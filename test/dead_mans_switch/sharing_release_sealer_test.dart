import 'package:family_vault/dead_mans_switch/release_builder.dart';
import 'package:family_vault/dead_mans_switch/supabase_switch.dart';
import 'package:family_vault/dead_mans_switch/switch_backend.dart';
import 'package:family_vault/dead_mans_switch/switch_controller.dart';
import 'package:family_vault/dead_mans_switch/switch_models.dart';
import 'package:family_vault/sharing/sharing_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

class RecordingBackend implements SwitchBackend {
  List<SealedPackage> escrowed = [];
  @override
  bool get isConnected => true;
  @override
  Future<void> pushPolicy(SwitchPolicy policy) async {}
  @override
  Future<void> recordCheckIn(DateTime at) async {}
  @override
  Future<void> escrowPackages(List<SealedPackage> p) async => escrowed = p;
  @override
  Future<void> clearEscrow() async => escrowed = [];
}

void main() {
  final crypto = SharingCrypto(
      argon2: const Argon2Params(memoryKiB: 64, iterations: 1, parallelism: 1));

  test('recipient opens their release; nobody else can', () async {
    final asha = await crypto.generateIdentity();
    final ravi = await crypto.generateIdentity();
    final sealer = SharingReleaseSealer(
      crypto: crypto,
      lookup: (email) async => email == 'asha@example.com'
          ? (userId: 'u-asha', publicKey: asha.publicKey)
          : null,
    );
    final pkg = ReleasePackage(
      contact: TrustedContact(id: 'c1', name: 'Asha', email: 'asha@example.com'),
      personalMessage: 'Everything is in the blue folder.',
      records: const [ReleasableRecord(kind: 'vault:legal', id: 'w', title: 'Will', data: {'n': 'x'})],
      ownerName: 'Ammi',
      createdAt: DateTime.utc(2026),
    );

    final sealed = await sealer.seal(pkg);
    expect(sealed.recipientUserId, 'u-asha');
    expect(sealed.ciphertext, isNot(contains('blue folder')));

    final key = await crypto.openSealedKey(asha, sealed.wrappedKey);
    final opened = await crypto.decryptRecord(releaseRecordId('c1'), sealed.ciphertext, key);
    expect(opened['message'], 'Everything is in the blue folder.');
    expect((opened['records'] as List).single['title'], 'Will');

    await expectLater(crypto.openSealedKey(ravi, sealed.wrappedKey), throwsA(isA<SharingCryptoException>()));
    // Bound to its contact: can't be passed off as someone else's package.
    await expectLater(crypto.decryptRecord(releaseRecordId('c2'), sealed.ciphertext, key),
        throwsA(isA<SharingCryptoException>()));
  });

  test('controller escrows reachable people and reports the rest', () async {
    final asha = await crypto.generateIdentity();
    final store = MemorySwitchConfigStore()
      ..saved = (SwitchConfig()
        ..contacts.addAll([
          TrustedContact(id: 'c1', name: 'Asha', email: 'asha@example.com'),
          TrustedContact(id: 'c2', name: 'Ravi', email: 'ravi@example.com'),
        ]));
    store.saved!.ruleFor('c1').recordKinds.add('vault:legal');
    store.saved!.ruleFor('c2').recordKinds.add('vault:legal');
    final backend = RecordingBackend();
    final c = SwitchController(
      store: store,
      backend: backend,
      sealer: SharingReleaseSealer(
        crypto: crypto,
        lookup: (e) async => e == 'asha@example.com' ? (userId: 'u', publicKey: asha.publicKey) : null,
      ),
    );
    await c.load();
    expect(await c.arm(
      records: const [ReleasableRecord(kind: 'vault:legal', id: 'w', title: 'Will', data: {})],
      ownerName: 'Ammi',
    ), isEmpty);
    expect(backend.escrowed.map((p) => p.contactId), ['c1']);
    expect(c.unreachableContacts, ['Ravi']);
    expect(c.lastEscrowError, isNull);
  });
}
