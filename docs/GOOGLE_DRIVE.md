# Google Drive storage

FamilyVault can keep its cloud data in each user's own Google Drive instead of
a FamilyVault server. Nobody runs a server, and storage comes from the user's
free Google space. Everything is encrypted on the device before upload.

Choose it in **Settings > Where your data is kept**. New installs default to
Google Drive; builds that have server settings keep using the server until the
user switches.

## What goes where

```
My Drive/FamilyVault/
  backups/   familyvault-backup-<time>.fvbackup   newest 5 kept (AES-256-GCM, backup password)
  switch/    familyvault-switch.json              timing, names, emails, package file ids
             heartbeat.json                       last check-in
             release/<contact>.fvrelease          sealed per person, private until release
```

The app asks only for the `drive.file` scope, so it can see the files it
created and nothing else in the user's Drive. Google rates `drive.file` as
non-sensitive, so the app needs no yearly security assessment (unlike `drive`
or `drive.readonly`).

## Dead man's switch timer

The phone can't release anything if its owner is gone, so a short Google Apps
Script runs in the owner's own Google account
([apps_script/FamilyVaultSwitch.gs](../apps_script/FamilyVaultSwitch.gs)).
Every hour it reads the two switch files, emails the owner reminders using the
same rules as `SwitchEngine`, and when the grace period ends shares each
package with its person and emails them. It does each release once.

The owner sets it up once from **Where your data is kept**: Copy script, open
script.google.com, New project, paste, choose `install`, Run, allow access.
Because it is their own script, Google shows an "unverified app" warning;
they choose Advanced and continue. `uninstall` stops it.

As a backstop the same screen links to Google's Inactive Account Manager,
which can hand the FamilyVault folder to up to 10 people after 3 to 18 months
without activity.

Timing tests for the script: `node --test test/apps_script/switch_rules.test.js`.

## Family cards

With no server, people swap public keys directly. In **Where your data is
kept > Family cards** each person creates a sharing key once (saved in their
Drive as `FamilyVault/identity.json`, the private half encrypted under a
sharing passphrase with Argon2id), then copies their card (`FV1:...`, also
shown as a QR code) to family members, who paste it in. Both phones show a
20-digit safety code to compare, so a swapped card is caught.

The switch seals each trusted person's package to the card with the same
email. People without a card are listed as not reachable yet; adding their
card re-seals right away.

A recipient opens the file from the email (or from an Inactive Account
Manager download) on the Dead Man's Switch screen: "Someone left you records?
Open them here". Their sharing passphrase unlocks their key.

Cards can be pasted as text or scanned as a QR code with the camera
(Android uses the Play services barcode model, downloaded on first use).

## Sharing records with family

On Drive, the Family tab and every item's share button use family cards
instead of server accounts. Sharing a record writes it, sealed for one person,
into `FamilyVault/shares/<hash>.fvshare` in the sharer's Drive:

```
FamilyVault/shares/
  index.json          { sha256(email): share file id }   id is in your family card
  <hash>.fvshare      records sealed for that person (fresh AES-256-GCM key each save)
```

Both files are readable by anyone with their id (link sharing), and the share
file is also shared with the person's Google account. The `drive.file` scope
can't open other people's files, so the reading app downloads them by id with
an API key (`GOOGLE_API_KEY`, restricted to the Drive API). Anyone who got a
link would see only ciphertext, the sender's name and email, and hashed
recipient emails. Removing a person rewrites their file without the record.
Cards made before sharing existed have no index id; the Family tab says who
needs to send theirs again.

## One-time Google Cloud setup (app owner)

All free, in one Google Cloud project:

1. **APIs & Services > Library**: enable the Google Drive API.
2. **OAuth consent screen**: app name, support email, logo, a home page and a
   privacy policy page on a domain you own (e.g. maanyaventures.com). Add the
   scope `.../auth/drive.file`. Then **Publish app**: in testing mode Google
   allows only 100 test users and sign-ins expire after 7 days.
3. **Credentials > Create OAuth client ID**:
   * **Web application**. Authorized JavaScript origins: the address the web
     build is served from, plus `http://localhost:7357` for development. Copy
     its client id.
   * **Android**. Package name `com.familyvault.app.family_vault`
     and the SHA-1 of each signing key (`keytool -list -v -keystore <keystore>`,
     or `./gradlew signingReport` in `android/`).
4. **Credentials > Create credentials > API key**. Restrict it to the Google
   Drive API (and to your Android app and web address). It lets the app
   download files family members shared by link.
5. Put the web client id and API key in `config/supabase.local.json` (or any file passed
   with `--dart-define-from-file`):
   ```json
   { "GOOGLE_WEB_CLIENT_ID": "1234-abc.apps.googleusercontent.com",
     "GOOGLE_API_KEY": "AIza..." }
   ```
   Neither is a secret (both ship inside the app), but keep the key restricted.
   Android uses the web client id as the server client id.
6. Web development: `flutter run -d chrome --web-port 7357 --dart-define-from-file=config/supabase.local.json`.

On web, Google access tokens last one hour and can't be renewed silently; the
app then asks the user to tap Reconnect.
