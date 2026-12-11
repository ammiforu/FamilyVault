import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/vault_item.dart';
import '../services/password_import.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';
import 'vault_screen.dart';

/// Brings saved passwords over from Google Password Manager (Chrome) in
/// three steps: export there, pick the file here, delete the file.
class PasswordImportScreen extends StatefulWidget {
  const PasswordImportScreen({super.key});

  @override
  State<PasswordImportScreen> createState() => _PasswordImportScreenState();
}

class _PasswordImportScreenState extends State<PasswordImportScreen> {
  ImportPlan? _plan;
  final Set<VaultItem> _skip = {};
  bool _updateChanged = true;
  String? _error;
  String? _source;
  int? _imported;
  bool _busy = false;

  Future<void> _openGoogle() async {
    await launchUrl(Uri.parse(PasswordImport.googleExportUrl), mode: LaunchMode.externalApplication);
  }

  Future<void> _pick() async {
    setState(() {
      _error = null;
      _imported = null;
    });
    final files = await FilePicker.pickFiles(dialogTitle: 'Choose the passwords .csv file');
    if (files.isEmpty) return;
    try {
      final text = utf8.decode(await files.first.readAsBytes(), allowMalformed: true);
      _source = PasswordImport.detect(text);
      final items = PasswordImport.parse(text);
      final plan = PasswordImport.plan(items, StorageService.instance.items);
      setState(() {
        _plan = plan;
        _skip.clear();
      });
      if (plan.total == 0) setState(() => _error = 'Everything in that file is already in your vault.');
    } on FormatException catch (e) {
      setState(() {
        _plan = null;
        _error = e.message;
      });
    }
  }

  Future<void> _import() async {
    final plan = _plan!;
    setState(() => _busy = true);
    final fresh = plan.fresh.where((i) => !_skip.contains(i)).toList();
    final updates = _updateChanged
        ? [for (final (old, inc) in plan.changed) old.copyWith(password: inc.password, notes: old.notes.isEmpty ? inc.notes : old.notes)]
        : <VaultItem>[];
    await StorageService.instance.addVaultItems(fresh);
    if (updates.isNotEmpty) await StorageService.instance.replaceVaultItems(updates);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _imported = fresh.length + updates.length;
      _plan = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    return LedgerPage(
      title: 'Import passwords',
      kicker: 'FROM CHROME, BITWARDEN, 1PASSWORD, LASTPASS',
      children: [
        const SizedBox(height: 8),
        Text(
          'Google doesn’t let other apps read your saved passwords, so this takes one export. '
          'The file never leaves this device; the passwords go straight into your encrypted vault.',
          style: TextStyle(fontSize: 14, color: l.muted, height: 1.4),
        ),
        const SectionHead('1. Export from Google'),
        Text(
          'Open Google Password Manager, tap Settings, then “Export passwords” and confirm it’s you. '
          'It saves a file called “Google Passwords.csv”.',
          style: TextStyle(fontSize: 14, color: l.ink, height: 1.4),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _openGoogle,
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('Open Google Password Manager'),
          ),
        ),
        const SectionHead('2. Pick the file'),
        Text(
          'Also reads exports from Bitwarden (.csv or unencrypted .json), 1Password (.csv), LastPass (.csv), Firefox, Safari and Edge. '
          '2-step keys come across too, so your codes keep working. Secure notes and cards are kept as notes and cards.',
          style: TextStyle(fontSize: 13, color: l.muted, height: 1.4),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: _busy ? null : _pick,
            icon: const Icon(Icons.file_open_outlined, size: 18),
            label: const Text('Choose the exported file'),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: l.wax, fontSize: 14)),
        ],
        if (_plan != null && _plan!.total > 0) ..._preview(_plan!),
        if (_imported != null) ..._done(_imported!),
      ],
    );
  }

  List<Widget> _preview(ImportPlan plan) {
    final l = context.ledger;
    final chosen = plan.fresh.length - _skip.length;
    return [
      const SizedBox(height: 16),
      if (_source != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: MonoLabel('${_source!.toUpperCase()} FILE', color: l.muted)),
      FigureStrip([
        ('New', '${plan.fresh.length}', l.moss),
        ('Changed', '${plan.changed.length}', plan.changed.isEmpty ? null : l.ochre),
        ('Already here', '${plan.duplicates}', null),
      ]),
      if (plan.changed.isNotEmpty)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _updateChanged,
          onChanged: (v) => setState(() => _updateChanged = v),
          title: Text('Update ${plan.changed.length} password${plan.changed.length == 1 ? '' : 's'} that changed'),
        ),
      if (plan.fresh.isNotEmpty) ...[
        SectionHead('New logins',
            trailing: TextButton(
              onPressed: () => setState(() => _skip.length == plan.fresh.length ? _skip.clear() : _skip.addAll(plan.fresh)),
              child: Text(_skip.length == plan.fresh.length ? 'Select all' : 'Select none'),
            )),
        for (final i in plan.fresh)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: !_skip.contains(i),
            onChanged: (v) => setState(() => v == true ? _skip.remove(i) : _skip.add(i)),
            title: Text(i.title, overflow: TextOverflow.ellipsis),
            subtitle: Text(i.username, overflow: TextOverflow.ellipsis),
          ),
      ],
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _busy || (chosen == 0 && !(_updateChanged && plan.changed.isNotEmpty)) ? null : _import,
        child: Text('Import ${chosen + (_updateChanged ? plan.changed.length : 0)} into the vault'),
      ),
    ];
  }

  List<Widget> _done(int n) {
    final l = context.ledger;
    return [
      const SectionHead('3. Delete the export file'),
      Text(
        'Imported $n login${n == 1 ? '' : 's'}. The .csv file you downloaded is not encrypted, so delete it '
        'from your Downloads folder now.',
        style: TextStyle(fontSize: 14, color: l.ink, height: 1.4),
      ),
      const SizedBox(height: 8),
      Text(
        'To give a login to someone in your family, open it in Documents & logins and tap Share. '
        'Only the people you tick can open it.',
        style: TextStyle(fontSize: 13, color: l.muted, height: 1.4),
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton(
          onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const VaultScreen())),
          child: const Text('See my logins'),
        ),
      ),
    ];
  }
}
