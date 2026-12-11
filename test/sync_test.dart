import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:family_vault/drive/drive_vault.dart';
import 'package:family_vault/models/vault_item.dart';
import 'package:family_vault/services/storage_service.dart';
import 'package:family_vault/services/vault_crypto.dart';
import 'package:family_vault/sync/sync_engine.dart';
import 'package:family_vault/sync/vault_sync.dart';
import 'package:family_vault/sync/sync_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'drive/fake_drive.dart';

class _Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _Paths(this.d, this.c);
  final String d, c;
  @override
  Future<String?> getApplicationDocumentsPath() async => d;
  @override
  Future<String?> getTemporaryPath() async => c;
}

Map<String, dynamic> rec(String id, String v) => {'id': id, 'v': v};

/// One simulated phone for the engine tests.
class Phone {
  Phone(this.records);
  Map<String, List<Map<String, dynamic>>> records;
  SyncEntries meta = {};

  /// Syncs against [cloud] and returns the merge.
  SyncMerge sync(Cloud cloud, DateTime now) {
    final m = SyncEngine.merge(local: records, localMeta: meta, remote: cloud.entries, now: now);
    records = m.records;
    meta = m.meta;
    cloud.entries = m.shared;
    return m;
  }

  List<String> ids(String c) => (records[c] ?? []).map((r) => '${r['id']}').toList();
  String? val(String c, String id) => records[c]?.where((r) => r['id'] == id).map((r) => '${r['v']}').firstOrNull;
}

class Cloud {
  SyncEntries entries = {};
}

void main() {
  final t0 = DateTime(2026, 12, 1, 9);
  DateTime at(int min) => t0.add(Duration(minutes: min));

  group('engine', () {
    test('a second phone receives what the first has', () {
      final cloud = Cloud();
      final a = Phone({'items': [rec('1', 'bank'), rec('2', 'wifi')]});
      a.sync(cloud, at(0));
      final b = Phone({'items': []});
      final m = b.sync(cloud, at(5));
      expect(b.ids('items'), ['1', '2']);
      expect(m.addedOrChanged, 2);
      expect(m.remoteNeedsUpdate, isFalse);
    });

    test('edits on both phones to different records both survive', () {
      final cloud = Cloud();
      final a = Phone({'items': [rec('1', 'x'), rec('2', 'y')]});
      a.sync(cloud, at(0));
      final b = Phone({'items': []});
      b.sync(cloud, at(1));
      a.records['items']![0] = rec('1', 'x-from-a');
      b.records['items']![1] = rec('2', 'y-from-b');
      a.sync(cloud, at(10));
      b.sync(cloud, at(11));
      a.sync(cloud, at(12));
      for (final p in [a, b]) {
        expect(p.val('items', '1'), 'x-from-a');
        expect(p.val('items', '2'), 'y-from-b');
      }
    });

    test('the same record edited on both phones: newest edit wins everywhere', () {
      final cloud = Cloud();
      final a = Phone({'items': [rec('1', 'x')]});
      a.sync(cloud, at(0));
      final b = Phone({'items': []});
      b.sync(cloud, at(1));
      a.records['items']![0] = rec('1', 'a-edit');
      b.records['items']![0] = rec('1', 'b-edit');
      b.sync(cloud, at(20)); // b edited and synced later
      a.sync(cloud, at(30)); // a syncs afterwards but its edit is older? no: a's edit is noticed at 30
      // a noticed its change only at its own sync time (30), so a wins:
      b.sync(cloud, at(40));
      expect(a.val('items', '1'), b.val('items', '1'));
      expect(a.val('items', '1'), 'a-edit');
    });

    test('a deletion reaches the other phone and the record does not come back', () {
      final cloud = Cloud();
      final a = Phone({'items': [rec('1', 'x'), rec('2', 'y')]});
      a.sync(cloud, at(0));
      final b = Phone({'items': []});
      b.sync(cloud, at(1));
      a.records['items']!.removeWhere((r) => r['id'] == '1');
      a.sync(cloud, at(10));
      final m = b.sync(cloud, at(11));
      expect(b.ids('items'), ['2']);
      expect(m.removed, 1);
      a.sync(cloud, at(12));
      b.sync(cloud, at(13));
      expect(a.ids('items'), ['2']);
      expect(b.ids('items'), ['2']);
    });

    test('re-adding a deleted record with the same id brings it back', () {
      final cloud = Cloud();
      final a = Phone({'items': [rec('1', 'x')]});
      a.sync(cloud, at(0));
      a.records['items'] = [];
      a.sync(cloud, at(5));
      a.records['items'] = [rec('1', 'again')];
      a.sync(cloud, at(10));
      final b = Phone({'items': []});
      b.sync(cloud, at(11));
      expect(b.val('items', '1'), 'again');
    });

    test('syncing twice with no changes changes nothing', () {
      final cloud = Cloud();
      final a = Phone({'items': [rec('1', 'x')], 'members': [rec('m', 'Asha')]});
      a.sync(cloud, at(0));
      final m = a.sync(cloud, at(5));
      expect(m.changedLocally, isFalse);
      expect(m.remoteNeedsUpdate, isFalse);
    });

    test('a phone joining with its own older copy does not overwrite newer shared edits', () {
      final cloud = Cloud();
      final a = Phone({'items': [rec('1', 'new text')]});
      a.sync(cloud, at(100));
      // b restored an old backup of the same record and never synced
      final b = Phone({'items': [rec('1', 'old text'), rec('9', 'only on b')]});
      b.sync(cloud, at(200));
      expect(b.val('items', '1'), 'new text');
      a.sync(cloud, at(210));
      expect(a.ids('items'), containsAll(['1', '9']));
      expect(a.val('items', '1'), 'new text');
    });

    test('old tombstones are forgotten, recent ones kept', () {
      final cloud = Cloud();
      final a = Phone({'items': [rec('1', 'x'), rec('2', 'y')]});
      a.sync(cloud, at(0));
      a.records['items'] = [];
      a.sync(cloud, at(1));
      expect(cloud.entries['items']!['1']!.del, isTrue);
      a.sync(cloud, at(1 + 60 * 24 * 91)); // 91 days later
      expect(cloud.entries['items']!.containsKey('1'), isFalse);
    });

    test('records without an id are left alone, and a damaged shared entry deletes nothing', () {
      final cloud = Cloud()
        ..entries = {
          'items': {'7': const SyncEntry(t: 5, h: 'zz')} // not deleted, but no data
        };
      final a = Phone({'items': [rec('7', 'mine'), {'v': 'no id'}]});
      a.sync(cloud, at(0));
      expect(a.records['items']!.length, 2);
    });

    test('entries survive a JSON round trip', () {
      final e = {
        'items': {'1': SyncEntry(t: 5, h: 'ab', data: rec('1', 'x')), '2': const SyncEntry(t: 6, h: '', del: true)}
      };
      final back = syncEntriesFromJson(jsonDecode(jsonEncode(syncEntriesToJson(e))));
      expect(back['items']!['1']!.data, rec('1', 'x'));
      expect(back['items']!['2']!.del, isTrue);
    });

    test('hash ignores key order', () {
      expect(SyncEngine.hashOf({'a': 1, 'b': {'x': 1, 'y': 2}}), SyncEngine.hashOf({'b': {'y': 2, 'x': 1}, 'a': 1}));
      expect(SyncEngine.hashOf({'a': 1}), isNot(SyncEngine.hashOf({'a': 2})));
    });
  });

  group('two phones through a fake Drive', () {
    late Directory root;
    late FakeDrive drive;
    final prefsByPhone = <String, Map<String, Object>>{};
    String? current;

    Future<Map<String, Object>> snapshotPrefs() async {
      final p = await SharedPreferences.getInstance();
      return {for (final k in p.getKeys()) k: p.get(k)!};
    }

    /// Switches the app to look like [phone], creating it on first use.
    Future<void> use(String phone, {required String passphrase}) async {
      if (current != null) prefsByPhone[current!] = await snapshotPrefs();
      StorageService.instance.clearSession();
      final d = await Directory('${root.path}/$phone/docs').create(recursive: true);
      final c = await Directory('${root.path}/$phone/cache').create(recursive: true);
      PathProviderPlatform.instance = _Paths(d.path, c.path);
      final first = !prefsByPhone.containsKey(phone);
      SharedPreferences.setMockInitialValues(prefsByPhone[phone] ?? {});
      current = phone;
      if (first) {
        await StorageService.instance.createVault(passphrase);
      } else {
        expect((await StorageService.instance.unlock(passphrase)).ok, isTrue);
      }
    }

    VaultSync syncer() => VaultSync(StorageService.instance, DriveVault(drive));

    setUp(() async {
      root = await Directory.systemTemp.createTemp('fv_sync_');
      drive = FakeDrive();
      prefsByPhone.clear();
      current = null;
    });
    tearDown(() async {
      StorageService.instance.clearSession();
      await root.delete(recursive: true);
    });

    test('items, photos, deletes and the legacy guide travel between phones; Drive only sees ciphertext', () async {
      const pass = 'sync passphrase 123';
      await use('A', passphrase: 'maple river lantern');
      final a = StorageService.instance;
      final photo = await a.keepAttachmentBytes('card.jpg', Uint8List.fromList(List.generate(300, (i) => i % 251)));
      await a.addVaultItem(VaultItem(id: 'v1', title: 'Passport', category: VaultCategory.document, attachmentPath: photo, notes: 'SECRET-NOTE-XYZ'));
      await a.addVaultItem(VaultItem(id: 'v2', title: 'Netflix', category: VaultCategory.login, username: 'fam', password: 'SECRET-PASS-XYZ'));
      await a.setLegacyAnswer('funeral', 'Cremation');
      final first = await syncer().sync(pass);
      expect(first.firstTime, isTrue);

      // Everything in Drive is ciphertext.
      final all = drive.files.values.where((e) => !e.folder).toList();
      expect(all.map((e) => e.name), contains(VaultSync.fileName));
      for (final e in all) {
        final text = latin1.decode(e.bytes!);
        expect(text.contains('SECRET-NOTE-XYZ') || text.contains('SECRET-PASS-XYZ') || text.contains('Passport'), isFalse);
      }

      // Phone B joins.
      await use('B', passphrase: 'another phone pass');
      final b = StorageService.instance;
      await syncer().sync(pass);
      expect(b.items.map((i) => i.id).toSet().containsAll(['v1', 'v2']), isTrue);
      expect(b.legacyGuide['funeral'], 'Cremation');
      final passport = b.items.firstWhere((i) => i.id == 'v1');
      expect(passport.attachmentPath, isNot(photo), reason: 'path points into phone B own folder');
      expect(passport.attachmentPath.replaceAll('\\', '/'), contains('/B/docs/attachments/'));
      expect((await b.readAttachment(passport.attachmentPath)).length, 300);

      // B edits one login and deletes the passport.
      await b.replaceVaultItems([b.items.firstWhere((i) => i.id == 'v2').copyWith(password: 'new-pass')]);
      await b.deleteVaultItem('v1');
      await syncer().sync(pass);

      // Back on A, B's work arrives.
      await use('A', passphrase: 'maple river lantern');
      final r = await syncer().sync(pass);
      expect(r.removed, 1);
      expect(StorageService.instance.items.map((i) => i.id), ['v2']);
      expect(StorageService.instance.items.single.password, 'new-pass');
      expect(StorageService.instance.lastSyncAt, isNotNull);

      // A third sync with nothing new does nothing.
      final again = await syncer().sync(pass);
      expect(again.nothingChanged, isTrue);
    });

    test('a wrong passphrase is refused and changes nothing', () async {
      await use('A', passphrase: 'maple river lantern');
      await StorageService.instance.addVaultItem(VaultItem(id: 'v1', title: 'One', category: VaultCategory.login));
      await syncer().sync('right passphrase 1');
      await use('B', passphrase: 'another phone pass');
      final before = StorageService.instance.items.length;
      await expectLater(syncer().sync('wrong passphrase 1'), throwsA(isA<VaultCryptoException>()));
      expect(StorageService.instance.items.length, before);
      expect(await syncer().remoteExists(), isTrue);
    });
  });

  testWidgets('sync screen explains itself and offers Sync now', (t) async {
    t.view.physicalSize = const Size(900, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    StorageService.instance.clearSession();
    await t.pumpWidget(MaterialApp(home: SyncScreen(syncFor: () => VaultSync(StorageService.instance, DriveVault(FakeDrive())))));
    await t.pump();
    expect(find.text('Sync devices'), findsOneWidget);
    expect(find.text('Sync now'), findsWidgets);
    expect(find.textContaining('newest change'), findsWidgets);
    expect(t.takeException(), isNull);
  });
}
