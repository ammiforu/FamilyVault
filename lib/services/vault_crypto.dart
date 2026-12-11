// Pure-Dart cryptography core for FamilyVault.
//
// No Flutter imports here so it can be unit-tested with plain `dart test`
// and reused by other modules (e.g. the dead man's switch release packages).
//
// Design:
//   * A random 256-bit data key (DEK) encrypts the vault with AES-256-GCM.
//   * The DEK is "wrapped" (encrypted) with a key-encryption key (KEK)
//     derived from the owner's passphrase with Argon2id and a random salt.
//   * Unlocking = deriving the KEK and successfully unwrapping the DEK. The
//     GCM authentication tag proves the passphrase is right, so no separate
//     password hash is stored.
//   * Changing the passphrase only re-wraps the DEK; the vault is untouched.
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

/// Thrown when a passphrase is wrong or ciphertext has been tampered with.
class VaultCryptoException implements Exception {
  final String message;
  VaultCryptoException(this.message);
  @override
  String toString() => 'VaultCryptoException: $message';
}

/// Argon2id cost parameters. Stored next to the salt so they can be raised
/// later without breaking old vaults or backups.
class KdfParams {
  /// Memory in KiB.
  final int memoryKiB;
  final int iterations;
  final int parallelism;
  final Uint8List salt;

  const KdfParams({required this.memoryKiB, required this.iterations, required this.parallelism, required this.salt});

  // GUESS: OWASP 2024+ minimum recommendation for Argon2id
  // (19 MiB, 2 passes, 1 lane). Pure-Dart Argon2 is slower than native, so
  // this is a balance between brute-force cost and unlock time on phones.
  static const int defaultMemoryKiB = 19456;
  static const int defaultIterations = 2;
  static const int defaultParallelism = 1;

  factory KdfParams.fresh() => KdfParams(
    memoryKiB: defaultMemoryKiB,
    iterations: defaultIterations,
    parallelism: defaultParallelism,
    salt: VaultCrypto.randomBytes(16),
  );

  Map<String, dynamic> toJson() => {
    'alg': 'argon2id',
    'm': memoryKiB,
    't': iterations,
    'p': parallelism,
    'salt': base64.encode(salt),
  };

  factory KdfParams.fromJson(Map<String, dynamic> json) {
    if (json['alg'] != 'argon2id') {
      throw VaultCryptoException('Unsupported key derivation: ${json['alg']}');
    }
    return KdfParams(
      memoryKiB: json['m'] as int,
      iterations: json['t'] as int,
      parallelism: json['p'] as int,
      salt: base64.decode(json['salt'] as String),
    );
  }
}

class VaultCrypto {
  static final AesGcm _aes = AesGcm.with256bits();
  static const int nonceLength = 12;
  static const int macLength = 16;

  static Uint8List randomBytes(int length) {
    final rnd = Random.secure();
    return Uint8List.fromList(List<int>.generate(length, (_) => rnd.nextInt(256)));
  }

  /// Fresh random 256-bit AES key.
  static Future<SecretKey> generateKey() => _aes.newSecretKey();

  static Future<Uint8List> exportKey(SecretKey key) async => Uint8List.fromList(await key.extractBytes());

  static SecretKey importKey(List<int> bytes) {
    if (bytes.length != 32) throw VaultCryptoException('Key must be 32 bytes');
    return SecretKeyData(List<int>.from(bytes));
  }

  /// Derives a 256-bit key from a passphrase with Argon2id. Slow on purpose.
  ///
  /// Uses the pure-Dart implementation explicitly so results are identical on
  /// every platform (mobile, desktop and web).
  static Future<SecretKey> deriveKeyFromPassphrase(String passphrase, KdfParams params) async {
    final argon = DartArgon2id(
      parallelism: params.parallelism,
      memory: params.memoryKiB,
      iterations: params.iterations,
      hashLength: 32,
    );
    return argon.deriveKey(secretKey: SecretKey(utf8.encode(passphrase)), nonce: params.salt);
  }

  /// AES-256-GCM. Output layout: nonce(12) || ciphertext || tag(16).
  static Future<Uint8List> encryptBytes(List<int> plain, SecretKey key, {List<int> aad = const []}) async {
    final box = await _aes.encrypt(plain, secretKey: key, nonce: _aes.newNonce(), aad: aad);
    return Uint8List.fromList(box.concatenation());
  }

  static Future<Uint8List> decryptBytes(List<int> blob, SecretKey key, {List<int> aad = const []}) async {
    if (blob.length < nonceLength + macLength) {
      throw VaultCryptoException('Ciphertext too short');
    }
    try {
      final box = SecretBox.fromConcatenation(blob, nonceLength: nonceLength, macLength: macLength);
      final plain = await _aes.decrypt(box, secretKey: key, aad: aad);
      return Uint8List.fromList(plain);
    } on SecretBoxAuthenticationError {
      throw VaultCryptoException('Wrong key or data was modified');
    }
  }

  static Future<String> encryptString(String plain, SecretKey key, {String context = ''}) async =>
      base64.encode(await encryptBytes(utf8.encode(plain), key, aad: utf8.encode(context)));

  static Future<String> decryptString(String blobBase64, SecretKey key, {String context = ''}) async {
    final Uint8List blob;
    try {
      blob = base64.decode(blobBase64.trim());
    } on FormatException {
      throw VaultCryptoException('Not a valid encrypted payload');
    }
    return utf8.decode(await decryptBytes(blob, key, aad: utf8.encode(context)));
  }
}

/// The passphrase-protected wrapper around the vault data key.
/// Serialized to JSON and stored in SharedPreferences.
class Keyring {
  static const int formatVersion = 3;
  static const String _wrapContext = 'FamilyVault/keyring/v3';

  final KdfParams kdf;
  final String wrappedKey; // base64(nonce || enc(DEK) || tag)

  const Keyring({required this.kdf, required this.wrappedKey});

  /// Creates a brand-new data key protected by [passphrase].
  /// Returns the keyring to persist and the unwrapped key for this session.
  static Future<(Keyring, SecretKey)> create(String passphrase, {KdfParams? params}) async {
    final dek = await VaultCrypto.generateKey();
    final ring = await wrap(dek, passphrase, params: params);
    return (ring, dek);
  }

  /// Wraps an existing data key with a (new) passphrase.
  static Future<Keyring> wrap(SecretKey dek, String passphrase, {KdfParams? params}) async {
    final kdf = params ?? KdfParams.fresh();
    final kek = await VaultCrypto.deriveKeyFromPassphrase(passphrase, kdf);
    final wrapped = await VaultCrypto.encryptBytes(
      await VaultCrypto.exportKey(dek),
      kek,
      aad: utf8.encode(_wrapContext),
    );
    return Keyring(kdf: kdf, wrappedKey: base64.encode(wrapped));
  }

  /// Returns the data key, or throws [VaultCryptoException] if the
  /// passphrase is wrong.
  Future<SecretKey> unlock(String passphrase) async {
    final kek = await VaultCrypto.deriveKeyFromPassphrase(passphrase, kdf);
    final raw = await VaultCrypto.decryptBytes(base64.decode(wrappedKey), kek, aad: utf8.encode(_wrapContext));
    return VaultCrypto.importKey(raw);
  }

  String toJsonString() => json.encode({'v': formatVersion, 'kdf': kdf.toJson(), 'wrappedKey': wrappedKey});

  factory Keyring.fromJsonString(String s) {
    final m = json.decode(s) as Map<String, dynamic>;
    if (m['v'] != formatVersion) throw VaultCryptoException('Unsupported keyring version ${m['v']}');
    return Keyring(kdf: KdfParams.fromJson(m['kdf'] as Map<String, dynamic>), wrappedKey: m['wrappedKey'] as String);
  }
}

/// Self-contained encrypted backup file (.fvbackup).
///
/// Binary layout:
///   "FVBK" (4 bytes) | version (1 byte) | header length (4 bytes, big endian)
///   | header JSON (UTF-8: KDF params incl. salt) | nonce || ciphertext || tag
///
/// The whole prefix (magic..header) is authenticated as GCM associated data,
/// so the KDF parameters cannot be swapped without detection. The key is
/// derived from the backup password alone, so the file can be restored on a
/// new device that has never seen this vault.
class EncryptedBackupFile {
  static const List<int> magic = [0x46, 0x56, 0x42, 0x4B]; // FVBK
  static const int version = 1;

  static bool looksLikeBackup(List<int> bytes) =>
      bytes.length > 9 && bytes[0] == magic[0] && bytes[1] == magic[1] && bytes[2] == magic[2] && bytes[3] == magic[3];

  static Future<Uint8List> seal(List<int> plain, String password, {KdfParams? params}) async {
    final kdf = params ?? KdfParams.fresh();
    final header = utf8.encode(json.encode({'kdf': kdf.toJson(), 'cipher': 'AES-256-GCM'}));
    final prefix = BytesBuilder()
      ..add(magic)
      ..addByte(version)
      ..add((ByteData(4)..setUint32(0, header.length)).buffer.asUint8List())
      ..add(header);
    final prefixBytes = prefix.toBytes();
    final key = await VaultCrypto.deriveKeyFromPassphrase(password, kdf);
    final body = await VaultCrypto.encryptBytes(plain, key, aad: prefixBytes);
    return (BytesBuilder()
          ..add(prefixBytes)
          ..add(body))
        .toBytes();
  }

  static Future<Uint8List> open(List<int> file, String password) async {
    if (!looksLikeBackup(file)) throw VaultCryptoException('Not a FamilyVault backup file');
    if (file[4] != version) throw VaultCryptoException('Unsupported backup version ${file[4]}');
    final bytes = Uint8List.fromList(file);
    final headerLen = ByteData.sublistView(bytes, 5, 9).getUint32(0);
    final headerEnd = 9 + headerLen;
    if (headerEnd > bytes.length) throw VaultCryptoException('Backup file is truncated');
    final header = json.decode(utf8.decode(bytes.sublist(9, headerEnd))) as Map<String, dynamic>;
    final kdf = KdfParams.fromJson(header['kdf'] as Map<String, dynamic>);
    final key = await VaultCrypto.deriveKeyFromPassphrase(password, kdf);
    try {
      return await VaultCrypto.decryptBytes(bytes.sublist(headerEnd), key, aad: bytes.sublist(0, headerEnd));
    } on VaultCryptoException {
      throw VaultCryptoException('Wrong backup password, or the file is damaged');
    }
  }
}

/// Escalating delay after repeated wrong passphrases.
class UnlockThrottle {
  // GUESS: 5 free attempts, then 30s doubling up to 1 hour. No auto-wipe,
  // because wiping a family vault after typos is worse than the risk here.
  static const int freeAttempts = 5;
  static const Duration baseDelay = Duration(seconds: 30);
  static const Duration maxDelay = Duration(hours: 1);

  static Duration delayAfter(int failedAttempts) {
    if (failedAttempts < freeAttempts) return Duration.zero;
    final exp = failedAttempts - freeAttempts;
    if (exp >= 7) return maxDelay; // 30s * 2^7 = 64 min > cap
    final d = baseDelay * (1 << exp);
    return d > maxDelay ? maxDelay : d;
  }
}

/// Minimum passphrase rules shown on setup / change.
class PassphrasePolicy {
  // GUESS: 10 characters minimum; long passphrases beat complexity rules.
  static const int minLength = 10;

  static String? validate(String passphrase) {
    if (passphrase.length < minLength) {
      return 'Use at least $minLength characters. A few random words works well.';
    }
    if (RegExp(r'^\d+$').hasMatch(passphrase)) {
      return 'Numbers only are easy to guess. Add some words or letters.';
    }
    return null;
  }
}

/// A long random code that opens the vault if the passphrase is forgotten.
///
/// 25 characters from a 30-letter alphabet (about 122 bits, far beyond
/// guessing), shown as five groups of five. The alphabet leaves out 0, O, 1,
/// I, L and U so it is easy to copy by hand and read back.
class RecoveryCode {
  static const String alphabet = 'ABCDEFGHJKMNPQRSTVWXYZ23456789';
  static const int length = 25;

  static String generate() {
    final rnd = Random.secure();
    return format(List.generate(length, (_) => alphabet[rnd.nextInt(alphabet.length)]).join());
  }

  /// Groups of five separated by dashes.
  static String format(String raw) {
    final out = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      if (i > 0 && i % 5 == 0) out.write('-');
      out.write(raw[i]);
    }
    return out.toString();
  }

  /// The canonical form: uppercase, grouped, spaces and dashes ignored.
  static String normalize(String input) =>
      format(input.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), ''));

  static bool looksValid(String input) {
    final raw = normalize(input).replaceAll('-', '');
    return raw.length == length && raw.split('').every(alphabet.contains);
  }
}

/// Derives a separate key for one purpose from the vault data key, so the
/// data key itself is never used for anything but the vault.
class SubKeys {
  static final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  static Future<SecretKey> derive(SecretKey dataKey, String purpose) =>
      _hkdf.deriveKey(secretKey: dataKey, info: utf8.encode(purpose), nonce: const <int>[]);
}

/// Backup that carries its own key (.fvbackup, version 2).
///
/// The vault is encrypted with the vault's own data key, and the header holds
/// that data key wrapped twice: once by the passphrase and once by the
/// recovery code. So a new phone opens it with either one, gets the same data
/// key back (fingerprint, sharing key and other devices keep working), and no
/// separate backup password is needed.
///
/// Binary layout: "FVBK" | 2 | header length (4 bytes, big endian) | header
/// JSON | nonce || ciphertext || tag. The prefix is authenticated as GCM
/// associated data.
class KeyedBackupFile {
  static const int version = 2;

  static Future<Uint8List> seal(
    List<int> plain, {
    required SecretKey dataKey,
    required String keyring,
    String? recoveryKeyring,
  }) async {
    final header = utf8.encode(json.encode({
      'cipher': 'AES-256-GCM',
      'keyring': keyring,
      if (recoveryKeyring != null) 'recovery': recoveryKeyring,
    }));
    final prefix = (BytesBuilder()
          ..add(EncryptedBackupFile.magic)
          ..addByte(version)
          ..add((ByteData(4)..setUint32(0, header.length)).buffer.asUint8List())
          ..add(header))
        .toBytes();
    final body = await VaultCrypto.encryptBytes(plain, dataKey, aad: prefix);
    return (BytesBuilder()
          ..add(prefix)
          ..add(body))
        .toBytes();
  }

  static bool isKeyed(List<int> file) => EncryptedBackupFile.looksLikeBackup(file) && file[4] == version;

  /// Opens with the passphrase or the recovery code (either works). Returns
  /// the contents, the data key and the two keyrings to install locally.
  static Future<KeyedBackupContents> open(List<int> file, String secret) async {
    if (!isKeyed(file)) throw VaultCryptoException('Not a FamilyVault backup file');
    final bytes = Uint8List.fromList(file);
    final headerLen = ByteData.sublistView(bytes, 5, 9).getUint32(0);
    final headerEnd = 9 + headerLen;
    if (headerEnd > bytes.length) throw VaultCryptoException('Backup file is truncated');
    final header = json.decode(utf8.decode(bytes.sublist(9, headerEnd))) as Map<String, dynamic>;
    final keyring = header['keyring'] as String;
    final recovery = header['recovery'] as String?;

    SecretKey? dek;
    try {
      dek = await Keyring.fromJsonString(keyring).unlock(secret);
    } on VaultCryptoException {
      if (recovery != null && RecoveryCode.looksValid(secret)) {
        try {
          dek = await Keyring.fromJsonString(recovery).unlock(RecoveryCode.normalize(secret));
        } on VaultCryptoException {
          dek = null;
        }
      }
    }
    if (dek == null) throw VaultCryptoException('Wrong passphrase or recovery code');
    try {
      final plain = await VaultCrypto.decryptBytes(bytes.sublist(headerEnd), dek, aad: bytes.sublist(0, headerEnd));
      return KeyedBackupContents(plain: plain, dataKey: dek, keyring: keyring, recoveryKeyring: recovery);
    } on VaultCryptoException {
      throw VaultCryptoException('The backup file is damaged');
    }
  }
}

class KeyedBackupContents {
  const KeyedBackupContents({required this.plain, required this.dataKey, required this.keyring, this.recoveryKeyring});
  final Uint8List plain;
  final SecretKey dataKey;
  final String keyring;
  final String? recoveryKeyring;
}
