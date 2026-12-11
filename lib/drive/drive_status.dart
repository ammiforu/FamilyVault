// Keeps Google Drive working quietly in the background: a daily encrypted
// backup that opens with the vault passphrase or recovery code, and a slim
// banner when Google access ran out and needs one tap.

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/storage_service.dart';
import 'cloud_backend.dart';
import 'google_drive_account.dart';

class DriveAutoBackup {
  static const _lastKey = 'drive_auto_backup_last_ms';
  static const every = Duration(hours: 24);
  static bool _running = false;

  /// Backs up to Drive if connected and the last backup is older than a day.
  /// Never throws; a failed run is retried at the next unlock.
  static Future<bool> maybeRun({bool force = false}) async {
    if (_running) return false;
    _running = true;
    try {
      final account = GoogleDriveAccount.instance;
      await account.restore();
      if (!account.isConnected || !StorageService.instance.isUnlocked) return false;
      if (await CloudBackendSetting.load() != CloudBackend.googleDrive) return false;
      final prefs = await SharedPreferences.getInstance();
      final last = DateTime.fromMillisecondsSinceEpoch(prefs.getInt(_lastKey) ?? 0);
      if (!force && DateTime.now().difference(last) < every) return false;
      final export = await StorageService.instance.exportKeyedBackup();
      await account.vault.uploadBackup(export.fileName, export.bytes);
      await prefs.setInt(_lastKey, DateTime.now().millisecondsSinceEpoch);
      return true;
    } catch (e) {
      debugPrint('FamilyVault: automatic Drive backup skipped: $e');
      return false;
    } finally {
      _running = false;
    }
  }

  static Future<DateTime?> lastRun() async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_lastKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }
}

/// A one-line strip shown at the top of the app when Google access ran out.
class DriveReconnectBanner extends StatefulWidget {
  const DriveReconnectBanner({super.key});

  @override
  State<DriveReconnectBanner> createState() => _DriveReconnectBannerState();
}

class _DriveReconnectBannerState extends State<DriveReconnectBanner> {
  final _account = GoogleDriveAccount.instance;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _account.addListener(_changed);
  }

  @override
  void dispose() {
    _account.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _reconnect() async {
    setState(() => _working = true);
    try {
      await _account.reconnect();
      DriveAutoBackup.maybeRun();
    } catch (_) {
      // Window closed or blocked; the strip stays.
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_account.isConnected || !_account.needsReconnect) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.secondaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
          child: Row(children: [
            const Icon(Icons.cloud_off_outlined, size: 18),
            const SizedBox(width: 10),
            const Expanded(child: Text('Google Drive needs one tap to keep syncing.', style: TextStyle(fontSize: 13))),
            TextButton(onPressed: _working ? null : _reconnect, child: const Text('Reconnect')),
          ]),
        ),
      ),
    );
  }
}
