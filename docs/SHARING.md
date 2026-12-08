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

1. Create a project at supabase.com (the free tier is enough).
2. Run the migration: either paste the SQL file into the SQL editor, or
   `supabase link --project-ref <ref> && supabase db push`.
3. Authentication > Providers > Email: keep it on. Under Email Templates >
   Magic Link, include `{{ .Token }}` so the email carries a 6-digit code.
4. Build the app with your project's URL and anon key:

   ```
   flutter run --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
               --dart-define=SUPABASE_ANON_KEY=<anon key>
   ```

   Without these, the Family Sharing screen just says sharing isn't set up and
   the rest of the app works as before.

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
