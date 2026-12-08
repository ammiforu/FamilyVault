import 'package:family_vault/sharing/supabase_sharing_backend.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const https = 'https://vault.example.com';
  const lan = 'http://192.168.8.141:8001';

  Future<String> pick(Set<String> up, {String primary = https, String fallback = lan}) =>
      SupabaseConfig.chooseUrl(primary: primary, fallback: fallback, isReachable: (u) async => up.contains(u));

  test('uses the tunnel when it answers', () async => expect(await pick({https, lan}), https));
  test('falls back to the LAN when the tunnel is down', () async => expect(await pick({lan}), lan));
  test('stays on the tunnel when nothing answers', () async => expect(await pick({}), https));
  test('no fallback configured', () async => expect(await pick({}, fallback: ''), https));
  test('only a LAN address configured', () async => expect(await pick({}, primary: ''), lan));
}
