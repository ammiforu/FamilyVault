import 'dart:convert';
import 'dart:io';

import 'package:family_vault/models/vault_item.dart';
import 'package:family_vault/models/warranty_receipt.dart';
import 'package:family_vault/services/encryption_service.dart';
import 'package:family_vault/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _FakePaths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

void main() {
  late Directory docs;
  final storage = StorageService.instance;

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('fv_test_');
    PathProviderPlatform.instance = _FakePaths(docs.path);
    SharedPreferences.setMockInitialValues({});
    storage.clearSession();
  });

  tearDown(() async {
    storage.clearSession();
    await docs.delete(recursive: true);
  });

  File vaultFile() => File('${docs.path}/family_vault_bundle_v3.enc');

  test('vault file is AES-GCM ciphertext and unlocks only with the passphrase', () async {
    await storage.createVault('maple river lantern');
    await storage.addItem(
      VaultItem(id: '1', title: 'Bank login', category: VaultCategory.values.first, password: 'hunter2-secret'),
    );

    final onDisk = await vaultFile().readAsString();
    expect(onDisk.contains('Bank login'), isFalse);
    expect(utf8.decode(base64.decode(onDisk), allowMalformed: true).contains('hunter2'), isFalse);

    storage.clearSession();
    expect(storage.items, isEmpty);

    expect((await storage.unlock('wrong passphrase')).ok, isFalse);
    expect((await storage.unlock('maple river lantern')).ok, isTrue);
    expect(storage.items.single.password, 'hunter2-secret');
  });

  test('locks out after repeated wrong passphrases', () async {
    await storage.createVault('maple river lantern');
    storage.clearSession();
    UnlockResult r = const UnlockResult.success();
    for (var i = 0; i < 5; i++) {
      r = await storage.unlock('wrong $i wrong wrong');
    }
    expect(r.lockedUntil, isNotNull);
    // Even the right passphrase is refused while locked out.
    final blocked = await storage.unlock('maple river lantern');
    expect(blocked.ok, isFalse);
    expect(storage.isUnlocked, isFalse);
  });

  test('changing the passphrase keeps the data', () async {
    await storage.createVault('first passphrase');
    await storage.addItem(VaultItem(id: '1', title: 'Deed', category: VaultCategory.values.first));
    expect((await storage.changePassphrase('nope nope nope', 'second passphrase')).ok, isFalse);
    expect((await storage.changePassphrase('first passphrase', 'second passphrase')).ok, isTrue);
    storage.clearSession();
    expect((await storage.unlock('first passphrase')).ok, isFalse);
    expect((await storage.unlock('second passphrase')).ok, isTrue);
    expect(storage.items.single.title, 'Deed');
  });

  test('migrates an old PIN + XOR vault and removes the old copy', () async {
    final legacy = json.encode({
      'version': 2,
      'members': [
        {'id': 'm1', 'name': 'My Family', 'role': 'Admin', 'colorValue': 0xFF10B981, 'isCurrentUser': true},
      ],
      'activeMemberId': 'm1',
      'items': [VaultItem(id: 'x', title: 'Old passport', category: VaultCategory.values.first).toJson()],
    });
    final legacyFile = File('${docs.path}/family_vault_bundle_v2.enc');
    await legacyFile.writeAsString(EncryptionService.encryptPayload(legacy, '1234'));
    SharedPreferences.setMockInitialValues({
      'master_pin_hash': EncryptionService.hashPin('1234'),
      'vault_is_setup': true,
    });

    expect(await storage.securityState(), VaultSecurityState.legacyPin);
    expect((await storage.unlockLegacyPin('9999')).ok, isFalse);
    expect((await storage.unlockLegacyPin('1234')).ok, isTrue);
    await storage.completeLegacyMigration('new strong passphrase');

    expect(await storage.securityState(), VaultSecurityState.passphrase);
    expect(await legacyFile.exists(), isFalse);
    storage.clearSession();
    expect((await storage.unlock('new strong passphrase')).ok, isTrue);
    expect(storage.items.single.title, 'Old passport');
  });

  test('encrypted backup carries document photos and restores them', () async {
    final photo = File('${docs.path}/receipt.jpg');
    final photoBytes = List<int>.generate(5000, (i) => i % 256);
    await photo.writeAsBytes(photoBytes);

    await storage.createVault('maple river lantern');
    await storage.addWarranty(
      WarrantyReceipt(
        id: 'w1',
        itemName: 'Fridge',
        storeMerchant: 'Store',
        purchaseDate: DateTime(2026, 1, 1),
        price: 900,
        imagePath: photo.path,
      ),
    );
    await storage.addItem(
      VaultItem(
        id: 'gone',
        title: 'Lost scan',
        category: VaultCategory.values.first,
        attachmentPath: '${docs.path}/does-not-exist.jpg',
      ),
    );

    final export = await storage.exportEncryptedBackup('backup pass 123');
    expect(export.photosIncluded, 1);
    expect(export.photosMissing, 1);
    expect(utf8.decode(export.bytes, allowMalformed: true).contains('Fridge'), isFalse);

    // Simulate a new phone: wipe everything, set up a fresh vault, restore.
    await photo.delete();
    await vaultFile().delete();
    storage.clearSession();
    SharedPreferences.setMockInitialValues({});
    await storage.createVault('different device pass');

    await expectLater(
      storage.restoreEncryptedBackup(export.bytes, 'wrong password!'),
      throwsA(isA<VaultCryptoException>()),
    );
    final restored = await storage.restoreEncryptedBackup(export.bytes, 'backup pass 123');
    expect(restored.photosRestored, 1);

    final w = storage.warranties.single;
    expect(w.itemName, 'Fridge');
    expect(w.imagePath, isNot(photo.path));
    expect(w.imagePath, endsWith('.fvenc'));
    expect(await File(w.imagePath).readAsBytes(), isNot(photoBytes)); // encrypted on disk
    expect(await storage.readAttachment(w.imagePath), photoBytes);

    // Restored data is saved under the new device's passphrase.
    storage.clearSession();
    expect((await storage.unlock('different device pass')).ok, isTrue);
    expect(storage.warranties.single.itemName, 'Fridge');
  });
}
