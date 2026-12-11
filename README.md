# FamilyVault

A private, encrypted vault for a family's important records: homes and land, documents and logins, money, insurance, vehicles, receipts, bills and health. You can share records with family members end to end encrypted, and a dead man's switch can hand chosen records to people you trust if you stop checking in.

**Platform:** Android first. The web build is used for testing. iOS, desktop and macOS targets exist in the Flutter project but are not supported yet.

---

## Screenshots

The app was redesigned as a "ledger": paper, ink and a single wax-seal accent, in light and dark.

| Ledger (home), light | Vault index, light |
| :---: | :---: |
| <img src="docs/screenshots/ledger/s1-ledger-light.png" width="280"/> | <img src="docs/screenshots/ledger/s3-vault-light.png" width="280"/> |

| Dead man's switch, dark | Desktop / web, dark |
| :---: | :---: |
| <img src="docs/screenshots/ledger/s4-switch-dark.png" width="280"/> | <img src="docs/screenshots/ledger/s6-desktop-dark.png" width="420"/> |

---

## Where your data lives

- **Your vault stays on your device.** Every record is stored encrypted on the phone (or in the browser for the web build). There is no FamilyVault cloud and no account is needed to use the vault.
- **Sharing and the dead man's switch are optional.** When you turn them on, the app talks to a Supabase server that *you* host. It only ever uploads records that are already encrypted on your device, so the server stores ciphertext it cannot read.
- **What the server does see:** the email addresses you sign in and invite with, who is in your family, who a record is shared with, a record's type, and when you last checked in. It never sees record contents or your passphrases.
- **Some lookups use public web services.** Address search, map tiles, VIN decoding, exchange rates and the optional valuations send the address, VIN or currency you look up to those services (listed below). Nothing else from the vault is sent.
- **Photos and settings are encrypted too.** Photos you attach (documents, receipts, policies) are saved on the device as AES-256-GCM encrypted files under the vault key, and only decrypted in memory to show them. When you remove a photo its file is deleted. The dead man's switch settings, family cards and the list of what you shared through Google Drive are encrypted the same way. Plain photos and settings saved by older versions are encrypted automatically the next time you unlock, and the plain copies in the app's folders are deleted. On the web build photos are kept inside the encrypted vault itself.

---

## Features

### Security
- **Real encryption.** Records are encrypted with **AES-256-GCM** under a random vault key. That key is protected by your passphrase through **Argon2id** (19 MiB, 2 passes).
- **Passphrase lock with lockout.** After 5 wrong passphrases the app waits 30 seconds, doubling each time up to 1 hour.
- **Upgrade from old PIN vaults.** Vaults from older versions that used a 4–6 digit PIN are re-encrypted on first unlock.
- **Encrypted backups.** Backups to your own Google Drive hold all records *and* attached photos, encrypted with AES-256-GCM under the vault key, and open on a new phone with your passphrase or your printed recovery code. You can also export a `.fvbackup` file under its own password.
- **Easy unlock.** Fingerprint or face every day on Android; the passphrase only at setup and as a fallback; a printable recovery code if you ever forget it.
- **Your own Google Drive, no server.** Connect Google Drive to keep encrypted backups, family sharing and the dead man's switch in your own Drive. See [docs/GOOGLE_DRIVE.md](docs/GOOGLE_DRIVE.md).
- **Starts empty.** No sample data, no tracking, no API keys in the code.

### What you can keep in the vault
- **Documents & logins:** IDs, deeds, legal papers, passwords, cards, Wi-Fi, notes and emergency info, with photo attachments.
- **Homes & land:** address search with autocomplete, an interactive OpenStreetMap map where you can drop a pin, building size lookup, tax dates, a one-tap Zillow lookup, and optional live values from RentCast.
- **Money:** bank, investment, retirement and loan accounts with a net worth view, assets vs. debts, multiple currencies with live exchange rates, and a privacy toggle that hides the totals.
- **Policies:** life insurance / LIC, health, auto and home, with nominee or beneficiary, agent contact, premium cycle, policy and claim photos, and claim status.
- **Vehicles:** free VIN decoding (NHTSA), registration and insurance dates, oil change and service logs, and optional live market prices from MarketCheck with an offline estimate as fallback.
- **Receipts & warranties:** receipt photos, serial numbers and warranty countdowns.
- **Bills:** recurring bills and subscriptions with due days, auto-pay status, and monthly and yearly totals.
- **Health:** blood groups, allergies, medications, vaccines and doctors for each family member.
- **Home upkeep:** recurring tasks like filters and smoke alarm batteries, with one-tap "done".
- **Emergency card:** who to call and key medical alerts, one tap to copy.

### Tools
- **Everything that expires:** one timeline of renewals and expiries across the vault, soonest first.
- **Import from a sheet:** pull rows from a Google Sheets link or paste CSV, and export the vault as CSV for Sheets or Excel.
- **Import passwords** from Chrome / Google, Bitwarden (.csv or unencrypted .json), 1Password (.csv), LastPass (.csv), Firefox, Safari and Edge. The app recognises the file, brings 2-step keys across so codes keep working, keeps secure notes and cards as notes and cards, skips what is already in the vault, and offers to update passwords that changed. Encrypted Bitwarden exports are refused with a clear message. Everything happens on the device.
- **Sync devices** through your own Google Drive: use FamilyVault on several phones. Each phone keeps its own encrypted vault; a single extra file, sealed with a sync passphrase (Argon2id + AES-256-GCM) that never leaves your phones, is all Google holds. Changes merge record by record, the newest edit wins, deletions travel (and expire after 90 days), and photos and scans come along. Bank links, API keys and the dead man's switch setup stay on the phone that made them. Nothing is sent anywhere but your Drive.
- **Password health:** flags weak, reused, very common and year-old passwords, and gives the vault a score. It uses a list built into the app and checks everything on the device, so no password or hash is ever sent anywhere.
- **2-step codes:** save a site's setup key (or otpauth:// link) on a login and the app shows the live 6-digit code with a countdown. Codes are made on the device (RFC 6238, SHA-1/256/512), no network.
- **Autofill (Android 8+):** turn on FamilyVault as the autofill service and tap "Fill from FamilyVault" on a login form. You unlock the vault first and pick one login; nothing is cached outside the encrypted vault. Not yet tried on a real phone.
- **Scan to PDF:** Add > "Scan pages to a PDF". Photograph each page, and the app joins them into one PDF (the photos are embedded as they are, camera rotation fixed) that is encrypted in the vault and included in backups. You can save a copy out to open in any PDF viewer. Built with no outside library or service.
- **Expiry dates from text:** a detector finds the expiry or renewal date in text (passport, licence, card MM/YY, passport machine-readable zone) and skips birth and issue dates. On Android the page text is read on the phone by Google ML Kit's bundled Latin model (no upload; the photo is written to a temp file only while it is read, then deleted), and the date is suggested for you to check. Elsewhere you type or pick the date.
- **If something happens:** a readiness check (will saved, IDs, insurance, accounts, emergency card, someone able to open the vault, funeral wishes), 22 questions a family would need answered (who to call, where the will and keys are, bills that must not lapse, wishes, online accounts), and fill-in drafts: letter to family, note to the executor, funeral wishes, online-account instructions, plus a will outline and a power of attorney outline to take to a lawyer. Drafts pull from your answers, show blanks as `[__________]`, and can be saved in the vault, copied or saved as a file. The will and power of attorney drafts say plainly that they are not valid until a lawyer checks and you sign them properly; this is not legal advice.
- **Password generator** for strong random passwords.
- **Profiles on this device:** switch whose view you see. This is local only. For real sharing, use Family below.

### Family sharing (optional)
- Sign in with an emailed 6-digit code, create a family and invite people by email.
- Each person gets their own key pair (X25519). On a server their private key is backed up under a separate **sharing passphrase**; with Google Drive it is protected by the vault key, so no extra passphrase is needed.
- Shared records are encrypted with AES-256-GCM, and the record key is sealed separately for each person you share with. The server stores only ciphertext.
- Share documents & logins and properties today. Shared records appear read-only under "Shared with me".
- Details: [docs/SHARING.md](docs/SHARING.md).

### Dead man's switch (optional)
- Check in regularly by pressing the wax seal. The defaults are every **30 days**, with reminders **3 days and 1 day** before, then a **7-day grace period** with daily reminders. You can change the check-in interval (7 to 180 days) and the grace period (1 to 30 days).
- Choose who receives what. The app seals a separate encrypted package for each recipient and stores it on your server ahead of time.
- If you miss the check-in and the grace period, a scheduled job on your server releases each package to its recipient, who decrypts it on their own device. The server never sees the contents.
- **Emergency access on request:** besides the check-in timer, a trusted person can ask for their package now. You are told at once and have 1 to 30 days (7 by default) to say no, or you can approve early. If you do not answer, they get it when the wait ends. After a "no" they cannot ask again for 30 days. Needs a FamilyVault server (run `supabase/migrations/20261211000000_emergency_access.sql` and schedule `dms_emergency_evaluate()` with pg_cron); it is not available through Google Drive.
- Details: [docs/dead-mans-switch.md](docs/dead-mans-switch.md).

### Design
- The **Ledger** design: Newsreader, IBM Plex and Caveat fonts (bundled, no font CDN), quiet motion that respects the system's reduce-motion setting.
- Five places in the navigation: **Ledger** (home), **Vault**, **Family**, **Switch** and **More**. On wide screens (840 px and up) they move to a sidebar.
- **Light and dark themes,** switched from More, and remembered between launches.

---

## External services

All of these work without keys unless marked optional. Optional keys are entered in Settings and stored encrypted in the vault.

| Use | Service |
| --- | --- |
| Address search | ArcGIS World Geocoder, Komoot Photon, OpenStreetMap Nominatim |
| Map tiles and building size | OpenStreetMap, Overpass API |
| VIN decoding and vehicle models | NHTSA vPIC |
| Exchange rates | open.er-api.com |
| Home values (optional key) | RentCast |
| Vehicle prices (optional key) | MarketCheck |
| Sheet import | Google Sheets public CSV export |
| Sharing and dead man's switch (optional) | Your own Supabase server |

---

## Build and run

### Android
```bash
flutter pub get
flutter build apk --release
```
Output: `build/app/outputs/flutter-apk/app-release.apk`. GitHub Actions (`.github/workflows/build-all.yml`) runs the tests and builds the APK on every push.

### Web (for testing)
```bash
flutter run -d web-server --web-hostname=0.0.0.0 --web-port=8080
```

### With sharing and the dead man's switch
1. Host Supabase yourself (or use supabase.com) and apply the migrations in `supabase/migrations/`. The switch also needs `pg_cron` to run `dms_evaluate()` on a schedule.
2. Copy `config/supabase.example.json` to `config/supabase.local.json` and fill in your server address and anon key. That file is git-ignored; never commit it, and never put the service role key in it.
3. Run with `scripts/run_with_supabase.sh -d <device>` (macOS/Linux), `.\scripts\run_with_supabase.ps1` (Windows), or `flutter run --dart-define-from-file=config/supabase.local.json`.

Without that config the app works fully offline and the Family screen says sharing isn't set up. Full setup: [docs/SHARING.md](docs/SHARING.md).

### Tests
```bash
flutter test                         # app tests (crypto, storage, sharing, switch)
supabase/tests/run_rls_tests.sh      # database access rules, against a local Postgres
```
