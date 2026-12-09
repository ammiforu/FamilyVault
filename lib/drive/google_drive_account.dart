// Google account connection for storing FamilyVault data in the user's own
// Drive. Asks only for `drive.file`: the app can see the files it created and
// nothing else in the user's Drive. Google rates this scope non-sensitive, so
// the app needs no paid security assessment.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'drive_client.dart';
import 'drive_files.dart';
import 'drive_sharing.dart';
import 'drive_vault.dart';
import 'family_cards.dart';

class GoogleDriveConfig {
  /// OAuth client id of type "Web application". The web build signs in with
  /// it; Android passes it as the server client id, and also needs an Android
  /// OAuth client for its package name and signing key (docs/GOOGLE_DRIVE.md).
  static const webClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  static bool get isSet => webClientId.isNotEmpty;
}

class GoogleDriveAccount extends ChangeNotifier {
  GoogleDriveAccount._();
  static final GoogleDriveAccount instance = GoogleDriveAccount._();

  static const scopes = <String>['https://www.googleapis.com/auth/drive.file'];
  static const _emailKey = 'google_drive_email';

  bool _initialized = false;
  String? _token;
  DateTime? _tokenExpiry;
  String? email;

  bool get isConnected => email != null;

  /// Set when the last call needed the user to connect again (web tokens last
  /// one hour and can't be refreshed silently).
  bool needsReconnect = false;

  late final DriveClient drive = DriveClient(accessToken);
  late final DriveVault vault = DriveVault(drive);

  /// This person's sharing key, kept encrypted in their Drive.
  late final DriveIdentity identity = DriveIdentity(vault);

  /// Sharing single records with people whose family card you have.
  late final DriveSharingService sharing = DriveSharingService(
    vault: vault,
    myEmail: () => email ?? '',
    publicDownload: PublicDriveReader(token: accessToken).download,
  );

  Future<void> _init() async {
    if (_initialized) return;
    const id = GoogleDriveConfig.webClientId;
    await GoogleSignIn.instance.initialize(
      clientId: kIsWeb ? id : null,
      serverClientId: kIsWeb ? null : id,
    );
    _initialized = true;
  }

  /// Restores a previous connection without showing anything.
  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    email = prefs.getString(_emailKey);
    notifyListeners();
  }

  void _keep(GoogleSignInClientAuthorization a) {
    _token = a.accessToken;
    // Google access tokens last an hour; renew a little early.
    _tokenExpiry = DateTime.now().add(const Duration(minutes: 50));
    needsReconnect = false;
  }

  /// Must be called from a button press: shows Google's consent screen.
  Future<String> connect() async {
    if (!GoogleDriveConfig.isSet) {
      throw StateError('Google Drive is not set up in this build (GOOGLE_WEB_CLIENT_ID is missing).');
    }
    await _init();
    _keep(await GoogleSignIn.instance.authorizationClient.authorizeScopes(scopes));
    final address = await drive.accountEmail();
    email = address;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_emailKey, address);
    await vault.rootFolder();
    notifyListeners();
    return address;
  }

  Future<void> disconnect() async {
    try {
      await _init();
      await GoogleSignIn.instance.disconnect();
    } catch (_) {
      // Already disconnected, or never initialized on this run.
    }
    _token = null;
    _tokenExpiry = null;
    email = null;
    identity.lock();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_emailKey);
    notifyListeners();
  }

  /// A current access token, renewed silently where the platform allows.
  Future<String> accessToken() async {
    if (_token != null && _tokenExpiry != null && DateTime.now().isBefore(_tokenExpiry!)) {
      return _token!;
    }
    await _init();
    final a = await GoogleSignIn.instance.authorizationClient.authorizationForScopes(scopes);
    if (a == null) {
      needsReconnect = true;
      notifyListeners();
      throw const DriveException(401, 'Connect Google Drive again to continue.');
    }
    _keep(a);
    return a.accessToken;
  }
}
