import 'dart:convert';
import 'dart:io';

import 'package:cross_file/cross_file.dart';

import 'dart:typed_data';

import 'package:family_vault/dead_mans_switch/switch_controller.dart';
import 'package:family_vault/drive/family_cards.dart';
import 'package:family_vault/dead_mans_switch/switch_models.dart';
import 'package:family_vault/models/vault_item.dart';
import 'package:family_vault/models/warranty_receipt.dart';
import 'package:family_vault/services/sealed_prefs.dart';
import 'package:family_vault/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _FakePaths(this.docs, this.cache);
  final String docs;
  final String cache;
  @override
  Future<String?> getApplicationDocumentsPath() async => docs;
  @override
  Future<String?> getTemporaryPath() async => cache;
}

/// A recognisable "photo": the marker must never appear in files on disk.
List<int> photoBytes(String marker) => [...utf8.encode('JPEG $marker '), ...List<int>.generate(4000, (i) => i % 251)];

bool fileContains(File f, String marker) => utf8.decode(f.readAsBytesSync(), allowMalformed: true).contains(marker);

void main() {
  late Directory root;
  late Directory docs;
  late Directory cache;
  final storage = StorageService.instance;
  const pass = 'maple river lantern';

  setUp(() async {
    root = await Directory.systemTemp.createTemp('fv_enc_');
    docs = await Directory('${root.path}/docs').create();
    cache = await Directory('${root.path}/cache').create();
    PathProviderPlatform.instance = _FakePaths(docs.path, cache.path);
    SharedPreferences.setMockInitialValues({});
    storage.clearSession();
  });

  tearDown(() async {
    storage.clearSession();
    await root.delete(recursive: true);
  });

  group('attachments on the device', () {
    test('a kept photo is encrypted and the picker copy in the cache is removed', () async {
      await storage.createVault(pass);
      final picked = File('${cache.path}/image_picker_123.jpg')..writeAsBytesSync(photoBytes('SECRET-PASSPORT'));

      final kept = await storage.keepAttachment(XFile(picked.path, name: 'passport.jpg'));

      expect(kept, endsWith('.fvenc'));
      expect(kept, startsWith('${docs.path}/attachments/'));
      expect(fileContains(File(kept), 'SECRET-PASSPORT'), isFalse);
      expect(picked.existsSync(), isFalse, reason: 'plaintext picker copy must not linger');
      expect(await storage.readAttachment(kept), photoBytes('SECRET-PASSPORT'));

      // Locked: the file cannot be read.
      storage.clearSession();
      await expectLater(storage.readAttachment(kept), throwsStateError);
      expect((await storage.unlock(pass)).ok, isTrue);
      expect(await storage.readAttachment(kept), photoBytes('SECRET-PASSPORT'));
    });

    test('a photo outside the app folders (e.g. the gallery) is never deleted', () async {
      await storage.createVault(pass);
      final gallery = await Directory('${root.path}/DCIM').create();
      final original = File('${gallery.path}/IMG_1.jpg')..writeAsBytesSync(photoBytes('GALLERY'));
      await storage.keepAttachment(XFile(original.path));
      expect(original.existsSync(), isTrue);
    });

    test('plain photos from older versions are encrypted at unlock and the plain copies removed', () async {
      await storage.createVault(pass);
      final attachments = await Directory('${docs.path}/attachments').create();
      final oldItemPhoto = File('${attachments.path}/abc_deed.jpg')..writeAsBytesSync(photoBytes('DEED'));
      final oldReceipt = File('${cache.path}/receipt.jpg')..writeAsBytesSync(photoBytes('RECEIPT'));
      final gallery = await Directory('${root.path}/DCIM').create();
      final galleryPhoto = File('${gallery.path}/policy.jpg')..writeAsBytesSync(photoBytes('POLICY'));

      await storage.addItem(
        VaultItem(
          id: '1',
          title: 'House deed',
          category: VaultCategory.values.first,
          attachmentPath: oldItemPhoto.path,
        ),
      );
      await storage.addWarranty(
        WarrantyReceipt(
          id: 'w1',
          itemName: 'Fridge',
          storeMerchant: 'Store',
          purchaseDate: DateTime(2026, 1, 1),
          price: 900,
          imagePath: oldReceipt.path,
        ),
      );
      await storage.addItem(
        VaultItem(
          id: '2',
          title: 'Policy scan',
          category: VaultCategory.values.first,
          attachmentPath: galleryPhoto.path,
        ),
      );
      await storage.addItem(
        VaultItem(
          id: '3',
          title: 'Missing',
          category: VaultCategory.values.first,
          attachmentPath: '${docs.path}/attachments/gone.jpg',
        ),
      );

      storage.clearSession();
      expect((await storage.unlock(pass)).ok, isTrue);
      await storage.attachmentMigrationDone;

      final deed = storage.items.firstWhere((i) => i.id == '1').attachmentPath;
      final receipt = storage.warranties.single.imagePath;
      final policy = storage.items.firstWhere((i) => i.id == '2').attachmentPath;
      for (final p in [deed, receipt, policy]) {
        expect(p, endsWith('.fvenc'));
      }
      expect(storage.items.firstWhere((i) => i.id == '3').attachmentPath, endsWith('gone.jpg'));

      expect(await storage.readAttachment(deed), photoBytes('DEED'));
      expect(await storage.readAttachment(receipt), photoBytes('RECEIPT'));
      expect(await storage.readAttachment(policy), photoBytes('POLICY'));

      expect(oldItemPhoto.existsSync(), isFalse);
      expect(oldReceipt.existsSync(), isFalse);
      expect(galleryPhoto.existsSync(), isTrue, reason: 'only app-owned copies are deleted');

      // No plaintext photo left anywhere in the app folder.
      for (final f in docs.listSync(recursive: true).whereType<File>()) {
        for (final m in ['DEED', 'RECEIPT', 'POLICY']) {
          expect(fileContains(f, m), isFalse, reason: '${f.path} holds $m in the clear');
        }
      }

      // The new paths were saved, and a second run changes nothing.
      storage.clearSession();
      expect((await storage.unlock(pass)).ok, isTrue);
      await storage.attachmentMigrationDone;
      expect(storage.items.firstWhere((i) => i.id == '1').attachmentPath, deed);
      expect(await storage.encryptLegacyAttachments(), 0);

      // Backups carry the decrypted photo under its original name.
      final export = await storage.exportEncryptedBackup('backup pass 123');
      expect(export.photosIncluded, 3);
      expect(export.photosMissing, 1);
    });
  });

  group('dead man\'s switch settings', () {
    SwitchConfig sample() => SwitchConfig(
      contacts: [TrustedContact(id: 'c1', name: 'Asha Rao', email: 'asha.secret@example.com', relationship: 'Sister')],
    );

    test('are stored encrypted with the vault key', () async {
      await storage.createVault(pass);
      final store = PrefsSwitchConfigStore();
      await store.save(sample());

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(PrefsSwitchConfigStore.key)!;
      expect(raw.contains('asha.secret'), isFalse);
      expect(utf8.decode(base64.decode(raw), allowMalformed: true).contains('asha.secret'), isFalse);
      expect(prefs.getString(PrefsSwitchConfigStore.legacyKey), isNull);

      final back = await store.load();
      expect(back!.contacts.single.email, 'asha.secret@example.com');
    });

    test('old plain settings are moved into the encrypted form', () async {
      await storage.createVault(pass);
      SharedPreferences.setMockInitialValues({PrefsSwitchConfigStore.legacyKey: json.encode(sample().toJson())});
      final store = PrefsSwitchConfigStore();
      final loaded = await store.load();
      expect(loaded!.contacts.single.name, 'Asha Rao');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PrefsSwitchConfigStore.legacyKey), isNull);
      expect(prefs.getString(PrefsSwitchConfigStore.key)!.contains('Asha'), isFalse);
      expect((await store.load())!.contacts.single.name, 'Asha Rao');
    });

    test('while locked they are neither read nor overwritten', () async {
      await storage.createVault(pass);
      final store = PrefsSwitchConfigStore();
      await store.save(sample());
      final prefs = await SharedPreferences.getInstance();
      final before = prefs.getString(PrefsSwitchConfigStore.key);
      storage.clearSession();

      await expectLater(store.load(), throwsA(isA<VaultLockedException>()));
      final c = SwitchController(store: store);
      await c.load();
      expect(c.isLoaded, isFalse);
      await c.saveChanges(); // must not replace the real settings with blanks
      expect(prefs.getString(PrefsSwitchConfigStore.key), before);

      expect((await storage.unlock(pass)).ok, isTrue);
      await c.load();
      expect(c.isLoaded, isTrue);
      expect(c.config.contacts.single.email, 'asha.secret@example.com');
      c.unload();
      expect(c.isLoaded, isFalse);
      expect(c.config.contacts, isEmpty);
    });
  });

  group('removed photos', () {
    Future<String> keep(String marker) async {
      final f = File('${cache.path}/$marker.jpg')..writeAsBytesSync(photoBytes(marker));
      return storage.keepAttachment(XFile(f.path));
    }

    test('removing or replacing a photo deletes its encrypted file after the save', () async {
      await storage.createVault(pass);
      final first = await keep('FIRST');
      await storage.addItem(
        VaultItem(id: '1', title: 'Deed', category: VaultCategory.values.first, attachmentPath: first),
      );

      final second = await keep('SECOND');
      final item = storage.items.single;
      await storage.updateItem(VaultItem(id: '1', title: item.title, category: item.category, attachmentPath: second));
      expect(File(first).existsSync(), isFalse);
      expect(File(second).existsSync(), isTrue);

      await storage.deleteItem('1');
      expect(File(second).existsSync(), isFalse);
    });

    test('a photo shared by two records stays until neither uses it', () async {
      await storage.createVault(pass);
      final shared = await keep('SHARED');
      await storage.addItem(
        VaultItem(id: '1', title: 'A', category: VaultCategory.values.first, attachmentPath: shared),
      );
      await storage.addItem(
        VaultItem(id: '2', title: 'B', category: VaultCategory.values.first, attachmentPath: shared),
      );
      await storage.deleteItem('1');
      expect(File(shared).existsSync(), isTrue);
      await storage.deleteItem('2');
      expect(File(shared).existsSync(), isFalse);
    });

    test('photos from a cancelled form are cleaned up at the next unlock', () async {
      await storage.createVault(pass);
      final used = await keep('USED');
      await storage.addItem(VaultItem(id: '1', title: 'A', category: VaultCategory.values.first, attachmentPath: used));
      final abandoned = await keep('ABANDONED'); // picked, form cancelled

      storage.clearSession();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect((await storage.unlock(pass)).ok, isTrue);
      await storage.attachmentMigrationDone;

      expect(File(used).existsSync(), isTrue);
      expect(File(abandoned).existsSync(), isFalse);
      expect(await storage.readAttachment(used), photoBytes('USED'));
    });

    test('a photo being added during the cleanup is kept', () async {
      await storage.createVault(pass);
      final fresh = await keep('FRESH');
      expect(
        await storage.removeUnusedAttachmentFiles(olderThan: DateTime.now().subtract(const Duration(minutes: 1))),
        0,
      );
      expect(File(fresh).existsSync(), isTrue);
    });
  });

  group('family cards', () {
    setUp(() => SealedPrefs.sealer = const StorageVaultSealer());

    final card = FamilyCard(
      name: 'Ravi Kumar',
      email: 'ravi.secret@example.com',
      publicKey: Uint8List.fromList(List.filled(32, 7)),
    );

    test('are stored encrypted, and old plain lists are migrated', () async {
      await storage.createVault(pass);
      SharedPreferences.setMockInitialValues({
        'family_cards_v1': jsonEncode([card.toJson()]),
      });
      final store = FamilyCardStore();
      expect((await store.all()).single.email, 'ravi.secret@example.com');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('family_cards_v1'), isNull);
      final raw = prefs.getString('family_cards_v2')!;
      expect(raw.contains('ravi'), isFalse);

      await store.add(FamilyCard(name: 'Sita', email: 'sita@example.com', publicKey: card.publicKey));
      expect(prefs.getString('family_cards_v2')!.contains('sita'), isFalse);
      expect((await store.all()).map((c) => c.email), containsAll(['ravi.secret@example.com', 'sita@example.com']));

      storage.clearSession();
      await expectLater(store.all(), throwsA(isA<VaultLockedException>()));
    });
  });
}
