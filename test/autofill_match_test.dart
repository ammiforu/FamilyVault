import 'package:family_vault/autofill/autofill_match.dart';
import 'package:family_vault/models/vault_item.dart';
import 'package:flutter_test/flutter_test.dart';

VaultItem login(String id, String title, String url, {String pw = 'x1'}) =>
    VaultItem(id: id, title: title, category: VaultCategory.login, url: url, password: pw);

void main() {
  final items = [
    login('1', 'Google', 'https://accounts.google.com'),
    login('2', 'Netflix', 'netflix.com/login'),
    login('3', 'BBC', 'https://www.bbc.co.uk'),
    login('4', 'Empty', 'https://empty.com', pw: ''),
    VaultItem(id: '5', title: 'Passport', category: VaultCategory.document, url: 'https://google.com', password: 'p'),
  ];

  test('matches by site, ignoring subdomain and www', () {
    expect(AutofillMatch.forRequest(items, webDomain: 'mail.google.com').map((i) => i.id), ['1']);
    expect(AutofillMatch.forRequest(items, webDomain: 'www.netflix.com').map((i) => i.id), ['2']);
    expect(AutofillMatch.forRequest(items, webDomain: 'news.bbc.co.uk').map((i) => i.id), ['3']);
  });
  test('matches by app package name', () {
    expect(AutofillMatch.forRequest(items, packageName: 'com.netflix.mediaclient').map((i) => i.id), ['2']);
  });
  test('only logins with a password; unknown site gives no match', () {
    expect(AutofillMatch.forRequest(items, webDomain: 'empty.com'), isEmpty);
    expect(AutofillMatch.forRequest(items, webDomain: 'evil-google.com.attacker.io'), isEmpty);
  });
  test('lookalike domain is not treated as the real site', () {
    expect(AutofillMatch.forRequest(items, webDomain: 'googlee.com'), isEmpty);
    expect(AutofillMatch.forRequest(items, webDomain: 'gle.com'), isEmpty);
  });
}
