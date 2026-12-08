// Decides where the switch is in its life cycle at a given moment.
//
// Pure Dart and deterministic (time is passed in), so it is easy to test and
// the server-side job (supabase/migrations/*_dead_mans_switch.sql) follows the
// same rules.
//
// Timeline, with I = check-in interval and G = grace period:
//
//   lastCheckIn ──────────── due = lastCheckIn + I ──── releaseAt = due + G
//        │   healthy   │ reminders │      overdue (grace)       │ triggered
//                      ^ lead times before due  ^ every graceReminderEvery

import 'switch_models.dart';

enum SwitchPhase {
  /// Switch is off.
  disabled,

  /// Enabled, not yet due.
  healthy,

  /// Inside a reminder window before the due date.
  reminderWindow,

  /// Check-in missed, grace period running.
  overdue,

  /// Grace period over; records should be released.
  triggered,

  /// Release has been carried out.
  released,
}

enum ReminderKind { beforeDue, duringGrace, finalWarning }

class ReminderDue {
  /// Stable key so the same reminder is never sent twice.
  final String key;
  final ReminderKind kind;
  final DateTime scheduledFor;
  const ReminderDue(this.key, this.kind, this.scheduledFor);

  @override
  String toString() => 'ReminderDue($key, $kind, $scheduledFor)';
}

class SwitchStatus {
  final SwitchPhase phase;
  final DateTime? dueAt;
  final DateTime? releaseAt;
  final DateTime now;

  const SwitchStatus({
    required this.phase,
    required this.now,
    this.dueAt,
    this.releaseAt,
  });

  Duration? get timeUntilDue => dueAt?.difference(now);
  Duration? get timeUntilRelease => releaseAt?.difference(now);

  bool get needsAttention =>
      phase == SwitchPhase.reminderWindow ||
      phase == SwitchPhase.overdue ||
      phase == SwitchPhase.triggered;
}

class SwitchEngine {
  const SwitchEngine();

  SwitchStatus evaluate(SwitchPolicy p, DateTime now) {
    if (p.releasedAt != null) {
      return SwitchStatus(phase: SwitchPhase.released, now: now);
    }
    if (!p.enabled || p.lastCheckIn == null) {
      return SwitchStatus(phase: SwitchPhase.disabled, now: now);
    }
    final due = p.lastCheckIn!.add(p.checkInInterval);
    final releaseAt = due.add(p.gracePeriod);

    SwitchPhase phase;
    if (p.triggeredAt != null || !now.isBefore(releaseAt)) {
      phase = SwitchPhase.triggered;
    } else if (!now.isBefore(due)) {
      phase = SwitchPhase.overdue;
    } else if (_maxLead(p) > Duration.zero &&
        !now.isBefore(due.subtract(_maxLead(p)))) {
      phase = SwitchPhase.reminderWindow;
    } else {
      phase = SwitchPhase.healthy;
    }
    return SwitchStatus(phase: phase, now: now, dueAt: due, releaseAt: releaseAt);
  }

  Duration _maxLead(SwitchPolicy p) => p.reminderLeadTimes.isEmpty
      ? Duration.zero
      : p.reminderLeadTimes.reduce((a, b) => a > b ? a : b);

  /// All reminders for the current check-in cycle, in time order.
  List<ReminderDue> scheduleForCycle(SwitchPolicy p) {
    if (!p.enabled || p.lastCheckIn == null || p.releasedAt != null) return [];
    final cycle = p.lastCheckIn!.toUtc().toIso8601String();
    final due = p.lastCheckIn!.add(p.checkInInterval);
    final releaseAt = due.add(p.gracePeriod);
    final out = <ReminderDue>[];

    for (final lead in p.reminderLeadTimes) {
      if (lead <= Duration.zero || lead >= p.checkInInterval) continue;
      out.add(ReminderDue('$cycle/before/${lead.inHours}h', ReminderKind.beforeDue,
          due.subtract(lead)));
    }

    if (p.graceReminderEvery > Duration.zero) {
      var t = due;
      var i = 0;
      while (t.isBefore(releaseAt)) {
        out.add(ReminderDue('$cycle/grace/$i', ReminderKind.duringGrace, t));
        t = t.add(p.graceReminderEvery);
        i++;
      }
    }

    // Last chance, 24h before release (or at grace start if grace is shorter).
    final finalAt = releaseAt.subtract(const Duration(hours: 24));
    out.add(ReminderDue('$cycle/final', ReminderKind.finalWarning,
        finalAt.isBefore(due) ? due : finalAt));

    out.sort((a, b) => a.scheduledFor.compareTo(b.scheduledFor));
    return out;
  }

  /// Reminders that are due now and have not been sent yet. Only the most
  /// recent of each kind is returned, so a phone that was off for a week
  /// doesn't fire a burst of stale reminders.
  List<ReminderDue> remindersToSend(
      SwitchPolicy p, DateTime now, Set<String> alreadySent) {
    final status = evaluate(p, now);
    if (status.phase == SwitchPhase.triggered ||
        status.phase == SwitchPhase.released ||
        status.phase == SwitchPhase.disabled) {
      return [];
    }
    final latestByKind = <ReminderKind, ReminderDue>{};
    for (final r in scheduleForCycle(p)) {
      if (r.scheduledFor.isAfter(now)) continue;
      if (status.phase == SwitchPhase.overdue &&
          r.kind == ReminderKind.beforeDue) {
        continue;
      }
      latestByKind[r.kind] = r;
    }
    return latestByKind.values
        .where((r) => !alreadySent.contains(r.key))
        .toList()
      ..sort((a, b) => a.scheduledFor.compareTo(b.scheduledFor));
  }
}
