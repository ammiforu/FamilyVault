import 'package:flutter/material.dart';

class AppTheme {
  static const Color obsidianBg = Color(0xFF0B0D10);
  static const Color obsidianCard = Color(0xFF14171D);
  static const Color obsidianBorder = Color(0xFF232832);
  static const Color obsidianNav = Color(0xFF101318);

  static const Color ivoryBg = Color(0xFFF6F5F1);
  static const Color ivoryCard = Color(0xFFFFFFFF);
  static const Color ivoryBorder = Color(0xFFE7E4DC);
  static const Color ivoryNav = Color(0xFFFFFFFF);

  static const Color emeraldAccent = Color(0xFF10B981);
  static const Color mintAccent = Color(0xFF34D399);
  static const Color forestPrimary = Color(0xFF0F766E);
  static const Color indigoAccent = Color(0xFF6366F1);

  static ThemeData lightTheme() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: forestPrimary,
      primary: forestPrimary,
      secondary: emeraldAccent,
      brightness: Brightness.light,
      surface: ivoryCard,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: ivoryBg,
      cardTheme: CardThemeData(
        elevation: 0,
        color: ivoryCard,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: ivoryBorder, width: 1),
        ),
      ),
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: ivoryBg,
        foregroundColor: Color(0xFF111827),
        titleTextStyle: TextStyle(
          color: Color(0xFF111827),
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: ivoryNav,
        surfaceTintColor: Colors.transparent,
        indicatorColor: forestPrimary.withAlpha(28),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF1EFE9),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: ivoryBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: ivoryBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: forestPrimary, width: 1.5),
        ),
      ),
      dividerTheme: const DividerThemeData(color: ivoryBorder, thickness: 1),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  static ThemeData darkTheme() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: mintAccent,
      primary: mintAccent,
      secondary: indigoAccent,
      brightness: Brightness.dark,
      surface: obsidianCard,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: obsidianBg,
      cardTheme: CardThemeData(
        elevation: 0,
        color: obsidianCard,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: obsidianBorder, width: 1),
        ),
      ),
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: obsidianBg,
        foregroundColor: Color(0xFFF3F4F6),
        titleTextStyle: TextStyle(
          color: Color(0xFFF3F4F6),
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: obsidianNav,
        surfaceTintColor: Colors.transparent,
        indicatorColor: mintAccent.withAlpha(35),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF191D24),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: obsidianBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: obsidianBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: mintAccent, width: 1.5),
        ),
      ),
      dividerTheme: const DividerThemeData(color: obsidianBorder, thickness: 1),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}

/// Reusable centered max-width wrapper so web/desktop views never stretch awkwardly.
class ResponsiveContent extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const ResponsiveContent({
    super.key,
    required this.child,
    this.maxWidth = 1120,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
