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
| Server + crypto wiring | `lib/dead_mans_switch/supabase_switch.dart` |
| Tests | `test/dead_mans_switch/`, `supabase/tests/dead_mans_switch_test.sql` (run via `supabase/tests/run_rls_tests.sh`) |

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

## Going live

`lib/dead_mans_switch/supabase_switch.dart` connects the switch to the
FamilyVault server and the sharing crypto when the build has Supabase settings
(`config/supabase.local.json`). The switch becomes live once the owner signs in
to Family Sharing. Each trusted person needs a FamilyVault account in the
owner's family so their public key can be found. The screen names anyone who
can't be reached yet, and they're picked up at the next check-in after they join.
Each package is encrypted with `SharingCrypto.encryptRecord`, bound to
`dms-release:<contactId>`, and its key is sealed with `SharingCrypto.sealKeyFor`.

Before the server job runs, apply the migration and schedule `dms_evaluate()`
with pg_cron (see the end of the migration). Without a build that has Supabase
settings, the app stays local-only and says so.

## Guesses to confirm

- Default timing (30 days / 7 days grace / reminders 3 and 1 day before).
- Unlocking the vault counts as a check-in by default.
- Release is all-at-once when the grace period ends. No "trusted verifier" who must confirm first.
- Recipients are matched by account or by the verified email they sign in with.
- The switch config (names, emails, record ids, no record contents) is stored in SharedPreferences encrypted with the vault data key (AES-256-GCM, key `dead_mans_switch_config_v2`). Plain v1 configs are migrated on the first load after unlock. It can only be read while the vault is unlocked.

## Follow-ups

- Email/push worker that drains `dms_reminder_outbox` and `dms_release_notices` (e.g. a Supabase Edge Function).
- Local phone notifications for reminders when offline (`flutter_local_notifications`).
- Recipient-side "Open what was left for you" screen (decrypt with `openSealedKey` + `decryptRecord`).
- Optional verifier step and SMS reminders.
- Attachments: records reference file paths today, so files themselves aren't in a release yet.

## Emergency access on request

A second way in, next to the check-in timer. The owner turns on **Emergency access** (Switch > Emergency access) and picks how long they have to say no (1 to 30 days).

1. A trusted person opens the same screen and taps **Ask**. They only see owners who named them and turned requests on.
2. The owner is told (a row in the reminder queue, drained by the same worker as check-in reminders) and sees **Say no** and **Give access now** buttons.
3. Say no: refused, and that person cannot ask again for 30 days.
4. Give access now: that one person's package is released at once.
5. No answer: `dms_emergency_evaluate()` (run it from pg_cron every 15 minutes) releases the package when the wait ends.

Nothing about the encryption changes. The package was sealed for the recipient when the switch was armed; a request only decides when the server lets them fetch it. Server rules live in `supabase/migrations/20261211000000_emergency_access.sql`; the same rules are in `lib/dead_mans_switch/emergency_access.dart` and are tested. Not available through Google Drive, because the other person cannot write to your Drive.

The SQL has not been run against a live Supabase project here. Apply it to a test project and try a request end to end before relying on it.
