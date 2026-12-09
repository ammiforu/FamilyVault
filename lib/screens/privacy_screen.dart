import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/ledger.dart';

/// Plain-language account of what stays on the phone and what leaves it.
/// Keep this in step with the code: every network call the app makes
/// should be listed here.
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final body = TextStyle(fontSize: 15, height: 1.5, color: l.ink);
    final muted = TextStyle(fontSize: 14, height: 1.5, color: l.muted);

    Widget row(String title, String note) => LedgerRow(title: title, note: note);

    return Scaffold(
      appBar: AppBar(title: const Text('What leaves your phone')),
      body: ResponsiveContent(
        maxWidth: 760,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
          children: [
            Text(
              'Your vault is encrypted on your phone. Only what you choose to share leaves it, and it stays encrypted.',
              style: TextStyle(fontFamily: AppFonts.serif, fontSize: 22, height: 1.35, color: l.ink),
            ),
            const SizedBox(height: 12),
            Text(
              'The vault file is locked with your passphrase (AES-256-GCM, key from Argon2id). Without the passphrase nobody can read it, including us.',
              style: muted,
            ),
            const SectionHead('Stays on this phone'),
            row('Everything in the vault', 'Documents, logins, homes, money, policies, vehicles, receipts, bills, health'),
            row('Your passphrase', 'Never stored and never sent anywhere'),
            row('Backups', 'Encrypted .fvbackup files, saved where you choose'),
            row('Switch timing on this phone', 'Check-in dates and settings for If I go quiet'),
            const SectionHead('Leaves only if you use Family Sharing'),
            row('Shared records', 'Encrypted on your phone first. The server sees only scrambled data.'),
            row('Your email and family membership', 'So family members can find each other and sign in'),
            const SectionHead('Leaves only if you turn on the switch'),
            row('Release packages', 'Encrypted for each trusted person before they leave your phone'),
            row('Check-in times', 'So the server knows when you have gone quiet'),
            row('Trusted people’s emails', 'Kept readable so they can be told when a release happens'),
            const SectionHead('Lookups you start yourself'),
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('These send only what you type for that lookup, never the vault.', style: muted),
            ),
            row('Address search and maps', 'ArcGIS, Photon, Nominatim and OpenStreetMap tiles'),
            row('Building size', 'Overpass (OpenStreetMap data)'),
            row('Vehicle VIN and models', 'NHTSA, the US vehicle safety agency'),
            row('Currency rates', 'open.er-api.com'),
            row('Home and car values', 'RentCast and MarketCheck, only if you add your own API keys'),
            row('Import from a sheet', 'Google Sheets, only the link you paste'),
            row('Open in Maps or Zillow', 'Opens your browser with that address'),
            const SizedBox(height: 20),
            Text('No ads, no analytics, no tracking.', style: body),
          ],
        ),
      ),
    );
  }
}
