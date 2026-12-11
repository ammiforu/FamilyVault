import 'dart:io';

import 'package:family_vault/models/vault_item.dart';
import 'package:family_vault/services/storage_service.dart';
import 'package:family_vault/services/vault_crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _FakePaths(this.docs);
  final String docs;
  @override
  Future<String?> getApplicationDocumentsPath() async => docs;
  @override
  Future<String?> getTemporaryPath() async => docs;
}

void main() {
  late Directory root;
  final storage = StorageService.instance;
  const pass = 'maple river lantern';

  Future<void> newPhone() async {
    storage.clearSession();
    await root.delete(recursive: true);
    root = await Directory.systemTemp.createTemp('fv_rec_');
    PathProviderPlatform.instance = _FakePaths(root.path);
    SharedPreferences.setMockInitialValues({});
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('fv_rec_');
    PathProviderPlatform.instance = _FakePaths(root.path);
    SharedPreferences.setMockInitialValues({});
    storage.clearSession();
  });

  tearDown(() async {
    storage.clearSession();
    if (root.existsSync()) await root.delete(recursive: true);
  });

  group('RecoveryCode', () {
    test('is 25 easy-to-read letters in five groups, and typing is forgiving', () {
      final code = RecoveryCode.generate();
      expect(code, matches(RegExp(r'^[A-Z2-9]{5}(-[A-Z2-9]{5}){4}$')));
      expect(code, isNot(matches(RegExp('[01ILOU]'))));
      expect(RecoveryCode.looksValid(code), isTrue);
      final typed = code.toLowerCase().replaceAll('-', ' ');
      expect(RecoveryCode.normalize(typed), code);
      expect(RecoveryCode.looksValid('short'), isFalse);
      expect(RecoveryCode.generate(), isNot(code));
    });
  });

  group('recovery code', () {
    test('opens the vault when the passphrase is forgotten, then a new passphrase is set', () async {
      final code = await storage.createVault(pass);
      expect(await storage.hasRecoveryCode(), isTrue);
      await storage.addItem(VaultItem(id: '1', title: 'Deed', category: VaultCategory.values.first));
      storage.clearSession();

      expect((await storage.unlockWithRecoveryCode('AAAAA-AAAAA-AAAAA-AAAAA-AAAAA')).ok, isFalse);
      final r = await storage.unlockWithRecoveryCode(code.toLowerCase().replaceAll('-', ' '));
      expect(r.ok, isTrue);
      expect(storage.items.single.title, 'Deed');
      expect(storage.needsNewPassphrase, isTrue);

      await storage.setPassphraseAfterRecovery('a brand new passphrase');
      storage.clearSession();
      expect((await storage.unlock(pass)).ok, isFalse);
      expect((await storage.unlock('a brand new passphrase')).ok, isTrue);
      // The recovery code still works afterwards.
      storage.clearSession();
      expect((await storage.unlockWithRecoveryCode(code)).ok, isTrue);
    });

    test('a new passphrase cannot be set without the recovery code', () async {
      await storage.createVault(pass);
      expect(() => storage.setPassphraseAfterRecovery('sneaky new passphrase'), throwsStateError);
    });

    test('a new code replaces the old one', () async {
      final first = await storage.createVault(pass);
      final second = await storage.makeNewRecoveryCode();
      storage.clearSession();
      expect((await storage.unlockWithRecoveryCode(first)).ok, isFalse);
      expect((await storage.unlockWithRecoveryCode(second)).ok, isTrue);
    });
  });

  group('backups that carry their own key', () {
    test('restore on a new phone with the passphrase keeps the same vault key', () async {
      await storage.createVault(pass);
      await storage.addItem(VaultItem(id: '1', title: 'Passport', category: VaultCategory.values.first));
      final sub = await (await storage.vaultSubKey('test'))!.extractBytes();
      final backup = await storage.exportKeyedBackup();
      expect(KeyedBackupFile.isKeyed(backup.bytes), isTrue);
      expect(String.fromCharCodes(backup.bytes), isNot(contains('Passport')));

      await newPhone();
      expect(await storage.securityState(), VaultSecurityState.notSetUp);
      await expectLater(storage.restoreKeyedBackup(backup.bytes, 'wrong passphrase'), throwsA(isA<VaultCryptoException>()));
      await storage.restoreKeyedBackup(backup.bytes, pass);
      expect(storage.items.single.title, 'Passport');
      expect(storage.needsNewPassphrase, isFalse);
      // Same vault key, so the sharing key in Drive still opens.
      expect(await (await storage.vaultSubKey('test'))!.extractBytes(), sub);

      // And the passphrase opens it from now on.
      storage.clearSession();
      expect(await storage.securityState(), VaultSecurityState.passphrase);
      expect((await storage.unlock(pass)).ok, isTrue);
      expect(storage.items.single.title, 'Passport');
    });

    test('restore on a new phone with only the recovery code asks for a new passphrase', () async {
      final code = await storage.createVault(pass);
      await storage.addItem(VaultItem(id: '1', title: 'Will', category: VaultCategory.values.first));
      final backup = await storage.exportKeyedBackup();

      await newPhone();
      await storage.restoreKeyedBackup(backup.bytes, code);
      expect(storage.items.single.title, 'Will');
      expect(storage.needsNewPassphrase, isTrue);
      await storage.setPassphraseAfterRecovery('remembered this time');
      storage.clearSession();
      expect((await storage.unlock('remembered this time')).ok, isTrue);
    });

    test('older password backups still restore through the same entry point', () async {
      await storage.createVault(pass);
      await storage.addItem(VaultItem(id: '1', title: 'Old', category: VaultCategory.values.first));
      final old = await storage.exportEncryptedBackup('separate backup password');
      final keyed = await storage.exportKeyedBackup();
      await storage.replaceVaultItems([]);
      await storage.restoreEncryptedBackup(old.bytes, 'separate backup password');
      expect(storage.items.single.title, 'Old');
      await storage.replaceVaultItems([]);
      await storage.restoreEncryptedBackup(keyed.bytes, pass);
      expect(storage.items.single.title, 'Old');
    });

    test('a tampered backup is refused', () async {
      await storage.createVault(pass);
      final backup = await storage.exportKeyedBackup();
      final bad = List<int>.from(backup.bytes);
      bad[bad.length - 20] ^= 1;
      await expectLater(storage.restoreKeyedBackup(bad, pass), throwsA(isA<VaultCryptoException>()));
    });
  });
}
