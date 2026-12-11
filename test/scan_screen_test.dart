import 'dart:io';
import 'dart:typed_data';

import 'package:family_vault/scanner/pdf_builder.dart';
import 'package:family_vault/scanner/scan_document_screen.dart';
import 'package:family_vault/scanner/text_recognizer.dart';
import 'package:family_vault/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _Paths(this.d, this.c);
  final String d, c;
  @override
  Future<String?> getApplicationDocumentsPath() async => d;
  @override
  Future<String?> getTemporaryPath() async => c;
}

Uint8List jpeg(int w, int h) => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xC0, 0, 17, 8, h >> 8, h & 255, w >> 8, w & 255, 3, 1, 0x11, 0, 2, 0x11, 0, 3, 0x11, 0, 0xFF, 0xD9]);

class _Reader implements PageTextReader {
  @override
  Future<String> read(Uint8List jpeg) async => 'DRIVING LICENCE\nDate of birth 01/02/1990\nValid until 15/08/2030';
}

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('fv_scan_');
    final d = await Directory('${root.path}${Platform.pathSeparator}docs').create();
    final c = await Directory('${root.path}${Platform.pathSeparator}cache').create();
    PathProviderPlatform.instance = _Paths(d.path, c.path);
    SharedPreferences.setMockInitialValues({});
    StorageService.instance.clearSession();
    await StorageService.instance.createVault('maple river lantern');
  });
  tearDown(() async {
    ScannerText.reader = null;
    StorageService.instance.clearSession();
    await root.delete(recursive: true);
  });

  testWidgets('saves pages as one encrypted PDF item with the typed date', (tester) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: ScanDocumentScreen(initialPages: [jpeg(1200, 1600), jpeg(1200, 1600)])));
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Lease');
    await tester.enterText(find.byType(TextField).at(1), '2027-05-01');
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.runAsync(() async {
      await tester.tap(find.byType(FilledButton));
      for (var i = 0; i < 40 && StorageService.instance.items.isEmpty; i++) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
    });
    await tester.pump();
    final item = StorageService.instance.items.single;
    expect((item.title, item.expiryDate), ('Lease', '2027-05-01'));
    expect(item.attachmentPath, endsWith('.fvenc'));
    final bytes = await tester.runAsync(() => StorageService.instance.readAttachment(item.attachmentPath));
    expect(PdfBuilder.looksLikePdf(bytes!), isTrue);
    expect(PdfBuilder.pageCount(bytes), 2);
    final raw = File(item.attachmentPath).readAsBytesSync();
    expect(PdfBuilder.looksLikePdf(raw), isFalse, reason: 'file on disk must be ciphertext');
  });

  testWidgets('with a reader, the date is suggested from the page text', (tester) async {
    ScannerText.reader = _Reader();
    await tester.pumpWidget(MaterialApp(home: ScanDocumentScreen(initialPages: [jpeg(100, 100)])));
    await tester.pump();
    await tester.pump();
    expect(find.text('Save as PDF'), findsOneWidget);
    expect(find.text('2030-08-15'), findsOneWidget);
    expect(find.textContaining('Date read from the page'), findsOneWidget);
  });
}
