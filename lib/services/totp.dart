import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Time-based one-time passwords (RFC 6238), made on the device from a secret
/// the person saves. Works with the codes sites show as a QR or "setup key".
class Totp {
  final List<int> secret;
  final int digits;
  final int period;
  final Hash algorithm;
  final String issuer;
  final String account;

  Totp(this.secret, {this.digits = 6, this.period = 30, this.algorithm = sha1, this.issuer = '', this.account = ''});

  /// Accepts a bare base32 key ("JBSW Y3DP EHPK 3PXP") or an
  /// `otpauth://totp/Label?secret=...&digits=...&period=...&algorithm=...` link.
  /// Returns null when it is not a usable secret.
  static Totp? parse(String input) {
    final text = input.trim();
    if (text.isEmpty) return null;
    if (text.toLowerCase().startsWith('otpauth://')) {
      final uri = Uri.tryParse(text);
      if (uri == null || uri.host.toLowerCase() != 'totp') return null;
      final key = decodeBase32(uri.queryParameters['secret'] ?? '');
      if (key == null || key.isEmpty) return null;
      final digits = int.tryParse(uri.queryParameters['digits'] ?? '') ?? 6;
      final period = int.tryParse(uri.queryParameters['period'] ?? '') ?? 30;
      if (digits < 6 || digits > 8 || period < 1 || period > 300) return null;
      final alg = switch ((uri.queryParameters['algorithm'] ?? 'SHA1').toUpperCase()) {
        'SHA1' => sha1,
        'SHA256' => sha256,
        'SHA512' => sha512,
        _ => null,
      };
      if (alg == null) return null;
      var label = Uri.decodeComponent(uri.path.replaceFirst('/', ''));
      var issuer = uri.queryParameters['issuer'] ?? '';
      if (label.contains(':')) {
        final at = label.indexOf(':');
        if (issuer.isEmpty) issuer = label.substring(0, at);
        label = label.substring(at + 1);
      }
      return Totp(key, digits: digits, period: period, algorithm: alg, issuer: issuer.trim(), account: label.trim());
    }
    final key = decodeBase32(text);
    if (key == null || key.length < 10) return null; // under 80 bits is not a real 2-step key
    return Totp(key);
  }

  /// RFC 4648 base32, ignoring spaces, dashes, case and padding.
  static List<int>? decodeBase32(String input) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    final clean = input.toUpperCase().replaceAll(RegExp(r'[\s-]'), '').replaceAll(RegExp(r'=+$'), '');
    if (clean.isEmpty) return null;
    var bits = 0;
    var value = 0;
    final out = <int>[];
    for (final ch in clean.split('')) {
      final v = alphabet.indexOf(ch);
      if (v < 0) return null;
      value = (value << 5) | v;
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        out.add((value >> bits) & 0xff);
      }
    }
    return out;
  }

  /// The code for the moment [at] (UTC seconds are used, so the phone's time
  /// zone does not matter).
  String codeAt(DateTime at) => hotp(at.toUtc().millisecondsSinceEpoch ~/ 1000 ~/ period);

  String hotp(int counter) {
    final msg = ByteData(8)..setUint64(0, counter);
    final mac = Hmac(algorithm, secret).convert(msg.buffer.asUint8List()).bytes;
    final off = mac.last & 0x0f;
    final bin = ((mac[off] & 0x7f) << 24) | (mac[off + 1] << 16) | (mac[off + 2] << 8) | mac[off + 3];
    var mod = 1;
    for (var i = 0; i < digits; i++) {
      mod *= 10;
    }
    return (bin % mod).toString().padLeft(digits, '0');
  }

  int secondsLeft(DateTime at) => period - (at.toUtc().millisecondsSinceEpoch ~/ 1000 % period);

  /// Groups the code for reading: "123 456".
  static String grouped(String code) =>
      code.length == 6 ? '${code.substring(0, 3)} ${code.substring(3)}' : code.length == 8 ? '${code.substring(0, 4)} ${code.substring(4)}' : code;

  static String encodeBase32(List<int> bytes) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    final sb = StringBuffer();
    var bits = 0;
    var value = 0;
    for (final b in bytes) {
      value = (value << 8) | b;
      bits += 8;
      while (bits >= 5) {
        bits -= 5;
        sb.write(alphabet[(value >> bits) & 31]);
      }
    }
    if (bits > 0) sb.write(alphabet[(value << (5 - bits)) & 31]);
    return sb.toString();
  }

  static List<int> utf8Bytes(String s) => utf8.encode(s);
}
