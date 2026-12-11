import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';
import '../dead_mans_switch/switch_controller.dart';
import '../dead_mans_switch/vault_records_adapter.dart';
import 'cloud_backend.dart';
import 'family_cards_screen.dart';
import 'google_drive_account.dart';

/// Settings > Where your data is kept. Chooses Google Drive or a FamilyVault
/// server, connects Google Drive, and walks the owner through turning on the
/// dead man's switch timer in their own Google account.
class CloudStorageScreen extends StatefulWidget {
  const CloudStorageScreen({super.key});

  @override
  State<CloudStorageScreen> createState() => _CloudStorageScreenState();
}

class _CloudStorageScreenState extends State<CloudStorageScreen> {
  final _account = GoogleDriveAccount.instance;
  CloudBackend? _backend;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _account.addListener(_refresh);
    _load();
  }

  @override
  void dispose() {
    _account.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    await _account.restore();
    final b = await CloudBackendSetting.load();
    if (mounted) setState(() => _backend = b);
  }

  void _snack(String text, {bool ok = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: ok ? context.ledger.moss : context.ledger.wax,
      behavior: SnackBarBehavior.floating,
    ));
  }

  Future<void> _choose(CloudBackend b) async {
    await CloudBackendSetting.save(b);
    await connectSwitchToCloud();
    setState(() => _backend = b);
  }

  Future<void> _connect() async {
    setState(() => _working = true);
    try {
      final email = await _account.connect();
      await connectSwitchToCloud();
      // A switch armed before connecting starts writing to Drive now.
      final v = VaultRecordsAdapter();
      await SwitchController.instance.syncWithServer(records: v.records(), ownerName: v.ownerName);
      _snack('Connected to Google Drive as $email.');
    } catch (e) {
      _snack('Could not connect to Google Drive: $e', ok: false);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _reconnect() async {
    setState(() => _working = true);
    try {
      await _account.reconnect();
      _snack('Google Drive is connected again.');
    } catch (e) {
      _snack('Could not reconnect: $e', ok: false);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _disconnect() async {
    await _account.disconnect();
    _snack('Google Drive disconnected. Files already in your Drive stay there.');
  }

  Future<void> _copyScript() async {
    final code = await rootBundle.loadString('apps_script/FamilyVaultSwitch.gs');
    await Clipboard.setData(ClipboardData(text: code));
    _snack('Script copied. Paste it into the new Apps Script project.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final backend = _backend;
    return Scaffold(
      appBar: AppBar(title: const Text('Where your data is kept')),
      body: backend == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Your vault always lives on this device. Backups, family sharing and the dead man\'s switch use one of these, and everything is encrypted before it leaves the device.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                RadioGroup<CloudBackend>(
                  groupValue: backend,
                  onChanged: (b) => b == null ? null : _choose(b),
                  child: const Column(children: [
                    RadioListTile(
                      value: CloudBackend.googleDrive,
                      title: Text('My Google Drive'),
                      subtitle: Text('Free, uses your own Google storage. No server needed.'),
                    ),
                    RadioListTile(
                      value: CloudBackend.familyVaultServer,
                      title: Text('A FamilyVault server'),
                      subtitle: Text('For families who run their own server.'),
                    ),
                  ]),
                ),
                if (backend == CloudBackend.googleDrive) ...[
                  const Divider(height: 32),
                  Text('Google Drive', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  if (!GoogleDriveConfig.isSet)
                    const Text('This build has no Google sign-in set up yet (GOOGLE_WEB_CLIENT_ID). See docs/GOOGLE_DRIVE.md.')
                  else if (_account.isConnected) ...[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.cloud_done_outlined, color: context.ledger.moss),
                      title: Text(_account.email!),
                      subtitle: Text(_account.needsReconnect
                          ? 'Google access ran out. Tap Reconnect; you will not have to pick the account again.'
                          : 'FamilyVault can see only the files it made in your Drive.'),
                      trailing: TextButton(onPressed: _disconnect, child: const Text('Disconnect')),
                    ),
                    if (_account.needsReconnect)
                      FilledButton(onPressed: _working ? null : _reconnect, child: const Text('Reconnect')),
                  ] else
                    FilledButton.icon(
                      onPressed: _working ? null : _connect,
                      icon: const Icon(Icons.add_to_drive_outlined),
                      label: const Text('Connect Google Drive'),
                    ),
                  if (_account.isConnected)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.badge_outlined),
                      title: const Text('Family cards'),
                      subtitle: const Text('Swap keys with family so records can be sealed for them'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => const FamilyCardsScreen())),
                    ),
                  const Divider(height: 32),
                  Text("Dead man's switch timer", style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  const Text(
                    'Your phone can\'t release anything if you are gone, so a small script runs in your own Google account. '
                    'It checks your last check-in every hour, emails you reminders, and when the grace period ends shares each sealed package with its person.',
                  ),
                  const SizedBox(height: 8),
                  const Text('1. Copy the script.\n'
                      '2. Open script.google.com, choose New project, and paste it in place of the sample code.\n'
                      '3. Pick "install" next to Run, press Run, and allow access. Google warns that the app is unverified because it is your own script: choose Advanced, then continue.'),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    OutlinedButton.icon(
                      onPressed: _copyScript,
                      icon: const Icon(Icons.copy_rounded),
                      label: const Text('Copy script'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => launchUrl(Uri.parse('https://script.google.com/home/start'),
                          mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new_rounded),
                      label: const Text('Open script.google.com'),
                    ),
                  ]),
                  const Divider(height: 32),
                  Text('Backstop: Google Inactive Account Manager', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  const Text(
                    'If the script ever stops, Google can still hand your FamilyVault folder to up to 10 people after 3 to 18 months without activity. '
                    'Choose Drive, pick the people who are also your trusted contacts, and they can import the files into FamilyVault.',
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => launchUrl(Uri.parse('https://myaccount.google.com/inactive'),
                          mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new_rounded),
                      label: const Text('Set up Inactive Account Manager'),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
