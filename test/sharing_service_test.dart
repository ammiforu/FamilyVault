import 'package:family_vault/sharing/sharing_crypto.dart';
import 'package:family_vault/sharing/sharing_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_sharing_backend.dart';

void main() {
  final fastCrypto = SharingCrypto(argon2: const Argon2Params(memoryKiB: 64, iterations: 1, parallelism: 1));
  late FakeServer server;
  late SharingService owner, spouse, child, outsider;

  SharingService device(String uid, String email) =>
      SharingService(FakeSharingBackend(server, uid, email), crypto: fastCrypto);

  setUp(() async {
    server = FakeServer();
    owner = device('u-owner', 'owner@example.com');
    spouse = device('u-spouse', 'spouse@example.com');
    child = device('u-child', 'child@example.com');
    outsider = device('u-out', 'out@example.com');
    for (final s in [owner, spouse, child, outsider]) {
      await s.setUpOrUnlock(passphrase: 'long enough passphrase');
    }
  });

  Future<String> familyWithSpouseAndChild() async {
    final fam = await owner.ensureMyFamily();
    await owner.backend.inviteByEmail(fam.id, 'Spouse@Example.com');
    await owner.backend.inviteByEmail(fam.id, 'child@example.com');
    for (final s in [spouse, child]) {
      final inv = await s.backend.invitesForMe();
      await s.backend.acceptInvite(inv.single.id);
    }
    return fam.id;
  }

  final deed = SharedPayload(type: 'property', localId: 'p1', title: 'Lake house', data: {'parcel': '12-34'});

  test('owner invites family and shares a record with chosen members', () async {
    final fid = await familyWithSpouseAndChild();
    await owner.share(deed, familyId: fid, recipientIds: ['u-spouse']);

    final seen = await spouse.sharedWithMe();
    expect(seen.single.payload.title, 'Lake house');
    expect(seen.single.payload.data['parcel'], '12-34');
    expect(await child.sharedWithMe(), isEmpty);
    expect(await outsider.sharedWithMe(), isEmpty);
    expect((await owner.sharedByMe()).single.payload.title, 'Lake house');
  });

  test('server only ever holds ciphertext', () async {
    final fid = await familyWithSpouseAndChild();
    await owner.share(deed, familyId: fid, recipientIds: ['u-spouse']);
    final stored = server.records.values.single.$3 + server.keys.values.single.values.join();
    expect(stored.contains('Lake house'), isFalse);
    expect(stored.contains('12-34'), isFalse);
    expect(server.profiles.values.every((p) => !p.keyBackup.contains('long enough')), isTrue);
  });

  test('changing recipients re-keys and removes access', () async {
    final fid = await familyWithSpouseAndChild();
    await owner.share(deed, familyId: fid, recipientIds: ['u-spouse', 'u-child']);
    final oldKeyForSpouse = server.keys.values.single['u-spouse'];
    expect(await child.sharedWithMe(), hasLength(1));

    await owner.share(deed, familyId: fid, recipientIds: ['u-child']);
    expect(await spouse.sharedWithMe(), isEmpty);
    expect(await child.sharedWithMe(), hasLength(1));
    expect(await owner.recipientsOf(deed), {'u-child'});
    expect(server.keys.values.single['u-spouse'], isNull);
    expect(oldKeyForSpouse, isNotNull);
  });

  test('cannot share with someone outside the family', () async {
    final fid = await familyWithSpouseAndChild();
    expect(() => owner.share(deed, familyId: fid, recipientIds: ['u-out']), throwsA(isA<SharingException>()));
  });

  test('outsider cannot accept an invite meant for someone else', () async {
    final fam = await owner.ensureMyFamily();
    await owner.backend.inviteByEmail(fam.id, 'spouse@example.com');
    final inv = (await spouse.backend.invitesForMe()).single;
    expect(() => outsider.backend.acceptInvite(inv.id), throwsStateError);
  });

  test('a new device unlocks with the passphrase, and a wrong one fails', () async {
    final fid = await familyWithSpouseAndChild();
    await owner.share(deed, familyId: fid, recipientIds: ['u-spouse']);

    final spouseLaptop = device('u-spouse', 'spouse@example.com');
    await expectLater(
        spouseLaptop.setUpOrUnlock(passphrase: 'not the passphrase'), throwsA(isA<SharingCryptoException>()));
    await spouseLaptop.setUpOrUnlock(passphrase: 'long enough passphrase');
    expect((await spouseLaptop.sharedWithMe()).single.payload.title, 'Lake house');
  });

  test('unshare deletes the record for everyone', () async {
    final fid = await familyWithSpouseAndChild();
    await owner.share(deed, familyId: fid, recipientIds: ['u-spouse']);
    await owner.unshare(deed);
    expect(await spouse.sharedWithMe(), isEmpty);
    expect(server.records, isEmpty);
  });

  test('removing a member takes away their keys', () async {
    final fid = await familyWithSpouseAndChild();
    await owner.share(deed, familyId: fid, recipientIds: ['u-spouse']);
    await owner.backend.removeMember(fid, 'u-spouse');
    expect(await spouse.sharedWithMe(), isEmpty);
  });

  test('short passphrase is refused on first setup', () async {
    final fresh = device('u-new', 'new@example.com');
    expect(() => fresh.setUpOrUnlock(passphrase: 'short'), throwsA(isA<SharingException>()));
  });
}
