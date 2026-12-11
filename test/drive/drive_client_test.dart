import 'dart:convert';
import 'dart:typed_data';

import 'package:family_vault/drive/drive_client.dart';
import 'package:family_vault/drive/drive_files.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('quotes names in search queries', () {
    expect(DriveClient.quote("Ammi's vault"), r"'Ammi\'s vault'");
    expect(DriveClient.quote(r'a\b'), r"'a\\b'");
  });

  test('lists with a scoped query and the bearer token', () async {
    late http.Request seen;
    final client = DriveClient(() async => 'tok', httpClient: MockClient((req) async {
      seen = req;
      return http.Response(
          jsonEncode({
            'files': [
              {'id': '1', 'name': 'backups', 'mimeType': DriveClient.folderMime, 'modifiedTime': '2026-01-02T00:00:00Z'},
            ]
          }),
          200);
    }));
    final files = await client.list(parentId: 'p1', name: 'backups', folders: true);
    expect(files.single.isFolder, true);
    expect(seen.headers['Authorization'], 'Bearer tok');
    final q = seen.url.queryParameters['q']!;
    expect(q, contains("'p1' in parents"));
    expect(q, contains('trashed = false'));
    expect(q, contains("name = 'backups'"));
  });

  test('uploads multipart and updates by id with PATCH', () async {
    final seen = <http.Request>[];
    final client = DriveClient(() async => 'tok', httpClient: MockClient((req) async {
      seen.add(req);
      return http.Response(jsonEncode({'id': 'f9', 'name': 'x.fvbackup'}), 200);
    }));
    await client.upload(name: 'x.fvbackup', bytes: Uint8List.fromList([1, 2, 3]), parentId: 'p1');
    await client.upload(name: 'x.fvbackup', bytes: Uint8List.fromList([4]), existingId: 'f9');
    expect(seen[0].method, 'POST');
    expect(seen[0].url.path, '/upload/drive/v3/files');
    expect(seen[0].headers['Content-Type'], startsWith('multipart/related; boundary='));
    expect(latin1.decode(seen[0].bodyBytes), contains('"parents":["p1"]'));
    expect(seen[1].method, 'PATCH');
    expect(seen[1].url.path, '/upload/drive/v3/files/f9');
  });

  test('an expired token becomes a sign-in error; a missing file deletes quietly', () async {
    final client = DriveClient(() async => 'tok', httpClient: MockClient((req) async {
      if (req.method == 'DELETE') return http.Response('', 404);
      return http.Response(jsonEncode({'error': {'message': 'Invalid Credentials'}}), 401);
    }));
    await expectLater(
        client.accountEmail(), throwsA(isA<DriveException>().having((e) => e.needsSignIn, 'needsSignIn', true)));
    await client.delete('gone');
  });

  test('a 401 drops the token and retries once with a fresh one, body included', () async {
    var token = 'old';
    var dropped = 0;
    final seen = <http.Request>[];
    final client = DriveClient(
      () async => token,
      onUnauthorized: () async {
        dropped++;
        token = 'new';
      },
      httpClient: MockClient((req) async {
        seen.add(req);
        if (req.headers['Authorization'] == 'Bearer old') return http.Response('{"error":{"message":"expired"}}', 401);
        return http.Response(jsonEncode({'id': 'f1', 'name': 'a.bin'}), 200);
      }),
    );
    final f = await client.upload(name: 'a.bin', bytes: Uint8List.fromList([1, 2, 3]));
    expect(f.id, 'f1');
    expect(dropped, 1);
    expect(seen.length, 2);
    expect(seen.last.bodyBytes, seen.first.bodyBytes);
  });

  test('a second 401 is reported, not retried forever', () async {
    final client = DriveClient(() async => 'tok',
        onUnauthorized: () async {},
        httpClient: MockClient((req) async => http.Response('{"error":{"message":"no"}}', 401)));
    await expectLater(client.accountEmail(), throwsA(isA<DriveException>().having((e) => e.status, 'status', 401)));
  });
}
