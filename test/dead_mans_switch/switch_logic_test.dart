import 'package:family_vault/dead_mans_switch/release_builder.dart';
import 'package:family_vault/dead_mans_switch/switch_backend.dart';
import 'package:family_vault/dead_mans_switch/switch_controller.dart';
import 'package:family_vault/dead_mans_switch/switch_engine.dart';
import 'package:family_vault/dead_mans_switch/switch_models.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime.utc(2026, 1, 1, 9);

SwitchPolicy policy({DateTime? last}) => SwitchPolicy(
      enabled: true,
      checkInInterval: const Duration(days: 30),
      gracePeriod: const Duration(days: 7),
      reminderLeadTimes: const [Duration(days: 3), Duration(days: 1)],
      graceReminderEvery: const Duration(days: 1),
      lastCheckIn: last ?? t0,
    );

const records = [
  ReleasableRecord(kind: 'vault:legal', id: 'will', title: 'Will', data: {'x': 1}),
  ReleasableRecord(kind: 'vault:legal', id: 'poa', title: 'Power of attorney', data: {}),
  ReleasableRecord(kind: 'properties', id: 'house', title: 'House', data: {}),
  ReleasableRecord(kind: 'vault:login', id: 'email', title: 'Email login', data: {}),
];

SwitchConfig configWithContact() {
  final cfg = SwitchConfig(policy: SwitchPolicy(enabled: false));
  cfg.contacts.add(TrustedContact(id: 'c1', name: 'Asha', email: 'asha@example.com'));
  cfg.ruleFor('c1').recordKinds.add('vault:legal');
  return cfg;
}

class FakeBackend implements SwitchBackend {
  final checkIns = <DateTime>[];
  List<SealedPackage>? escrowed;
  bool cleared = false;
  @override
  bool get isConnected => true;
  @override
  Future<void> pushPolicy(SwitchPolicy policy) async {}
  @override
  Future<void> recordCheckIn(DateTime at) async => checkIns.add(at);
  @override
  Future<void> escrowPackages(List<SealedPackage> packages) async => escrowed = packages;
  @override
  Future<void> clearEscrow() async => cleared = true;
}

/// Behaves like the real server: a check-in without a policy row fails, and
/// it can be offline or signed out.
class StrictServer implements SwitchBackend {
  bool connected = false;
  bool failing = false;
  SwitchPolicy? row;
  final checkIns = <DateTime>[];
  List<SealedPackage>? escrowed;
  @override
  bool get isConnected => connected;
  @override
  Future<void> pushPolicy(SwitchPolicy policy) async {
    if (failing) throw Exception('network down');
    row = policy;
  }

  @override
  Future<void> recordCheckIn(DateTime at) async {
    if (failing) throw Exception('network down');
    if (row == null || !row!.enabled) throw Exception('no active switch for this user');
    checkIns.add(at);
  }

  @override
  Future<void> escrowPackages(List<SealedPackage> packages) async => escrowed = packages;
  @override
  Future<void> clearEscrow() async => escrowed = null;
}

class FakeSealer implements ReleaseSealer {
  final sealed = <ReleasePackage>[];
  @override
  bool get isAvailable => true;
  @override
  Future<SealedPackage> seal(ReleasePackage p) async {
    sealed.add(p);
    return SealedPackage(contactId: p.contact.id, recipientEmail: p.contact.email, ciphertext: 'AQID', wrappedKey: 'BAUG');
  }
}

void main() {
  const engine = SwitchEngine();

  group('SwitchEngine.evaluate', () {
    test('disabled when off or never checked in', () {
      expect(engine.evaluate(SwitchPolicy(), t0).phase, SwitchPhase.disabled);
      expect(engine.evaluate(SwitchPolicy(enabled: true), t0).phase, SwitchPhase.disabled);
    });

    test('walks through every phase on schedule', () {
      final p = policy();
      SwitchPhase at(Duration d) => engine.evaluate(p, t0.add(d)).phase;
      expect(at(const Duration(days: 1)), SwitchPhase.healthy);
      expect(at(const Duration(days: 26, hours: 23)), SwitchPhase.healthy);
      expect(at(const Duration(days: 27)), SwitchPhase.reminderWindow);
      expect(at(const Duration(days: 30)), SwitchPhase.overdue);
      expect(at(const Duration(days: 36, hours: 23)), SwitchPhase.overdue);
      expect(at(const Duration(days: 37)), SwitchPhase.triggered);
    });

    test('due and release dates', () {
      final s = engine.evaluate(policy(), t0);
      expect(s.dueAt, t0.add(const Duration(days: 30)));
      expect(s.releaseAt, t0.add(const Duration(days: 37)));
    });

    test('released wins over everything', () {
      final p = policy()..releasedAt = t0;
      expect(engine.evaluate(p, t0).phase, SwitchPhase.released);
    });
  });

  group('reminders', () {
    test('schedule has lead, grace and final reminders', () {
      final s = engine.scheduleForCycle(policy());
      final kinds = s.map((r) => r.kind).toList();
      expect(kinds.where((k) => k == ReminderKind.beforeDue).length, 2);
      expect(kinds.where((k) => k == ReminderKind.duringGrace).length, 7);
      expect(kinds.last, ReminderKind.finalWarning);
      expect(s.map((r) => r.key).toSet().length, s.length, reason: 'keys unique');
    });

    test('only the latest unsent reminder of each kind fires', () {
      final p = policy();
      final now = t0.add(const Duration(days: 29, hours: 12));
      final due = engine.remindersToSend(p, now, {});
      expect(due.length, 1);
      expect(due.single.key, endsWith('before/24h'));
      expect(engine.remindersToSend(p, now, {due.single.key}), isEmpty);
    });

    test('in grace, before-due reminders are dropped', () {
      final p = policy();
      final now = t0.add(const Duration(days: 32, hours: 1));
      final due = engine.remindersToSend(p, now, {});
      expect(due.map((r) => r.kind), [ReminderKind.duringGrace]);
      expect(due.single.key, endsWith('grace/2'));
    });

    test('final warning arrives one day before release', () {
      final now = t0.add(const Duration(days: 36, hours: 1));
      final kinds = engine.remindersToSend(policy(), now, {}).map((r) => r.kind);
      expect(kinds, contains(ReminderKind.finalWarning));
    });

    test('nothing once triggered', () {
      expect(engine.remindersToSend(policy(), t0.add(const Duration(days: 40)), {}), isEmpty);
    });
  });

  group('ReleaseBuilder', () {
    test('kinds, single picks and exclusions', () {
      final rule = ReleaseRule(
        contactId: 'c',
        recordKinds: {'vault:legal'},
        recordRefs: {'properties/house'},
        excludedRefs: {'vault:legal/poa'},
      );
      final picked = const ReleaseBuilder().select(rule, records).map((r) => r.id);
      expect(picked, ['will', 'house']);
    });

    test('contacts with nothing chosen get no package', () {
      final cfg = configWithContact();
      cfg.contacts.add(TrustedContact(id: 'c2', name: 'Ravi', email: 'r@example.com'));
      final pkgs = const ReleaseBuilder().build(config: cfg, records: records, ownerName: 'Ammi', now: t0);
      expect(pkgs.map((p) => p.contact.name), ['Asha']);
      expect(pkgs.single.toJson()['format'], 'familyvault.release.v1');
      expect((pkgs.single.toJson()['records'] as List).length, 2);
    });
  });

  group('SwitchConfig', () {
    test('validate catches missing pieces', () {
      final cfg = SwitchConfig();
      expect(cfg.validate(), contains('Add at least one trusted person.'));
      cfg.contacts.add(TrustedContact(id: 'c', name: 'Bo'));
      expect(cfg.validate().join(), allOf(contains('email or phone'), contains('Choose what Bo')));
      cfg.policy.checkInInterval = const Duration(hours: 2);
      expect(cfg.validate().join(), contains('at least 1 day'));
    });

    test('json round trip', () {
      final cfg = configWithContact()..policy = policy();
      cfg.ruleFor('c1').personalMessage = 'Love you';
      final back = SwitchConfig.fromJson(cfg.toJson());
      expect(back.toJson(), cfg.toJson());
      expect(back.policy.lastCheckIn, t0);
    });
  });

  group('SwitchController', () {
    late DateTime now;
    late MemorySwitchConfigStore store;
    late InAppReminderNotifier notifier;

    SwitchController make({SwitchBackend? backend, ReleaseSealer? sealer}) => SwitchController(
          store: store,
          notifier: notifier,
          clock: () => now,
          backend: backend ?? const LocalOnlyBackend(),
          sealer: sealer ?? const UnavailableSealer(),
        );

    setUp(() {
      now = t0;
      store = MemorySwitchConfigStore()..saved = configWithContact();
      notifier = InAppReminderNotifier();
    });

    test('arm refuses an incomplete setup', () async {
      store.saved = SwitchConfig();
      final c = make();
      await c.load();
      expect(await c.arm(), isNotEmpty);
      expect(c.config.policy.enabled, isFalse);
    });

    test('full cycle: arm, remind, check in, trigger', () async {
      final c = make();
      await c.load();
      expect(await c.arm(), isEmpty);
      expect(c.status.phase, SwitchPhase.healthy);
      expect(c.isLocalOnly, isTrue);

      now = t0.add(const Duration(days: 29, hours: 1));
      await c.tick();
      expect(notifier.pending, hasLength(1));
      await c.tick();
      expect(notifier.pending, hasLength(1), reason: 'not sent twice');

      await c.checkIn();
      expect(notifier.pending, isEmpty);
      expect(c.status.dueAt, now.add(const Duration(days: 30)));

      now = now.add(const Duration(days: 38));
      final s = await c.tick();
      expect(s.phase, SwitchPhase.triggered);
      expect(c.config.policy.triggeredAt, now);

      // Survives a restart.
      final again = make();
      await again.load();
      expect(again.config.policy.triggeredAt, now);
    });

    test('unlock checks in only when allowed', () async {
      final c = make();
      await c.load();
      await c.arm();
      now = t0.add(const Duration(days: 10));
      await c.onVaultUnlocked();
      expect(c.config.policy.lastCheckIn, now);

      c.config.policy.unlockCountsAsCheckIn = false;
      now = t0.add(const Duration(days: 12));
      await c.onVaultUnlocked();
      expect(c.config.policy.lastCheckIn, t0.add(const Duration(days: 10)));
    });

    test('with a server and crypto, arm and check-in escrow sealed packages', () async {
      final backend = FakeBackend();
      final sealer = FakeSealer();
      final c = make(backend: backend, sealer: sealer);
      await c.load();
      await c.arm(records: records, ownerName: 'Ammi');
      expect(backend.checkIns, [t0]);
      expect(backend.escrowed, hasLength(1));
      expect(sealer.sealed.single.records.map((r) => r.id), ['will', 'poa']);

      now = t0.add(const Duration(days: 5));
      await c.checkIn(records: records, ownerName: 'Ammi');
      expect(backend.checkIns.last, now);
      expect(sealer.sealed, hasLength(2));

      await c.disarm();
      expect(backend.cleared, isTrue);
    });

    test('a switch armed before sign-in reaches the server once signed in', () async {
      final server = StrictServer();
      final c = make(backend: server, sealer: FakeSealer());
      await c.load();
      expect(await c.arm(records: records, ownerName: 'Ammi'), isEmpty);
      expect(server.row, isNull, reason: 'signed out: nothing sent');

      server.connected = true;
      await c.syncWithServer(records: records, ownerName: 'Ammi');
      expect(server.row?.enabled, isTrue);
      expect(server.checkIns, [t0]);
      expect(server.escrowed, hasLength(1));
      expect(c.lastSyncError, isNull);
    });

    test('check-in sends the policy first, so the server accepts it', () async {
      final server = StrictServer();
      final c = make(backend: server, sealer: FakeSealer());
      await c.load();
      await c.arm();
      server.connected = true;
      now = t0.add(const Duration(days: 2));
      await c.onVaultUnlocked(records: records, ownerName: 'Ammi');
      expect(server.row?.enabled, isTrue);
      expect(server.checkIns, [now]);
    });

    test('server errors are reported, not thrown', () async {
      final server = StrictServer()
        ..connected = true
        ..failing = true;
      final c = make(backend: server, sealer: FakeSealer());
      await c.load();
      expect(await c.arm(), isEmpty);
      expect(c.config.policy.enabled, isTrue, reason: 'still armed on the device');
      expect(c.lastSyncError, isNotNull);
      await c.checkIn();
      await c.disarm();
      expect(c.config.policy.enabled, isFalse);

      server.failing = false;
      await c.arm();
      expect(c.lastSyncError, isNull);
    });

    test('sync does nothing while off or signed out', () async {
      final server = StrictServer();
      final c = make(backend: server, sealer: FakeSealer());
      await c.load();
      server.connected = true;
      await c.syncWithServer();
      expect(server.row, isNull);
    });

    test('local-only never seals', () async {
      final c = make();
      await c.load();
      expect(await c.escrow(records, 'Ammi'), isFalse);
    });
  });
}
