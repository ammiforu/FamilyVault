import 'package:flutter/material.dart';
import 'autofill/autofill_app.dart';
import 'scanner/mlkit_reader.dart';
import 'screens/lock_screen.dart';
import 'services/biometric_unlock.dart';
import 'services/reminders.dart';
import 'services/storage_service.dart';
import 'theme/app_theme.dart';
import 'theme/appearance.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MlKitPageReader.install();
  final securityState = await StorageService.instance.securityState();
  await Appearance.instance.load();
  await TextSize.instance.load();
  await Reminders.instance.load();
  await BiometricUnlock.instance.load();

  runApp(FamilyVaultApp(securityState: securityState));
}

/// Entry point for the Android autofill screen (see AutofillAuthActivity).
@pragma('vm:entry-point')
void autofillMain() => runAutofillApp();

class FamilyVaultApp extends StatefulWidget {
  final VaultSecurityState securityState;
  final bool initialIsDark;
  const FamilyVaultApp({
    super.key,
    required this.securityState,
    this.initialIsDark = true,
  });

  @override
  State<FamilyVaultApp> createState() => _FamilyVaultAppState();
}

class _FamilyVaultAppState extends State<FamilyVaultApp> {
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: Appearance.instance,
      builder: (context, mode, _) => MaterialApp(
        title: 'FamilyVault',
        debugShowCheckedModeBanner: false,
        themeMode: mode,
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        builder: TextSize.apply,
        home: Builder(
          builder: (ctx) => LockScreen(
            initialState: widget.securityState,
            onThemeToggle: () => Appearance.instance.toggle(ctx),
            isDarkMode: Appearance.instance.isDark(ctx),
          ),
        ),
      ),
    );
  }
}
