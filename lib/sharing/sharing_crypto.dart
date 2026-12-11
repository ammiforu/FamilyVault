import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// End-to-end encryption used for sharing records with family members.
///
/// * Every account has an X25519 identity keypair. The public key is stored
///   on the server; the private key never leaves the device unencrypted.
/// * Each shared record is encrypted with its own random AES-256-GCM content
///   key. The record id is bound in as associated data, so the server cannot
///   swap one record's ciphertext for another's.
/// * The content key is "sealed" for each recipient: an ephemeral X25519
///   exchange with the recipient's public key, HKDF-SHA256, then AES-256-GCM.
/// * For restoring on a new device, the private key is backed up to the
///   server encrypted with a key derived from a sharing passphrase (Argon2id).
///
/// This is independent of the local vault encryption, which lives in
/// lib/services and is not touched here.
class SharingCrypto {
  SharingCrypto({Argon2Params? argon2})
      : _argon2Params = argon2 ?? Argon2Params.recommended;

  static const int _version = 1;
  static final _x25519 = X25519();
  static final _aes = AesGcm.with256bits();
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  final Argon2Params _argon2Params;

  // ------------------------------------------------------------ identity

  Future<SharingIdentity> generateIdentity() async {
    final pair = await _x25519.newKeyPair();
    final priv = await pair.extractPrivateKeyBytes();
    final pub = (await pair.extractPublicKey()).bytes;
    return SharingIdentity(Uint8List.fromList(priv), Uint8List.fromList(pub));
  }

  /// Encrypts the identity's private key with a passphrase so it can be kept
  /// on the server and restored on another device.
  Future<String> backupIdentity(SharingIdentity id, String passphrase) async {
    final rng = Random.secure();
    final salt = List<int>.generate(16, (_) => rng.nextInt(256));
    final key = await _passphraseKey(passphrase, salt, _argon2Params);
    final box = await _aes.encrypt(id.privateKey,
        secretKey: key, aad: utf8.encode('familyvault-identity-v1'));
    return jsonEncode({
      'v': _version,
      'kdf': 'argon2id',
      'm': _argon2Params.memoryKiB,
      't': _argon2Params.iterations,
      'p': _argon2Params.parallelism,
      'salt': base64.encode(salt),
      'box': base64.encode(box.concatenation()),
      'pub': base64.encode(id.publicKey),
    });
  }

  /// Throws [SharingCryptoException] if the passphrase is wrong.
  Future<SharingIdentity> restoreIdentity(String backup, String passphrase) async {
    try {
      final j = jsonDecode(backup) as Map<String, dynamic>;
      final params = Argon2Params(
          memoryKiB: j['m'] as int, iterations: j['t'] as int, parallelism: j['p'] as int);
      final key = await _passphraseKey(passphrase, base64.decode(j['salt'] as String), params);
      final box = SecretBox.fromConcatenation(base64.decode(j['box'] as String),
          nonceLength: 12, macLength: 16);
      final priv = await _aes.decrypt(box,
          secretKey: key, aad: utf8.encode('familyvault-identity-v1'));
      final pair = await _x25519.newKeyPairFromSeed(priv);
      final pub = (await pair.extractPublicKey()).bytes;
      if (base64.encode(pub) != j['pub']) {
        throw const SharingCryptoException('Key backup is inconsistent');
      }
      return SharingIdentity(Uint8List.fromList(priv), Uint8List.fromList(pub));
    } on SecretBoxAuthenticationError {
      throw const SharingCryptoException('Wrong sharing passphrase');
    } on FormatException {
      throw const SharingCryptoException('Key backup is damaged');
    }
  }

  static const _vaultWrapAad = 'familyvault-identity-vault-v1';

  /// Backs up the identity encrypted with a key from the vault (no separate
  /// passphrase). Anyone who can open the vault can open it; nobody else.
  Future<String> backupIdentityWithKey(SharingIdentity id, SecretKey key) async {
    final box = await _aes.encrypt(id.privateKey, secretKey: key, aad: utf8.encode(_vaultWrapAad));
    return jsonEncode({'v': 2, 'vk': base64.encode(box.concatenation()), 'pub': base64.encode(id.publicKey)});
  }

  /// True if [backup] was made by [backupIdentityWithKey].
  static bool hasVaultWrap(String backup) {
    try {
      return (jsonDecode(backup) as Map<String, dynamic>)['vk'] is String;
    } catch (_) {
      return false;
    }
  }

  /// Throws [SharingCryptoException] if [key] is not the one it was made with.
  Future<SharingIdentity> restoreIdentityWithKey(String backup, SecretKey key) async {
    try {
      final j = jsonDecode(backup) as Map<String, dynamic>;
      final box = SecretBox.fromConcatenation(base64.decode(j['vk'] as String), nonceLength: 12, macLength: 16);
      final priv = await _aes.decrypt(box, secretKey: key, aad: utf8.encode(_vaultWrapAad));
      final pair = await _x25519.newKeyPairFromSeed(priv);
      final pub = (await pair.extractPublicKey()).bytes;
      if (base64.encode(pub) != j['pub']) throw const SharingCryptoException('Key backup is inconsistent');
      return SharingIdentity(Uint8List.fromList(priv), Uint8List.fromList(pub));
    } on SecretBoxAuthenticationError {
      throw const SharingCryptoException('This sharing key belongs to a different vault');
    } on FormatException {
      throw const SharingCryptoException('Key backup is damaged');
    }
  }

  Future<SecretKey> _passphraseKey(String passphrase, List<int> salt, Argon2Params p) {
    final argon = Argon2id(
        memory: p.memoryKiB, iterations: p.iterations, parallelism: p.parallelism, hashLength: 32);
    return argon.deriveKeyFromPassword(password: passphrase, nonce: salt);
  }

  // ------------------------------------------------------------ records

  Future<Uint8List> newContentKey() async =>
      Uint8List.fromList(await (await _aes.newSecretKey()).extractBytes());

  Future<String> encryptRecord(String recordId, Map<String, dynamic> payload, Uint8List contentKey) async {
    final box = await _aes.encrypt(utf8.encode(jsonEncode(payload)),
        secretKey: SecretKey(contentKey), aad: _recordAad(recordId));
    return base64.encode([_version, ...box.concatenation()]);
  }

  Future<Map<String, dynamic>> decryptRecord(String recordId, String ciphertext, Uint8List contentKey) async {
    final raw = base64.decode(ciphertext);
    if (raw.isEmpty || raw[0] != _version) {
      throw const SharingCryptoException('Unknown record format');
    }
    try {
      final box = SecretBox.fromConcatenation(raw.sublist(1), nonceLength: 12, macLength: 16);
      final clear = await _aes.decrypt(box, secretKey: SecretKey(contentKey), aad: _recordAad(recordId));
      return jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
    } on SecretBoxAuthenticationError {
      throw const SharingCryptoException('Record was tampered with or key is wrong');
    }
  }

  List<int> _recordAad(String recordId) => utf8.encode('familyvault-record-v1:$recordId');

  // ------------------------------------------------------------ key sealing

  /// Seals [contentKey] so only the holder of [recipientPublicKey] can open it.
  Future<String> sealKeyFor(Uint8List recipientPublicKey, Uint8List contentKey) async {
    final eph = await _x25519.newKeyPair();
    final ephPub = (await eph.extractPublicKey()).bytes;
    final wrapKey = await _wrapKey(eph, recipientPublicKey, ephPub, recipientPublicKey);
    final box = await _aes.encrypt(contentKey, secretKey: wrapKey);
    return base64.encode([_version, ...ephPub, ...box.concatenation()]);
  }

  Future<Uint8List> openSealedKey(SharingIdentity me, String sealed) async {
    final raw = base64.decode(sealed);
    if (raw.length < 1 + 32 + 12 + 16 || raw[0] != _version) {
      throw const SharingCryptoException('Unknown key format');
    }
    final ephPub = raw.sublist(1, 33);
    final pair = await _x25519.newKeyPairFromSeed(me.privateKey);
    final wrapKey = await _wrapKey(pair, ephPub, ephPub, me.publicKey);
    try {
      final box = SecretBox.fromConcatenation(raw.sublist(33), nonceLength: 12, macLength: 16);
      return Uint8List.fromList(await _aes.decrypt(box, secretKey: wrapKey));
    } on SecretBoxAuthenticationError {
      throw const SharingCryptoException('This key was not sealed for you');
    }
  }

  /// X25519(mine, theirs) then HKDF, with both public keys bound into info.
  Future<SecretKey> _wrapKey(SimpleKeyPair mine, List<int> theirPub,
      List<int> ephemeralPub, List<int> recipientPub) async {
    final shared = await _x25519.sharedSecretKey(
        keyPair: mine, remotePublicKey: SimplePublicKey(theirPub, type: KeyPairType.x25519));
    return _hkdf.deriveKey(
        secretKey: shared,
        nonce: const <int>[],
        info: [...utf8.encode('familyvault-seal-v1'), ...ephemeralPub, ...recipientPub]);
  }

  // ------------------------------------------------------------ fingerprints

  /// A short code two people can compare in person (or on a call) to check
  /// the server handed out the right public key. 20 digits in groups of 5.
  static Future<String> safetyCode(Uint8List publicKey) async {
    final h = (await Sha256().hash(publicKey)).bytes;
    final groups = <String>[];
    for (var i = 0; i < 4; i++) {
      final n = (h[i * 3] << 16 | h[i * 3 + 1] << 8 | h[i * 3 + 2]) % 100000;
      groups.add(n.toString().padLeft(5, '0'));
    }
    return groups.join(' ');
  }
}

class SharingIdentity {
  SharingIdentity(this.privateKey, this.publicKey);
  final Uint8List privateKey;
  final Uint8List publicKey;
  String get publicKeyBase64 => base64.encode(publicKey);
}

class Argon2Params {
  const Argon2Params({required this.memoryKiB, required this.iterations, required this.parallelism});

  /// OWASP's minimum Argon2id setting (19 MiB, 2 passes, 1 lane).
  static const recommended = Argon2Params(memoryKiB: 19456, iterations: 2, parallelism: 1);

  final int memoryKiB;
  final int iterations;
  final int parallelism;
}

class SharingCryptoException implements Exception {
  const SharingCryptoException(this.message);
  final String message;
  @override
  String toString() => message;
}
