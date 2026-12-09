import 'package:family_vault/drive/cloud_backend.dart';
import 'package:family_vault/drive/cloud_storage_screen.dart';
import 'package:family_vault/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('defaults to Google Drive and shows the switch timer steps', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme(), home: const CloudStorageScreen()));
    await tester.pumpAndSettle();
    expect(find.text('My Google Drive'), findsOneWidget);
    // Tests run without a client id, so the screen says sign-in isn't set up.
    expect(find.textContaining('GOOGLE_WEB_CLIENT_ID'), findsOneWidget);
    expect(find.text('Copy script'), findsOneWidget);
    expect(await CloudBackendSetting.load(), CloudBackend.googleDrive);

    await tester.tap(find.text('A FamilyVault server'));
    await tester.pumpAndSettle();
    expect(find.text('Copy script'), findsNothing);
    expect(await CloudBackendSetting.load(), CloudBackend.familyVaultServer);
  });
}
