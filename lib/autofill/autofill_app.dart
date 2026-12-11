import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/vault_item.dart';
import '../screens/lock_screen.dart';
import '../services/biometric_unlock.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../theme/appearance.dart';
import '../widgets/ledger.dart';
import 'autofill_match.dart';

const _channel = MethodChannel('familyvault/autofill');

/// Runs inside the small screen Android opens when someone taps "Fill from
/// FamilyVault" in another app. The vault must be unlocked here first, so the
/// system never sees a password without the passphrase (or fingerprint).
Future<void> runAutofillApp() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = await StorageService.instance.securityState();
  await Appearance.instance.load();
  await BiometricUnlock.instance.load();
  final request = Map<String, dynamic>.from(await _channel.invokeMethod('request') as Map);
  runApp(MaterialApp(
    title: 'FamilyVault',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.lightTheme(),
    darkTheme: AppTheme.darkTheme(),
    themeMode: Appearance.instance.value,
    home: LockScreen(
      initialState: state,
      afterUnlock: (_) => AutofillPicker(webDomain: request['webDomain'] as String?, packageName: request['package'] as String?),
    ),
  ));
}

class AutofillPicker extends StatefulWidget {
  final String? webDomain;
  final String? packageName;
  const AutofillPicker({super.key, this.webDomain, this.packageName});

  @override
  State<AutofillPicker> createState() => _AutofillPickerState();
}

class _AutofillPickerState extends State<AutofillPicker> {
  bool _showAll = false;

  Future<void> _pick(VaultItem i) => _channel.invokeMethod('deliver', {'username': i.username, 'password': i.password});

  @override
  Widget build(BuildContext context) {
    final all = StorageService.instance.items.where((i) => i.category == VaultCategory.login && i.password.isNotEmpty).toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final matches = AutofillMatch.forRequest(all, webDomain: widget.webDomain, packageName: widget.packageName);
    final shown = (_showAll || matches.isEmpty) ? all : matches;
    final where = widget.webDomain ?? widget.packageName ?? 'this app';
    return LedgerPage(
      title: 'Fill a login',
      kicker: 'FOR ${where.toUpperCase()}',
      actions: [TextButton(onPressed: () => _channel.invokeMethod('cancel'), child: const Text('Cancel'))],
      children: [
        if (all.isEmpty)
          const EmptyNote('No saved logins yet.')
        else ...[
          if (matches.isEmpty) const EmptyNote('Nothing saved for this one. Pick any login below.'),
          for (var n = 0; n < shown.length; n++)
            LedgerRow(
              topRule: n == 0,
              title: shown[n].title,
              note: shown[n].username,
              onTap: () => _pick(shown[n]),
            ),
          if (!_showAll && matches.isNotEmpty && matches.length < all.length)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: TextButton(onPressed: () => setState(() => _showAll = true), child: Text('Show all ${all.length} logins', style: TextStyle(color: context.ledger.muted))),
            ),
        ],
      ],
    );
  }
}
