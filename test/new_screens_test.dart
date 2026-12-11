import 'dart:io';

import 'package:family_vault/models/bank_link.dart';
import 'package:family_vault/models/credit_score.dart';
import 'package:family_vault/models/wealth_account.dart';
import 'package:family_vault/screens/bank_link_screen.dart';
import 'package:family_vault/screens/credit_score_screen.dart';
import 'package:family_vault/screens/password_import_screen.dart';
import 'package:family_vault/screens/wealth_screen.dart';
import 'package:family_vault/services/storage_service.dart';
import 'package:family_vault/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _FakePaths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

void main() {
  late Directory docs;
  final storage = StorageService.instance;

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('fv_screens_');
    PathProviderPlatform.instance = _FakePaths(docs.path);
    SharedPreferences.setMockInitialValues({});
    storage.clearSession();
  });

  tearDown(() async {
    storage.clearSession();
    await docs.delete(recursive: true);
  });

  Future<void> show(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(400 * 3, 860 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: AppTheme.lightTheme(), home: w));
    await t.pump();
  }

  testWidgets('password import explains the three steps', (t) async {
    await t.runAsync(() => storage.createVault('maple river lantern'));
    await show(t, const PasswordImportScreen());
    expect(find.text('Open Google Password Manager'), findsOneWidget);
    expect(find.text('Choose the exported file'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('credit scores show the latest and when to check again', (t) async {
    await t.runAsync(() async {
      await storage.createVault('maple river lantern');
      await storage.saveCreditScore(CreditScore(id: 'c1', member: 'Dad', score: 742, checkedOn: DateTime(2026, 11, 1), bureau: 'Credit Karma'));
    });
    await show(t, const CreditScoreScreen());
    expect(find.text('742'), findsOneWidget);
    expect(find.textContaining('CHECK AGAIN'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('bank links and linked accounts render', (t) async {
    await t.runAsync(() async {
      await storage.createVault('maple river lantern');
      await storage.saveBankLink(BankLink(id: 'l1', provider: 'simplefin', label: 'SimpleFIN Bridge · Chase', secret: 'x', lastSynced: DateTime(2026, 12, 1)));
      await storage.applyLinkedAccounts('l1', [
        WealthAccount(id: 'a', institution: 'Chase', accountType: AccountType.checking, accountName: 'Checking', balance: 10, externalId: 'a1'),
      ]);
    });
    await show(t, const BankLinkScreen());
    expect(find.text('SimpleFIN Bridge · Chase'), findsOneWidget);
    expect(find.text('Refresh'), findsOneWidget);
    expect(t.takeException(), isNull);

    await show(t, const WealthScreen());
    expect(find.textContaining('linked'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
