import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'package:flutter/services.dart';
import '../services/storage_service.dart';
import '../services/vault_crypto.dart' show EncryptedBackupFile;
import '../drive/cloud_storage_screen.dart';
import '../drive/drive_vault.dart';
import '../drive/google_drive_account.dart';
import 'recovery_code_screen.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _working = false;

  void _snack(String text, {bool ok = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: ok ? context.ledger.moss : context.ledger.wax,
        duration: const Duration(seconds: 5),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Asks for a backup password. With [confirm], asks twice and applies the
  /// passphrase rules (used when creating a backup).
  Future<String?> _askBackupPassword({required bool confirm}) {
    final pwCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String error = '';
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(confirm ? 'Protect this backup' : 'Backup password'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                confirm
                    ? 'The backup file is encrypted with this password. You (or your family) will need it to restore. It can be the same as your vault passphrase.'
                    : 'Enter your vault passphrase or recovery code. For a backup made with its own password, enter that password.',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pwCtrl,
                obscureText: true,
                autofocus: true,
                decoration: InputDecoration(
                    labelText: confirm ? 'Backup password' : 'Passphrase or recovery code', border: const OutlineInputBorder()),
              ),
              if (confirm) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: confirmCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Confirm password', border: OutlineInputBorder()),
                ),
              ],
              if (error.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(error, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 13)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (confirm) {
                  final problem = PassphrasePolicy.validate(pwCtrl.text) ??
                      (pwCtrl.text != confirmCtrl.text ? 'Passwords do not match.' : null);
                  if (problem != null) {
                    setDialogState(() => error = problem);
                    return;
                  }
                } else if (pwCtrl.text.isEmpty) {
                  return;
                }
                Navigator.of(ctx).pop(pwCtrl.text);
              },
              child: Text(confirm ? 'Create backup' : 'Restore'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportEncryptedBackup() async {
    final password = await _askBackupPassword(confirm: true);
    if (password == null) return;
    setState(() => _working = true);
    try {
      final export = await StorageService.instance.exportEncryptedBackup(password);
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save encrypted backup',
        fileName: export.fileName,
        bytes: export.bytes,
      );
      if (saved == null) return; // user cancelled the save dialog
      final missing = export.photosMissing > 0
          ? ' ${export.photosMissing} photo(s) could not be found on this device and were skipped.'
          : '';
      _snack('Encrypted backup saved with ${export.photosIncluded} photo(s).$missing');
    } catch (e) {
      _snack('Could not create backup: $e', ok: false);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _restoreEncryptedBackup() async {
    final files = await FilePicker.pickFiles(dialogTitle: 'Choose a FamilyVault backup');
    if (files.isEmpty) return;
    final bytes = await files.first.readAsBytes();
    if (!EncryptedBackupFile.looksLikeBackup(bytes)) {
      _snack('That file is not an encrypted FamilyVault backup (.fvbackup).', ok: false);
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Replace this vault?'),
        content: const Text('Restoring replaces everything currently in this vault with the contents of the backup.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Continue')),
        ],
      ),
    );
    if (confirmed != true) return;
    final password = await _askBackupPassword(confirm: false);
    if (password == null) return;
    setState(() => _working = true);
    try {
      final r = await StorageService.instance.restoreEncryptedBackup(bytes, password);
      if (mounted) await afterKeyedRestore(context);
      _snack('Vault restored, including ${r.photosRestored} photo(s).');
    } on VaultCryptoException catch (e) {
      _snack(e.message, ok: false);
    } catch (e) {
      _snack('Could not restore backup: $e', ok: false);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  final _drive = GoogleDriveAccount.instance;

  @override
  void initState() {
    super.initState();
    _drive.restore().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _openStorageSettings() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CloudStorageScreen()));
    if (mounted) setState(() {});
  }

  Future<void> _backupToDrive() async {
    setState(() => _working = true);
    try {
      // Opens with the vault passphrase or the recovery code: no extra password.
      final export = await StorageService.instance.exportKeyedBackup();
      await _drive.vault.uploadBackup(export.fileName, export.bytes);
      _snack('Encrypted backup saved to Google Drive (FamilyVault/backups) with ${export.photosIncluded} photo(s).');
    } catch (e) {
      _snack('Could not back up to Google Drive: $e', ok: false);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _restoreFromDrive() async {
    setState(() => _working = true);
    List<DriveBackup> backups;
    try {
      backups = await _drive.vault.listBackups();
    } catch (e) {
      _snack('Could not read Google Drive: $e', ok: false);
      return;
    } finally {
      if (mounted) setState(() => _working = false);
    }
    if (!mounted) return;
    if (backups.isEmpty) {
      _snack('No FamilyVault backups in your Google Drive yet.', ok: false);
      return;
    }
    final chosen = await showDialog<DriveBackup>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Restore which backup?'),
        children: [
          for (final b in backups)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(b),
              child: Text(b.modifiedTime == null ? b.name : '${b.modifiedTime!.toLocal()}'.split('.').first),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Replace this vault?'),
        content: const Text('Restoring replaces everything currently in this vault with the contents of the backup.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Continue')),
        ],
      ),
    );
    if (confirmed != true) return;
    final password = await _askBackupPassword(confirm: false);
    if (password == null) return;
    setState(() => _working = true);
    try {
      final bytes = await _drive.vault.downloadBackup(chosen.id);
      final r = await StorageService.instance.restoreEncryptedBackup(bytes, password);
      if (mounted) await afterKeyedRestore(context);
      _snack('Vault restored from Google Drive, including ${r.photosRestored} photo(s).');
    } on VaultCryptoException catch (e) {
      _snack(e.message, ok: false);
    } catch (e) {
      _snack('Could not restore from Google Drive: $e', ok: false);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _restoreCloudJsonDialog() {
    final textCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore old unencrypted backup'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Older versions of FamilyVault copied an unencrypted JSON backup to the clipboard. Paste it below to restore it. New backups are encrypted files instead.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: textCtrl,
              maxLines: 8,
              decoration: const InputDecoration(
                hintText: 'Paste backup JSON here...',
                border: OutlineInputBorder(),
              ),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final content = textCtrl.text.trim();
              if (content.isEmpty) return;

              final success = await StorageService.instance.restoreCloudBackupJson(content);
              if (mounted) {
                Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(success ? '✓ Entire Family Vault restored successfully!' : 'Failed to parse backup format.'),
                    backgroundColor: success ? context.ledger.moss : context.ledger.wax,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            child: const Text('Restore vault'),
          ),
        ],
      ),
    );
  }

  void _exportCsvDialog() {
    final csv = StorageService.instance.exportAllToCsv();
    Clipboard.setData(ClipboardData(text: csv));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Everything is copied as CSV, ready to paste into Google Sheets.'),
        backgroundColor: context.ledger.moss,
        duration: Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _importSmartCsvDialog() {
    final textCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import from Google Sheets'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Paste rows from your Google Sheets or Excel spreadsheet. Our smart engine will automatically categorize them into Wealth, Vehicles, Properties, Warranties, and Passwords!',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: textCtrl,
              maxLines: 8,
              decoration: const InputDecoration(
                hintText: 'Paste rows from a Google Sheet here',
                border: OutlineInputBorder(),
              ),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final content = textCtrl.text.trim();
              if (content.isEmpty) return;

              final count = await StorageService.instance.importSmartCsv(content);
              if (mounted) {
                Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('✓ Successfully imported $count items across all family modules!'),
                    backgroundColor: context.ledger.moss,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            child: const Text('Import rows'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Backup & restore'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // PRIVACY GUARANTEE BANNER
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: context.ledger.moss.withAlpha(20),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: context.ledger.moss.withAlpha(80)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_person_rounded, color: context.ledger.moss, size: 32),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '100% Local-First & Zero-Knowledge',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: context.ledger.moss),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Your wealth, vehicles, deeds, receipts, and passwords never touch third-party servers. All data is encrypted directly on your device. You can sync or backup to your own personal Google Drive, iCloud, or local storage anytime.',
                        style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // GOOGLE DRIVE
          Text('Google Drive', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
          const SizedBox(height: 8),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            child: Column(
              children: _drive.isConnected
                  ? [
                      ListTile(
                        leading: Icon(Icons.add_to_drive_outlined, color: context.ledger.ink),
                        title: const Text('Back up to Google Drive'),
                        subtitle: Text('Encrypted, into FamilyVault/backups in ${_drive.email}. The newest 5 are kept.'),
                        trailing: _working
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.cloud_upload_outlined),
                        onTap: _working ? null : _backupToDrive,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(Icons.restore_rounded, color: context.ledger.ink),
                        title: const Text('Restore from Google Drive'),
                        subtitle: const Text('Pick one of your Drive backups'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: _working ? null : _restoreFromDrive,
                      ),
                    ]
                  : [
                      ListTile(
                        leading: Icon(Icons.add_to_drive_outlined, color: context.ledger.ink),
                        title: const Text('Connect Google Drive'),
                        subtitle: const Text('Keep encrypted backups in your own Drive'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: _openStorageSettings,
                      ),
                    ],
            ),
          ),
          const SizedBox(height: 20),

          // CLOUD BACKUP OPTIONS
          Text('Your own cloud (Google Drive, iCloud)', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
          const SizedBox(height: 8),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            child: Column(
              children: [
                ListTile(
                  leading: Icon(Icons.cloud_upload_outlined, color: context.ledger.ink),
                  title: const Text('Export an encrypted backup'),
                  subtitle: const Text('AES-256 encrypted .fvbackup with all data and document photos'),
                  trailing: _working
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.save_alt_rounded),
                  onTap: _working ? null : _exportEncryptedBackup,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.cloud_download_outlined, color: context.ledger.ink),
                  title: const Text('Restore an encrypted backup'),
                  subtitle: const Text('Pick a .fvbackup file from Drive, iCloud or this device'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _working ? null : _restoreEncryptedBackup,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.history_rounded),
                  title: const Text('Restore old unencrypted backup'),
                  subtitle: const Text('Paste JSON from an older app version'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _working ? null : _restoreCloudJsonDialog,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // GOOGLE SHEETS FULL INTEGRATION
          Text('Spreadsheets', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
          const SizedBox(height: 8),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            child: Column(
              children: [
                ListTile(
                  leading: Icon(Icons.file_download_outlined, color: context.ledger.moss),
                  title: const Text('Export everything as CSV'),
                  subtitle: const Text('Wealth, Vehicles, Properties, Receipts & Passwords'),
                  trailing: const Icon(Icons.copy_rounded),
                  onTap: _exportCsvDialog,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.auto_awesome_rounded, color: context.ledger.ochre),
                  title: const Text('Import from Google Sheets'),
                  subtitle: const Text('Intelligently parses & distributes columns to modules'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _importSmartCsvDialog,
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }
}
