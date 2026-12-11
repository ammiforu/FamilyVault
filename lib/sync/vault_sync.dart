import 'dart:convert';
import 'dart:typed_data';

import '../drive/drive_files.dart';
import '../drive/drive_vault.dart';
import '../services/storage_service.dart';
import '../services/vault_crypto.dart';
import 'sync_engine.dart';

class SyncResult {
  const SyncResult({required this.gained, required this.removed, required this.uploaded, required this.firstTime});
  final int gained;
  final int removed;
  final bool uploaded;

  /// True when this sync created the shared file.
  final bool firstTime;

  bool get nothingChanged => gained == 0 && removed == 0 && !uploaded;
}

/// Keeps several devices in step through one encrypted file in the person's
/// own Google Drive. The file is sealed with a sync passphrase that never
/// leaves the devices; Google only ever holds ciphertext.
class VaultSync {
  VaultSync(this.storage, this.drive, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final StorageService storage;
  final DriveVault drive;
  final DateTime Function() _clock;

  static const fileName = 'familyvault-sync.fvsync';
  static const _format = 'familyvault-sync';

  /// Whether the shared file exists yet, so the screen can tell "start
  /// syncing" from "join".
  Future<bool> remoteExists() async {
    final folder = await drive.syncFolder();
    return (await drive.drive.find(fileName, parentId: folder, folder: false)) != null;
  }

  /// Merges this device with the shared file and writes the result back.
  /// Throws [VaultCryptoException] for a wrong passphrase or a damaged file;
  /// nothing is changed in that case.
  Future<SyncResult> sync(String passphrase) async {
    final folder = await drive.syncFolder();
    final raw = await drive.readFile(folder, fileName);

    var remote = <String, Map<String, SyncEntry>>{};
    var remoteFiles = <String, Uint8List>{};
    if (raw != null) {
      final plain = await EncryptedBackupFile.open(raw, passphrase);
      final doc = json.decode(utf8.decode(plain)) as Map<String, dynamic>;
      if (doc['format'] != _format) throw VaultCryptoException('Not a FamilyVault sync file');
      remote = syncEntriesFromJson(doc['c']);
      remoteFiles = {
        for (final e in ((doc['files'] as Map?) ?? const {}).entries) '${e.key}': base64.decode('${e.value}'),
      };
    }

    final snap = await storage.syncSnapshot();
    final merge = SyncEngine.merge(
      local: snap.records,
      localMeta: syncEntriesFromJson(storage.syncMetaJson),
      remote: remote,
      now: _clock(),
    );

    // Files this device lacks come from the shared copy.
    final needed = <String>{};
    for (final list in merge.records.values) {
      for (final r in list) {
        _collectTokens(r, needed);
      }
    }
    final incoming = {
      for (final n in needed)
        if (!snap.files.containsKey(n) && remoteFiles.containsKey(n)) n: remoteFiles[n]!,
    };

    final metaJson = syncEntriesToJson(merge.meta);
    if (merge.changedLocally) {
      await storage.applySync(merge.records, metaJson, incoming);
    } else {
      await storage.markSynced(metaJson);
    }

    // Keep only files that some record still points at.
    var upload = merge.remoteNeedsUpdate;
    final shareFiles = <String, Uint8List>{
      for (final n in needed)
        if (snap.files[n] != null || remoteFiles[n] != null) n: (snap.files[n] ?? remoteFiles[n])!,
    };
    if (!upload && shareFiles.length != remoteFiles.length) upload = true;
    if (upload) {
      final doc = json.encode({
        'format': _format,
        'version': 1,
        'at': _clock().toUtc().toIso8601String(),
        'c': syncEntriesToJson(merge.shared),
        'files': {for (final e in shareFiles.entries) e.key: base64.encode(e.value)},
      });
      final sealed = await EncryptedBackupFile.seal(utf8.encode(doc), passphrase);
      await drive.writeFile(folder, fileName, sealed, mimeType: 'application/octet-stream');
    }
    return SyncResult(gained: merge.addedOrChanged, removed: merge.removed, uploaded: upload, firstTime: raw == null);
  }

  static void _collectTokens(Object? node, Set<String> out) {
    if (node is String) {
      if (node.startsWith('fvsync:')) out.add(node.substring(7));
    } else if (node is List) {
      for (final e in node) {
        _collectTokens(e, out);
      }
    } else if (node is Map) {
      for (final e in node.values) {
        _collectTokens(e, out);
      }
    }
  }
}
