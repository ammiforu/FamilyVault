import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/lock_screen.dart';
import 'services/storage_service.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final securityState = await StorageService.instance.securityState();
  final prefs = await SharedPreferences.getInstance();
  final isDark = prefs.getBool('theme_is_dark') ?? true;

  runApp(FamilyVaultApp(securityState: securityState, initialIsDark: isDark));
}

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
  late ThemeMode _themeMode = widget.initialIsDark ? ThemeMode.dark : ThemeMode.light;

  Future<void> _toggleTheme() async {
    final nextDark = _themeMode != ThemeMode.dark;
    setState(() {
      _themeMode = nextDark ? ThemeMode.dark : ThemeMode.light;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('theme_is_dark', nextDark);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FamilyVault',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: AppTheme.lightTheme(),
      darkTheme: AppTheme.darkTheme(),
      home: LockScreen(
        initialState: widget.securityState,
        onThemeToggle: _toggleTheme,
        isDarkMode: _themeMode == ThemeMode.dark,
      ),
    );
  }
}
