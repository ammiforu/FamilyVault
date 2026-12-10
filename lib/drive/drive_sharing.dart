// Sharing single records with family through Google Drive, with no server.
//
// In the owner's Drive:
//   FamilyVault/shares/index.json        { sha256(recipient email): share file id }
//   FamilyVault/shares/<hash>.fvshare    records sealed for that one person
//
// Both are readable by anyone who has the file id (link sharing), and the
// share file is also shared with the recipient's Google account. Each record
// is AES-256-GCM encrypted with a fresh key that is sealed to the recipient's
// public key from their family card, so a leaked link shows only ciphertext.
// The index id travels in the owner's family card; the recipient's app reads
// the index, finds its own hashed email, and downloads its share file.

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hash;
import '../services/sealed_prefs.dart';

import '../sharing/sharing_crypto.dart';
import '../sharing/sharing_service.dart' show SharedPayload;
import 'drive_files.dart';
import 'drive_vault.dart';
import 'family_cards.dart';

typedef PublicDownload = Future<Uint8List> Function(String fileId);

class DriveSharedRecord {
  const DriveSharedRecord({required this.from, required this.payload, required this.updatedAt});
  final FamilyCard from;
  final SharedPayload payload;
  final DateTime updatedAt;
}

class DriveSharingException implements Exception {
  const DriveSharingException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What this person has shared and with whom. Kept on this device; the
/// records themselves are in Drive, sealed for each recipient.
class _SharedByMeEntry {
  _SharedByMeEntry(this.type, this.localId, this.title, this.emails);
  final String type;
  final String localId;
  final String title;
  final Set<String> emails;

  Map<String, dynamic> toJson() => {'type': type, 'localId': localId, 'title': title, 'emails': emails.toList()..sort()};
  static _SharedByMeEntry fromJson(Map<String, dynamic> j) => _SharedByMeEntry(
      j['type'] as String, j['localId'] as String, j['title'] as String? ?? '', {...(j['emails'] as List).cast<String>()});
}

class DriveSharingService {
  DriveSharingService({
    required this.vault,
    required this.myEmail,
    required this.publicDownload,
    FamilyCardStore? cards,
    SharingCrypto? crypto,
    DateTime Function()? clock,
  })  : cards = cards ?? FamilyCardStore(),
        crypto = crypto ?? SharingCrypto(),
        _clock = clock ?? DateTime.now;

  final DriveVault vault;
  final String Function() myEmail;
  final PublicDownload publicDownload;
  final FamilyCardStore cards;
  final SharingCrypto crypto;
  final DateTime Function() _clock;

  static const sharesName = 'shares';
  static const indexName = 'index.json';
  static const _prefsKey = 'drive_shared_by_me_v2';
  static const _legacyPrefsKey = 'drive_shared_by_me_v1';
  static const _prefsContext = 'FamilyVault/drive-shared-by-me/v2';

  static String emailHash(String email) =>
      hash.sha256.convert(utf8.encode('familyvault-share:${email.trim().toLowerCase()}')).toString();

  String? _sharesId;
  Future<String> _sharesFolder() async =>
      _sharesId ??= (await vault.drive.ensureFolder(sharesName, parentId: await vault.rootFolder())).id;

  Uint8List _bytes(Object json) => Uint8List.fromList(utf8.encode(jsonEncode(json)));

  Future<Map<String, dynamic>?> _readJson(String folder, String name) async {
    final raw = await vault.readFile(folder, name);
    return raw == null ? null : jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
  }

  /// The id that goes in my family card. Creates the index on first use.
  Future<String> ensureIndex() async {
    final folder = await _sharesFolder();
    final existing = await vault.drive.find(indexName, parentId: folder, folder: false);
    if (existing != null) return existing.id;
    final f = await vault.writeFile(folder, indexName, _bytes({'format': 'familyvault-share-index', 'v': 1, 'entries': {}}));
    await vault.drive.shareWithAnyoneWithLink(f.id);
    return f.id;
  }

  // ------------------------------------------------------------ sharing

  Future<Map<String, _SharedByMeEntry>> _loadMine() async {
    final raw = await SealedPrefs.read(_prefsKey, _prefsContext, legacyKey: _legacyPrefsKey);
    if (raw == null) return {};
    return {
      for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries)
        e.key: _SharedByMeEntry.fromJson(e.value as Map<String, dynamic>),
    };
  }

  Future<void> _saveMine(Map<String, _SharedByMeEntry> m) async {
    await SealedPrefs.write(_prefsKey, _prefsContext, jsonEncode({for (final e in m.entries) e.key: e.value.toJson()}));
  }

  /// Emails this record is currently shared with.
  Future<Set<String>> recipientsOf(SharedPayload p) async => (await _loadMine())[p.recordId]?.emails ?? {};

  /// Records I have shared: (title, type, emails).
  Future<List<({String title, String type, String localId, Set<String> emails})>> sharedByMe() async => [
        for (final e in (await _loadMine()).values)
          (title: e.title, type: e.type, localId: e.localId, emails: e.emails),
      ];

  /// Shares [payload] with exactly [emails] (people with a family card).
  /// Anyone it was shared with before and not in [emails] loses it.
  Future<void> share(SharedPayload payload, Set<String> emails, {required String myName}) async {
    final wanted = emails.map((e) => e.trim().toLowerCase()).toSet();
    final mine = await _loadMine();
    final before = mine[payload.recordId]?.emails ?? <String>{};
    for (final email in {...wanted, ...before}) {
      final card = await cards.byEmail(email);
      if (wanted.contains(email) && card == null) {
        throw DriveSharingException('No family card for $email yet.');
      }
      await _updateShareFile(email, myName: myName, (records) async {
        if (wanted.contains(email)) {
          final key = await crypto.newContentKey();
          records[payload.recordId] = {
            'ciphertext': await crypto.encryptRecord(payload.recordId, payload.toJson(), key),
            'wrappedKey': await crypto.sealKeyFor(card!.publicKey, key),
            'updatedAt': _clock().toUtc().toIso8601String(),
          };
        } else {
          records.remove(payload.recordId);
        }
      });
    }
    if (wanted.isEmpty) {
      mine.remove(payload.recordId);
    } else {
      mine[payload.recordId] = _SharedByMeEntry(payload.type, payload.localId, payload.title, wanted);
    }
    await _saveMine(mine);
  }

  Future<void> unshare(SharedPayload payload, {required String myName}) => share(payload, {}, myName: myName);

  Future<void> _updateShareFile(
      String email, Future<void> Function(Map<String, dynamic> records) change, {required String myName}) async {
    final folder = await _sharesFolder();
    final h = emailHash(email);
    final name = '${h.substring(0, 24)}.fvshare';
    final current = await _readJson(folder, name);
    final records = Map<String, dynamic>.from(current?['records'] as Map? ?? {});
    await change(records);
    final f = await vault.writeFile(
      folder,
      name,
      _bytes({
        'format': 'familyvault-share',
        'v': 1,
        'from': {'name': myName, 'email': myEmail()},
        'to': h,
        'updatedAt': _clock().toUtc().toIso8601String(),
        'records': records,
      }),
    );
    if (current == null) {
      await vault.drive.shareWithAnyoneWithLink(f.id);
      await vault.drive.shareWithEmail(f.id, email);
      // Point the index at the new file.
      final indexId = await ensureIndex();
      final index = await _readJson(folder, indexName) ?? {};
      final entries = Map<String, dynamic>.from(index['entries'] as Map? ?? {})..[h] = f.id;
      await vault.drive.upload(
          name: indexName,
          existingId: indexId,
          bytes: _bytes({'format': 'familyvault-share-index', 'v': 1, 'entries': entries}),
          mimeType: 'application/json');
    }
  }

  // ------------------------------------------------------------ reading

  /// Records family members shared with me, newest first. People whose card
  /// has no share index (old cards) are listed in [missingIndex].
  Future<({List<DriveSharedRecord> records, List<FamilyCard> missingIndex, List<String> failed})> sharedWithMe(
      SharingIdentity me) async {
    final out = <DriveSharedRecord>[];
    final missing = <FamilyCard>[];
    final failed = <String>[];
    final mine = emailHash(myEmail());
    for (final card in await cards.all()) {
      if (card.shareIndexId == null) {
        missing.add(card);
        continue;
      }
      try {
        final index = jsonDecode(utf8.decode(await publicDownload(card.shareIndexId!))) as Map<String, dynamic>;
        final fileId = (index['entries'] as Map?)?[mine] as String?;
        if (fileId == null) continue; // they haven't shared anything with me
        final file = jsonDecode(utf8.decode(await publicDownload(fileId))) as Map<String, dynamic>;
        if (file['format'] != 'familyvault-share' || file['to'] != mine) continue;
        for (final e in (file['records'] as Map<String, dynamic>? ?? {}).entries) {
          final r = e.value as Map<String, dynamic>;
          try {
            final key = await crypto.openSealedKey(me, r['wrappedKey'] as String);
            final json = await crypto.decryptRecord(e.key, r['ciphertext'] as String, key);
            out.add(DriveSharedRecord(
              from: card,
              payload: SharedPayload.fromJson(json),
              updatedAt: DateTime.tryParse(r['updatedAt'] as String? ?? '') ?? DateTime(2000),
            ));
          } on SharingCryptoException {
            continue; // sealed for an older key of mine; skip rather than hide everything
          }
        }
      } catch (_) {
        failed.add(card.name.isEmpty ? card.email : card.name);
      }
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return (records: out, missingIndex: missing, failed: failed);
  }
}
