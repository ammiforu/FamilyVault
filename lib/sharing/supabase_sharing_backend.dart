import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'sharing_backend.dart';

/// Supabase connection settings, read at build time from
/// config/supabase.local.json via --dart-define-from-file:
///
/// * SUPABASE_URL: the main HTTPS address (e.g. the Cloudflare Tunnel URL).
/// * SUPABASE_LAN_URL: optional plain-HTTP address on the home network, used
///   only when the main address can't be reached.
/// * SUPABASE_ANON_KEY: the project's anon (public) key.
class SupabaseConfig {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const lanUrl = String.fromEnvironment('SUPABASE_LAN_URL');
  static const anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static bool get isSet => (url.isNotEmpty || lanUrl.isNotEmpty) && anonKey.isNotEmpty;

  static bool _initialized = false;
  static String? _activeUrl;

  /// The address in use after [ensureInitialized], for display.
  static String? get activeUrl => _activeUrl;

  /// Safe to call more than once; does nothing when not configured.
  static Future<void> ensureInitialized() async {
    if (!isSet || _initialized) return;
    try {
      final chosen = await chooseUrl(primary: url, fallback: lanUrl, isReachable: _healthy);
      await Supabase.initialize(url: chosen, anonKey: anonKey);
      _activeUrl = chosen;
      _initialized = true;
    } catch (_) {
      // Never block the app on the sync server; the sharing screen retries.
    }
  }

  /// Main address first; the fallback only if the main one is down and the
  /// fallback answers. If neither answers, stay on the main address.
  static Future<String> chooseUrl({
    required String primary,
    required String fallback,
    required Future<bool> Function(String) isReachable,
  }) async {
    if (fallback.isEmpty) return primary;
    if (primary.isEmpty) return fallback;
    if (await isReachable(primary)) return primary;
    if (await isReachable(fallback)) return fallback;
    return primary;
  }

  static Future<bool> _healthy(String base) async {
    try {
      final res = await http
          .get(Uri.parse('$base/auth/v1/health'), headers: {'apikey': anonKey})
          .timeout(const Duration(seconds: 3));
      return res.statusCode < 500;
    } catch (_) {
      return false;
    }
  }
}

class SupabaseSharingBackend implements SharingBackend {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  bool get isConfigured => SupabaseConfig.isSet && SupabaseConfig._initialized;

  @override
  BackendUser? get currentUser {
    if (!isConfigured) return null;
    final u = _db.auth.currentUser;
    return u == null ? null : BackendUser(id: u.id, email: u.email ?? '');
  }

  String get _uid => _db.auth.currentUser!.id;

  @override
  Future<void> sendSignInCode(String email) =>
      _db.auth.signInWithOtp(email: email.trim(), shouldCreateUser: true);

  @override
  Future<void> verifySignInCode(String email, String code) async {
    await _db.auth.verifyOTP(email: email.trim(), token: code.trim(), type: OtpType.email);
  }

  @override
  Future<void> signOut() => _db.auth.signOut();

  @override
  Future<RemoteProfile?> myProfile() async {
    final row = await _db.from('profiles').select().eq('id', _uid).maybeSingle();
    return row == null ? null : _profile(row);
  }

  @override
  Future<void> saveProfile({required String displayName, required String publicKey, required String keyBackup}) async {
    await _db.from('profiles').upsert({
      'id': _uid,
      'email': currentUser!.email,
      'display_name': displayName,
      'public_key': publicKey,
      'key_backup': keyBackup,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  @override
  Future<List<RemoteFamily>> myFamilies() async {
    final rows = await _db.from('families').select().order('created_at');
    return [for (final r in rows) RemoteFamily(id: r['id'], name: r['name'], ownerId: r['owner_id'])];
  }

  @override
  Future<RemoteFamily> createFamily(String name) async {
    final r = await _db.from('families').insert({'name': name, 'owner_id': _uid}).select().single();
    return RemoteFamily(id: r['id'], name: r['name'], ownerId: r['owner_id']);
  }

  @override
  Future<List<RemoteMember>> familyMembers(String familyId) async {
    final members = await _db.from('family_members').select().eq('family_id', familyId);
    final ids = [for (final m in members) m['user_id'] as String];
    if (ids.isEmpty) return [];
    final profiles = await _db.from('profiles').select().inFilter('id', ids);
    final byId = {for (final p in profiles) p['id'] as String: p};
    return [
      for (final m in members)
        if (byId[m['user_id']] case final p?)
          RemoteMember(
            userId: m['user_id'],
            role: m['role'],
            email: p['email'],
            displayName: p['display_name'],
            publicKey: p['public_key'],
          ),
    ];
  }

  @override
  Future<void> removeMember(String familyId, String userId) =>
      _db.from('family_members').delete().eq('family_id', familyId).eq('user_id', userId);

  @override
  Future<void> inviteByEmail(String familyId, String email) => _db.from('family_invites').insert({
        'family_id': familyId,
        'email': email.trim().toLowerCase(),
        'invited_by': _uid,
      });

  @override
  Future<List<RemoteInvite>> invitesSentFor(String familyId) async {
    final rows = await _db.from('family_invites').select().eq('family_id', familyId).eq('status', 'pending');
    return rows.map(_invite).toList();
  }

  @override
  Future<List<RemoteInvite>> invitesForMe() async {
    final rows = await _db
        .from('family_invites')
        .select()
        .eq('status', 'pending')
        .ilike('email', currentUser!.email);
    return rows.map(_invite).toList();
  }

  @override
  Future<void> revokeInvite(String inviteId) =>
      _db.from('family_invites').update({'status': 'revoked'}).eq('id', inviteId);

  @override
  Future<String> acceptInvite(String inviteId) async =>
      await _db.rpc('accept_invite', params: {'invite_id': inviteId}) as String;

  @override
  Future<void> upsertRecord({
    required String id,
    required String familyId,
    required String ciphertext,
    required Map<String, String> wrappedKeysByUser,
  }) =>
      _db.rpc('share_record', params: {'rid': id, 'fid': familyId, 'ct': ciphertext, 'keys': wrappedKeysByUser});

  @override
  Future<void> deleteRecord(String id) => _db.from('shared_records').delete().eq('id', id);

  @override
  Future<List<RemoteRecord>> readableRecords() async {
    final keys = await _db.from('record_keys').select().eq('recipient_id', _uid);
    final keyByRecord = {for (final k in keys) k['record_id'] as String: k['wrapped_key'] as String};
    if (keyByRecord.isEmpty) return [];
    final rows = await _db.from('shared_records').select().inFilter('id', keyByRecord.keys.toList());
    return [
      for (final r in rows)
        RemoteRecord(
          id: r['id'],
          ownerId: r['owner_id'],
          familyId: r['family_id'],
          ciphertext: r['ciphertext'],
          wrappedKey: keyByRecord[r['id']]!,
          updatedAt: DateTime.parse(r['updated_at']),
        ),
    ];
  }

  @override
  Future<List<String>> recipientsOf(String recordId) async {
    final rows = await _db.from('record_keys').select('recipient_id').eq('record_id', recordId);
    return [for (final r in rows) r['recipient_id'] as String];
  }

  RemoteProfile _profile(Map<String, dynamic> r) => RemoteProfile(
        id: r['id'],
        email: r['email'],
        displayName: r['display_name'],
        publicKey: r['public_key'],
        keyBackup: r['key_backup'],
      );

  RemoteInvite _invite(Map<String, dynamic> r) =>
      RemoteInvite(id: r['id'], familyId: r['family_id'], email: r['email'], status: r['status']);
}
