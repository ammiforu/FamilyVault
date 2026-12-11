import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:family_vault/main.dart';
import 'package:family_vault/services/storage_service.dart';

void main() {
  testWidgets('FamilyVault basic smoke test', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const FamilyVaultApp(securityState: VaultSecurityState.notSetUp));
    await tester.pump();
    await tester.pump();
    expect(find.text('Set up FamilyVault'), findsOneWidget);
    await tester.tap(find.byKey(const Key('startNewButton')));
    await tester.pump();
    expect(find.text('Choose a passphrase'), findsOneWidget);
    expect(find.byKey(const Key('confirmField')), findsOneWidget);
  });
}
