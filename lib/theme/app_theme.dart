import 'package:flutter/material.dart';

/// "Heirloom ledger": warm paper, ink, thin rules and a single wax-seal red.
///
/// Rules of the look:
/// * Ink is the primary colour. Wax red is reserved for the dead man's switch
///   and for things that are overdue; it is never decoration.
/// * Moss marks good news (assets, gains, healthy states); ochre marks "soon".
/// * Structure comes from hairline rules and type, not from boxes, gradients
///   or coloured icon tiles.
/// * Newsreader (serif) carries headings and money, IBM Plex Sans the body,
///   IBM Plex Mono dates and reference numbers.
@immutable
class Ledger extends ThemeExtension<Ledger> {
  final Color paper;
  final Color surface;
  final Color ink;
  final Color muted;
  final Color rule;
  final Color ruleStrong;
  final Color wax;
  final Color moss;
  final Color ochre;

  const Ledger({
    required this.paper,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.rule,
    required this.ruleStrong,
    required this.wax,
    required this.moss,
    required this.ochre,
  });

  static const light = Ledger(
    paper: Color(0xFFF4EFE6),
    surface: Color(0xFFFBF8F2),
    ink: Color(0xFF1C1B19),
    muted: Color(0xFF6B655B),
    rule: Color(0xFFDDD5C7),
    ruleStrong: Color(0xFFCFC6B5),
    wax: Color(0xFF9A3324),
    moss: Color(0xFF3F5B45),
    ochre: Color(0xFF8A5A14),
  );

  static const dark = Ledger(
    paper: Color(0xFF16150F),
    surface: Color(0xFF1E1C16),
    ink: Color(0xFFEDE6D8),
    muted: Color(0xFFA79F90),
    rule: Color(0xFF34312A),
    ruleStrong: Color(0xFF4A463D),
    wax: Color(0xFFD2694F),
    moss: Color(0xFF8DB394),
    ochre: Color(0xFFD4A256),
  );

  static Ledger of(BuildContext context) =>
      Theme.of(context).extension<Ledger>() ?? light;

  @override
  Ledger copyWith({
    Color? paper,
    Color? surface,
    Color? ink,
    Color? muted,
    Color? rule,
    Color? ruleStrong,
    Color? wax,
    Color? moss,
    Color? ochre,
  }) =>
      Ledger(
        paper: paper ?? this.paper,
        surface: surface ?? this.surface,
        ink: ink ?? this.ink,
        muted: muted ?? this.muted,
        rule: rule ?? this.rule,
        ruleStrong: ruleStrong ?? this.ruleStrong,
        wax: wax ?? this.wax,
        moss: moss ?? this.moss,
        ochre: ochre ?? this.ochre,
      );

  @override
  Ledger lerp(Ledger? other, double t) {
    if (other == null) return this;
    return Ledger(
      paper: Color.lerp(paper, other.paper, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      rule: Color.lerp(rule, other.rule, t)!,
      ruleStrong: Color.lerp(ruleStrong, other.ruleStrong, t)!,
      wax: Color.lerp(wax, other.wax, t)!,
      moss: Color.lerp(moss, other.moss, t)!,
      ochre: Color.lerp(ochre, other.ochre, t)!,
    );
  }
}

/// Shortcut: `context.ledger.wax`.
extension LedgerContext on BuildContext {
  Ledger get ledger => Ledger.of(this);
}

/// Motion: quick, ease-out, nothing bounces. Everything respects the
/// platform's reduce-motion setting through [AppMotion.of].
class AppMotion {
  static const fast = Duration(milliseconds: 150);
  static const base = Duration(milliseconds: 200);
  static const slow = Duration(milliseconds: 320);
  static const ease = Cubic(0.25, 1, 0.5, 1); // out-quart

  /// [d], or zero when the user asked the OS to reduce motion.
  static Duration of(BuildContext context, Duration d) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false ? Duration.zero : d;
}

class AppFonts {
  static const serif = 'Newsreader';
  static const sans = 'IBMPlexSans';
  static const mono = 'IBMPlexMono';
  static const hand = 'Caveat';

  static const tabular = [FontFeature.tabularFigures(), FontFeature.liningFigures()];
}

class AppTheme {
  // Legacy names kept so older screens compile; they now point at the ledger
  // palette (light values). Prefer `context.ledger` in new code.
  static const Color obsidianBg = Color(0xFF16150F);
  static const Color obsidianCard = Color(0xFF1E1C16);
  static const Color obsidianBorder = Color(0xFF34312A);
  static const Color obsidianNav = Color(0xFF16150F);

  static const Color ivoryBg = Color(0xFFF4EFE6);
  static const Color ivoryCard = Color(0xFFFBF8F2);
  static const Color ivoryBorder = Color(0xFFDDD5C7);
  static const Color ivoryNav = Color(0xFFF4EFE6);

  static const Color emeraldAccent = Color(0xFF3F5B45);
  static const Color mintAccent = Color(0xFF8DB394);
  static const Color forestPrimary = Color(0xFF1C1B19);
  static const Color indigoAccent = Color(0xFF6B655B);

  static ThemeData lightTheme() => _build(Ledger.light, Brightness.light);
  static ThemeData darkTheme() => _build(Ledger.dark, Brightness.dark);

  static ThemeData _build(Ledger l, Brightness b) {
    final scheme = ColorScheme(
      brightness: b,
      primary: l.ink,
      onPrimary: l.paper,
      primaryContainer: l.rule,
      onPrimaryContainer: l.ink,
      secondary: l.wax,
      onSecondary: l.paper,
      secondaryContainer: l.wax.withAlpha(30),
      onSecondaryContainer: l.wax,
      tertiary: l.moss,
      onTertiary: l.paper,
      tertiaryContainer: l.moss.withAlpha(30),
      onTertiaryContainer: l.moss,
      error: l.wax,
      onError: l.paper,
      errorContainer: l.wax.withAlpha(30),
      onErrorContainer: l.wax,
      surface: l.surface,
      onSurface: l.ink,
      onSurfaceVariant: l.muted,
      surfaceContainerLowest: l.paper,
      surfaceContainerLow: l.paper,
      surfaceContainer: l.surface,
      surfaceContainerHigh: l.surface,
      surfaceContainerHighest: Color.alphaBlend(l.rule.withAlpha(90), l.surface),
      outline: l.ruleStrong,
      outlineVariant: l.rule,
      inverseSurface: l.ink,
      onInverseSurface: l.paper,
      inversePrimary: l.paper,
      surfaceTint: Colors.transparent,
      shadow: Colors.black,
      scrim: Colors.black,
    );

    TextStyle serif(double size, {FontWeight w = FontWeight.w400, double h = 1.15}) =>
        TextStyle(fontFamily: AppFonts.serif, fontSize: size, fontWeight: w, height: h, letterSpacing: -0.2, color: l.ink);

    final text = TextTheme(
      displayLarge: serif(52, h: 1.05),
      displayMedium: serif(44, h: 1.05),
      displaySmall: serif(36, h: 1.1),
      headlineLarge: serif(32),
      headlineMedium: serif(28),
      headlineSmall: serif(24),
      titleLarge: serif(22),
      titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, height: 1.35, color: l.ink),
      titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.35, color: l.ink),
      bodyLarge: TextStyle(fontSize: 16, height: 1.5, color: l.ink),
      bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: l.ink),
      bodySmall: TextStyle(fontSize: 12.5, height: 1.4, color: l.muted),
      labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: l.ink),
      labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: l.muted),
      labelSmall: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, letterSpacing: 0.3, color: l.muted),
    );

    const radius = BorderRadius.all(Radius.circular(4));
    final shape = RoundedRectangleBorder(borderRadius: radius);
    OutlineInputBorder field(Color c, [double w = 1]) =>
        OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: c, width: w));

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      fontFamily: AppFonts.sans,
      textTheme: text,
      extensions: [l],
      scaffoldBackgroundColor: l.paper,
      canvasColor: l.paper,
      splashFactory: InkSparkle.splashFactory,
      highlightColor: l.ink.withAlpha(10),
      splashColor: l.ink.withAlpha(14),
      dividerColor: l.rule,
      dividerTheme: DividerThemeData(color: l.rule, thickness: 1, space: 1),
      cardTheme: CardThemeData(
        elevation: 0,
        color: l.surface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: const BorderRadius.all(Radius.circular(6)), side: BorderSide(color: l.rule)),
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: l.paper,
        surfaceTintColor: Colors.transparent,
        foregroundColor: l.ink,
        // Matches PageTitle in widgets/ledger.dart, so a page with an app
        // bar reads the same as one built with LedgerPage.
        toolbarHeight: 76,
        titleSpacing: 8,
        titleTextStyle: serif(32, h: 1.1),
        iconTheme: IconThemeData(color: l.ink, size: 22),
      ),
      iconTheme: IconThemeData(color: l.ink, size: 22),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: l.paper,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Colors.transparent,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        height: 68,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? l.ink : l.muted, size: 22),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(
            fontFamily: AppFonts.sans,
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w400,
            color: s.contains(WidgetState.selected) ? l.ink : l.muted,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: l.ink,
          foregroundColor: l.paper,
          minimumSize: const Size(64, 48),
          shape: shape,
          textStyle: const TextStyle(fontFamily: AppFonts.sans, fontSize: 15, fontWeight: FontWeight.w500),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: l.ink,
          foregroundColor: l.paper,
          minimumSize: const Size(64, 48),
          shape: shape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: l.ink,
          minimumSize: const Size(64, 48),
          side: BorderSide(color: l.ink),
          shape: shape,
          textStyle: const TextStyle(fontFamily: AppFonts.sans, fontSize: 15, fontWeight: FontWeight.w500),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: l.ink,
          shape: shape,
          textStyle: const TextStyle(fontFamily: AppFonts.sans, fontSize: 14, fontWeight: FontWeight.w500, decoration: TextDecoration.underline),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: l.ink,
        foregroundColor: l.paper,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: const StadiumBorder(),
        extendedTextStyle: const TextStyle(fontFamily: AppFonts.sans, fontWeight: FontWeight.w500),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: l.surface,
        labelStyle: TextStyle(color: l.muted),
        floatingLabelStyle: TextStyle(color: l.ink),
        hintStyle: TextStyle(color: l.muted),
        prefixIconColor: l.muted,
        suffixIconColor: l.muted,
        border: field(l.ruleStrong),
        enabledBorder: field(l.ruleStrong),
        focusedBorder: field(l.ink, 1.5),
        errorBorder: field(l.wax),
        focusedErrorBorder: field(l.wax, 1.5),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: l.surface,
        selectedColor: l.rule,
        secondarySelectedColor: l.rule,
        checkmarkColor: l.ink,
        side: BorderSide(color: l.ruleStrong),
        labelStyle: TextStyle(fontFamily: AppFonts.sans, fontSize: 13, color: l.ink),
        secondaryLabelStyle: TextStyle(fontFamily: AppFonts.sans, fontSize: 13, color: l.ink),
        shape: shape,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: l.muted,
        textColor: l.ink,
        titleTextStyle: TextStyle(fontFamily: AppFonts.sans, fontSize: 15, color: l.ink),
        subtitleTextStyle: TextStyle(fontFamily: AppFonts.sans, fontSize: 13, color: l.muted),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: l.ink,
        unselectedLabelColor: l.muted,
        indicatorColor: l.ink,
        dividerColor: l.rule,
        labelStyle: const TextStyle(fontFamily: AppFonts.sans, fontSize: 14, fontWeight: FontWeight.w600),
        unselectedLabelStyle: const TextStyle(fontFamily: AppFonts.sans, fontSize: 14),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: l.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: const BorderRadius.all(Radius.circular(8)), side: BorderSide(color: l.rule)),
        titleTextStyle: serif(24),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: l.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: l.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(12))),
        showDragHandle: true,
        dragHandleColor: l.ruleStrong,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: l.ink,
        contentTextStyle: TextStyle(fontFamily: AppFonts.sans, color: l.paper, fontSize: 14),
        actionTextColor: l.paper,
        behavior: SnackBarBehavior.floating,
        shape: shape,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? l.paper : l.muted),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? l.ink : l.surface),
        trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? l.ink : l.ruleStrong),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? l.ink : Colors.transparent),
        checkColor: WidgetStatePropertyAll(l.paper),
        side: BorderSide(color: l.ruleStrong, width: 1.5),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(2))),
      ),
      radioTheme: RadioThemeData(fillColor: WidgetStatePropertyAll(l.ink)),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: l.ink, linearTrackColor: l.rule, circularTrackColor: l.rule),
      sliderTheme: SliderThemeData(activeTrackColor: l.ink, thumbColor: l.ink, inactiveTrackColor: l.rule),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(shape),
          side: WidgetStatePropertyAll(BorderSide(color: l.ruleStrong)),
          backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? l.ink : Colors.transparent),
          foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? l.paper : l.ink),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: l.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: const BorderRadius.all(Radius.circular(6)), side: BorderSide(color: l.rule)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: l.ink, borderRadius: radius),
        textStyle: TextStyle(color: l.paper, fontSize: 12),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        },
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
