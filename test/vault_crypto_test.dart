import 'dart:convert';
import 'dart:typed_data';

import 'package:family_vault/services/vault_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

// Cheap Argon2 settings so the tests run fast. Production uses KdfParams.fresh().
KdfParams fastParams() => KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1, salt: VaultCrypto.randomBytes(16));

void main() {
  group('AES-GCM', () {
    test('round-trips and uses a fresh nonce each time', () async {
      final key = await VaultCrypto.generateKey();
      final a = await VaultCrypto.encryptString('hello vault', key, context: 'ctx');
      final b = await VaultCrypto.encryptString('hello vault', key, context: 'ctx');
      expect(a, isNot(equals(b)));
      expect(await VaultCrypto.decryptString(a, key, context: 'ctx'), 'hello vault');
    });

    test('rejects the wrong key, wrong context and tampering', () async {
      final key = await VaultCrypto.generateKey();
      final other = await VaultCrypto.generateKey();
      final blob = await VaultCrypto.encryptBytes(utf8.encode('secret'), key, aad: [1, 2]);
      expect(() => VaultCrypto.decryptBytes(blob, other, aad: [1, 2]), throwsA(isA<VaultCryptoException>()));
      expect(() => VaultCrypto.decryptBytes(blob, key, aad: [9]), throwsA(isA<VaultCryptoException>()));
      final tampered = List<int>.from(blob)..[20] ^= 1;
      expect(() => VaultCrypto.decryptBytes(tampered, key, aad: [1, 2]), throwsA(isA<VaultCryptoException>()));
    });
  });

  group('Argon2id', () {
    test('is deterministic for the same passphrase and salt', () async {
      // Deterministic: same passphrase + salt + params => same key.
      final p = KdfParams(
        memoryKiB: 64,
        iterations: 2,
        parallelism: 1,
        salt: Uint8List.fromList(List<int>.filled(16, 7)),
      );
      final k1 = await VaultCrypto.exportKey(await VaultCrypto.deriveKeyFromPassphrase('pass phrase', p));
      final k2 = await VaultCrypto.exportKey(await VaultCrypto.deriveKeyFromPassphrase('pass phrase', p));
      final k3 = await VaultCrypto.exportKey(await VaultCrypto.deriveKeyFromPassphrase('pass phrasf', p));
      expect(k1, equals(k2));
      expect(k1, isNot(equals(k3)));
      expect(k1.length, 32);
      // Cross-checked against the reference Argon2 implementation (argon2-cffi).
      expect(
        k1.map((x) => x.toRadixString(16).padLeft(2, '0')).join(),
        '2bba619c1f924a37f2d149c663a72a0198e69258f283ac1db3bbe511c7aa88f3',
      );
    });
  });

  group('Keyring', () {
    test('unlocks with the right passphrase only', () async {
      final (ring, dek) = await Keyring.create('correct horse battery', params: fastParams());
      final restored = Keyring.fromJsonString(ring.toJsonString());
      final unlocked = await restored.unlock('correct horse battery');
      expect(await VaultCrypto.exportKey(unlocked), await VaultCrypto.exportKey(dek));
      expect(() => restored.unlock('wrong horse battery'), throwsA(isA<VaultCryptoException>()));
    });

    test('re-wrapping keeps the same data key', () async {
      final (ring, dek) = await Keyring.create('first passphrase', params: fastParams());
      final unlocked = await ring.unlock('first passphrase');
      final rewrapped = await Keyring.wrap(unlocked, 'second passphrase', params: fastParams());
      expect(
        await VaultCrypto.exportKey(await rewrapped.unlock('second passphrase')),
        await VaultCrypto.exportKey(dek),
      );
      expect(() => rewrapped.unlock('first passphrase'), throwsA(isA<VaultCryptoException>()));
    });
  });

  group('EncryptedBackupFile', () {
    test('seals and opens; wrong password and edited header fail', () async {
      final plain = utf8.encode('{"vault":true}');
      final file = await EncryptedBackupFile.seal(plain, 'backup password', params: fastParams());
      expect(EncryptedBackupFile.looksLikeBackup(file), isTrue);
      expect(utf8.decode(await EncryptedBackupFile.open(file, 'backup password')), '{"vault":true}');
      expect(() => EncryptedBackupFile.open(file, 'nope nope nope'), throwsA(isA<VaultCryptoException>()));
      // Plaintext must not appear anywhere in the file.
      expect(utf8.decode(file, allowMalformed: true).contains('vault":true'), isFalse);
      // Flip a byte inside the header JSON: authentication must fail.
      final edited = List<int>.from(file)..[12] ^= 1;
      expect(() => EncryptedBackupFile.open(edited, 'backup password'), throwsA(anything));
    });
  });

  group('UnlockThrottle', () {
    test('escalates after free attempts and caps at one hour', () {
      expect(UnlockThrottle.delayAfter(4), Duration.zero);
      expect(UnlockThrottle.delayAfter(5), const Duration(seconds: 30));
      expect(UnlockThrottle.delayAfter(6), const Duration(seconds: 60));
      expect(UnlockThrottle.delayAfter(30), const Duration(hours: 1));
    });
  });

  group('PassphrasePolicy', () {
    test('rejects short and digits-only passphrases', () {
      expect(PassphrasePolicy.validate('1234'), isNotNull);
      expect(PassphrasePolicy.validate('1234567890123'), isNotNull);
      expect(PassphrasePolicy.validate('maple river lantern'), isNull);
    });
  });
}
