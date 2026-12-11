import 'package:flutter/material.dart';

import '../drive/google_drive_account.dart';
import '../services/storage_service.dart';
import '../services/vault_crypto.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';
import 'vault_sync.dart';

/// Keeps this phone and the family's other phones in step through one
/// encrypted file in the owner's own Google Drive.
class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key, this.syncFor});

  /// Test hook: builds the sync to run instead of using the live Drive.
  final VaultSync Function()? syncFor;

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  static String? _remembered; // for this app session only, never saved
  bool _busy = false;
  String? _message;
  bool _ok = true;

  VaultSync _make() => widget.syncFor?.call() ?? VaultSync(StorageService.instance, GoogleDriveAccount.instance.vault);

  bool get _connected => widget.syncFor != null || GoogleDriveAccount.instance.isConnected;

  Future<void> _run() async {
    final sync = _make();
    var pass = _remembered;
    if (pass == null) {
      final exists = await sync.remoteExists();
      if (!mounted) return;
      pass = await _askPassphrase(context, create: !exists);
      if (pass == null) return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final r = await sync.sync(pass);
      _remembered = pass;
      final bits = <String>[
        if (r.firstTime) 'Started syncing. Use the same passphrase on your other phones.',
        if (r.gained > 0) '${r.gained} record${r.gained == 1 ? '' : 's'} came in.',
        if (r.removed > 0) '${r.removed} deleted on another phone.',
        if (r.uploaded && !r.firstTime) 'Your changes were sent.',
        if (r.nothingChanged) 'Already up to date.',
      ];
      setState(() {
        _ok = true;
        _message = bits.join(' ');
      });
    } on VaultCryptoException {
      _remembered = null;
      setState(() {
        _ok = false;
        _message = 'That passphrase does not open the synced copy, or the file is damaged. Nothing was changed.';
      });
    } catch (e) {
      setState(() {
        _ok = false;
        _message = 'Could not sync: $e';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _when(DateTime? t) {
    if (t == null) return 'Never';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'Just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final last = StorageService.instance.lastSyncAt;
    return LedgerPage(
      title: 'Sync devices',
      kicker: 'THROUGH YOUR OWN GOOGLE DRIVE',
      children: [
        const SizedBox(height: 8),
        Text(
          'Use FamilyVault on more than one phone. Each phone keeps its own encrypted vault, and this adds one more '
          'encrypted file to your Google Drive that they all read and update. The newest change to each record wins, '
          'and a record deleted on one phone is deleted on the others. Google only ever holds scrambled data; the '
          'sync passphrase never leaves your phones.',
          style: TextStyle(fontSize: 14, color: l.muted, height: 1.4),
        ),
        FigureStrip([
          ('Last sync', _when(last), null),
          ('Google Drive', _connected ? 'Connected' : 'Not connected', _connected ? l.moss : l.ochre),
        ]),
        const SectionHead('Sync now'),
        Text(
          'First time on a phone: choose the same sync passphrase you chose on the first phone. '
          'Bank links, API keys and the dead man’s switch settings are not synced; they stay where you set them up.',
          style: TextStyle(fontSize: 13, color: l.muted, height: 1.4),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: _busy || !_connected ? null : _run,
            icon: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync_rounded, size: 18),
            label: Text(_busy ? 'Syncing…' : 'Sync now'),
          ),
        ),
        if (!_connected) ...[
          const SizedBox(height: 8),
          Text('Connect Google Drive first (Settings > Where your data is kept).', style: TextStyle(fontSize: 13, color: l.wax)),
        ],
        if (_message != null) ...[
          const SizedBox(height: 12),
          Text(_message!, style: TextStyle(fontSize: 14, color: _ok ? l.ink : l.wax, height: 1.4)),
        ],
        const SectionHead('Good to know'),
        Text(
          '• Sync when you open the app on a phone, and again after big edits, so changes do not pile up.\n'
          '• If two phones edit the same record before either syncs, the later edit wins.\n'
          '• Photos and scans travel too, so the first sync can take a while.\n'
          '• Keep phone clocks on automatic time; the newest change is judged by the clock.\n'
          '• A phone that has not synced for 90 days may bring back records deleted meanwhile.',
          style: TextStyle(fontSize: 13, color: l.muted, height: 1.5),
        ),
      ],
    );
  }
}

/// Asks for the sync passphrase; twice when starting sync for the first time.
Future<String?> _askPassphrase(BuildContext context, {required bool create}) {
  final a = TextEditingController();
  final b = TextEditingController();
  var error = '';
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(create ? 'Choose a sync passphrase' : 'Sync passphrase'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            create
                ? 'It protects the synced copy in your Google Drive. Use the same one on every phone. At least 10 characters.'
                : 'Enter the passphrase you chose when you started syncing.',
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: a,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Sync passphrase', border: OutlineInputBorder()),
          ),
          if (create) ...[
            const SizedBox(height: 10),
            TextField(controller: b, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm', border: OutlineInputBorder())),
          ],
          if (error.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(error, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 13)),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (create && a.text.length < 10) return setState(() => error = 'Use at least 10 characters.');
              if (create && a.text != b.text) return setState(() => error = 'The passphrases do not match.');
              if (a.text.isEmpty) return;
              Navigator.pop(ctx, a.text);
            },
            child: Text(create ? 'Start syncing' : 'Continue'),
          ),
        ],
      ),
    ),
  );
}
