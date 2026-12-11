import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SecretKey;
import 'package:family_vault/dead_mans_switch/release_builder.dart';
import 'package:family_vault/dead_mans_switch/supabase_switch.dart';
import 'package:family_vault/dead_mans_switch/switch_backend.dart';
import 'package:family_vault/dead_mans_switch/switch_models.dart';
import 'package:family_vault/drive/drive_files.dart';
import 'package:family_vault/drive/drive_switch_backend.dart';
import 'package:family_vault/drive/drive_vault.dart';
import 'package:family_vault/drive/family_cards.dart';
import 'package:family_vault/drive/release_opener.dart';
import 'package:family_vault/sharing/sharing_crypto.dart';
import 'package:family_vault/services/sealed_prefs.dart';
import 'package:family_vault/services/vault_crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_drive.dart';

final fast = SharingCrypto(argon2: const Argon2Params(memoryKiB: 64, iterations: 1, parallelism: 1));

void main() {
  // Settings in prefs are sealed with the vault key; use a fixed test key.
  setUpAll(() => SealedPrefs.sealer = KeyVaultSealer(VaultCrypto.importKey(List.filled(32, 9))));

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('FamilyCard', () {
    final card = FamilyCard(name: 'Ravi', email: 'ravi@example.com', publicKey: Uint8List.fromList(List.filled(32, 7)));

    test('round-trips through text, even inside a chat message', () {
      final text = card.encode();
      expect(text, startsWith('FV1:'));
      expect(text, isNot(contains('=')));
      expect(text, endsWith('.'));
      final wrapped = 'Here is my card:\n${text.substring(0, 20)}\n${text.substring(20)}\nthanks';
      final back = FamilyCard.decode(wrapped);
      expect(back.name, 'Ravi');
      expect(back.email, 'ravi@example.com');
      expect(back.publicKey, card.publicKey);
    });

    test('rejects text that is not a card or is damaged', () {
      expect(() => FamilyCard.decode('hello'), throwsFormatException);
      expect(() => FamilyCard.decode('FV1:abc.'), throwsFormatException);
      final badKey = 'FV1:${base64Url.encode(utf8.encode(jsonEncode({'n': 'x', 'e': 'x@y.z', 'k': 'AAAA'}))).replaceAll('=', '')}.';
      expect(() => FamilyCard.decode(badKey), throwsFormatException);
    });

    test('store replaces by email and finds case-insensitively', () async {
      final store = FamilyCardStore();
      await store.add(card);
      await store.add(FamilyCard(name: 'Ravi K', email: 'ravi@example.com', publicKey: card.publicKey));
      expect((await store.all()).single.name, 'Ravi K');
      expect(await store.byEmail(' RAVI@example.com '), isNotNull);
      await store.remove('ravi@example.com');
      expect(await store.all(), isEmpty);
    });
  });

  group('DriveIdentity', () {
    SecretKey key(int b) => SecretKey(List<int>.filled(32, b));

    test('opens by itself with the vault key, and only with that vault', () async {
      final drive = FakeDrive();
      final id = DriveIdentity(DriveVault(drive), crypto: fast, vaultKey: () async => key(1));
      expect(await id.exists(), false);
      expect(await id.unlock(), isNull);
      final made = await id.unlockOrCreate();
      expect(await id.publicKey(), made.publicKey);

      // Same vault on another device (restored from a Drive backup).
      final again = DriveIdentity(DriveVault(drive), crypto: fast, vaultKey: () async => key(1));
      expect((await again.unlock())!.publicKey, made.publicKey);

      // A different vault cannot open it, and a locked vault cannot either.
      final other = DriveIdentity(DriveVault(drive), crypto: fast, vaultKey: () async => key(2));
      await expectLater(other.unlock(), throwsA(isA<IdentityException>()));
      final locked = DriveIdentity(DriveVault(drive), crypto: fast, vaultKey: () async => null);
      await expectLater(locked.unlock(), throwsA(isA<IdentityException>()));
      expect(drive.namesIn((await drive.find('FamilyVault'))!.id), contains('identity.json'));

      // The file holds no passphrase-wrapped copy.
      final raw = utf8.decode((await DriveVault(drive).readFile(await DriveVault(drive).rootFolder(), 'identity.json'))!);
      expect(raw, isNot(contains('salt')));
    });

    test('an old passphrase key moves to the vault key once', () async {
      final drive = FakeDrive();
      final vault = DriveVault(drive);
      final old = await fast.generateIdentity();
      await vault.writeFile(await vault.rootFolder(), 'identity.json',
          Uint8List.fromList(utf8.encode(await fast.backupIdentity(old, 'old sharing passphrase'))));

      final id = DriveIdentity(DriveVault(drive), crypto: fast, vaultKey: () async => key(3));
      await expectLater(id.unlock(), throwsA(isA<IdentityNeedsPassphrase>()));
      await expectLater(id.unlockWithOldPassphrase('wrong one!!'), throwsA(isA<IdentityException>()));
      final moved = await id.unlockWithOldPassphrase('old sharing passphrase');
      expect(moved.publicKey, old.publicKey);

      final later = DriveIdentity(DriveVault(drive), crypto: fast, vaultKey: () async => key(3));
      expect((await later.unlock())!.publicKey, old.publicKey);
    });

    test('replaceKey makes a new key when the old one belongs to another vault', () async {
      final drive = FakeDrive();
      final a = await DriveIdentity(DriveVault(drive), crypto: fast, vaultKey: () async => key(4)).unlockOrCreate();
      final b = DriveIdentity(DriveVault(drive), crypto: fast, vaultKey: () async => key(5));
      final fresh = await b.replaceKey();
      expect(fresh.publicKey, isNot(a.publicKey));
      expect((await DriveIdentity(DriveVault(drive), crypto: fast, vaultKey: () async => key(5)).unlock())!.publicKey,
          fresh.publicKey);
    });
  });

  test('switch package sealed from a family card opens only for that person', () async {
    // Recipient makes a key in their own Drive and hands over a card.
    final recipient =
        DriveIdentity(DriveVault(FakeDrive()), crypto: fast, vaultKey: () async => SecretKey(List<int>.filled(32, 9)));
    final me = await recipient.unlockOrCreate();
    final stranger = await fast.generateIdentity();
    final store = FamilyCardStore();
    await store.add(FamilyCard(name: 'Ravi', email: 'ravi@example.com', publicKey: me.publicKey));

    // Owner seals and escrows into the owner's Drive.
    final ownerDrive = FakeDrive();
    final vault = DriveVault(ownerDrive);
    final backend = DriveSwitchBackend(vault, isSignedIn: () => true);
    final sealer = SharingReleaseSealer(
      crypto: fast,
      lookup: (email) async {
        final c = await store.byEmail(email);
        return c == null ? null : (userId: c.email, publicKey: c.publicKey);
      },
    );
    final contact = TrustedContact(id: 'c1', name: 'Ravi', email: 'Ravi@example.com');
    final pkg = ReleasePackage(
      contact: contact,
      personalMessage: 'The deed is in the blue folder.',
      records: const [
        ReleasableRecord(kind: 'vault:legal', id: 'w1', title: 'Will', data: {'location': 'Bank locker 12'}),
      ],
      ownerName: 'Ammi',
      createdAt: DateTime.utc(2026, 12, 9),
    );
    final sealed = await sealer.seal(pkg);
    await backend.pushPolicy(SwitchPolicy(enabled: true, lastCheckIn: DateTime.utc(2026, 12, 9)));
    await backend.escrowPackages([sealed]);

    // No card, no package.
    await expectLater(
      sealer.seal(ReleasePackage(
          contact: TrustedContact(id: 'c2', name: 'Nobody', email: 'no@example.com'),
          personalMessage: 'x',
          records: const [],
          ownerName: 'Ammi',
          createdAt: DateTime.utc(2026))),
      throwsA(isA<RecipientNotReachable>()),
    );

    final file = await vault.readFile(await vault.releaseFolder(), 'c1.fvrelease');
    expect(utf8.decode(file!), isNot(contains('Bank locker')));
    final opened = await openRelease(file, me, crypto: fast);
    expect(opened.from, 'Ammi');
    expect(opened.message, 'The deed is in the blue folder.');
    expect(opened.byKind['Wills & legal documents']!.single.data['location'], 'Bank locker 12');

    await expectLater(openRelease(file, stranger, crypto: fast), throwsA(isA<ReleaseOpenException>()));
    await expectLater(openRelease(Uint8List.fromList(utf8.encode('{}')), me, crypto: fast),
        throwsA(isA<ReleaseOpenException>()));
  });
}
