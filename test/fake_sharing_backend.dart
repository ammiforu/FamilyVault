import 'package:family_vault/sharing/sharing_backend.dart';

/// In-memory server shared by several [FakeSharingBackend] "devices". It
/// applies the same access rules as the Supabase RLS policies.
class FakeServer {
  final profiles = <String, RemoteProfile>{};
  final families = <String, RemoteFamily>{};
  final members = <String, Map<String, String>>{}; // family -> user -> role
  final invites = <String, RemoteInvite>{};
  final records = <String, (String owner, String family, String ct)>{};
  final keys = <String, Map<String, String>>{}; // record -> user -> wrapped
  int _seq = 0;
  String nextId() => 'id-${_seq++}';
}

class FakeSharingBackend implements SharingBackend {
  FakeSharingBackend(this.server, this.userId, this.email);
  final FakeServer server;
  final String userId;
  final String email;
  bool signedIn = true;

  @override
  bool get isConfigured => true;
  @override
  BackendUser? get currentUser => signedIn ? BackendUser(id: userId, email: email) : null;
  @override
  Future<void> sendSignInCode(String email) async {}
  @override
  Future<void> verifySignInCode(String email, String code) async => signedIn = true;
  @override
  Future<void> signOut() async => signedIn = false;

  @override
  Future<RemoteProfile?> myProfile() async => server.profiles[userId];
  @override
  Future<void> saveProfile({required String displayName, required String publicKey, required String keyBackup}) async {
    server.profiles[userId] =
        RemoteProfile(id: userId, email: email, displayName: displayName, publicKey: publicKey, keyBackup: keyBackup);
  }

  bool _member(String fid, String uid) => server.members[fid]?.containsKey(uid) ?? false;

  @override
  Future<List<RemoteFamily>> myFamilies() async =>
      server.families.values.where((f) => _member(f.id, userId)).toList();
  @override
  Future<RemoteFamily> createFamily(String name) async {
    final f = RemoteFamily(id: server.nextId(), name: name, ownerId: userId);
    server.families[f.id] = f;
    server.members[f.id] = {userId: 'owner'};
    return f;
  }

  @override
  Future<List<RemoteMember>> familyMembers(String familyId) async {
    if (!_member(familyId, userId)) return [];
    return [
      for (final e in server.members[familyId]!.entries)
        if (server.profiles[e.key] case final p?)
          RemoteMember(userId: e.key, role: e.value, email: p.email, displayName: p.displayName, publicKey: p.publicKey),
    ];
  }

  @override
  Future<void> removeMember(String familyId, String uid) async {
    if (server.families[familyId]?.ownerId != userId && uid != userId) return;
    server.members[familyId]?.remove(uid);
    for (final e in server.records.entries) {
      if (e.value.$2 == familyId && e.value.$1 != uid) server.keys[e.key]?.remove(uid);
    }
  }

  @override
  Future<void> inviteByEmail(String familyId, String email) async {
    if (server.families[familyId]?.ownerId != userId) throw StateError('RLS: not owner');
    final i = RemoteInvite(id: server.nextId(), familyId: familyId, email: email.toLowerCase(), status: 'pending');
    server.invites[i.id] = i;
  }

  @override
  Future<List<RemoteInvite>> invitesSentFor(String familyId) async =>
      server.invites.values.where((i) => i.familyId == familyId && i.status == 'pending').toList();
  @override
  Future<List<RemoteInvite>> invitesForMe() async =>
      server.invites.values.where((i) => i.email == email.toLowerCase() && i.status == 'pending').toList();
  @override
  Future<void> revokeInvite(String inviteId) async {
    final i = server.invites[inviteId]!;
    server.invites[inviteId] = RemoteInvite(id: i.id, familyId: i.familyId, email: i.email, status: 'revoked');
  }

  @override
  Future<String> acceptInvite(String inviteId) async {
    final i = server.invites[inviteId];
    if (i == null || i.status != 'pending' || i.email != email.toLowerCase()) throw StateError('invalid invite');
    if (!server.profiles.containsKey(userId)) throw StateError('set up key first');
    server.members[i.familyId]![userId] = 'member';
    server.invites[inviteId] = RemoteInvite(id: i.id, familyId: i.familyId, email: i.email, status: 'accepted');
    return i.familyId;
  }

  @override
  Future<void> upsertRecord(
      {required String id,
      required String familyId,
      required String ciphertext,
      required Map<String, String> wrappedKeysByUser}) async {
    final existing = server.records[id];
    if (existing != null && existing.$1 != userId) throw StateError('RLS: not owner');
    if (!_member(familyId, userId)) throw StateError('RLS: not in family');
    for (final uid in wrappedKeysByUser.keys) {
      if (!_member(familyId, uid)) throw StateError('RLS: recipient not in family');
    }
    server.records[id] = (userId, familyId, ciphertext);
    server.keys[id] = Map.of(wrappedKeysByUser);
  }

  @override
  Future<void> deleteRecord(String id) async {
    if (server.records[id]?.$1 == userId) {
      server.records.remove(id);
      server.keys.remove(id);
    }
  }

  @override
  Future<List<RemoteRecord>> readableRecords() async => [
        for (final e in server.records.entries)
          if (server.keys[e.key]?[userId] case final k?)
            RemoteRecord(
                id: e.key,
                ownerId: e.value.$1,
                familyId: e.value.$2,
                ciphertext: e.value.$3,
                wrappedKey: k,
                updatedAt: DateTime.now()),
      ];

  @override
  Future<List<String>> recipientsOf(String recordId) async =>
      server.records[recordId]?.$1 == userId ? server.keys[recordId]!.keys.toList() : [];
}
