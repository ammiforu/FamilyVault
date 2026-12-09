import 'dart:io';

import 'package:family_vault/models/vault_item.dart';
import 'package:family_vault/models/warranty_receipt.dart';
import 'package:family_vault/screens/family_view_screen.dart';
import 'package:family_vault/screens/search_screen.dart';
import 'package:family_vault/services/reminders.dart';
import 'package:family_vault/services/storage_service.dart';
import 'package:family_vault/sharing/sharing_service.dart';
import 'package:family_vault/theme/appearance.dart';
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
    docs = await Directory.systemTemp.createTemp('fv_ease_');
    PathProviderPlatform.instance = _FakePaths(docs.path);
    SharedPreferences.setMockInitialValues({});
    storage.clearSession();
  });

  tearDown(() async {
    storage.clearSession();
    await docs.delete(recursive: true);
  });

  group('vault search', () {
    test('finds titles and fields across sections, never passwords', () async {
      await storage.createVault('maple river lantern');
      await storage.addItem(VaultItem(
        id: 'p1',
        title: 'Passport',
        category: VaultCategory.document,
        notes: 'Renew at the consulate',
        password: 'hunter2secret',
      ));
      await storage.addWarranty(WarrantyReceipt(
        id: 'w1',
        itemName: 'Washer',
        category: 'Appliance',
        storeMerchant: 'Costco',
        purchaseDate: DateTime(2025, 1, 1),
        price: 900,
        warrantyPeriodMonths: 24,
      ));

      expect(searchVault(storage, 'pass').map((h) => h.title), ['Passport']);
      final consulate = searchVault(storage, 'CONSULATE');
      expect(consulate.single.section, 'Documents & logins');
      expect(consulate.single.match, 'Renew at the consulate');
      expect(searchVault(storage, 'costco').single.section, 'Receipts & warranties');
      expect(searchVault(storage, 'hunter2'), isEmpty);
      expect(searchVault(storage, '  '), isEmpty);
    });
  });

  group('fingerprint unlock key', () {
    test('the saved data key reopens the vault; a wrong key does not', () async {
      await storage.createVault('maple river lantern');
      await storage.addItem(VaultItem(id: 'a', title: 'Deed', category: VaultCategory.legal));
      final key = await storage.currentDataKeyBytes();
      storage.clearSession();
      expect(storage.isUnlocked, isFalse);

      expect(await storage.unlockWithDataKey(List.filled(32, 7)), isFalse);
      expect(storage.isUnlocked, isFalse);

      expect(await storage.unlockWithDataKey(key!), isTrue);
      expect(storage.items.single.title, 'Deed');
    });

    test('refuses when there is no saved vault, so it can never start a blank one', () async {
      expect(await storage.unlockWithDataKey(List.filled(32, 1)), isFalse);
      expect(storage.isUnlocked, isFalse);
    });
  });

  group('expiry reminders', () {
    test('plans 30, 7 and 1 day reminders at 9 am, skipping the past', () {
      final now = DateTime(2026, 12, 9, 14);
      final plan = Reminders.plan([
        (title: 'Car insurance', category: 'Vehicle', subtitle: 'Geico', date: DateTime(2026, 12, 20), daysLeft: 11),
      ], now);
      expect(plan.map((p) => p.when), [DateTime(2026, 12, 13, 9), DateTime(2026, 12, 19, 9)]);
      expect(plan.first.title, 'Car insurance is due in 7 days');
      expect(plan.last.title, 'Car insurance is due tomorrow');
      expect(plan.first.body, 'Vehicle · Geico');
      expect(plan.map((p) => p.id).toSet().length, 2);
    });

    test('keeps at most 60, soonest first', () {
      final now = DateTime(2026, 1, 1);
      final many = [
        for (var i = 0; i < 40; i++)
          (title: 'Item $i', category: 'Bill', subtitle: '', date: DateTime(2026, 3, 1).add(Duration(days: i)), daysLeft: 60 + i),
      ];
      final plan = Reminders.plan(many, now);
      expect(plan.length, 60);
      for (var i = 1; i < plan.length; i++) {
        expect(plan[i].when.isBefore(plan[i - 1].when), isFalse);
      }
    });
  });

  group('what my family sees', () {
    SharedRecordView rec(String id, String title) => SharedRecordView(
          recordId: id,
          ownerId: 'me',
          payload: SharedPayload(type: 'vault_item', localId: id, title: title, data: const {}),
          updatedAt: DateTime(2026),
        );

    test('groups shared records by the person who can open them', () {
      final grouped = groupSharedByPerson(
        [rec('1', 'Will'), rec('2', 'Bank login'), rec('3', 'Deed')],
        {
          '1': {'mom', 'son'},
          '2': {'mom'},
          '3': <String>{},
        },
      );
      expect(grouped['mom'], ['Bank login', 'Will']);
      expect(grouped['son'], ['Will']);
      expect(grouped.containsKey('me'), isFalse);
    });
  });

  group('text size', () {
    test('remembers the chosen size', () async {
      await TextSize.instance.set(1.3);
      TextSize.instance.value = 1.0;
      await TextSize.instance.load();
      expect(TextSize.instance.value, 1.3);
      await TextSize.instance.set(1.0);
    });
  });
}
