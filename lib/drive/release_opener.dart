// Opens a dead man's switch package (.fvrelease) that was shared with you,
// either by the owner's switch script or from a Google Inactive Account
// Manager download.

import 'dart:convert';
import 'dart:typed_data';

import '../dead_mans_switch/supabase_switch.dart' show releaseRecordId;
import '../sharing/sharing_crypto.dart';

class OpenedRecord {
  const OpenedRecord({required this.kindLabel, required this.title, required this.data});
  final String kindLabel;
  final String title;
  final Map<String, dynamic> data;
}

class OpenedRelease {
  const OpenedRelease({
    required this.from,
    required this.toName,
    required this.createdAt,
    required this.message,
    required this.records,
  });
  final String from;
  final String toName;
  final DateTime? createdAt;
  final String message;
  final List<OpenedRecord> records;

  Map<String, List<OpenedRecord>> get byKind {
    final out = <String, List<OpenedRecord>>{};
    for (final r in records) {
      out.putIfAbsent(r.kindLabel, () => []).add(r);
    }
    return out;
  }
}

class ReleaseOpenException implements Exception {
  const ReleaseOpenException(this.message);
  final String message;
  @override
  String toString() => message;
}

Future<OpenedRelease> openRelease(Uint8List fileBytes, SharingIdentity me, {SharingCrypto? crypto}) async {
  final c = crypto ?? SharingCrypto();
  final Map<String, dynamic> file;
  try {
    file = jsonDecode(utf8.decode(fileBytes)) as Map<String, dynamic>;
  } catch (_) {
    throw const ReleaseOpenException('That is not a FamilyVault release file (.fvrelease).');
  }
  if (file['format'] != 'familyvault-release') {
    throw const ReleaseOpenException('That is not a FamilyVault release file (.fvrelease).');
  }
  final Map<String, dynamic> j;
  try {
    final key = await c.openSealedKey(me, file['wrappedKey'] as String);
    j = await c.decryptRecord(releaseRecordId(file['contactId'] as String), file['ciphertext'] as String, key);
  } on SharingCryptoException {
    throw const ReleaseOpenException(
        'This file was not sealed for your key. Open it on the account whose family card the owner added.');
  }
  return OpenedRelease(
    from: j['from'] as String? ?? '',
    toName: (j['to'] as Map?)?['name'] as String? ?? '',
    createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
    message: j['message'] as String? ?? '',
    records: [
      for (final r in (j['records'] as List<dynamic>? ?? const []))
        OpenedRecord(
          kindLabel: (r as Map)['kindLabel'] as String? ?? r['kind'] as String? ?? 'Records',
          title: r['title'] as String? ?? 'Untitled',
          data: (r['data'] as Map?)?.cast<String, dynamic>() ?? const {},
        ),
    ],
  );
}
