import 'dart:io';

import 'package:family_vault/legacy/legacy_guide.dart';
import 'package:family_vault/legacy/legacy_guide_screen.dart';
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

void main() {
  group('guide data', () {
    test('question ids are unique and every section has questions', () {
      final ids = LegacyGuide.questions.map((q) => q.id).toList();
      expect(ids.toSet().length, ids.length);
      for (final s in LegacyGuide.sections) {
        expect(LegacyGuide.questions.any((q) => q.section == s), isTrue, reason: s);
      }
      for (final q in LegacyGuide.questions) {
        expect(LegacyGuide.sections, contains(q.section));
      }
    });

    test('every template placeholder has a field, every field is used, prefill ids exist', () {
      for (final t in LegacyTemplates.all) {
        final used = RegExp(r'\{\{(\w+)\}\}').allMatches(t.body).map((m) => m.group(1)!).toSet();
        final keys = t.fields.map((f) => f.key).toSet();
        expect(used.difference(keys), isEmpty, reason: '${t.id} uses unknown fields');
        expect(keys.difference(used), isEmpty, reason: '${t.id} has unused fields');
        for (final f in t.fields) {
          if (f.prefillFrom != null) expect(LegacyGuide.byId(f.prefillFrom!), isNotNull, reason: '${t.id}.${f.key}');
        }
      }
    });

    test('legal drafts carry the not-legal-advice notice', () {
      for (final t in LegacyTemplates.all.where((t) => t.isLegal)) {
        expect(t.body, contains('not legal advice'), reason: t.id);
        expect(t.body, contains('Signed:'));
      }
    });

    test('rendering fills values and shows visible gaps for blanks', () {
      final t = LegacyTemplates.byId('funeral')!;
      final out = t.render({'name': 'Asha', 'wishes': 'Cremation'});
      expect(out, contains('Funeral and memorial wishes of Asha'));
      expect(out, contains('My wishes: Cremation'));
      expect(out, contains('[__________]'));
      expect(out, isNot(contains('{{')));
      expect(t.missing({'name': 'Asha'}).length, t.fields.length - 1);
      expect(t.render({'name': '  '}), contains('wishes of [__________]'));
    });

    test('readiness counts what is present and what is written', () {
      final empty = Readiness.checks(const ReadinessFacts(), {});
      expect(Readiness.percent(empty), 0);
      final all = Readiness.checks(
        const ReadinessFacts(hasWill: true, hasId: true, hasInsurance: true, hasEmergencyCard: true, hasAccounts: true, switchArmed: true, hasTrustedPeople: true),
        {'will_where': 'safe', 'firstcall': 'Asha', 'funeral': 'simple'},
      );
      expect(Readiness.percent(all), 100);
      final armedNoPeople = Readiness.checks(const ReadinessFacts(switchArmed: true), {});
      expect(armedNoPeople.firstWhere((c) => c.title.contains('open this vault')).done, isFalse);
      expect(LegacyGuide.answered({'funeral': 'x', 'pets': '  '}), 1);
    });
  });

  group('storage and screen', () {
    late Directory root;
    setUp(() async {
      root = await Directory.systemTemp.createTemp('fv_legacy_');
      final d = await Directory('${root.path}${Platform.pathSeparator}docs').create();
      final c = await Directory('${root.path}${Platform.pathSeparator}cache').create();
      PathProviderPlatform.instance = _Paths(d.path, c.path);
      SharedPreferences.setMockInitialValues({});
      StorageService.instance.clearSession();
      await StorageService.instance.createVault('maple river lantern');
    });
    tearDown(() async {
      StorageService.instance.clearSession();
      await root.delete(recursive: true);
    });

    test('answers persist across lock/unlock and in backups', () async {
      final s = StorageService.instance;
      await s.setLegacyAnswer('funeral', 'Cremation, no flowers');
      await s.setLegacyAnswer('pets', '   ');
      expect(s.legacyGuide, {'funeral': 'Cremation, no flowers'});
      s.clearSession();
      expect((await s.unlock('maple river lantern')).ok, isTrue);
      expect(s.legacyGuide['funeral'], 'Cremation, no flowers');
      final b = await s.exportEncryptedBackup('correct horse battery');
      await s.setLegacyAnswer('funeral', 'changed');
      await s.restoreEncryptedBackup(b.bytes, 'correct horse battery');
      expect(s.legacyGuide['funeral'], 'Cremation, no flowers');
      await s.setLegacyAnswer('funeral', '');
      expect(s.legacyGuide, isEmpty);
    });

    testWidgets('guide shows questions and the template screen prefills from answers', (tester) async {
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() => StorageService.instance.setLegacyAnswer('funeral', 'Burial by the lake'));
      await tester.pumpWidget(const MaterialApp(home: LegacyGuideScreen()));
      await tester.pump();
      expect(find.text('If something happens'), findsOneWidget);
      expect(find.text('Burial by the lake'), findsOneWidget);

      await tester.pumpWidget(MaterialApp(home: TemplateFillScreen(template: LegacyTemplates.byId('funeral')!)));
      await tester.pump();
      expect(find.textContaining('My wishes: Burial by the lake'), findsOneWidget);
      expect(find.text('Save in vault'), findsOneWidget);
    });
  });
}
