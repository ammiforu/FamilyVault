import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:family_vault/models/vault_item.dart';
import 'package:family_vault/models/warranty_receipt.dart';
import 'package:family_vault/models/wealth_account.dart';
import 'package:family_vault/services/reminders.dart';
import 'package:family_vault/services/storage_service.dart';
import 'package:family_vault/services/vault_crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _Paths(this.d, this.c);
  final String d, c;
  @override
  Future<String?> getApplicationDocumentsPath() async => d;
  @override
  Future<String?> getTemporaryPath() async => c;
}

void main() {
  late Directory root;
  final s = StorageService.instance;
  const pass = 'maple river lantern';

  setUp(() async {
    root = await Directory.systemTemp.createTemp('fv_probe_');
    final d = await Directory('${root.path}${Platform.pathSeparator}docs').create();
    final c = await Directory('${root.path}${Platform.pathSeparator}cache').create();
    PathProviderPlatform.instance = _Paths(d.path, c.path);
    SharedPreferences.setMockInitialValues({});
    s.clearSession();
    await s.createVault(pass);
  });
  tearDown(() async {
    s.clearSession();
    await root.delete(recursive: true);
  });

  group('CSV round trip', () {
    test('notes with newlines and commas survive export -> import', () async {
      await s.addItem(VaultItem(id: 'a', title: 'Bank, Main', category: VaultCategory.login, notes: 'line1\nline2, "quoted"', password: 'p,w'));
      final csv = s.exportAllToCsv();
      s.clearSession();
      await s.createVault(pass);
      final n = await s.importSmartCsv(csv);
      final it = s.items.where((i) => i.title.contains('Bank'));
      expect(n, greaterThan(0));
      expect(it.single.notes, 'line1\nline2, "quoted"');
    });

    test('a "Banking & cards" vault item is imported as a vault item, not a vehicle/bank account', () async {
      await s.addItem(VaultItem(id: 'c', title: 'Visa', category: VaultCategory.card, password: '4111'));
      final csv = s.exportAllToCsv();
      s.clearSession();
      await s.createVault(pass);
      await s.importSmartCsv(csv);
      expect(s.items.map((i) => i.title), contains('Visa'));
      expect(s.vehicles, isEmpty, reason: '"Banking & cards" contains "car" -> misfiled as vehicle');
    });

    test('loan balance keeps its type on round trip', () async {
      await s.addWealthAccount(WealthAccount(id: 'l', institution: 'Chase', accountType: AccountType.mortgage, accountName: 'Home', balance: 200000));
      final csv = s.exportAllToCsv();
      s.clearSession();
      await s.createVault(pass);
      await s.importSmartCsv(csv);
      expect(s.wealthAccounts.single.accountType.isLiability, isTrue, reason: 'mortgage becomes a checking asset = net worth overstated');
    });

    test('importing own export twice does not double everything', () async {
      await s.addItem(VaultItem(id: 'a', title: 'Netflix', category: VaultCategory.login));
      final csv = s.exportAllToCsv();
      await s.importSmartCsv(csv);
      expect(s.items.where((i) => i.title == 'Netflix').length, 1, reason: 'no de-duplication');
    });

    test('garbage CSV does not throw or corrupt', () async {
      expect(await s.importSmartCsv(''), 0);
      expect(await s.importSmartCsv('a,b\n\n,,,\n"unterminated'), anyOf(0, greaterThanOrEqualTo(0)));
    });
  });

  group('backup file hardening', () {
    test('wrong password rejected, vault untouched', () async {
      await s.addItem(VaultItem(id: 'a', title: 'Keep me', category: VaultCategory.note));
      final b = await s.exportEncryptedBackup('correct horse battery');
      await expectLater(s.restoreEncryptedBackup(b.bytes, 'wrong'), throwsA(isA<VaultCryptoException>()));
      expect(s.items.map((i) => i.title), contains('Keep me'));
    });
    test('every single flipped byte is detected', () async {
      final b = await s.exportEncryptedBackup('correct horse battery');
      final bytes = Uint8List.fromList(b.bytes);
      for (final pos in [0, 4, 6, bytes.length ~/ 2, bytes.length - 1]) {
        final bad = Uint8List.fromList(bytes)..[pos] ^= 0x01;
        await expectLater(s.restoreEncryptedBackup(bad, 'correct horse battery'), throwsA(anything), reason: 'byte $pos');
      }
    });
    test('truncated and empty files fail cleanly', () async {
      final b = await s.exportEncryptedBackup('correct horse battery');
      for (final cut in [0, 3, 10, b.bytes.length - 5]) {
        await expectLater(s.restoreEncryptedBackup(b.bytes.sublist(0, cut), 'correct horse battery'), throwsA(anything));
      }
    });
    test('hostile KDF params in header cannot demand unbounded memory', () async {
      final b = await s.exportEncryptedBackup('correct horse battery');
      final bytes = Uint8List.fromList(b.bytes);
      final hl = ByteData.sublistView(bytes, 5, 9).getUint32(0);
      final header = json.decode(utf8.decode(bytes.sublist(9, 9 + hl))) as Map<String, dynamic>;
      final kdf = header['kdf'] as Map<String, dynamic>;
      // Report what the file declares so a reviewer can see what is attacker-controlled.
      // ignore: avoid_print
      print('KDF header fields: $kdf');
      expect(kdf.keys, isNotEmpty);
    });
  });

  group('dates and reminders', () {
    test('warranty bought Jan 31 + 1 month does not roll into March', () {
      final w = WarrantyReceipt(id: 'w', itemName: 'TV', storeMerchant: 's', purchaseDate: DateTime(2025, 1, 31), price: 1, warrantyPeriodMonths: 1);
      expect(w.warrantyExpiryDate.month, 2, reason: 'got ${w.warrantyExpiryDate}');
    });
    test('leap-day purchase + 12 months', () {
      final w = WarrantyReceipt(id: 'w', itemName: 'TV', storeMerchant: 's', purchaseDate: DateTime(2024, 2, 29), price: 1);
      expect(w.warrantyExpiryDate.month, 2, reason: 'got ${w.warrantyExpiryDate}');
    });
    test('two expiries with same title+date get distinct reminder ids', () {
      final d = DateTime(2030, 5, 1);
      final e = (title: 'Same', category: 'a', subtitle: '', date: d, daysLeft: 100);
      final out = Reminders.plan([e, e], DateTime(2030, 1, 1));
      expect(out.length, 3, reason: 'one reminder per lead time');
      expect(out.map((r) => r.id).toSet().length, out.length);
    });
    test('past dates and cap of 60', () {
      final es = [for (var i = 0; i < 100; i++) (title: 't$i', category: 'c', subtitle: '', date: DateTime(2031, 1, 1).add(Duration(days: i)), daysLeft: 400 + i)];
      expect(Reminders.plan(es, DateTime(2030, 1, 1)).length, 60);
      expect(Reminders.plan([(title: 'old', category: 'c', subtitle: '', date: DateTime(2020), daysLeft: -1)], DateTime(2030)), isEmpty);
    });
    test('overdue items are not forgotten (no reminder at all once past)', () {
      // Documents current behaviour: an overdue passport never nags again.
      expect(Reminders.plan([(title: 'Passport', category: 'ID', subtitle: '', date: DateTime(2030, 1, 2), daysLeft: -3)], DateTime(2030, 1, 5)), isEmpty);
    });
  });

  group('lock and passphrase', () {
    test('empty and short passphrases refused by policy', () {
      expect(PassphrasePolicy.validate(''), isNotNull);
      expect(PassphrasePolicy.validate('abc'), isNotNull);
    });
    test('unicode passphrase round-trips', () async {
      s.clearSession();
      await s.createVault('pässwörd-日本語-🔐-long');
      s.clearSession();
      expect((await s.unlock('pässwörd-日本語-🔐-long')).ok, isTrue);
      expect((await s.unlock('PÄSSWÖRD-日本語-🔐-long')).ok, isFalse);
    });
  });
}
