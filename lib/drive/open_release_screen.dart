import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'family_cards.dart';
import 'google_drive_account.dart';
import 'passphrase_dialog.dart';
import 'release_opener.dart';

/// For a trusted person: open the .fvrelease file someone's switch left you.
class OpenReleaseScreen extends StatefulWidget {
  const OpenReleaseScreen({super.key});

  @override
  State<OpenReleaseScreen> createState() => _OpenReleaseScreenState();
}

class _OpenReleaseScreenState extends State<OpenReleaseScreen> {
  final _account = GoogleDriveAccount.instance;
  OpenedRelease? _opened;
  String? _error;
  bool _working = false;

  Future<void> _pick() async {
    setState(() => _error = null);
    final files = await FilePicker.pickFiles(dialogTitle: 'Choose the .fvrelease file');
    if (files.isEmpty || !mounted) return;
    final bytes = await files.first.readAsBytes();
    setState(() => _working = true);
    try {
      await _account.restore();
      if (!_account.isConnected) {
        throw const ReleaseOpenException(
            'Connect the Google account you gave your family card from (Settings > Where your data is kept).');
      }
      var me = _account.identity.unlocked;
      if (me == null) {
        if (!await _account.identity.exists()) {
          throw const ReleaseOpenException('This Google account has no sharing key yet, so nothing was sealed for it.');
        }
        if (!mounted) return;
        final pass = await askSharingPassphrase(context, create: false);
        if (pass == null) return;
        me = await _account.identity.setUpOrUnlock(pass);
      }
      final opened = await openRelease(bytes, me);
      setState(() => _opened = opened);
    } on ReleaseOpenException catch (e) {
      setState(() => _error = e.message);
    } on IdentityException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'Could not open the file: $e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final o = _opened;
    return Scaffold(
      appBar: AppBar(title: const Text('Open what was left for you')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (o == null) ...[
          const Text(
            'If someone chose you in their dead man\'s switch, you got an email with a link to a .fvrelease file. '
            'Download it, then choose it here. Only your sharing key can open it.',
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _working ? null : _pick,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('Choose the file'),
            ),
          ),
        ],
        if (_working) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: context.ledger.wax)),
        ],
        if (o != null) ...[
          Text('From ${o.from}', style: theme.textTheme.titleLarge),
          if (o.createdAt != null)
            Text('Prepared ${o.createdAt!.toLocal()}'.split('.').first, style: theme.textTheme.bodySmall),
          if (o.message.trim().isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(o.message, style: theme.textTheme.bodyLarge?.copyWith(fontStyle: FontStyle.italic)),
          ],
          const Divider(height: 32),
          for (final entry in o.byKind.entries) ...[
            Text(entry.key, style: theme.textTheme.titleMedium),
            for (final r in entry.value)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(r.title),
                children: [
                  for (final f in r.data.entries)
                    if (f.value != null && '${f.value}'.isNotEmpty)
                      ListTile(
                        dense: true,
                        title: Text(f.key),
                        subtitle: SelectableText('${f.value}'),
                      ),
                ],
              ),
            const SizedBox(height: 12),
          ],
        ],
      ]),
    );
  }
}
