/// What the sharing feature needs from a server. The Supabase implementation
/// is in supabase_sharing_backend.dart; tests use an in-memory fake.
///
/// Everything passed in here is either public (keys, emails) or already
/// encrypted on the device.
abstract class SharingBackend {
  bool get isConfigured;

  /// Signed-in user, or null.
  BackendUser? get currentUser;

  Future<void> sendSignInCode(String email);
  Future<void> verifySignInCode(String email, String code);
  Future<void> signOut();

  Future<RemoteProfile?> myProfile();
  Future<void> saveProfile({required String displayName, required String publicKey, required String keyBackup});

  /// Families the current user belongs to.
  Future<List<RemoteFamily>> myFamilies();
  Future<RemoteFamily> createFamily(String name);
  Future<List<RemoteMember>> familyMembers(String familyId);
  Future<void> removeMember(String familyId, String userId);

  Future<void> inviteByEmail(String familyId, String email);
  Future<List<RemoteInvite>> invitesSentFor(String familyId);
  Future<List<RemoteInvite>> invitesForMe();
  Future<void> revokeInvite(String inviteId);
  Future<String> acceptInvite(String inviteId);

  /// Writes the record and replaces its full set of wrapped keys.
  Future<void> upsertRecord({
    required String id,
    required String familyId,
    required String ciphertext,
    required Map<String, String> wrappedKeysByUser,
  });
  Future<void> deleteRecord(String id);

  /// Records the current user can read, each with their own wrapped key.
  Future<List<RemoteRecord>> readableRecords();

  /// User ids that currently hold a key for this record (owner only).
  Future<List<String>> recipientsOf(String recordId);
}

class BackendUser {
  const BackendUser({required this.id, required this.email});
  final String id;
  final String email;
}

class RemoteProfile {
  const RemoteProfile({
    required this.id,
    required this.email,
    required this.displayName,
    required this.publicKey,
    required this.keyBackup,
  });
  final String id;
  final String email;
  final String displayName;
  final String publicKey;
  final String keyBackup;
}

class RemoteFamily {
  const RemoteFamily({required this.id, required this.name, required this.ownerId});
  final String id;
  final String name;
  final String ownerId;
}

class RemoteMember {
  const RemoteMember({
    required this.userId,
    required this.role,
    required this.email,
    required this.displayName,
    required this.publicKey,
  });
  final String userId;
  final String role;
  final String email;
  final String displayName;
  final String publicKey;
}

class RemoteInvite {
  const RemoteInvite({required this.id, required this.familyId, required this.email, required this.status});
  final String id;
  final String familyId;
  final String email;
  final String status;
}

class RemoteRecord {
  const RemoteRecord({
    required this.id,
    required this.ownerId,
    required this.familyId,
    required this.ciphertext,
    required this.wrappedKey,
    required this.updatedAt,
  });
  final String id;
  final String ownerId;
  final String familyId;
  final String ciphertext;
  final String wrappedKey;
  final DateTime updatedAt;
}
