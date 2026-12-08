# Dead man's switch (v1)

The owner picks trusted people and what each one gets, sets how often they must
check in, and gets reminders. If they miss a check-in and the grace period runs
out, each trusted person can open the records chosen for them.

## How it works

```
last check-in ── due (+interval) ──── release (+grace) ──▶ released
     healthy   │ reminders before due │ grace: daily reminders, final warning 24h before
```

- **Check-in**: tap "I'm OK" on the switch screen. Unlocking the vault also counts (can be turned off).
- **Defaults**: check in every 30 days, 7-day grace, reminders 3 days and 1 day before. Minimum interval and grace are 1 day each so a typo can't release everything in minutes.
- **What each person gets**: whole categories (e.g. all wills and legal documents, including ones added later), plus single records, minus records held back, plus an optional personal message.
- **Preview**: "Preview what each person would receive" shows exactly what would go out if it fired now.

## Where the code is

| Piece | File |
|---|---|
| Data model (contacts, rules, policy) | `lib/dead_mans_switch/switch_models.dart` |
| Timing rules (phases, reminder schedule), pure Dart | `lib/dead_mans_switch/switch_engine.dart` |
| Builds each person's package | `lib/dead_mans_switch/release_builder.dart` |
| Plug-in points for server and encryption | `lib/dead_mans_switch/switch_backend.dart` |
| App state and persistence | `lib/dead_mans_switch/switch_controller.dart` |
| Screens | `lib/dead_mans_switch/switch_screen.dart` |
| Server job + tables (Supabase/Postgres) | `supabase/migrations/20261208010000_dead_mans_switch.sql` |
| Tests | `test/dead_mans_switch/`, `supabase/tests/dead_mans_switch_test.sql` |

Entry points: **More → Dead Man's Switch**, and **Settings → Security → Dead Man's Switch**.

## Why release happens on the server

If the owner is gone, so is their phone, so the phone can't be the thing that
releases. While the switch is on, the app encrypts each person's package with a
fresh key, wraps that key for the recipient, and stores both on the server where
the recipient can't see them yet. `dms_evaluate()` runs every 15 minutes
(pg_cron), queues reminders, and when the grace period ends marks the packages
released. The recipient then signs in and opens theirs. The server only ever
holds ciphertext. Row-level security stops the owner from faking a release and
stops anyone but the named recipient from reading a released package.

## Not live yet

Until FamilyVault accounts (Supabase) and real encryption (AES-GCM) are merged,
the app uses `LocalOnlyBackend` and `UnavailableSealer`: setup, check-ins and
in-app reminders work on the device, but nothing is sent, and the screen says so.
To go live, set `SwitchController.instance.backend` and `.sealer` to
implementations backed by the sharing service and `VaultCrypto`.

## Guesses to confirm

- Default timing (30 days / 7 days grace / reminders 3 and 1 day before).
- Unlocking the vault counts as a check-in by default.
- Release is all-at-once when the grace period ends. No "trusted verifier" who must confirm first.
- Recipients are matched by account or by the verified email they sign in with.
- The switch config is stored in SharedPreferences (names, emails, record ids, no record contents). Should move inside the encrypted vault once the new storage lands.

## Follow-ups

- Email/push worker that drains `dms_reminder_outbox` and `dms_release_notices` (e.g. a Supabase Edge Function).
- Local phone notifications for reminders when offline (`flutter_local_notifications`).
- Recipient-side "Open what was left for you" screen.
- Optional verifier step and SMS reminders.
- Attachments: records reference file paths today, so files themselves aren't in a release yet.
