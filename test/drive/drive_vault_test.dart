import 'dart:convert';
import 'dart:typed_data';

import 'package:family_vault/dead_mans_switch/switch_backend.dart';
import 'package:family_vault/dead_mans_switch/switch_models.dart';
import 'package:family_vault/drive/drive_switch_backend.dart';
import 'package:family_vault/drive/drive_vault.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_drive.dart';

Uint8List b(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  group('DriveVault backups', () {
    test('creates FamilyVault/backups once and keeps the newest five', () async {
      final drive = FakeDrive();
      final vault = DriveVault(drive);
      for (var i = 0; i < 7; i++) {
        await vault.uploadBackup('familyvault-backup-$i.fvbackup', b('cipher $i'));
      }
      expect(drive.namesIn('root'), ['FamilyVault']);
      final backups = await vault.listBackups();
      expect(backups.map((x) => x.name), [
        for (var i = 6; i >= 2; i--) 'familyvault-backup-$i.fvbackup',
      ]);
      expect(utf8.decode(await vault.downloadBackup(backups.first.id)), 'cipher 6');

      // A second vault object (app restart) finds the same folders.
      final again = DriveVault(drive);
      expect((await again.listBackups()).length, 5);
      expect(drive.files.values.where((e) => e.folder).length, 2);
    });
  });

  group('DriveSwitchBackend', () {
    late FakeDrive drive;
    late DriveVault vault;
    late DriveSwitchBackend backend;
    var signedIn = true;

    Future<Map<String, dynamic>> policyDoc() async => jsonDecode(utf8.decode(
            (await vault.readFile(await vault.switchFolder(), DriveSwitchBackend.policyFile))!))
        as Map<String, dynamic>;

    SealedPackage pkg(String id, String email) =>
        SealedPackage(contactId: id, recipientEmail: email, ciphertext: 'ct-$id', wrappedKey: 'wk-$id');

    setUp(() {
      drive = FakeDrive();
      vault = DriveVault(drive);
      signedIn = true;
      backend = DriveSwitchBackend(vault, isSignedIn: () => signedIn, ownerName: 'Ammi');
    });

    test('writes timing, heartbeat and private packages', () async {
      final at = DateTime.utc(2026, 3, 1, 9);
      final policy = SwitchPolicy(enabled: true, lastCheckIn: at);
      await backend.pushPolicy(policy);
      await backend.recordCheckIn(at.add(const Duration(days: 2)));
      await backend.escrowPackages([pkg('c1', 'a@example.com'), pkg('c2', 'b@example.com')]);

      final doc = await policyDoc();
      expect(doc['format'], 'familyvault-switch');
      expect(doc['enabled'], true);
      expect(doc['checkInIntervalHours'], 720);
      expect(doc['gracePeriodHours'], 168);
      expect(doc['ownerName'], 'Ammi');
      expect((doc['packages'] as List).map((p) => p['email']), ['a@example.com', 'b@example.com']);
      expect(doc.toString(), isNot(contains('ct-c1')), reason: 'no package contents in the policy file');

      final hb = jsonDecode(utf8.decode(
          (await vault.readFile(await vault.switchFolder(), DriveSwitchBackend.heartbeatFile))!));
      expect(hb['lastCheckIn'], '2026-03-03T09:00:00.000Z');

      final release = await vault.releaseFolder();
      expect(drive.namesIn(release), ['c1.fvrelease', 'c2.fvrelease']);
      final firstId = (doc['packages'] as List).first['fileId'] as String;
      final sealed = jsonDecode(utf8.decode(await drive.download(firstId)));
      expect(sealed['ciphertext'], 'ct-c1');
      expect(sealed['wrappedKey'], 'wk-c1');
    });

    test('re-escrow replaces in place and drops people removed', () async {
      await backend.pushPolicy(SwitchPolicy(enabled: true, lastCheckIn: DateTime.utc(2026)));
      await backend.escrowPackages([pkg('c1', 'a@example.com'), pkg('c2', 'b@example.com')]);
      final before = (await policyDoc())['packages'] as List;
      await backend.escrowPackages([pkg('c1', 'a@example.com')]);
      final after = (await policyDoc())['packages'] as List;
      expect(after.single['fileId'], before.first['fileId'], reason: 'same file id, so links stay valid');
      expect(drive.namesIn(await vault.releaseFolder()), ['c1.fvrelease']);
    });

    test('after an app restart a policy change keeps the package list', () async {
      await backend.pushPolicy(SwitchPolicy(enabled: true, lastCheckIn: DateTime.utc(2026)));
      await backend.escrowPackages([pkg('c1', 'a@example.com')]);

      final restarted = DriveSwitchBackend(DriveVault(drive), isSignedIn: () => true);
      await restarted.pushPolicy(SwitchPolicy(enabled: true, checkInInterval: const Duration(days: 10)));
      final doc = await policyDoc();
      expect(doc['checkInIntervalHours'], 240);
      expect((doc['packages'] as List).single['contactId'], 'c1');
    });

    test('turning off clears packages; signed out does nothing', () async {
      await backend.pushPolicy(SwitchPolicy(enabled: true, lastCheckIn: DateTime.utc(2026)));
      await backend.escrowPackages([pkg('c1', 'a@example.com')]);
      await backend.clearEscrow();
      expect(drive.namesIn(await vault.releaseFolder()), isEmpty);
      expect((await policyDoc())['packages'], isEmpty);

      signedIn = false;
      final count = drive.files.length;
      await backend.recordCheckIn(DateTime.utc(2026, 5));
      expect(drive.files.length, count);
      expect(backend.isConnected, false);
    });
  });
}
