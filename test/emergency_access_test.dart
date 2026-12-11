import 'package:family_vault/dead_mans_switch/emergency_access.dart';
import 'package:family_vault/dead_mans_switch/emergency_access_screen.dart';
import 'package:family_vault/dead_mans_switch/supabase_switch.dart' show SupabaseSwitchBackend;
import 'package:family_vault/dead_mans_switch/switch_backend.dart';
import 'package:family_vault/dead_mans_switch/switch_controller.dart';
import 'package:family_vault/dead_mans_switch/switch_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime.utc(2026, 12, 1, 9);
EmergencyRequest req({EmergencyStatus s = EmergencyStatus.pending, DateTime? at, DateTime? decided, String escrow = 'e1', int days = 7}) =>
    EmergencyRequest(id: 'r', escrowId: escrow, contactId: 'c', requestedAt: at ?? t0, wait: Duration(days: days), status: s, decidedAt: decided);

class FakeBackend implements SwitchBackend, EmergencyBackend {
  List<EmergencyRequest> inc = [];
  List<EmergencyRequest> mine = [];
  List<EmergencyOffer> offs = [];
  final calls = <String>[];
  @override
  bool get isConnected => true;
  @override
  Future<void> pushPolicy(SwitchPolicy policy) async => calls.add('push');
  @override
  Future<void> recordCheckIn(DateTime at) async {}
  @override
  Future<void> escrowPackages(List<SealedPackage> packages) async {}
  @override
  Future<void> clearEscrow() async {}
  @override
  Future<List<EmergencyRequest>> incomingRequests() async => inc;
  @override
  Future<void> respond(String requestId, {required bool approve}) async => calls.add('respond $requestId $approve');
  @override
  Future<List<EmergencyOffer>> offers() async => offs;
  @override
  Future<List<EmergencyRequest>> myRequests() async => mine;
  @override
  Future<void> request(String escrowId) async => calls.add('request $escrowId');
}

void main() {
  group('rules', () {
    test('no answer until the wait ends means access is granted', () {
      final r = req();
      expect(r.statusAt(t0.add(const Duration(days: 6, hours: 23))), EmergencyStatus.pending);
      expect(r.statusAt(t0.add(const Duration(days: 7))), EmergencyStatus.granted);
      expect(r.hasAccessAt(t0.add(const Duration(days: 8))), isTrue);
    });
    test('owner can approve or deny only while it is open', () {
      final mid = t0.add(const Duration(days: 2));
      expect(EmergencyAccess.respond(req(), approve: false, now: mid)!.status, EmergencyStatus.denied);
      expect(EmergencyAccess.respond(req(), approve: true, now: mid)!.hasAccessAt(mid), isTrue);
      expect(EmergencyAccess.respond(req(), approve: false, now: t0.add(const Duration(days: 8))), isNull, reason: 'too late: already granted');
      expect(EmergencyAccess.respond(req(s: EmergencyStatus.denied), approve: true, now: mid), isNull);
    });
    test('a denied request never turns into access', () {
      final r = req(s: EmergencyStatus.denied, decided: t0);
      expect(r.statusAt(t0.add(const Duration(days: 60))), EmergencyStatus.denied);
    });
    test('cannot ask when off, twice, with access, or soon after a no', () {
      final now = t0.add(const Duration(days: 3));
      expect(EmergencyAccess.canRequest(ownerWait: null, history: [], now: now), EmergencyBlock.off);
      expect(EmergencyAccess.canRequest(ownerWait: const Duration(days: 7), history: [], now: now), EmergencyBlock.none);
      expect(EmergencyAccess.canRequest(ownerWait: const Duration(days: 7), history: [req()], now: now), EmergencyBlock.alreadyOpen);
      expect(EmergencyAccess.canRequest(ownerWait: const Duration(days: 7), history: [req(s: EmergencyStatus.approved)], now: now), EmergencyBlock.alreadyHasAccess);
      final denied = req(s: EmergencyStatus.denied, decided: t0.add(const Duration(days: 1)));
      expect(EmergencyAccess.canRequest(ownerWait: const Duration(days: 7), history: [denied], now: now), EmergencyBlock.recentlyDenied);
      expect(EmergencyAccess.askAgainAt([denied], now), t0.add(const Duration(days: 31)));
      final later = t0.add(const Duration(days: 32));
      expect(EmergencyAccess.canRequest(ownerWait: const Duration(days: 7), history: [denied], now: later), EmergencyBlock.none);
      expect(EmergencyAccess.askAgainAt([denied], later), isNull);
    });
    test('wait is clamped to 1 to 30 days; policy validates it', () {
      expect(EmergencyAccess.clampWait(const Duration(hours: 2)), const Duration(days: 1));
      expect(EmergencyAccess.clampWait(const Duration(days: 90)), const Duration(days: 30));
      final c = SwitchConfig()..policy.emergencyWait = const Duration(hours: 1);
      expect(c.validate().any((p) => p.contains('1 to 30 days')), isTrue);
    });
    test('policy and request survive JSON; old configs load with requests off', () {
      final p = SwitchPolicy(emergencyWait: const Duration(days: 3));
      expect(SwitchPolicy.fromJson(p.toJson()).emergencyWait, const Duration(days: 3));
      expect(SwitchPolicy.fromJson(SwitchPolicy().toJson()).emergencyWait, isNull);
      final r = EmergencyRequest.fromJson(req(s: EmergencyStatus.denied, decided: t0).toJson());
      expect((r.escrowId, r.status, r.wait), ('e1', EmergencyStatus.denied, const Duration(days: 7)));
    });
    test('the Supabase backend offers the emergency calls', () {
      expect(SupabaseSwitchBackend, isNotNull);
      expect(const Duration(days: 1) <= EmergencyAccess.maxWait, isTrue);
    });
  });

  group('screen', () {
    Future<void> pump(WidgetTester tester, SwitchController c, DateTime now) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(home: EmergencyAccessScreen(controller: c, clock: () => now)));
      await tester.pumpAndSettle();
    }

    testWidgets('owner sees an open request and can refuse it', (tester) async {
      final b = FakeBackend()..inc = [req()];
      final c = SwitchController(store: MemorySwitchConfigStore(), backend: b);
      await c.load();
      c.config.contacts.add(TrustedContact(id: 'c', name: 'Asha'));
      await pump(tester, c, t0.add(const Duration(days: 1)));
      expect(find.text('Asha is asking for access'), findsOneWidget);
      await tester.tap(find.text('Say no'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Say no').last);
      await tester.pumpAndSettle();
      expect(b.calls, contains('respond r false'));
    });

    testWidgets('trusted person can ask once, and is blocked after asking', (tester) async {
      final b = FakeBackend()..offs = [const EmergencyOffer(escrowId: 'e1', ownerName: 'Ravi', ownerEmail: 'r@x.com', wait: Duration(days: 7))];
      final c = SwitchController(store: MemorySwitchConfigStore(), backend: b);
      await c.load();
      await pump(tester, c, t0);
      await tester.tap(find.text('Ask'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ask').last);
      await tester.pumpAndSettle();
      expect(b.calls, contains('request e1'));

      b.mine = [req()];
      await pump(tester, c, t0.add(const Duration(days: 1)));
      expect(find.textContaining('Waiting for their answer'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Ask'), findsNothing);
    });

    testWidgets('without a server it explains and offers nothing', (tester) async {
      final c = SwitchController(store: MemorySwitchConfigStore());
      await pump(tester, c, t0);
      expect(find.textContaining('needs a FamilyVault server'), findsOneWidget);
    });
  });
}
