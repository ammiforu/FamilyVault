import 'package:flutter/material.dart';
import '../drive/cloud_storage_screen.dart';
import '../dead_mans_switch/switch_screen.dart';
import 'package:flutter/services.dart';
import '../models/vault_item.dart';
import '../services/storage_service.dart';
import '../dead_mans_switch/switch_controller.dart';
import '../theme/app_theme.dart';
import '../theme/appearance.dart';
import 'family_sharing_screen.dart';
import 'lock_screen.dart';
import 'recovery_code_screen.dart';
import '../drive/drive_status.dart';

class SettingsScreen extends StatefulWidget {
  final VoidCallback onThemeToggle;
  final bool isDarkMode;

  const SettingsScreen({
    super.key,
    required this.onThemeToggle,
    required this.isDarkMode,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late bool _isDarkMode = widget.isDarkMode;

  Future<void> _newRecoveryCode() async {
    final storage = StorageService.instance;
    final had = await storage.hasRecoveryCode();
    if (!mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(had ? 'Make a new recovery code?' : 'Make a recovery code?'),
        content: Text(had
            ? 'Your old code stops working on this phone. Backups already in Google Drive still open with the old code, so keep it until the next backup.'
            : 'You will see a code to print or write down. It opens your vault if you forget your passphrase or get a new phone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Make code')),
        ],
      ),
    );
    if (go != true || !mounted) return;
    final code = await storage.makeNewRecoveryCode();
    DriveAutoBackup.maybeRun(force: true); // so Drive backups use the new code
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecoveryCodeScreen(code: code)));
  }

  void _changePassphraseDialog() {
    final oldCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String error = '';
    bool busy = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Change vault passphrase'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: oldCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Current passphrase'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: newCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New passphrase (${PassphrasePolicy.minLength}+ characters)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: confirmCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Confirm new passphrase'),
              ),
              if (error.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(error, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 13)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      final problem = PassphrasePolicy.validate(newCtrl.text) ??
                          (newCtrl.text != confirmCtrl.text ? 'New passphrases do not match.' : null);
                      if (problem != null) {
                        setDialogState(() => error = problem);
                        return;
                      }
                      setDialogState(() {
                        busy = true;
                        error = '';
                      });
                      final r = await StorageService.instance.changePassphrase(oldCtrl.text, newCtrl.text);
                      if (!ctx.mounted) return;
                      if (!r.ok) {
                        setDialogState(() {
                          busy = false;
                          error = r.lockedUntil != null
                              ? 'Too many wrong attempts. Try again later.'
                              : 'Current passphrase is incorrect.';
                        });
                        return;
                      }
                      Navigator.of(ctx).pop();
                      DriveAutoBackup.maybeRun(force: true); // new backups open with the new passphrase
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Vault passphrase updated.'), behavior: SnackBarBehavior.floating),
                      );
                    },
              child: const Text('Update passphrase'),
            ),
          ],
        ),
      ),
    );
  }

  void _exportJsonBackup() {
    final jsonStr = StorageService.instance.exportToCsv(); // CSV format
    Clipboard.setData(ClipboardData(text: jsonStr));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Vault backup copied. Keep it somewhere safe.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _lockNow() {
    StorageService.instance.clearSession();
    SwitchController.instance.unload();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => LockScreen(
        initialState: VaultSecurityState.passphrase,
        onThemeToggle: widget.onThemeToggle,
        isDarkMode: _isDarkMode,
      )),
      (route) => false,
    );
  }

  void _configureValuationApisDialog() {
    final storage = StorageService.instance;
    final rentcastCtrl = TextEditingController(text: storage.rentcastApiKey);
    final marketcheckCtrl = TextEditingController(text: storage.marketcheckApiKey);
    final zipCtrl = TextEditingController(text: storage.defaultZipCode);
    bool obscureKeys = true;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Valuation keys'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Stored locally in your encrypted vault. Used only when fetching live property (RentCast) and vehicle (MarketCheck) market values.',
                  style: TextStyle(fontSize: 12, color: context.ledger.muted),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: rentcastCtrl,
                  obscureText: obscureKeys,
                  decoration: InputDecoration(
                    labelText: 'RentCast API Key (Homes)',
                    hintText: 'app.rentcast.io',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(obscureKeys ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setDialogState(() => obscureKeys = !obscureKeys),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: marketcheckCtrl,
                  obscureText: obscureKeys,
                  decoration: const InputDecoration(
                    labelText: 'MarketCheck API Key (Vehicles)',
                    hintText: 'marketcheck.com',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: zipCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'ZIP code for vehicle prices (optional)',
                    hintText: 'e.g. 78704',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                await StorageService.instance.updateValuationApiKeys(
                  rentcastKey: rentcastCtrl.text,
                  marketcheckKey: marketcheckCtrl.text,
                  defaultZip: zipCtrl.text,
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (mounted) {
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('✓ Valuation API keys saved to encrypted vault!'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              child: const Text('Save keys'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totalItems = StorageService.instance.items.length;
    final logins = StorageService.instance.items.where((i) => i.category == VaultCategory.login).length;
    final cards = StorageService.instance.items.where((i) => i.category == VaultCategory.card).length;
    final docs = StorageService.instance.items.where((i) => i.category == VaultCategory.document).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
      ),
      body: ResponsiveContent(
        child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Vault Stats Card
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('What the vault holds', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _StatColumn(count: totalItems.toString(), label: 'Total Items'),
                      _StatColumn(count: logins.toString(), label: 'Logins'),
                      _StatColumn(count: cards.toString(), label: 'Cards'),
                      _StatColumn(count: docs.toString(), label: 'Documents'),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // Security Section
          Text('Security & Protection', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
          const SizedBox(height: 8),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.family_restroom_rounded),
                  title: const Text('Family sharing'),
                  subtitle: const Text('Invite family and share chosen records, end-to-end encrypted'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const FamilySharingScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.pin_outlined),
                  title: const Text('Change vault passphrase'),
                  subtitle: const Text('Re-protects your vault key; data stays as is'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _changePassphraseDialog,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.key_outlined),
                  title: const Text('Recovery code'),
                  subtitle: const Text('Opens your vault if you forget your passphrase. Make a new one to print'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _newRecoveryCode,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.timer_outlined),
                  title: const Text("Dead Man's Switch"),
                  subtitle: const Text('Check-ins, trusted people and what they receive'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const DeadMansSwitchScreen()),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.lock_clock_outlined),
                  title: const Text('Lock the vault now'),
                  subtitle: const Text('Immediately lock and require your passphrase to re-enter'),
                  trailing: Icon(Icons.lock_rounded, color: context.ledger.ochre),
                  onTap: _lockNow,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Backup & Data
          Text('Data and backup', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
          const SizedBox(height: 8),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.add_to_drive_outlined),
                  title: const Text('Where your data is kept'),
                  subtitle: const Text('Your Google Drive or a FamilyVault server'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const CloudStorageScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.table_view_outlined, color: context.ledger.moss),
                  title: const Text('Export as CSV for Google Sheets'),
                  subtitle: const Text('Copy full spreadsheet records to clipboard'),
                  trailing: const Icon(Icons.copy_rounded),
                  onTap: _exportJsonBackup,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.cleaning_services_rounded, color: context.ledger.wax),
                  title: const Text('Clear everything and start again'),
                  subtitle: const Text('Erase all vault records and reset to an empty vault'),
                  onTap: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Clear everything?'),
                        content: const Text('This will erase all current vault items, vehicles, properties, and accounts so you can start completely fresh.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
                          FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: context.ledger.wax),
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: const Text('Clear everything'),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true) {
                      await StorageService.instance.clearAllDataAndStartFresh();
                      if (mounted) {
                        setState(() {});
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('✓ Vault cleared! Ready for your real family data.'), behavior: SnackBarBehavior.floating),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Appearance & Integrations
          Text('Preferences & Live APIs', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
          const SizedBox(height: 8),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            child: Column(
              children: [
                ListTile(
                  leading: Icon(Icons.auto_graph_rounded, color: context.ledger.ink),
                  title: const Text('Valuation keys (RentCast, MarketCheck)'),
                  subtitle: Text(
                    StorageService.instance.rentcastApiKey.isNotEmpty || StorageService.instance.marketcheckApiKey.isNotEmpty
                        ? 'Configured: ${[
                            if (StorageService.instance.rentcastApiKey.isNotEmpty) 'RentCast',
                            if (StorageService.instance.marketcheckApiKey.isNotEmpty) 'MarketCheck',
                          ].join(' & ')}'
                        : 'Optional: Add API keys for live home & vehicle pricing',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _configureValuationApisDialog,
                ),
                const Divider(height: 1),
                const ListTile(leading: Icon(Icons.contrast), title: Text('Appearance')),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Align(alignment: Alignment.centerLeft, child: AppearancePicker()),
                ),
                const ListTile(title: Text('Text size'), subtitle: Text('On top of your phone’s own text size')),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Align(alignment: Alignment.centerLeft, child: TextSizePicker()),
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),

          // App Info
          Center(
            child: Column(
              children: [
                Icon(Icons.shield_rounded, size: 36, color: context.ledger.ink),
                const SizedBox(height: 4),
                const Text('FamilyVault v1.0.0', style: TextStyle(fontWeight: FontWeight.bold)),
                Text(
                  'End-to-End Local Encrypted Vault for Android & iOS',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  final String count;
  final String label;

  const _StatColumn({required this.count, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(count, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold, color: theme.colorScheme.primary)),
        const SizedBox(height: 2),
        Text(label, style: theme.textTheme.bodySmall),
      ],
    );
  }
}
