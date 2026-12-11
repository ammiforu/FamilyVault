import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../widgets/ledger.dart';

/// Turns on "Fill from FamilyVault" in Android's autofill settings.
class AutofillSetupScreen extends StatefulWidget {
  const AutofillSetupScreen({super.key});

  @override
  State<AutofillSetupScreen> createState() => _AutofillSetupScreenState();
}

class _AutofillSetupScreenState extends State<AutofillSetupScreen> with WidgetsBindingObserver {
  static const _channel = MethodChannel('familyvault/system');
  String _status = 'checking';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    var s = 'unsupported';
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        s = await _channel.invokeMethod<String>('autofillStatus') ?? 'unsupported';
      } catch (_) {}
    }
    if (mounted) setState(() => _status = s);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final text = switch (_status) {
      'on' => 'Autofill is on for some service. Make sure FamilyVault is the one chosen in Android settings.',
      'off' => 'Autofill is off. Turn it on and choose FamilyVault as the service.',
      'unsupported' => 'Autofill works on Android 8 or newer. This device or build cannot use it.',
      _ => 'Checking…',
    };
    return LedgerPage(
      title: 'Autofill',
      kicker: 'FILL LOGINS IN OTHER APPS',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
        ),
        Text(
          'When a login form asks for a password, tap "Fill from FamilyVault". You unlock the vault (passphrase or fingerprint) and pick the login. '
          'FamilyVault only hands over the one login you choose. Nothing is stored outside the encrypted vault.',
          style: TextStyle(color: l.muted, height: 1.4),
        ),
        const SizedBox(height: 20),
        if (_status == 'on' || _status == 'off')
          FilledButton(
            onPressed: () async {
              final ok = await _channel.invokeMethod<bool>('openAutofillSettings') ?? false;
              if (!ok && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Open Settings > Passwords & accounts > Autofill service.')));
              }
            },
            child: const Text('Open Android autofill settings'),
          ),
      ],
    );
  }
}
