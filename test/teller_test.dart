import 'dart:convert';
import 'dart:io';

import 'package:family_vault/models/wealth_account.dart';
import 'package:family_vault/services/banks/bank_sync.dart';
import 'package:family_vault/services/banks/simplefin_client.dart';
import 'package:family_vault/services/banks/teller_client.dart';
import 'package:family_vault/services/storage_service.dart';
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

String code(String token, String bank) => 'teller:${base64.encode(utf8.encode(jsonEncode({'t': token, 'b': bank, 'e': 'enr_1'})))}';

const accountsJson = '''[
 {"id":"acc_chk","name":"Total Checking","type":"depository","subtype":"checking","last_four":"1234","currency":"USD","status":"open","institution":{"id":"chase","name":"Chase"}},
 {"id":"acc_cc","name":"Sapphire","type":"credit","subtype":"credit_card","last_four":"9876","currency":"USD","status":"open","institution":{"id":"chase","name":"Chase"}},
 {"id":"acc_old","name":"Old savings","type":"depository","subtype":"savings","status":"closed","institution":{"name":"Chase"}}
]''';

MockClient relay(List<http.Request> seen, {int status = 200}) => MockClient((req) async {
      seen.add(req);
      if (status != 200) return http.Response('{"error":{"code":"enrollment.disconnected.user_action.mfa_required"}}', status);
      if (req.url.path == '/v1/accounts') return http.Response(accountsJson, 200);
      if (req.url.path == '/v1/accounts/acc_chk/balances') return http.Response('{"ledger":"1520.33","available":"1500.00"}', 200);
      if (req.url.path == '/v1/accounts/acc_cc/balances') return http.Response('{"ledger":"310.10","available":"4689.90"}', 200);
      return http.Response('', 404);
    });

void main() {
  test('decodes the code from the Connect page', () {
    final c = TellerClient.decodeCode(code('tok_abc', 'Chase'));
    expect(c.token, 'tok_abc');
    expect(c.bank, 'Chase');
    expect(TellerClient.looksLikeCode('  teller:abc'), isTrue);
    expect(() => TellerClient.decodeCode('teller:%%%'), throwsA(isA<SimpleFinException>()));
  });

  test('reads balances through the relay with the token as basic auth', () async {
    final seen = <http.Request>[];
    final c = TellerClient(client: relay(seen), relayUrl: 'https://bank.example');
    final r = await c.fetchBalances('tok_abc');
    expect(r.errors, isEmpty);
    expect(r.accounts, hasLength(2)); // the closed account is skipped
    final cc = r.accounts.firstWhere((a) => a.externalId == 'acc_cc');
    expect(cc.accountType, AccountType.creditCard);
    expect(cc.balance, 310.10);
    expect(cc.maskedNumber, '9876');
    final chk = r.accounts.firstWhere((a) => a.externalId == 'acc_chk');
    expect(chk.balance, 1520.33);
    expect(chk.institution, 'Chase');
    expect(seen.every((q) => q.url.host == 'bank.example'), isTrue);
    expect(seen.first.headers['Authorization'], 'Basic ${base64.encode(utf8.encode('tok_abc:'))}');
    expect(c.connectPage.toString(), 'https://bank.example/connect');
  });

  test('a disconnected bank asks to reconnect', () async {
    final c = TellerClient(client: relay([], status: 404), relayUrl: 'https://bank.example');
    expect(() => c.fetchBalances('t'), throwsA(isA<SimpleFinException>().having((e) => e.message, 'm', contains('sign in again'))));
  });

  group('with a vault', () {
    late Directory docs;
    final storage = StorageService.instance;
    setUp(() async {
      docs = await Directory.systemTemp.createTemp('fv_teller_');
      PathProviderPlatform.instance = _FakePaths(docs.path);
      SharedPreferences.setMockInitialValues({});
      storage.clearSession();
      await storage.createVault('maple river lantern');
    });
    tearDown(() async {
      storage.clearSession();
      await docs.delete(recursive: true);
    });

    test('pasting a Teller code links the bank and fills Money', () async {
      final sync = BankSync(teller: TellerClient(client: relay([]), relayUrl: 'https://bank.example'));
      final (link, added) = await sync.connect(code('tok_secret_1', 'Chase'));
      expect(link.provider, 'teller');
      expect(added, 2);
      expect(storage.bankLinks.single.label, 'Teller · Chase');
      expect(storage.netWorth, closeTo(1520.33 - 310.10, 0.001));
      await storage.saveVaultBundle();
      final raw = await File('${docs.path}/family_vault_bundle_v3.enc').readAsString();
      expect(raw.contains('tok_secret_1'), isFalse);
    });

    test('a failed first connect saves nothing', () async {
      final sync = BankSync(teller: TellerClient(client: relay([], status: 401), relayUrl: 'https://bank.example'));
      await expectLater(sync.connect(code('t', 'Chase')), throwsA(isA<SimpleFinException>()));
      expect(storage.bankLinks, isEmpty);
      expect(storage.wealthAccounts, isEmpty);
    });
  });
}
