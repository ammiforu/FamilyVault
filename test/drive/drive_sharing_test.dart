import 'dart:convert';

import 'package:family_vault/drive/drive_files.dart';
import 'package:family_vault/drive/drive_sharing.dart';
import 'package:family_vault/drive/drive_vault.dart';
import 'package:family_vault/drive/family_cards.dart';
import 'package:family_vault/sharing/sharing_crypto.dart';
import 'package:family_vault/sharing/sharing_service.dart';
import 'package:family_vault/services/sealed_prefs.dart';
import 'package:family_vault/services/vault_crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_drive.dart';

final fast = SharingCrypto(argon2: const Argon2Params(memoryKiB: 64, iterations: 1, parallelism: 1));

/// Cards are per device; each person in the test gets their own store by
/// swapping SharedPreferences contents.
class Person {
  Person(this.name, this.email);
  final String name;
  final String email;
  final drive = FakeDrive();
  late final vault = DriveVault(drive);
  late SharingIdentity id;
  Map<String, Object> prefs = {};
  late final DriveSharingService sharing;

  Future<void> use() async {
    SharedPreferences.setMockInitialValues(prefs);
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    prefs = {for (final k in p.getKeys()) k: p.get(k)!};
  }
}

void main() {
  // Settings in prefs are sealed with the vault key; use a fixed test key.
  setUpAll(() => SealedPrefs.sealer = KeyVaultSealer(VaultCrypto.importKey(List.filled(32, 9))));

  late Person ammi, ravi, sita;
  late Map<String, FakeDrive> world;

  Future<FamilyCard> cardOf(Person p) async =>
      FamilyCard(name: p.name, email: p.email, publicKey: p.id.publicKey, shareIndexId: await p.sharing.ensureIndex());

  Future<void> addCard(Person to, FamilyCard card) async {
    await to.use();
    await FamilyCardStore().add(card);
    await to.save();
  }

  setUp(() async {
    ammi = Person('Ammi', 'ammi@example.com');
    ravi = Person('Ravi', 'ravi@example.com');
    sita = Person('Sita', 'sita@example.com');
    world = {};
    for (final p in [ammi, ravi, sita]) {
      p.id = await fast.generateIdentity();
      // A reader that can open link-shared files in anybody's Drive.
      p.sharing = DriveSharingService(
        vault: p.vault,
        myEmail: () => p.email,
        crypto: fast,
        publicDownload: (id) async {
          for (final d in world.values) {
            if (d.files.containsKey(id)) return d.publicDownload(id);
          }
          throw StateError('404');
        },
      );
      world[p.email] = p.drive;
    }
    // Everyone swaps cards with Ammi.
    for (final p in [ravi, sita]) {
      await addCard(ammi, await cardOf(p));
      await addCard(p, await cardOf(ammi));
    }
  });

  final will = SharedPayload(type: 'vault_item', localId: 'w1', title: 'Will', data: {'location': 'Locker 12'});
  final house = SharedPayload(type: 'property', localId: 'h1', title: 'House', data: {'address': '1 Main St'});

  test('a shared record reaches only the people chosen', () async {
    await ammi.use();
    await ammi.sharing.share(will, {'ravi@example.com'}, myName: 'Ammi');
    await ammi.sharing.share(house, {'ravi@example.com', 'sita@example.com'}, myName: 'Ammi');
    expect(await ammi.sharing.recipientsOf(will), {'ravi@example.com'});
    await ammi.save();

    // Files are link-shared and shared with the person's Google account.
    final shares = (await ammi.drive.find('shares', parentId: await ammi.vault.rootFolder()))!;
    final files = await ammi.drive.list(parentId: shares.id);
    expect(files.length, 3); // index + two share files
    for (final f in files) {
      expect(ammi.drive.linkShared, contains(f.id));
      expect(utf8.decode(await ammi.drive.download(f.id)), isNot(contains('Locker')));
    }

    await ravi.use();
    final r = await ravi.sharing.sharedWithMe(ravi.id);
    expect(r.records.map((x) => x.payload.title).toSet(), {'Will', 'House'});
    expect(r.records.firstWhere((x) => x.payload.title == 'Will').payload.data['location'], 'Locker 12');
    expect(r.records.first.from.name, 'Ammi');

    await sita.use();
    final s = await sita.sharing.sharedWithMe(sita.id);
    expect(s.records.map((x) => x.payload.title), ['House']);

    // Ravi's key can't open Sita's file even if he gets its id.
    final sitaFile = files.firstWhere((f) => f.name.startsWith(DriveSharingService.emailHash('sita@example.com').substring(0, 24)));
    final raw = jsonDecode(utf8.decode(await ammi.drive.download(sitaFile.id))) as Map<String, dynamic>;
    final rec = (raw['records'] as Map).values.first as Map;
    await expectLater(fast.openSealedKey(ravi.id, rec['wrappedKey'] as String), throwsA(isA<SharingCryptoException>()));
  });

  test('removing someone takes the record out of their file', () async {
    await ammi.use();
    await ammi.sharing.share(house, {'ravi@example.com', 'sita@example.com'}, myName: 'Ammi');
    await ammi.sharing.share(house, {'sita@example.com'}, myName: 'Ammi');
    await ammi.save();
    await ravi.use();
    expect((await ravi.sharing.sharedWithMe(ravi.id)).records, isEmpty);
    await sita.use();
    expect((await sita.sharing.sharedWithMe(sita.id)).records.single.payload.title, 'House');

    await ammi.use();
    await ammi.sharing.unshare(house, myName: 'Ammi');
    expect(await ammi.sharing.sharedByMe(), isEmpty);
    await sita.use();
    expect((await sita.sharing.sharedWithMe(sita.id)).records, isEmpty);
  });

  test('needs a card to share; old cards without an index are reported', () async {
    await ammi.use();
    await expectLater(ammi.sharing.share(will, {'stranger@example.com'}, myName: 'Ammi'),
        throwsA(isA<DriveSharingException>()));

    await ravi.use();
    await FamilyCardStore().add(FamilyCard(name: 'Old', email: 'old@example.com', publicKey: sita.id.publicKey));
    final r = await ravi.sharing.sharedWithMe(ravi.id);
    expect(r.missingIndex.single.name, 'Old');
  });

  test('family card carries the share index id', () {
    final c = FamilyCard(name: 'A', email: 'a@b.co', publicKey: ammi.id.publicKey, shareIndexId: 'abcdefghijklmnop');
    expect(FamilyCard.decode(c.encode()).shareIndexId, 'abcdefghijklmnop');
    final bad = FamilyCard(name: 'A', email: 'a@b.co', publicKey: ammi.id.publicKey, shareIndexId: 'x/../y');
    expect(FamilyCard.decode(bad.encode()).shareIndexId, isNull);
  });
}
