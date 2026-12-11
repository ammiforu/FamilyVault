// Where FamilyVault keeps things in the user's own Google Drive:
//
//   FamilyVault/
//     backups/   familyvault-backup-<time>.fvbackup  (newest [keepBackups] kept)
//     sync/      familyvault-sync.fvsync  all devices' shared, encrypted copy
//     switch/    familyvault-switch.json   timing + who gets which package
//                heartbeat.json            last check-in
//                release/<contactId>.fvrelease  sealed packages, never shared
//                                               until the switch fires
//
// Every file's contents are encrypted on the device first, except the switch
// files, which hold only timing, names, emails and Drive file ids (no records).

import 'dart:typed_data';

import 'drive_files.dart';

class DriveBackup {
  const DriveBackup({required this.id, required this.name, required this.modifiedTime, this.size});
  final String id;
  final String name;
  final DateTime? modifiedTime;
  final int? size;
}

class DriveVault {
  DriveVault(this.drive, {this.keepBackups = 5});

  final DriveFiles drive;
  final int keepBackups;

  static const rootName = 'FamilyVault';
  static const backupsName = 'backups';
  static const switchName = 'switch';
  static const releaseName = 'release';
  static const syncName = 'sync';

  String? _rootId, _backupsId, _switchId, _releaseId, _syncId;

  Future<String> rootFolder() async => _rootId ??= (await drive.ensureFolder(rootName)).id;
  Future<String> backupsFolder() async =>
      _backupsId ??= (await drive.ensureFolder(backupsName, parentId: await rootFolder())).id;
  Future<String> switchFolder() async =>
      _switchId ??= (await drive.ensureFolder(switchName, parentId: await rootFolder())).id;
  Future<String> syncFolder() async => _syncId ??= (await drive.ensureFolder(syncName, parentId: await rootFolder())).id;
  Future<String> releaseFolder() async =>
      _releaseId ??= (await drive.ensureFolder(releaseName, parentId: await switchFolder())).id;

  /// Uploads a sealed backup and deletes the oldest beyond [keepBackups].
  Future<DriveBackup> uploadBackup(String fileName, Uint8List bytes) async {
    final folder = await backupsFolder();
    final f = await drive.upload(name: fileName, bytes: bytes, parentId: folder);
    final all = await listBackups();
    for (final old in all.skip(keepBackups)) {
      if (old.id != f.id) await drive.delete(old.id);
    }
    return DriveBackup(id: f.id, name: f.name, modifiedTime: f.modifiedTime, size: bytes.length);
  }

  /// Backups in Drive, newest first.
  Future<List<DriveBackup>> listBackups() async {
    final files = await drive.list(parentId: await backupsFolder(), folders: false);
    final backups = files
        .where((f) => f.name.endsWith('.fvbackup'))
        .map((f) => DriveBackup(id: f.id, name: f.name, modifiedTime: f.modifiedTime, size: f.size))
        .toList();
    backups.sort((a, b) => (b.modifiedTime ?? DateTime(0)).compareTo(a.modifiedTime ?? DateTime(0)));
    return backups;
  }

  Future<Uint8List> downloadBackup(String id) => drive.download(id);

  /// Writes a small file in a folder, replacing one of the same name.
  Future<DriveFile> writeFile(String folderId, String name, Uint8List bytes, {String mimeType = 'application/json'}) async {
    final existing = await drive.find(name, parentId: folderId, folder: false);
    return drive.upload(name: name, bytes: bytes, parentId: folderId, existingId: existing?.id, mimeType: mimeType);
  }

  Future<Uint8List?> readFile(String folderId, String name) async {
    final existing = await drive.find(name, parentId: folderId, folder: false);
    return existing == null ? null : drive.download(existing.id);
  }
}
