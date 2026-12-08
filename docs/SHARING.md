# Family accounts and sharing (v1)

FamilyVault stays local-first. Sharing is opt-in: you sign in, invite family
members by email, and choose which records each person can open. Records are
encrypted on your device before upload, so the server (Supabase) only ever
stores ciphertext, public keys and who-shares-with-whom.

## How it works

| Piece | What it is |
| --- | --- |
| Account | Supabase Auth, email one-time code. No password to remember. |
| Sharing key | An X25519 keypair made on your device. The public key goes in `profiles`. The private key is uploaded only after encryption with your **sharing passphrase** (Argon2id, 19 MiB, 2 passes), so you can restore it on a new device. |
| Shared record | AES-256-GCM with a fresh random key each time you save its sharing. The record id is bound in, so rows can't be swapped. Type and title are inside the ciphertext. |
| Who can open it | The record key is sealed for each chosen person (X25519 + HKDF-SHA256 + AES-GCM) and stored in `record_keys`. You always get a copy for your other devices. |
| Removing access | Saving with fewer people re-encrypts with a new key. Removing someone from the family deletes their keys for that family's records. Anything they already viewed could have been copied. |
| Safety codes | Each person has a 20-digit code derived from their public key. Compare codes in person or on a call to be sure the server handed out the right key. |

Row level security on every table limits rows to the people they are meant for.
Joining a family only happens through `accept_invite()`, which checks that the
signed-in email matches the invite.

Code: `lib/sharing/` (crypto, service, Supabase client), `lib/screens/family_sharing_screen.dart`.
Database: `supabase/migrations/20261208000000_family_sharing.sql`.

## Setting up Supabase

Works with supabase.com or a self-hosted Supabase.

1. Apply the migration `supabase/migrations/20261208000000_family_sharing.sql`
   (SQL editor in Studio, `supabase db push`, or `psql` into the database).
2. Email sign-in must send a **6-digit code**, not only a link. On supabase.com,
   edit Authentication > Email Templates (Magic Link and Confirm signup) to
   include `{{ .Token }}`. Self-hosted: point `GOTRUE_MAILER_TEMPLATES_MAGIC_LINK`
   and `GOTRUE_MAILER_TEMPLATES_CONFIRMATION` at HTML templates that include
   `{{ .Token }}`, and set `GOTRUE_MAILER_OTP_LENGTH=6`.
3. Copy `config/supabase.example.json` to `config/supabase.local.json` and fill
   it in. That file is git-ignored. The anon key is meant for apps; never put
   the service role key or database password in it.
   * `SUPABASE_URL`: the main HTTPS address, e.g. your Cloudflare Tunnel hostname.
   * `SUPABASE_LAN_URL` (optional): the plain-HTTP home address. The app tries
     the main address first and uses this only if the main one doesn't answer.
     Leave it out to always use HTTPS.
   * `SUPABASE_ANON_KEY`.
   Changing the server later only means editing this file and rebuilding.
4. Run the app with it:
   * Windows: `.\scripts\run_with_supabase.ps1` (desktop),
     `-Device <id>` for a phone from `flutter devices`, or `-Apk` for a release APK.
   * macOS/Linux: `scripts/run_with_supabase.sh -d <device>`.
   * Or directly: `flutter run --dart-define-from-file=config/supabase.local.json`.

   Without a config, the Family Sharing screen says sharing isn't set up and
   the rest of the app works as before.

### HTTPS and the home-network fallback

The main address should be HTTPS (Cloudflare Tunnel to the API gateway on port
8001). Only the API needs to be in the tunnel: keep Studio (port 3002) off it,
or put it behind Cloudflare Access.

The optional LAN fallback is plain HTTP, so the builds allow cleartext HTTP to
`192.168.8.141` only: Android via `res/xml/network_security_config.xml`,
iOS/macOS via `NSAllowsLocalNetworking`. Records stay end-to-end encrypted
either way, but sign-in codes and session tokens cross the Wi-Fi unencrypted
when the fallback is used. Remove `SUPABASE_LAN_URL` to turn it off.

## Using it

* Settings > Family Sharing: sign in, choose a sharing passphrase, invite people by email.
* The invited person installs the app, signs in with that email, creates their
  own passphrase, and taps **Join**.
* Share from an item's detail screen (share icon), or "Share a record" on the
  Family Sharing screen (vault items and properties for now).
* Shared records show read-only under "Shared with me".

## Tests

* `flutter test test/sharing_crypto_test.dart test/sharing_service_test.dart`
  (crypto and end-to-end flows against an in-memory server).
* `supabase/tests/run_rls_tests.sh` applies the migration to a throwaway local
  Postgres and checks the RLS rules (needs `initdb`, `pg_ctl`, `psql`; run as a non-root user).

## Known gaps in v1

* Editing a shared record locally does not push the change; open the share sheet and Save again.
* The sharing passphrase is asked each time the app starts. Once the new vault
  encryption lands, the unlocked key can be cached inside the encrypted vault.
* Attachments (photos, PDFs) are not shared yet; they are local file paths today.
* Only vault items and properties can be shared; other record types are easy to add in `lib/sharing/shareables.dart`.
* One family per owner. Members can only share into families they belong to.
* Forgetting the sharing passphrase means records shared with you must be shared again.
