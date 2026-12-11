import 'package:crypto/crypto.dart';
import 'package:family_vault/models/vault_item.dart';
import 'package:family_vault/services/totp.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // RFC 6238 appendix B vectors (8 digits).
  final k1 = Totp.utf8Bytes('12345678901234567890');
  final k256 = Totp.utf8Bytes('12345678901234567890123456789012');
  final k512 = Totp.utf8Bytes('1234567890123456789012345678901234567890123456789012345678901234');
  DateTime t(int s) => DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);

  test('RFC 6238 vectors for SHA1, SHA256, SHA512', () {
    const cases = {59: ['94287082', '46119246', '90693936'], 1111111109: ['07081804', '68084774', '25091201'], 20000000000: ['65353130', '77737706', '47863826']};
    cases.forEach((time, want) {
      expect(Totp(k1, digits: 8).codeAt(t(time)), want[0]);
      expect(Totp(k256, digits: 8, algorithm: sha256).codeAt(t(time)), want[1]);
      expect(Totp(k512, digits: 8, algorithm: sha512).codeAt(t(time)), want[2]);
    });
  });

  test('base32 decode/encode and tolerant input', () {
    expect(Totp.decodeBase32('MFRGGZDF'), [97, 98, 99, 100, 101]);
    expect(Totp.encodeBase32([97, 98, 99, 100, 101]), 'MFRGGZDF');
    expect(Totp.decodeBase32('mfrg gzdf'), [97, 98, 99, 100, 101]);
    expect(Totp.decodeBase32('mfrg-gzdf==='), [97, 98, 99, 100, 101]);
    expect(Totp.decodeBase32('not base32!'), isNull);
  });

  test('parses otpauth links and bare keys', () {
    final a = Totp.parse('otpauth://totp/Example:alice@x.com?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&issuer=Example&digits=8&period=60&algorithm=SHA256')!;
    expect((a.digits, a.period, a.issuer, a.account), (8, 60, 'Example', 'alice@x.com'));
    expect(Totp.parse('GEZD GNBV GY3T QOJQ GEZD GNBV GY3T QOJQ')!.codeAt(t(59)), '287082');
    expect(Totp.parse('otpauth://hotp/x?secret=GEZDGNBVGY3TQOJQ'), isNull);
    expect(Totp.parse('otpauth://totp/x?secret=GEZDGNBVGY3TQOJQ&digits=12'), isNull);
    expect(Totp.parse('otpauth://totp/x?secret=GEZDGNBVGY3TQOJQ&algorithm=MD5'), isNull);
    expect(Totp.parse(''), isNull);
    expect(Totp.parse('ABC'), isNull, reason: 'too short to be real');
  });

  test('countdown and grouping', () {
    final x = Totp(k1);
    expect(x.secondsLeft(t(59)), 1);
    expect(x.secondsLeft(t(60)), 30);
    expect(Totp.grouped('123456'), '123 456');
    expect(Totp.grouped('12345678'), '1234 5678');
  });

  test('secret survives JSON round trip and old data loads', () {
    final i = VaultItem(id: '1', title: 'Mail', category: VaultCategory.login, totpSecret: 'GEZDGNBVGY3TQOJQ');
    expect(VaultItem.fromJson(i.toJson()).totpSecret, 'GEZDGNBVGY3TQOJQ');
    final old = i.toJson()..remove('totpSecret');
    expect(VaultItem.fromJson(old).totpSecret, '');
  });
}
