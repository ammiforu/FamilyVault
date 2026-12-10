// Family cards: how people swap public keys when there is no server.
//
// Each person's sharing key (X25519) lives in their own Drive as
// FamilyVault/identity.json, with the private half encrypted under their
// sharing passphrase (Argon2id), so it survives a lost phone.
//
// A family card is the public half plus a name and the Google email the
// person uses. It is copied as a short text ("FV1:...") and pasted into the
// other person's app, by message, email or in person. Comparing the 20-digit
// safety code on both phones proves the card wasn't swapped on the way.

import 'dart:convert';
import 'dart:typed_data';


import '../services/sealed_prefs.dart';
import '../sharing/sharing_crypto.dart';
import 'drive_vault.dart';

class FamilyCard {
  const FamilyCard({required this.name, required this.email, required this.publicKey, this.shareIndexId});

  final String name;
  final String email;
  final Uint8List publicKey;

  /// Drive id of this person's share index, where your app looks for records
  /// they shared with you. Missing on cards made before sharing existed.
  final String? shareIndexId;

  static const prefix = 'FV1:';

  String get publicKeyBase64 => base64.encode(publicKey);

  Map<String, dynamic> toJson() => {
        'n': name,
        'e': email,
        'k': publicKeyBase64,
        if (shareIndexId != null) 'i': shareIndexId,
      };

  /// The text people copy and paste. The final '.' marks the end, so words
  /// typed after it in a message aren't mistaken for part of the card.
  String encode() => '$prefix${base64Url.encode(utf8.encode(jsonEncode(toJson()))).replaceAll('=', '')}.';

  /// Accepts the card text with any surrounding words or line breaks (as it
  /// arrives in a chat message). Throws [FormatException] when it isn't one.
  static FamilyCard decode(String text) {
    final match = RegExp(r'FV1:([A-Za-z0-9_\-]+)\.').firstMatch(text.replaceAll(RegExp(r'\s'), ''));
    if (match == null) throw const FormatException('That is not a FamilyVault family card.');
    var body = match.group(1)!;
    body = body.padRight((body.length + 3) ~/ 4 * 4, '=');
    final Map<String, dynamic> j;
    try {
      j = jsonDecode(utf8.decode(base64Url.decode(body))) as Map<String, dynamic>;
    } catch (_) {
      throw const FormatException('That family card is damaged. Ask for it again.');
    }
    final key = base64.decode(j['k'] as String? ?? '');
    final email = (j['e'] as String? ?? '').trim().toLowerCase();
    if (key.length != 32 || !email.contains('@')) {
      throw const FormatException('That family card is damaged. Ask for it again.');
    }
    final index = j['i'];
    return FamilyCard(
      name: (j['n'] as String? ?? '').trim(),
      email: email,
      publicKey: Uint8List.fromList(key),
      shareIndexId: index is String && RegExp(r'^[A-Za-z0-9_\-]{10,200}$').hasMatch(index) ? index : null,
    );
  }

  factory FamilyCard.fromJson(Map<String, dynamic> j) => FamilyCard(
        name: j['n'] as String? ?? '',
        email: j['e'] as String? ?? '',
        publicKey: Uint8List.fromList(base64.decode(j['k'] as String)),
        shareIndexId: j['i'] as String?,
      );

  Future<String> safetyCode() => SharingCrypto.safetyCode(publicKey);
}

/// Cards from other people, kept on this device, encrypted with the vault
/// key (they name family members and their emails). Plain lists saved by
/// older versions are encrypted on first read.
class FamilyCardStore {
  static const _key = 'family_cards_v2';
  static const _legacyKey = 'family_cards_v1';
  static const _context = 'FamilyVault/family-cards/v2';

  Future<List<FamilyCard>> all() async {
    final raw = await SealedPrefs.read(_key, _context, legacyKey: _legacyKey);
    if (raw == null) return [];
    return [for (final j in jsonDecode(raw) as List<dynamic>) FamilyCard.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> _save(List<FamilyCard> cards) =>
      SealedPrefs.write(_key, _context, jsonEncode([for (final c in cards) c.toJson()]));

  /// Adds a card, replacing any earlier card for the same email.
  Future<void> add(FamilyCard card) async {
    final cards = (await all()).where((c) => c.email != card.email).toList()..add(card);
    cards.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    await _save(cards);
  }

  Future<void> remove(String email) async => _save((await all()).where((c) => c.email != email).toList());

  Future<FamilyCard?> byEmail(String email) async {
    final e = email.trim().toLowerCase();
    for (final c in await all()) {
      if (c.email == e) return c;
    }
    return null;
  }
}

class IdentityException implements Exception {
  const IdentityException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// This person's own sharing key, stored encrypted in their Drive.
class DriveIdentity {
  DriveIdentity(this.vault, {SharingCrypto? crypto}) : crypto = crypto ?? SharingCrypto();

  final DriveVault vault;
  final SharingCrypto crypto;

  static const fileName = 'identity.json';

  SharingIdentity? _unlocked;
  SharingIdentity? get unlocked => _unlocked;

  Future<String?> _readBackup() async {
    final raw = await vault.readFile(await vault.rootFolder(), fileName);
    return raw == null ? null : utf8.decode(raw);
  }

  Future<bool> exists() async => await _readBackup() != null;

  /// Public key without the passphrase, or null before setup.
  Future<Uint8List?> publicKey() async {
    final backup = await _readBackup();
    if (backup == null) return null;
    final pub = (jsonDecode(backup) as Map<String, dynamic>)['pub'] as String?;
    return pub == null ? null : Uint8List.fromList(base64.decode(pub));
  }

  /// First time: makes a key and saves it encrypted with [passphrase].
  /// Later: unlocks the saved key. Throws [IdentityException] on a wrong or
  /// too short passphrase.
  Future<SharingIdentity> setUpOrUnlock(String passphrase) async {
    final backup = await _readBackup();
    if (backup != null) {
      try {
        return _unlocked = await crypto.restoreIdentity(backup, passphrase);
      } on SharingCryptoException catch (e) {
        throw IdentityException(e.message);
      }
    }
    if (passphrase.length < 10) {
      throw const IdentityException('Use a sharing passphrase of at least 10 characters.');
    }
    final id = await crypto.generateIdentity();
    final json = await crypto.backupIdentity(id, passphrase);
    await vault.writeFile(await vault.rootFolder(), fileName, Uint8List.fromList(utf8.encode(json)));
    return _unlocked = id;
  }

  void lock() => _unlocked = null;
}
