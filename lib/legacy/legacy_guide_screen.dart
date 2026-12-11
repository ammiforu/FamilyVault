import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../dead_mans_switch/switch_controller.dart';
import '../models/vault_item.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';
import 'legacy_guide.dart';

/// "If something happens": a readiness check, questions your family would
/// need answered, and drafts you can fill in.
class LegacyGuideScreen extends StatefulWidget {
  const LegacyGuideScreen({super.key});

  @override
  State<LegacyGuideScreen> createState() => _LegacyGuideScreenState();
}

class _LegacyGuideScreenState extends State<LegacyGuideScreen> {
  final _s = StorageService.instance;

  @override
  void initState() {
    super.initState();
    final c = SwitchController.instance;
    if (!c.isLoaded) c.load().then((_) => mounted ? setState(() {}) : null);
  }

  ReadinessFacts _facts() {
    final items = _s.items;
    bool cat(VaultCategory c) => items.any((i) => i.category == c);
    final sw = SwitchController.instance;
    return ReadinessFacts(
      hasWill: cat(VaultCategory.legal),
      hasId: cat(VaultCategory.document),
      hasInsurance: _s.policies.isNotEmpty,
      hasEmergencyCard: cat(VaultCategory.emergency),
      hasAccounts: _s.wealthAccounts.isNotEmpty,
      switchArmed: sw.isLoaded && sw.config.policy.enabled,
      hasTrustedPeople: sw.isLoaded && sw.config.contacts.isNotEmpty,
      hasHealth: _s.healthRecords.isNotEmpty,
    );
  }

  Future<void> _edit(GuideQuestion q) async {
    final ctrl = TextEditingController(text: _s.legacyGuide[q.id] ?? '');
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(q.label),
        content: TextField(controller: ctrl, autofocus: true, maxLines: 5, minLines: 2, decoration: InputDecoration(hintText: q.hint, border: const OutlineInputBorder())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null) return;
    await _s.setLegacyAnswer(q.id, saved);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final answers = _s.legacyGuide;
    final checks = Readiness.checks(_facts(), answers);
    final pct = Readiness.percent(checks);
    final done = LegacyGuide.answered(answers);
    return LedgerPage(
      title: 'If something happens',
      kicker: 'WHAT YOUR FAMILY WOULD NEED',
      children: [
        FigureStrip([
          ('Ready', '$pct%', pct >= 80 ? null : (pct >= 50 ? l.ochre : l.wax)),
          ('Questions answered', '$done of ${LegacyGuide.questions.length}', null),
        ]),
        SectionHead('Checklist', trailing: TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LegacyTemplatesScreen())).then((_) => setState(() {})), child: const Text('Letters and drafts'))),
        for (var i = 0; i < checks.length; i++)
          LedgerRow(
            topRule: i == 0,
            title: checks[i].title,
            note: checks[i].done ? null : checks[i].detail,
            trailing: Icon(checks[i].done ? Icons.check_circle : Icons.radio_button_unchecked, size: 20, color: checks[i].done ? l.muted : l.wax),
          ),
        for (final sec in LegacyGuide.sections) ...[
          SectionHead(sec),
          for (final q in LegacyGuide.questions.where((q) => q.section == sec).toList().asMap().entries)
            LedgerRow(
              topRule: q.key == 0,
              title: q.value.label,
              note: (answers[q.value.id] ?? '').isEmpty ? q.value.hint : answers[q.value.id],
              noteMaxLines: 3,
              onTap: () => _edit(q.value),
              trailing: (answers[q.value.id] ?? '').isEmpty ? Icon(Icons.add, size: 18, color: l.muted) : Icon(Icons.check, size: 18, color: l.muted),
            ),
        ],
        const SizedBox(height: 16),
        Text('Answers are stored encrypted in your vault and included in backups. Do not write passwords here; say where they are kept.', style: TextStyle(fontSize: 12, color: l.muted)),
      ],
    );
  }
}

class LegacyTemplatesScreen extends StatelessWidget {
  const LegacyTemplatesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    return LedgerPage(
      title: 'Letters and drafts',
      kicker: 'FILL IN, THEN KEEP IN THE VAULT',
      children: [
        for (var i = 0; i < LegacyTemplates.all.length; i++)
          LedgerRow(
            topRule: i == 0,
            title: LegacyTemplates.all[i].title,
            note: LegacyTemplates.all[i].summary,
            trailing: LegacyTemplates.all[i].isLegal ? MonoLabel('LEGAL DRAFT', color: l.ochre) : null,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TemplateFillScreen(template: LegacyTemplates.all[i]))),
          ),
        const SizedBox(height: 16),
        Text('The will and power of attorney are outlines to help you decide and to take to a lawyer. They are not valid on their own.', style: TextStyle(fontSize: 12, color: l.muted)),
      ],
    );
  }
}

class TemplateFillScreen extends StatefulWidget {
  final LegacyTemplate template;
  const TemplateFillScreen({super.key, required this.template});

  @override
  State<TemplateFillScreen> createState() => _TemplateFillScreenState();
}

class _TemplateFillScreenState extends State<TemplateFillScreen> {
  final _ctrls = <String, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    final guide = StorageService.instance.legacyGuide;
    final me = StorageService.instance.activeMember?.name ?? '';
    for (final f in widget.template.fields) {
      var start = f.prefillFrom == null ? '' : (guide[f.prefillFrom!] ?? '');
      if (start.isEmpty && (f.key == 'name' || f.key == 'from')) start = me;
      _ctrls[f.key] = TextEditingController(text: start)..addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, String> get _values => {for (final e in _ctrls.entries) e.key: e.value.text};
  String get _text => widget.template.render(_values);

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _saveToVault() async {
    await StorageService.instance.addItem(VaultItem(
      id: const Uuid().v4(),
      title: widget.template.title,
      category: widget.template.isLegal ? VaultCategory.legal : VaultCategory.note,
      notes: _text,
    ));
    if (mounted) _snack('Saved in the vault.');
  }

  Future<void> _saveFile() async {
    final saved = await FilePicker.saveFile(dialogTitle: 'Save a copy', fileName: '${widget.template.id}.txt', bytes: Uint8List.fromList(utf8.encode(_text)));
    if (saved != null && mounted) _snack('Saved. That copy is not encrypted.');
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final missing = widget.template.missing(_values).length;
    return LedgerPage(
      title: widget.template.title,
      kicker: widget.template.isLegal ? 'DRAFT, NOT A LEGAL DOCUMENT' : 'FILL IN, THEN SAVE',
      children: [
        const SizedBox(height: 8),
        for (final f in widget.template.fields)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(
              controller: _ctrls[f.key],
              maxLines: f.multiline ? 4 : 1,
              minLines: 1,
              decoration: InputDecoration(labelText: f.label, hintText: f.hint.isEmpty ? null : f.hint, border: const OutlineInputBorder()),
            ),
          ),
        const SectionHead('Preview'),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(border: Border.all(color: l.rule)),
          child: SelectableText(_text, style: TextStyle(fontFamily: AppFonts.mono, fontSize: 12.5, height: 1.45, color: l.ink)),
        ),
        if (missing > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('$missing blank${missing == 1 ? '' : 's'} left, shown as [__________].', style: TextStyle(color: l.ochre, fontSize: 13))),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(onPressed: _saveToVault, child: const Text('Save in vault')),
          OutlinedButton(onPressed: () async { await Clipboard.setData(ClipboardData(text: _text)); if (mounted) _snack('Copied'); }, child: const Text('Copy')),
          OutlinedButton(onPressed: _saveFile, child: const Text('Save a file')),
        ]),
      ],
    );
  }
}
