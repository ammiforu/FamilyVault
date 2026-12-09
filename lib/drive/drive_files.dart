// The few Google Drive operations FamilyVault needs. Everything stored this
// way is already encrypted on the device, so Google only ever sees
// ciphertext plus file names chosen by the app.
//
// [DriveClient] talks to the Drive REST API v3. Tests use an in-memory fake.

import 'dart:typed_data';

class DriveFile {
  const DriveFile({
    required this.id,
    required this.name,
    this.modifiedTime,
    this.size,
    this.isFolder = false,
  });

  final String id;
  final String name;
  final DateTime? modifiedTime;
  final int? size;
  final bool isFolder;

  @override
  String toString() => 'DriveFile($name, $id)';
}

class DriveException implements Exception {
  const DriveException(this.status, this.message);
  final int status;
  final String message;

  /// The access token expired or was revoked; ask the user to connect again.
  bool get needsSignIn => status == 401;

  @override
  String toString() => 'Google Drive error $status: $message';
}

abstract class DriveFiles {
  /// Email address of the signed-in Google account.
  Future<String> accountEmail();

  /// Files and folders directly inside [parentId] (or the Drive root),
  /// newest first. Trashed files are left out.
  Future<List<DriveFile>> list({String? parentId, String? name, bool? folders});

  Future<DriveFile> createFolder(String name, {String? parentId});

  /// Creates a file, or replaces the contents of [existingId].
  Future<DriveFile> upload({
    required String name,
    required Uint8List bytes,
    String? parentId,
    String? existingId,
    String mimeType = 'application/octet-stream',
  });

  Future<Uint8List> download(String fileId);

  Future<void> delete(String fileId);

  /// Lets anyone with the file's id download it. Only used for files whose
  /// contents are encrypted for specific people.
  Future<void> shareWithAnyoneWithLink(String fileId);

  /// Gives [email] read access without Google sending an email. Returns
  /// false when Google refuses (e.g. not a Google account).
  Future<bool> shareWithEmail(String fileId, String email);
}

extension DriveFilesHelpers on DriveFiles {
  Future<DriveFile?> find(String name, {String? parentId, bool? folder}) async {
    final found = await list(parentId: parentId, name: name, folders: folder);
    return found.isEmpty ? null : found.first;
  }

  Future<DriveFile> ensureFolder(String name, {String? parentId}) async =>
      await find(name, parentId: parentId, folder: true) ??
      await createFolder(name, parentId: parentId);
}
