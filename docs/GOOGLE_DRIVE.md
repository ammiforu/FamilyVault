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

### Not done yet

Packages need each recipient's public key. On Drive those will come from
family cards (QR code or link) in the next change. Until then the switch writes
its timing and check-ins to Drive, so reminders work, but no packages are
escrowed. Recipients will open packages from a new "Open what was left for
you" screen, also in the next change.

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
4. Put the web client id in `config/supabase.local.json` (or any file passed
   with `--dart-define-from-file`):
   ```json
   { "GOOGLE_WEB_CLIENT_ID": "1234-abc.apps.googleusercontent.com" }
   ```
   The client id is not a secret. Android uses it as the server client id.
5. Web development: `flutter run -d chrome --web-port 7357 --dart-define-from-file=config/supabase.local.json`.

On web, Google access tokens last one hour and can't be renewed silently; the
app then asks the user to tap Reconnect.
