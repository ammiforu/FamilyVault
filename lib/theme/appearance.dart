import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Light, dark or follow-the-phone. One app-wide value, saved on the device.
class Appearance extends ValueNotifier<ThemeMode> {
  Appearance._() : super(ThemeMode.system);
  static final instance = Appearance._();

  static const _key = 'theme_mode';
  static const _legacyKey = 'theme_is_dark';

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    if (saved != null) {
      value = ThemeMode.values.firstWhere((m) => m.name == saved, orElse: () => ThemeMode.system);
    } else if (prefs.containsKey(_legacyKey)) {
      // Older builds only stored dark on/off.
      value = (prefs.getBool(_legacyKey) ?? true) ? ThemeMode.dark : ThemeMode.light;
    }
  }

  Future<void> set(ThemeMode mode) async {
    value = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, mode.name);
  }

  /// Whether the app is showing dark right now, resolving "system".
  bool isDark(BuildContext context) => switch (value) {
        ThemeMode.dark => true,
        ThemeMode.light => false,
        ThemeMode.system => MediaQuery.platformBrightnessOf(context) == Brightness.dark,
      };

  /// Flip between light and dark from whatever is showing now.
  Future<void> toggle(BuildContext context) => set(isDark(context) ? ThemeMode.light : ThemeMode.dark);
}

/// System / Light / Dark segmented control.
class AppearancePicker extends StatelessWidget {
  const AppearancePicker({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: Appearance.instance,
      builder: (context, mode, _) => SegmentedButton<ThemeMode>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: ThemeMode.system, label: Text('Phone'), icon: Icon(Icons.brightness_auto_outlined, size: 18)),
          ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode_outlined, size: 18)),
          ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode_outlined, size: 18)),
        ],
        selected: {mode},
        onSelectionChanged: (s) => Appearance.instance.set(s.first),
      ),
    );
  }
}

/// Extra text size on top of the phone's own setting: normal, large, larger.
class TextSize extends ValueNotifier<double> {
  TextSize._() : super(1.0);
  static final instance = TextSize._();

  static const _key = 'text_scale';
  static const choices = <(double, String)>[(1.0, 'Normal'), (1.15, 'Large'), (1.3, 'Larger')];

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getDouble(_key);
    if (saved != null && choices.any((c) => c.$1 == saved)) value = saved;
  }

  Future<void> set(double scale) async {
    value = scale;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_key, scale);
  }

  /// Wraps the app so every Text gets the chosen size, multiplied with the
  /// phone's accessibility size and capped so layouts stay usable.
  static Widget apply(BuildContext context, Widget? child) {
    return ValueListenableBuilder<double>(
      valueListenable: instance,
      builder: (context, scale, _) {
        final mq = MediaQuery.of(context);
        final phone = mq.textScaler.scale(1.0);
        final total = (phone * scale).clamp(0.8, 2.0);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(total)),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}

/// Normal / Large / Larger segmented control, with a live sample line.
class TextSizePicker extends StatelessWidget {
  const TextSizePicker({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: TextSize.instance,
      builder: (context, scale, _) => SegmentedButton<double>(
        key: const Key('text_size_picker'),
        showSelectedIcon: false,
        segments: [
          for (final (i, c) in TextSize.choices.indexed)
            ButtonSegment(
              value: c.$1,
              label: Text(c.$2),
              icon: Icon(Icons.format_size, size: 14.0 + i * 3),
            ),
        ],
        selected: {scale},
        onSelectionChanged: (s) => TextSize.instance.set(s.first),
      ),
    );
  }
}
