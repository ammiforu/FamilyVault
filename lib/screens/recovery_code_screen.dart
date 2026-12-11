import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/biometric_unlock.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';

/// Shows a new recovery code once, with ways to keep it: print or save a
/// recovery sheet, or copy it. The code is never stored by the app.
class RecoveryCodeScreen extends StatefulWidget {
  const RecoveryCodeScreen({super.key, required this.code, this.firstTime = false});

  final String code;

  /// Shown during setup: the user must confirm before going on.
  final bool firstTime;

  @override
  State<RecoveryCodeScreen> createState() => _RecoveryCodeScreenState();
}

class _RecoveryCodeScreenState extends State<RecoveryCodeScreen> {
  bool _saved = false;

  static String sheetHtml(String code, DateTime when) {
    const esc = HtmlEscape();
    final date = '${when.year}-${when.month.toString().padLeft(2, '0')}-${when.day.toString().padLeft(2, '0')}';
    return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>FamilyVault recovery sheet</title>
<style>
body{font-family:Georgia,serif;max-width:640px;margin:40px auto;padding:0 24px;color:#222}
h1{font-size:26px;margin-bottom:4px}
.code{font-family:"Courier New",monospace;font-size:28px;letter-spacing:2px;border:2px solid #222;padding:18px;text-align:center;margin:24px 0}
li{margin:6px 0}
.small{font-size:13px;color:#555}
@media print{button{display:none}}
</style></head><body>
<h1>FamilyVault recovery sheet</h1>
<p class="small">Made on ${esc.convert(date)}. Print this page or keep it with your important papers.</p>
<div class="code">${esc.convert(code)}</div>
<p>This code opens your vault if you forget your passphrase or move to a new phone.</p>
<ol>
<li>Install FamilyVault and choose <b>Restore from Google Drive</b> (or open your backup file).</li>
<li>Enter this code where it asks for your passphrase or recovery code.</li>
<li>Choose a new passphrase.</li>
</ol>
<p><b>Keep it private.</b> Anyone with this code and your backup can open your vault. Neither Google nor FamilyVault has a copy, so if you lose both this code and your passphrase, nobody can open the vault.</p>
<button onclick="window.print()">Print</button>
</body></html>''';
  }

  Future<void> _saveSheet() async {
    final bytes = Uint8List.fromList(utf8.encode(sheetHtml(widget.code, DateTime.now())));
    try {
      await FilePicker.saveFile(
        dialogTitle: 'Save your recovery sheet',
        fileName: 'FamilyVault-recovery-sheet.html',
        bytes: bytes,
      );
      if (!mounted) return;
      setState(() => _saved = true);
      _snack('Recovery sheet saved. Open it and print it, then keep the paper somewhere safe.');
    } catch (e) {
      _snack('Could not save the sheet: $e');
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    setState(() => _saved = true);
    _snack('Copied. Paste it somewhere safe, such as a password manager, then clear your clipboard.');
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = context.ledger;
    return PopScope(
      canPop: !widget.firstTime,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Your recovery code'),
          automaticallyImplyLeading: !widget.firstTime,
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    'If you ever forget your passphrase or get a new phone, this code opens your vault. '
                    'Nobody else has a copy, not Google and not us, so keep it on paper somewhere safe.',
                    style: theme.textTheme.bodyLarge?.copyWith(color: l.muted),
                  ),
                  const SizedBox(height: 24),
                  Container(
                    key: const Key('recoveryCode'),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
                    decoration: BoxDecoration(
                      border: Border.all(color: theme.colorScheme.onSurface, width: 1.5),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      widget.code,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 22, letterSpacing: 1.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: _saveSheet,
                      icon: const Icon(Icons.print_outlined),
                      label: const Text('Save a sheet to print'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: _copy,
                      icon: const Icon(Icons.copy_rounded),
                      label: const Text('Copy the code'),
                    ),
                  ),
                  if (widget.firstTime) ...[
                    const SizedBox(height: 16),
                    CheckboxListTile(
                      key: const Key('savedCheckbox'),
                      contentPadding: EdgeInsets.zero,
                      value: _saved,
                      onChanged: (v) => setState(() => _saved = v ?? false),
                      title: const Text('I wrote it down or saved the sheet'),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(
                        key: const Key('recoveryDoneButton'),
                        onPressed: _saved ? () => Navigator.of(context).pop(true) : null,
                        child: const Text('Continue'),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for a new passphrase twice. Returns it, or null if cancelled (only
/// when [canCancel]).
Future<String?> askNewPassphrase(BuildContext context, {String? message, bool canCancel = true}) {
  final a = TextEditingController();
  final b = TextEditingController();
  String error = '';
  return showDialog<String>(
    context: context,
    barrierDismissible: canCancel,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Choose a new passphrase'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(message ?? 'At least ${PassphrasePolicy.minLength} characters. A few random words works well.',
              style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          TextField(
            controller: a,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'New passphrase', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: b,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Confirm', border: OutlineInputBorder()),
          ),
          if (error.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(error, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 13)),
          ],
        ]),
        actions: [
          if (canCancel) TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final problem =
                  PassphrasePolicy.validate(a.text) ?? (a.text != b.text ? 'The passphrases do not match.' : null);
              if (problem != null) return setState(() => error = problem);
              Navigator.pop(ctx, a.text);
            },
            child: const Text('Save passphrase'),
          ),
        ],
      ),
    ),
  );
}

/// After restoring a backup that carries its own keys: asks for a new
/// passphrase if the recovery code was used, and refreshes fingerprint unlock
/// (the vault key may have changed).
Future<void> afterKeyedRestore(BuildContext context) async {
  final storage = StorageService.instance;
  if (storage.needsNewPassphrase && context.mounted) {
    final pass = await askNewPassphrase(context,
        canCancel: false, message: 'You opened the vault with your recovery code. Choose a new passphrase to finish.');
    if (pass != null) await storage.setPassphraseAfterRecovery(pass);
  }
  if (BiometricUnlock.instance.value) await BiometricUnlock.instance.enable();
}
