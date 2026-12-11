import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'storage_service.dart';

/// One reminder to schedule. Pure data so the planning can be tested.
class PlannedReminder {
  final int id;
  final DateTime when;
  final String title;
  final String body;
  const PlannedReminder(this.id, this.when, this.title, this.body);
}

/// Phone notifications before things expire: 30 days, 7 days and the day
/// before, at 9 in the morning. Android only; on web this is a no-op.
///
/// Notifications are built from the decrypted vault while it is open and
/// scheduled with the system, so they fire even when the app is closed.
/// They are marked private, so a locked phone hides their text.
class Reminders extends ValueNotifier<bool> {
  Reminders._() : super(false);
  static final instance = Reminders._();

  static const _key = 'reminders_on';
  static const leadDays = [30, 7, 1];
  static const _maxScheduled = 60;

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  Timer? _debounce;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    value = supported && (prefs.getBool(_key) ?? false);
    StorageService.onSaved = scheduleSoon;
  }

  Future<void> _init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) {
      // Fall back to UTC; times may be a few hours off but still fire.
    }
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
    _ready = true;
  }

  /// Turns reminders on or off. Turning on asks for notification permission
  /// and returns false if the person declines.
  Future<bool> setEnabled(bool on) async {
    if (!supported) return false;
    await _init();
    if (on) {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final granted = await android?.requestNotificationsPermission() ?? true;
      if (!granted) return false;
    }
    value = on;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, on);
    await reschedule();
    return true;
  }

  void scheduleSoon() {
    if (!value) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), reschedule);
  }

  /// Plans reminders from today's expiry list. Exposed for tests.
  static List<PlannedReminder> plan(
    List<({String title, String category, String subtitle, DateTime date, int daysLeft})> expiries,
    DateTime now,
  ) {
    final out = <PlannedReminder>[];
    final seen = <int>{};
    for (final e in expiries) {
      for (final lead in leadDays) {
        final day = DateTime(e.date.year, e.date.month, e.date.day).subtract(Duration(days: lead));
        final when = DateTime(day.year, day.month, day.day, 9);
        if (!when.isAfter(now)) continue;
        final phrase = lead == 1 ? 'tomorrow' : 'in $lead days';
        final id = Object.hash(e.title, e.date.millisecondsSinceEpoch, lead) & 0x7fffffff;
        if (!seen.add(id)) continue; // same item listed twice: one reminder
        out.add(PlannedReminder(
          id,
          when,
          '${e.title} is due $phrase',
          e.subtitle.isEmpty ? e.category : '${e.category} · ${e.subtitle}',
        ));
      }
    }
    out.sort((a, b) => a.when.compareTo(b.when));
    return out.take(_maxScheduled).toList();
  }

  Future<void> reschedule() async {
    if (!supported) return;
    await _init();
    await _plugin.cancelAll();
    if (!value) return;
    final planned = plan(StorageService.instance.getUnifiedExpiries(), DateTime.now());
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'expiry_reminders',
        'Expiry reminders',
        channelDescription: 'Renewals, premiums, warranties and registrations coming due',
        visibility: NotificationVisibility.private,
      ),
    );
    for (final r in planned) {
      await _plugin.zonedSchedule(
        id: r.id,
        scheduledDate: tz.TZDateTime.from(r.when, tz.local),
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: r.title,
        body: r.body,
      );
    }
  }
}
