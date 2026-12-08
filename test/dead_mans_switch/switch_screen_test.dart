import 'package:family_vault/dead_mans_switch/release_builder.dart';
import 'package:family_vault/dead_mans_switch/switch_controller.dart';
import 'package:family_vault/dead_mans_switch/switch_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const records = [
    ReleasableRecord(kind: 'vault:legal', id: 'will', title: 'My will', data: {}),
    ReleasableRecord(kind: 'properties', id: 'h', title: 'Lake house', data: {}),
  ];

  testWidgets('add a trusted person, pick records, turn on, check in', (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final store = MemorySwitchConfigStore();
    final c = SwitchController(store: store);
    await c.load();

    await tester.pumpWidget(MaterialApp(
      home: DeadMansSwitchScreen(controller: c, recordsSource: () => records, ownerName: 'Ammi'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Off'), findsOneWidget);
    expect(find.textContaining('Not live yet'), findsOneWidget);

    // Turning on with nothing set up explains what's missing.
    await tester.tap(find.byKey(const Key('dms_arm')));
    await tester.pumpAndSettle();
    expect(find.text('Almost there'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add trusted person'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('dms_contact_name')), 'Asha');
    await tester.enterText(find.byKey(const Key('dms_contact_email')), 'asha@example.com');
    await tester.tap(find.text('Wills & legal documents'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('My will'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dms_contact_save')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Asha'), findsWidgets);
    expect(find.textContaining('1 record'), findsOneWidget);
    expect(store.saved!.contacts.single.email, 'asha@example.com');
    expect(store.saved!.rules.single.recordRefs, {'vault:legal/will'});

    await tester.tap(find.byKey(const Key('dms_arm')));
    await tester.pumpAndSettle();
    expect(find.text('Armed'), findsOneWidget);
    expect(store.saved!.policy.enabled, isTrue);

    await tester.tap(find.byKey(const Key('dms_check_in')));
    await tester.pumpAndSettle();
    expect(find.text('Checked in. Timer reset.'), findsOneWidget);

    await tester.tap(find.text('Preview what each person would receive'));
    await tester.pumpAndSettle();
    expect(find.textContaining('My will'), findsOneWidget);
    expect(find.textContaining('Lake house'), findsNothing);
  });
}
