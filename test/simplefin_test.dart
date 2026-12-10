import 'dart:convert';

import 'package:family_vault/models/wealth_account.dart';
import 'package:family_vault/services/banks/simplefin_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const sample = '''
{"errlist":[{"code":"con.auth","msg":"Re-authenticate with Amex"}],
 "connections":[{"conn_id":"c1","name":"Chase","org_name":"Chase Bank"}],
 "accounts":[
  {"id":"a1","name":"Total Checking 1234","conn_id":"c1","currency":"USD","balance":"2450.17","balance-date":1765400000,"transactions":[]},
  {"id":"a2","name":"Sapphire Preferred","org":{"name":"Chase","domain":"chase.com"},"currency":"USD","balance":"-512.40","balance-date":1765400000},
  {"id":"a3","name":"Roth IRA","org":{"domain":"vanguard.com"},"currency":"usd","balance":"10000"}
 ]}''';

  test('maps SimpleFIN accounts to Money accounts', () {
    final r = SimpleFinClient.parseAccounts(sample);
    expect(r.errors.single, contains('Amex'));
    final [checking, card, ira] = r.accounts;
    expect(checking.institution, 'Chase Bank');
    expect(checking.accountType, AccountType.checking);
    expect(checking.maskedNumber, '1234');
    expect(checking.balance, 2450.17);
    expect(checking.externalId, 'a1');
    expect(checking.lastUpdated, DateTime.fromMillisecondsSinceEpoch(1765400000 * 1000));
    expect(card.accountType, AccountType.creditCard);
    expect(card.balance, 512.40);
    expect(card.isLiability, isTrue);
    expect(ira.accountType, AccountType.retirement);
    expect(ira.institution, 'vanguard.com');
    expect(ira.currency, 'USD');
  });

  test('claims a setup token, then reads balances only with basic auth', () async {
    final requests = <http.Request>[];
    final client = SimpleFinClient(client: MockClient((req) async {
      requests.add(req);
      if (req.method == 'POST') return http.Response('https://user:p%40ss@bridge.example/simplefin', 200);
      return http.Response(sample, 200);
    }));
    final token = base64.encode(utf8.encode('https://bridge.example/simplefin/claim/XYZ'));
    final access = await client.claim(token);
    expect(access, 'https://user:p%40ss@bridge.example/simplefin');
    expect(requests.first.url.toString(), 'https://bridge.example/simplefin/claim/XYZ');

    final r = await client.fetchBalances(access);
    expect(r.accounts, hasLength(3));
    final get = requests.last;
    expect(get.url.toString(), 'https://bridge.example/simplefin/accounts?balances-only=1');
    expect(get.url.userInfo, isEmpty);
    expect(get.headers['Authorization'], 'Basic ${base64.encode(utf8.encode('user:p@ss'))}');
  });

  test('a used token gives a clear warning', () async {
    final client = SimpleFinClient(client: MockClient((_) async => http.Response('', 403)));
    final token = base64.encode(utf8.encode('https://bridge.example/claim/1'));
    expect(() => client.claim(token), throwsA(isA<SimpleFinException>().having((e) => e.message, 'message', contains('already used'))));
  });

  test('junk is not a token', () async {
    final client = SimpleFinClient(client: MockClient((_) async => http.Response('', 500)));
    expect(() => client.claim('hello world'), throwsA(isA<SimpleFinException>()));
  });
}
