import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'drive_files.dart';

/// Returns a valid OAuth access token with the `drive.file` scope.
typedef AccessTokenProvider = Future<String> Function();

/// Drive REST API v3 over plain HTTP. With the `drive.file` scope the app can
/// only see files it created itself, which is all it needs.
class DriveClient implements DriveFiles {
  DriveClient(this._token, {http.Client? httpClient, this.onUnauthorized}) : _http = httpClient ?? http.Client();

  final AccessTokenProvider _token;
  final http.Client _http;

  /// Called when Google answers 401 (the token ran out or was revoked
  /// early). It should drop the cached token; the request is then tried once
  /// more with a fresh one.
  final Future<void> Function()? onUnauthorized;

  static const folderMime = 'application/vnd.google-apps.folder';
  static const _api = 'https://www.googleapis.com/drive/v3';
  static const _upload = 'https://www.googleapis.com/upload/drive/v3';
  static const _fields = 'id,name,mimeType,modifiedTime,size';

  Future<Map<String, String>> _auth() async => {'Authorization': 'Bearer ${await _token()}'};

  Future<http.Response> _send(http.BaseRequest Function() build) async {
    var req = build()..headers.addAll(await _auth());
    var res = await http.Response.fromStream(await _http.send(req));
    if (res.statusCode == 401 && onUnauthorized != null) {
      await onUnauthorized!();
      req = build()..headers.addAll(await _auth());
      res = await http.Response.fromStream(await _http.send(req));
    }
    if (res.statusCode >= 300) {
      String message = res.reasonPhrase ?? 'request failed';
      try {
        final err = jsonDecode(res.body);
        if (err is Map && err['error'] is Map) message = '${err['error']['message']}';
      } catch (_) {}
      throw DriveException(res.statusCode, message);
    }
    return res;
  }

  Future<Map<String, dynamic>> _json(String method, Uri uri, [Object? body]) async {
    final res = await _send(() {
      final req = http.Request(method, uri);
      if (body != null) {
        req.headers['Content-Type'] = 'application/json; charset=utf-8';
        req.body = jsonEncode(body);
      }
      return req;
    });
    return res.body.isEmpty ? <String, dynamic>{} : jsonDecode(res.body) as Map<String, dynamic>;
  }

  static DriveFile _file(Map<String, dynamic> j) => DriveFile(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        modifiedTime: j['modifiedTime'] is String ? DateTime.tryParse(j['modifiedTime'] as String) : null,
        size: j['size'] is String ? int.tryParse(j['size'] as String) : null,
        isFolder: j['mimeType'] == folderMime,
      );

  /// Quotes a value for a Drive search query.
  static String quote(String v) => "'${v.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";

  @override
  Future<String> accountEmail() async {
    final j = await _json('GET', Uri.parse('$_api/about?fields=user(emailAddress)'));
    return (j['user'] as Map?)?['emailAddress'] as String? ?? '';
  }

  @override
  Future<List<DriveFile>> list({String? parentId, String? name, bool? folders}) async {
    final q = <String>[
      '${quote(parentId ?? 'root')} in parents',
      'trashed = false',
      if (name != null) 'name = ${quote(name)}',
      if (folders == true) 'mimeType = ${quote(folderMime)}',
      if (folders == false) 'mimeType != ${quote(folderMime)}',
    ].join(' and ');
    final out = <DriveFile>[];
    String? page;
    do {
      final uri = Uri.parse('$_api/files').replace(queryParameters: {
        'q': q,
        'fields': 'nextPageToken,files($_fields)',
        'orderBy': 'modifiedTime desc',
        'pageSize': '100',
        'spaces': 'drive',
        if (page != null) 'pageToken': page,
      });
      final j = await _json('GET', uri);
      out.addAll((j['files'] as List<dynamic>? ?? []).map((f) => _file(f as Map<String, dynamic>)));
      page = j['nextPageToken'] as String?;
    } while (page != null);
    return out;
  }

  @override
  Future<DriveFile> createFolder(String name, {String? parentId}) async {
    final j = await _json('POST', Uri.parse('$_api/files?fields=$_fields'), {
      'name': name,
      'mimeType': folderMime,
      if (parentId != null) 'parents': [parentId],
    });
    return _file(j);
  }

  @override
  Future<DriveFile> upload({
    required String name,
    required Uint8List bytes,
    String? parentId,
    String? existingId,
    String mimeType = 'application/octet-stream',
  }) async {
    final boundary = 'fv${DateTime.now().microsecondsSinceEpoch}';
    final meta = <String, Object>{
      'name': name,
      if (existingId == null && parentId != null) 'parents': [parentId],
    };
    final body = BytesBuilder()
      ..add(utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n'))
      ..add(utf8.encode(jsonEncode(meta)))
      ..add(utf8.encode('\r\n--$boundary\r\nContent-Type: $mimeType\r\n\r\n'))
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--'));
    final uri = Uri.parse(existingId == null
        ? '$_upload/files?uploadType=multipart&fields=$_fields'
        : '$_upload/files/$existingId?uploadType=multipart&fields=$_fields');
    final payload = body.takeBytes();
    final res = await _send(() => http.Request(existingId == null ? 'POST' : 'PATCH', uri)
      ..headers['Content-Type'] = 'multipart/related; boundary=$boundary'
      ..bodyBytes = payload);
    return _file(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<Uint8List> download(String fileId) async {
    final res = await _send(() => http.Request('GET', Uri.parse('$_api/files/$fileId?alt=media')));
    return res.bodyBytes;
  }

  @override
  Future<void> delete(String fileId) async {
    try {
      await _send(() => http.Request('DELETE', Uri.parse('$_api/files/$fileId')));
    } on DriveException catch (e) {
      if (e.status != 404) rethrow; // already gone
    }
  }

  @override
  Future<void> shareWithAnyoneWithLink(String fileId) async {
    await _json('POST', Uri.parse('$_api/files/$fileId/permissions'), {'type': 'anyone', 'role': 'reader'});
  }

  @override
  Future<bool> shareWithEmail(String fileId, String email) async {
    try {
      await _json('POST', Uri.parse('$_api/files/$fileId/permissions?sendNotificationEmail=false'),
          {'type': 'user', 'role': 'reader', 'emailAddress': email});
      return true;
    } on DriveException catch (e) {
      if (e.needsSignIn) rethrow;
      return false;
    }
  }
}

/// Downloads files other people shared by link, by id. Uses an API key when
/// the build has one (GOOGLE_API_KEY), since the `drive.file` scope can't
/// open other people's files; otherwise tries the user's own token.
class PublicDriveReader {
  PublicDriveReader({AccessTokenProvider? token, String? apiKey, http.Client? httpClient})
      : _token = token,
        _apiKey = apiKey ?? const String.fromEnvironment('GOOGLE_API_KEY'),
        _http = httpClient ?? http.Client();

  final AccessTokenProvider? _token;
  final String _apiKey;
  final http.Client _http;

  Future<Uint8List> download(String fileId) async {
    final useKey = _apiKey.isNotEmpty;
    final uri = Uri.parse('${DriveClient._api}/files/$fileId').replace(queryParameters: {
      'alt': 'media',
      if (useKey) 'key': _apiKey,
    });
    final headers = <String, String>{};
    if (!useKey && _token != null) headers['Authorization'] = 'Bearer ${await _token()}';
    final res = await _http.get(uri, headers: headers);
    if (res.statusCode >= 300) {
      throw DriveException(res.statusCode, res.statusCode == 404 ? 'Shared file not found' : res.reasonPhrase ?? 'failed');
    }
    return res.bodyBytes;
  }
}
