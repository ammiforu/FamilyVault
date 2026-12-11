// Connects the dead man's switch to the FamilyVault server (Supabase) and
// to the end-to-end sharing crypto. See switch_backend.dart for the flow and
// supabase/migrations/*_dead_mans_switch.sql for the server side.

import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../sharing/sharing_crypto.dart';
import '../sharing/supabase_sharing_backend.dart';
import 'emergency_access.dart';
import 'release_builder.dart';
import 'switch_backend.dart';
import 'switch_controller.dart';
import 'switch_models.dart';

/// Looks up a recipient's account id and X25519 public key by email.
/// Returns null when they have no account visible to the owner.
typedef RecipientKeyLookup = Future<({String userId, Uint8List publicKey})?> Function(
    String email);

/// The associated data bound into a release package's encryption.
String releaseRecordId(String contactId) => 'dms-release:$contactId';

/// Encrypts each package with a fresh content key and seals that key to the
/// recipient's public key. The recipient opens it with
/// `SharingCrypto.openSealedKey` then `decryptRecord(releaseRecordId(...))`.
class SharingReleaseSealer implements ReleaseSealer {
  SharingReleaseSealer({
    required this.lookup,
    SharingCrypto? crypto,
    bool Function()? available,
  })  : crypto = crypto ?? SharingCrypto(),
        _available = available ?? (() => true);

  final RecipientKeyLookup lookup;
  final SharingCrypto crypto;
  final bool Function() _available;

  @override
  bool get isAvailable => _available();

  @override
  Future<SealedPackage> seal(ReleasePackage package) async {
    final c = package.contact;
    final recipient = c.email.trim().isEmpty ? null : await lookup(c.email.trim());
    if (recipient == null) throw RecipientNotReachable(c.name);
    final key = await crypto.newContentKey();
    final ciphertext = await crypto.encryptRecord(releaseRecordId(c.id), package.toJson(), key);
    final wrapped = await crypto.sealKeyFor(recipient.publicKey, key);
    return SealedPackage(
      contactId: c.id,
      recipientEmail: c.email.trim(),
      recipientUserId: recipient.userId,
      ciphertext: ciphertext,
      wrappedKey: wrapped,
    );
  }
}

class SupabaseSwitchBackend implements SwitchBackend, EmergencyBackend {
  SupabaseClient get _db => Supabase.instance.client;

  bool get _ready {
    if (!SupabaseConfig.isSet) return false;
    try {
      return _db.auth.currentUser != null;
    } catch (_) {
      return false; // Supabase not initialized yet.
    }
  }

  String get _uid => _db.auth.currentUser!.id;

  @override
  bool get isConnected => _ready;

  static String _interval(Duration d) => '${d.inHours} hours';

  @override
  Future<void> pushPolicy(SwitchPolicy p) async {
    if (!_ready) return;
    final settings = {
      'enabled': p.enabled,
      'check_in_interval': _interval(p.checkInInterval),
      'grace_period': _interval(p.gracePeriod),
      'reminder_leads': p.reminderLeadTimes.map(_interval).toList(),
      'grace_reminder_every': _interval(p.graceReminderEvery),
      'emergency_wait': p.emergencyWait == null ? null : _interval(p.emergencyWait!),
    };
    // No upsert: owners may not update owner_id, which upsert would touch.
    final updated = await _db
        .from('dms_policies')
        .update({...settings, 'updated_at': DateTime.now().toUtc().toIso8601String()})
        .eq('owner_id', _uid)
        .select('owner_id');
    if ((updated as List).isEmpty) {
      await _db.from('dms_policies').insert({...settings, 'owner_id': _uid});
    }
  }

  @override
  Future<void> recordCheckIn(DateTime at) async {
    if (!_ready) return;
    await _db.rpc('dms_check_in');
  }

  @override
  Future<void> escrowPackages(List<SealedPackage> packages) async {
    if (!_ready) return;
    await clearEscrow();
    if (packages.isEmpty) return;
    await _db.from('dms_escrow').insert(packages
        .map((p) => {
              'owner_id': _uid,
              'contact_id': p.contactId,
              'recipient_email': p.recipientEmail,
              'recipient_user_id': p.recipientUserId,
              'ciphertext': p.ciphertext,
              'wrapped_key': p.wrappedKey,
            })
        .toList());
  }

  @override
  Future<void> clearEscrow() async {
    if (!_ready) return;
    await _db.from('dms_escrow').delete().eq('owner_id', _uid).eq('released', false);
  }

  EmergencyRequest _req(Map<String, dynamic> r) => EmergencyRequest(
        id: r['id'] as String,
        escrowId: r['escrow_id'] as String? ?? '',
        contactId: r['contact_id'] as String? ?? '',
        contactName: r['contact_name'] as String? ?? '',
        requestedAt: DateTime.parse(r['requested_at'] as String),
        wait: Duration(hours: (r['wait_hours'] as num).toInt()),
        status: EmergencyStatus.values.asNameMap()[r['status']] ?? EmergencyStatus.pending,
        decidedAt: r['decided_at'] == null ? null : DateTime.parse(r['decided_at'] as String),
      );

  @override
  Future<List<EmergencyRequest>> incomingRequests() async {
    if (!_ready) return const [];
    final rows = await _db.rpc('dms_emergency_incoming') as List<dynamic>;
    return [for (final r in rows) _req(r as Map<String, dynamic>)];
  }

  @override
  Future<void> respond(String requestId, {required bool approve}) async {
    if (!_ready) return;
    await _db.rpc('dms_emergency_respond', params: {'p_request': requestId, 'p_approve': approve});
  }

  @override
  Future<List<EmergencyOffer>> offers() async {
    if (!_ready) return const [];
    final rows = await _db.rpc('dms_emergency_offers') as List<dynamic>;
    return [
      for (final r in rows)
        EmergencyOffer(
          escrowId: (r as Map<String, dynamic>)['escrow_id'] as String,
          ownerName: r['owner_name'] as String? ?? '',
          ownerEmail: r['owner_email'] as String? ?? '',
          wait: Duration(hours: (r['wait_hours'] as num).toInt()),
        ),
    ];
  }

  @override
  Future<List<EmergencyRequest>> myRequests() async {
    if (!_ready) return const [];
    final rows = await _db.rpc('dms_emergency_mine') as List<dynamic>;
    return [for (final r in rows) _req(r as Map<String, dynamic>)];
  }

  @override
  Future<void> request(String escrowId) async {
    if (!_ready) return;
    await _db.rpc('dms_emergency_request', params: {'p_escrow': escrowId});
  }

  /// Public key of a family member, by email. Profiles RLS only shows people
  /// who share a family with the owner.
  Future<({String userId, Uint8List publicKey})?> lookupRecipient(String email) async {
    final row = await _db
        .from('profiles')
        .select('id, public_key')
        .ilike('email', email)
        .maybeSingle();
    if (row == null) return null;
    final key = base64.decode(row['public_key'] as String);
    if (key.length != 32) return null;
    return (userId: row['id'] as String, publicKey: Uint8List.fromList(key));
  }
}

/// Points the app's switch at the server when it is configured. Safe to call
/// repeatedly; does nothing in builds without Supabase settings.
Future<void> connectSwitchToServer([SwitchController? controller]) async {
  if (!SupabaseConfig.isSet) return;
  await SupabaseConfig.ensureInitialized();
  final c = controller ?? SwitchController.instance;
  if (c.backend is SupabaseSwitchBackend) return;
  final backend = SupabaseSwitchBackend();
  c.backend = backend;
  c.sealer = SharingReleaseSealer(
    lookup: backend.lookupRecipient,
    available: () => backend.isConnected,
  );
}
