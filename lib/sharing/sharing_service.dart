import 'dart:convert';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import 'sharing_backend.dart';
import 'sharing_crypto.dart';

/// A record as it travels between family members. Everything here, including
/// the type and title, is inside the ciphertext.
class SharedPayload {
  SharedPayload({required this.type, required this.localId, required this.title, required this.data});

  /// 'vault_item' or 'property' for now.
  final String type;
  final String localId;
  final String title;
  final Map<String, dynamic> data;

  Map<String, dynamic> toJson() => {'type': type, 'localId': localId, 'title': title, 'data': data};

  factory SharedPayload.fromJson(Map<String, dynamic> j) => SharedPayload(
        type: j['type'] as String? ?? 'unknown',
        localId: j['localId'] as String? ?? '',
        title: j['title'] as String? ?? 'Untitled',
        data: (j['data'] as Map?)?.cast<String, dynamic>() ?? const {},
      );

  /// The same local record always maps to the same server row, so sharing it
  /// again updates it instead of making a copy.
  String get recordId => const Uuid().v5(_namespace, '$type:$localId');
  static const _namespace = '6f1e3b52-6c1a-4f4e-9d1e-8a2f6a7c0b11';
}

class SharedRecordView {
  SharedRecordView({required this.recordId, required this.ownerId, required this.payload, required this.updatedAt});
  final String recordId;
  final String ownerId;
  final SharedPayload payload;
  final DateTime updatedAt;
}

class SharingException implements Exception {
  const SharingException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Account, family and sharing logic. UI talks to this; it talks to a
/// [SharingBackend] and does all encryption on the device.
class SharingService {
  SharingService(this.backend, {SharingCrypto? crypto}) : crypto = crypto ?? SharingCrypto();

  final SharingBackend backend;
  final SharingCrypto crypto;

  SharingIdentity? _identity;
  bool get isUnlocked => _identity != null;
  BackendUser? get user => backend.currentUser;

  Future<bool> hasKeys() async => (await backend.myProfile()) != null;

  /// First time on this account: make a keypair and store it on the server,
  /// encrypted with [passphrase]. Later or on another device: unlock it.
  Future<void> setUpOrUnlock({required String passphrase, String displayName = ''}) async {
    final existing = await backend.myProfile();
    if (existing != null) {
      _identity = await crypto.restoreIdentity(existing.keyBackup, passphrase);
      if (_identity!.publicKeyBase64 != existing.publicKey) {
        _identity = null;
        throw const SharingException('Your key backup does not match your public key');
      }
      return;
    }
    if (passphrase.length < 10) {
      throw const SharingException('Use a sharing passphrase of at least 10 characters');
    }
    final id = await crypto.generateIdentity();
    final backup = await crypto.backupIdentity(id, passphrase);
    await backend.saveProfile(displayName: displayName, publicKey: id.publicKeyBase64, keyBackup: backup);
    _identity = id;
  }

  void lock() => _identity = null;

  Future<String> mySafetyCode() async => SharingCrypto.safetyCode(_requireIdentity().publicKey);

  // ------------------------------------------------------------ families

  /// The owner's family, created on first use.
  Future<RemoteFamily> ensureMyFamily({String name = 'My family'}) async {
    final me = _requireUser();
    final families = await backend.myFamilies();
    for (final f in families) {
      if (f.ownerId == me.id) return f;
    }
    return backend.createFamily(name);
  }

  // ------------------------------------------------------------ sharing

  /// Encrypts [payload] and gives a key to each of [recipientIds] (and to you,
  /// so your other devices can read it). Anyone who had a key before but is
  /// not in the list loses access: a fresh content key is used every time.
  Future<void> share(SharedPayload payload, {required String familyId, required Iterable<String> recipientIds}) async {
    final me = _requireUser();
    final id = _requireIdentity();
    final members = {for (final m in await backend.familyMembers(familyId)) m.userId: m};

    final keyHolders = {me.id, ...recipientIds};
    final contentKey = await crypto.newContentKey();
    final wrapped = <String, String>{};
    for (final uid in keyHolders) {
      final pub = uid == me.id ? id.publicKey : _publicKeyOf(members[uid], uid);
      wrapped[uid] = await crypto.sealKeyFor(pub, contentKey);
    }
    final ct = await crypto.encryptRecord(payload.recordId, payload.toJson(), contentKey);
    await backend.upsertRecord(id: payload.recordId, familyId: familyId, ciphertext: ct, wrappedKeysByUser: wrapped);
  }

  /// Stops sharing the record with everyone and deletes it from the server.
  Future<void> unshare(SharedPayload payload) => backend.deleteRecord(payload.recordId);

  /// Who currently holds a key, not counting you.
  Future<Set<String>> recipientsOf(SharedPayload payload) async {
    final me = _requireUser();
    return (await backend.recipientsOf(payload.recordId)).where((u) => u != me.id).toSet();
  }

  /// Records other family members shared with you.
  Future<List<SharedRecordView>> sharedWithMe() async =>
      (await _readable()).where((r) => r.ownerId != _requireUser().id).toList();

  /// Records you have shared.
  Future<List<SharedRecordView>> sharedByMe() async =>
      (await _readable()).where((r) => r.ownerId == _requireUser().id).toList();

  Future<List<SharedRecordView>> _readable() async {
    final id = _requireIdentity();
    final out = <SharedRecordView>[];
    for (final r in await backend.readableRecords()) {
      try {
        final key = await crypto.openSealedKey(id, r.wrappedKey);
        final json = await crypto.decryptRecord(r.id, r.ciphertext, key);
        out.add(SharedRecordView(
            recordId: r.id, ownerId: r.ownerId, payload: SharedPayload.fromJson(json), updatedAt: r.updatedAt));
      } on SharingCryptoException {
        // Skip anything that fails to decrypt rather than hiding everything.
        continue;
      }
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  Uint8List _publicKeyOf(RemoteMember? m, String uid) {
    if (m == null) throw SharingException('$uid is not in this family');
    return Uint8List.fromList(base64.decode(m.publicKey));
  }

  BackendUser _requireUser() => backend.currentUser ?? (throw const SharingException('Sign in first'));
  SharingIdentity _requireIdentity() =>
      _identity ?? (throw const SharingException('Unlock sharing with your passphrase first'));
}
