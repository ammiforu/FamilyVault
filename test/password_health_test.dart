import 'package:family_vault/models/vault_item.dart';
import 'package:family_vault/services/password_health.dart';
import 'package:flutter_test/flutter_test.dart';

VaultItem item(String id, String pw, {String title = 'Site', VaultCategory cat = VaultCategory.login, DateTime? updated}) =>
    VaultItem(id: id, title: title, category: cat, password: pw, updatedAt: updated);

void main() {
  test('common passwords incl. tweaks are caught', () {
    for (final p in ['password', 'Password1', 'P@ssw0rd', 'QWERTY', 'iloveyou!', 'letmein99']) {
      expect(PasswordHealth.isCommon(p), isTrue, reason: p);
    }
    expect(PasswordHealth.isCommon('correct horse battery staple'), isFalse);
  });

  test('strength ranks patterns below random text', () {
    expect(PasswordHealth.score('aaaaaaaaaa'), 0);
    expect(PasswordHealth.score('12345678'), 0);
    expect(PasswordHealth.score('qwertyuiop'), lessThanOrEqualTo(1));
    expect(PasswordHealth.score('Tr0ub4dor&3'), greaterThanOrEqualTo(2));
    expect(PasswordHealth.score('k7#Vq2!zLp9@xW4m'), 4);
    expect(PasswordHealth.score('correct horse battery staple'), greaterThanOrEqualTo(3));
  });

  test('a password built from the account name is weaker', () {
    expect(PasswordHealth.score('netflix2024', context: ['Netflix']), lessThan(PasswordHealth.score('netflix2024')));
  });

  test('finds weak, reused, old; ignores notes and empty', () {
    final now = DateTime(2026, 12, 1);
    final r = PasswordHealth.analyze([
      item('1', 'k7#Vq2!zLp9@xW4m', title: 'Bank', updated: now),
      item('2', 'Sh4red!Pass-Long-77', title: 'Mail', updated: now),
      item('3', 'Sh4red!Pass-Long-77', title: 'Shop', updated: now),
      item('4', 'password', title: 'Old forum', updated: now),
      item('5', 'k7#Vq2!zLp9@xW5n', title: 'Ancient', updated: DateTime(2020)),
      item('6', '', title: 'Empty'),
      item('7', 'secret note text', title: 'Note', cat: VaultCategory.note),
    ], now: now);
    expect(r.checked, 5);
    expect(r.where(PasswordIssue.reused).map((f) => f.item.id).toSet(), {'2', '3'});
    expect(r.where(PasswordIssue.common).single.item.id, '4');
    expect(r.where(PasswordIssue.old).single.item.id, '5');
    expect(r.findings.first.item.id, '4', reason: 'worst first');
    expect(r.findings.any((f) => f.item.id == '1'), isFalse);
    expect(r.score, inInclusiveRange(0, 100));
  });

  test('clean vault scores 100, empty vault scores 100', () {
    expect(PasswordHealth.analyze([]).score, 100);
    expect(PasswordHealth.analyze([item('1', 'k7#Vq2!zLp9@xW4m')]).score, 100);
  });
}
