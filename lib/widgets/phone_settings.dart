import 'package:flutter/material.dart';

import '../services/biometric_unlock.dart';
import '../services/reminders.dart';
import '../theme/app_theme.dart';

/// Reminders and fingerprint unlock switches. Both are Android-only; on
/// other platforms they show disabled with a short reason.
class PhoneSettings extends StatelessWidget {
  const PhoneSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final note = TextStyle(fontSize: 13, height: 1.4, color: l.muted);

    void say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

    return Column(
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: Reminders.instance,
          builder: (context, on, _) => SwitchListTile(
            key: const Key('reminders_switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Remind me before things expire'),
            subtitle: Text(
              Reminders.supported
                  ? '30 days, 7 days and the day before, at 9 am. Text is hidden on a locked phone.'
                  : 'Works in the Android app.',
              style: note,
            ),
            value: on,
            onChanged: Reminders.supported
                ? (v) async {
                    final ok = await Reminders.instance.setEnabled(v);
                    if (!ok && v) say('Notifications are blocked for FamilyVault in your phone settings.');
                  }
                : null,
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: BiometricUnlock.instance,
          builder: (context, on, _) => SwitchListTile(
            key: const Key('fingerprint_switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Open with fingerprint'),
            subtitle: Text(
              BiometricUnlock.supported
                  ? 'Your passphrase is still needed if the fingerprint fails. Keep it written down.'
                  : 'Works in the Android app.',
              style: note,
            ),
            value: on,
            onChanged: BiometricUnlock.supported
                ? (v) async {
                    if (v) {
                      final err = await BiometricUnlock.instance.enable();
                      if (err != null) say(err);
                    } else {
                      await BiometricUnlock.instance.disable();
                    }
                  }
                : null,
          ),
        ),
      ],
    );
  }
}
