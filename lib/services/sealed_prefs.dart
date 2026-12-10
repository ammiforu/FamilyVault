// Small pieces of app state kept in SharedPreferences, encrypted with the
// vault data key (AES-256-GCM). Used for settings that name people, such as
// the dead man's switch contacts, family cards and the Drive share list.
import 'package:cryptography/cryptography.dart' show SecretKey;
import 'package:shared_preferences/shared_preferences.dart';

import 'storage_service.dart';
import 'vault_crypto.dart';

/// Thrown when sealed settings are read or written while the vault is
/// locked: they are encrypted with the vault key.
class VaultLockedException implements Exception {
  const VaultLockedException();
  @override
  String toString() => 'The vault is locked';
}

/// Encrypts small strings with the vault key. Returns null while locked.
abstract class VaultSealer {
  Future<String?> seal(String plain, String context);
  Future<String?> open(String sealed, String context);
}

/// Uses the open vault's data key.
class StorageVaultSealer implements VaultSealer {
  const StorageVaultSealer();
  @override
  Future<String?> seal(String plain, String context) => StorageService.instance.sealWithVaultKey(plain, context);
  @override
  Future<String?> open(String sealed, String context) => StorageService.instance.openWithVaultKey(sealed, context);
}

/// Uses a fixed key. For tests and tools.
class KeyVaultSealer implements VaultSealer {
  KeyVaultSealer(this.key);
  final SecretKey key;
  @override
  Future<String?> seal(String plain, String context) => VaultCrypto.encryptString(plain, key, context: context);
  @override
  Future<String?> open(String sealed, String context) => VaultCrypto.decryptString(sealed, key, context: context);
}

class SealedPrefs {
  /// Swappable for tests.
  static VaultSealer sealer = const StorageVaultSealer();

  /// Reads and decrypts [key]. If only the plain [legacyKey] exists (saved by
  /// an older version), it is encrypted under [key] and the plain copy
  /// removed. Null when nothing is saved. Throws [VaultLockedException]
  /// while locked.
  static Future<String?> read(String key, String context, {String? legacyKey, VaultSealer? using}) async {
    final s = using ?? sealer;
    final prefs = await SharedPreferences.getInstance();
    final sealed = prefs.getString(key);
    if (sealed != null && sealed.isNotEmpty) {
      final plain = await s.open(sealed, context);
      if (plain == null) throw const VaultLockedException();
      return plain;
    }
    if (legacyKey == null) return null;
    final legacy = prefs.getString(legacyKey);
    if (legacy == null || legacy.isEmpty) return null;
    await write(key, context, legacy, using: s); // encrypted copy first
    await prefs.remove(legacyKey);
    return legacy;
  }

  /// Encrypts [plain] and saves it under [key]. Throws
  /// [VaultLockedException] while locked.
  static Future<void> write(String key, String context, String plain, {VaultSealer? using}) async {
    final sealed = await (using ?? sealer).seal(plain, context);
    if (sealed == null) throw const VaultLockedException();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, sealed);
  }
}
