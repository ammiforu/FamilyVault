import 'dart:convert';
import 'dart:io';

import 'package:family_vault/models/credit_score.dart';
import 'package:family_vault/models/wealth_account.dart';
import 'package:family_vault/services/banks/bank_sync.dart';
import 'package:family_vault/services/banks/simplefin_client.dart';
import 'package:family_vault/services/storage_service.dart';
import 'package:family_vault/sharing/shareables.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _FakePaths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

String _accounts(String checking) => '{"errlist":[],"accounts":['
    '{"id":"a1","name":"Checking 1234","org":{"name":"Chase"},"currency":"USD","balance":"$checking","balance-date":1765400000},'
    '{"id":"a2","name":"Freedom card","org":{"name":"Chase"},"currency":"USD","balance":"-90"}]}';

void main() {
  late Directory docs;
  final storage = StorageService.instance;

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('fv_bank_');
    PathProviderPlatform.instance = _FakePaths(docs.path);
    SharedPreferences.setMockInitialValues({});
    storage.clearSession();
    await storage.createVault('maple river lantern');
  });

  tearDown(() async {
    storage.clearSession();
    await docs.delete(recursive: true);
  });

  test('linking SimpleFIN adds accounts, refresh updates them, key stays encrypted', () async {
    var balance = '100.00';
    final sync = BankSync(
      simplefin: SimpleFinClient(client: MockClient((req) async {
        if (req.method == 'POST') return http.Response('https://u:secretpw@bridge.example/simplefin', 200);
        return http.Response(_accounts(balance), 200);
      })),
    );
    final (link, added) = await sync.connectSimpleFin(base64.encode(utf8.encode('https://bridge.example/claim/1')));
    expect(added, 2);
    expect(link.label, contains('Chase'));
    expect(storage.wealthAccounts.where((a) => a.linkId == link.id), hasLength(2));

    // The person renames an account; a refresh keeps the name, updates the balance.
    storage.wealthAccounts.firstWhere((a) => a.externalId == 'a1').accountName = 'Joint checking';
    balance = '250.50';
    expect(await sync.refresh(link), 0);
    final checking = storage.wealthAccounts.firstWhere((a) => a.externalId == 'a1');
    expect(checking.balance, 250.50);
    expect(checking.accountName, 'Joint checking');
    expect(storage.wealthAccounts, hasLength(2));

    // The access key and balances are never on disk in the clear.
    await storage.saveVaultBundle();
    final raw = await File('${docs.path}/family_vault_bundle_v3.enc').readAsString();
    expect(raw.contains('secretpw'), isFalse);
    expect(raw.contains('250.5'), isFalse);

    // And they survive a lock/unlock.
    storage.clearSession();
    expect((await storage.unlock('maple river lantern')).ok, isTrue);
    expect(storage.bankLinks.single.secret, contains('secretpw'));
    expect(storage.wealthAccounts.firstWhere((a) => a.externalId == 'a1').balance, 250.50);

    // Sharing an account never carries link details.
    final shared = Shareables.fromWealthAccount(checking);
    expect(shared.data.containsKey('linkId'), isFalse);
    expect(jsonEncode(shared.data).contains('secretpw'), isFalse);

    // Disconnecting keeps the accounts as manual ones.
    await storage.deleteBankLink(link.id);
    expect(storage.bankLinks, isEmpty);
    expect(storage.wealthAccounts, hasLength(2));
    expect(storage.wealthAccounts.every((a) => !a.isLinked), isTrue);
  });

  test('credit scores: latest per person, and a check-again date on the timeline', () async {
    await storage.saveCreditScore(CreditScore(id: 'c1', member: 'Dad', score: 700, checkedOn: DateTime(2026, 1, 10)));
    await storage.saveCreditScore(CreditScore(id: 'c2', member: 'Dad', score: 742, checkedOn: DateTime(2026, 11, 1), bureau: 'Credit Karma'));
    await storage.saveCreditScore(CreditScore(id: 'c3', member: 'Mom', score: 810, checkedOn: DateTime(2026, 10, 1), remindEveryMonths: 0));
    final latest = storage.latestCreditScores;
    expect(latest.map((s) => s.id), ['c2', 'c3']);
    expect(latest.first.band, 'Very good');
    final credit = storage.getUnifiedExpiries().where((e) => e.category == 'Credit').toList();
    expect(credit, hasLength(1));
    expect(credit.single.date, DateTime(2027, 2, 1));
    expect(credit.single.title, contains('Dad'));

    storage.clearSession();
    expect((await storage.unlock('maple river lantern')).ok, isTrue);
    expect(storage.creditScores, hasLength(3));
  });

  test('old account records without link fields still load', () {
    final a = WealthAccount.fromJson({'id': 'x', 'institution': 'Bank', 'accountType': 'savings', 'accountName': 'S', 'balance': 5});
    expect(a.isLinked, isFalse);
    expect(a.toJson().containsKey('linkId'), isFalse);
  });
}
