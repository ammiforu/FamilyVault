import 'dart:typed_data';

import 'package:family_vault/drive/drive_files.dart';

/// In-memory Drive for tests.
class FakeDrive implements DriveFiles {
  final Map<String, FakeEntry> files = {};
  int _next = 0;
  DateTime _clock = DateTime.utc(2026, 1, 1);

  DateTime _tick() => _clock = _clock.add(const Duration(minutes: 1));

  @override
  Future<String> accountEmail() async => 'owner@example.com';

  @override
  Future<List<DriveFile>> list({String? parentId, String? name, bool? folders}) async {
    final out = files.values
        .where((e) => e.parent == (parentId ?? 'root'))
        .where((e) => name == null || e.name == name)
        .where((e) => folders == null || e.folder == folders)
        .map((e) => e.toFile())
        .toList()
      ..sort((a, b) => b.modifiedTime!.compareTo(a.modifiedTime!));
    return out;
  }

  @override
  Future<DriveFile> createFolder(String name, {String? parentId}) async {
    final id = 'id${_next++}';
    files[id] = FakeEntry(id, name, parentId ?? 'root', null, true, _tick());
    return files[id]!.toFile();
  }

  @override
  Future<DriveFile> upload({
    required String name,
    required Uint8List bytes,
    String? parentId,
    String? existingId,
    String mimeType = 'application/octet-stream',
  }) async {
    if (existingId != null) {
      final e = files[existingId]!;
      e
        ..name = name
        ..bytes = bytes
        ..modified = _tick();
      return e.toFile();
    }
    final id = 'id${_next++}';
    files[id] = FakeEntry(id, name, parentId ?? 'root', bytes, false, _tick());
    return files[id]!.toFile();
  }

  @override
  Future<Uint8List> download(String fileId) async => files[fileId]!.bytes!;

  @override
  Future<void> delete(String fileId) async => files.remove(fileId);

  final Set<String> linkShared = {};
  final Map<String, Set<String>> sharedWith = {};

  @override
  Future<void> shareWithAnyoneWithLink(String fileId) async => linkShared.add(fileId);

  @override
  Future<bool> shareWithEmail(String fileId, String email) async {
    sharedWith.putIfAbsent(fileId, () => {}).add(email);
    return true;
  }

  /// What someone else can download by id: link-shared files only.
  Future<Uint8List> publicDownload(String fileId) async {
    if (!linkShared.contains(fileId) || !files.containsKey(fileId)) throw StateError('404 $fileId');
    return files[fileId]!.bytes!;
  }

  List<String> namesIn(String parentId) =>
      files.values.where((e) => e.parent == parentId).map((e) => e.name).toList()..sort();
}

class FakeEntry {
  FakeEntry(this.id, this.name, this.parent, this.bytes, this.folder, this.modified);
  final String id;
  String name;
  final String parent;
  Uint8List? bytes;
  final bool folder;
  DateTime modified;
  DriveFile toFile() => DriveFile(id: id, name: name, modifiedTime: modified, size: bytes?.length, isFolder: folder);
}
