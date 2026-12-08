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
    expect(find.text('Create a vault passphrase'), findsOneWidget);
  });
}
