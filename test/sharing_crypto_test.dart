import 'dart:convert';

import 'package:family_vault/sharing/sharing_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final crypto = SharingCrypto(argon2: const Argon2Params(memoryKiB: 64, iterations: 1, parallelism: 1));

  test('record round-trips for the intended recipient only', () async {
    final alice = await crypto.generateIdentity();
    final bob = await crypto.generateIdentity();
    final eve = await crypto.generateIdentity();

    final key = await crypto.newContentKey();
    final ct = await crypto.encryptRecord('rec-1', {'title': 'Deed', 'parcel': '12-34'}, key);
    final sealedForBob = await crypto.sealKeyFor(bob.publicKey, key);

    final bobKey = await crypto.openSealedKey(bob, sealedForBob);
    expect(await crypto.decryptRecord('rec-1', ct, bobKey), {'title': 'Deed', 'parcel': '12-34'});

    expect(() => crypto.openSealedKey(eve, sealedForBob), throwsA(isA<SharingCryptoException>()));
    expect(() => crypto.openSealedKey(alice, sealedForBob), throwsA(isA<SharingCryptoException>()));
  });

  test('ciphertext is bound to its record id', () async {
    final key = await crypto.newContentKey();
    final ct = await crypto.encryptRecord('rec-1', {'a': 1}, key);
    expect(() => crypto.decryptRecord('rec-2', ct, key), throwsA(isA<SharingCryptoException>()));
  });

  test('tampered ciphertext is rejected', () async {
    final key = await crypto.newContentKey();
    final raw = base64.decode(await crypto.encryptRecord('r', {'a': 1}, key));
    raw[raw.length - 20] ^= 1;
    expect(() => crypto.decryptRecord('r', base64.encode(raw), key), throwsA(isA<SharingCryptoException>()));
  });

  test('identity backup needs the right passphrase', () async {
    final id = await crypto.generateIdentity();
    final backup = await crypto.backupIdentity(id, 'correct horse battery');
    expect(backup.contains(base64.encode(id.privateKey)), isFalse);

    final restored = await crypto.restoreIdentity(backup, 'correct horse battery');
    expect(restored.privateKey, id.privateKey);
    expect(restored.publicKey, id.publicKey);

    expect(() => crypto.restoreIdentity(backup, 'wrong passphrase'), throwsA(isA<SharingCryptoException>()));
  });

  test('safety codes are stable and differ between keys', () async {
    final a = await crypto.generateIdentity();
    final b = await crypto.generateIdentity();
    final codeA = await SharingCrypto.safetyCode(a.publicKey);
    expect(codeA, matches(RegExp(r'^\d{5} \d{5} \d{5} \d{5}$')));
    expect(await SharingCrypto.safetyCode(a.publicKey), codeA);
    expect(await SharingCrypto.safetyCode(b.publicKey), isNot(codeA));
  });
}
