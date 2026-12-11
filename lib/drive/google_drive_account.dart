// Google account connection for storing FamilyVault data in the user's own
// Drive. Asks only for `drive.file`: the app can see the files it created and
// nothing else in the user's Drive. Google rates this scope non-sensitive, so
// the app needs no paid security assessment.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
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
  static const _tokenKey = 'google_drive_web_token';
  static const _tokenExpiryKey = 'google_drive_web_token_expiry';

  bool _initialized = false;
  String? _token;
  DateTime? _tokenExpiry;
  String? email;

  bool get isConnected => email != null;

  /// Set when the last call needed the user to connect again. On the web,
  /// Google's access tokens last an hour and a new one can only be fetched
  /// right after a tap or click (it opens a small Google window that closes
  /// by itself), so a background sync after an hour waits for one tap.
  bool needsReconnect = false;

  /// When the user last tapped or clicked anywhere in the app (web only).
  DateTime? _lastTap;

  late final DriveClient drive = DriveClient(accessToken, onUnauthorized: _dropToken);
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

  /// Restores a previous connection without showing anything. On the web
  /// this also brings back a token that is still valid, so reloading the page
  /// does not ask to reconnect.
  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    email = prefs.getString(_emailKey);
    if (kIsWeb && _token == null && email != null) {
      final t = prefs.getString(_tokenKey);
      final exp = DateTime.fromMillisecondsSinceEpoch(prefs.getInt(_tokenExpiryKey) ?? 0);
      if (t != null && exp.isAfter(DateTime.now())) {
        _token = t;
        _tokenExpiry = exp;
      }
    }
    _watchTaps();
    notifyListeners();
  }

  bool _watching = false;

  /// On the web, remembers the time of the last tap: the browser lets the
  /// app open Google's window for a fresh token only within a few seconds of
  /// one.
  void _watchTaps() {
    if (!kIsWeb || _watching) return;
    _watching = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
      if (event is PointerUpEvent) _lastTap = DateTime.now();
    });
  }

  bool get _justTapped => _lastTap != null && DateTime.now().difference(_lastTap!) < const Duration(seconds: 4);

  void _keep(GoogleSignInClientAuthorization a) {
    _token = a.accessToken;
    // Google access tokens last an hour; renew a little early.
    _tokenExpiry = DateTime.now().add(const Duration(minutes: 50));
    if (needsReconnect) {
      needsReconnect = false;
      notifyListeners();
    }
    if (kIsWeb) {
      // Kept for this browser only, so a page reload within the hour keeps
      // working. The token can reach only the files FamilyVault made.
      SharedPreferences.getInstance().then((p) {
        p.setString(_tokenKey, a.accessToken);
        p.setInt(_tokenExpiryKey, _tokenExpiry!.millisecondsSinceEpoch);
      });
    }
  }

  Future<void> _dropToken() async {
    final old = _token;
    _token = null;
    _tokenExpiry = null;
    if (old != null) {
      try {
        await _init();
        await GoogleSignIn.instance.authorizationClient.clearAuthorizationToken(accessToken: old);
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_tokenExpiryKey);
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
    await _dropToken();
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
    final client = GoogleSignIn.instance.authorizationClient;
    GoogleSignInClientAuthorization? a;
    if (kIsWeb) {
      // The web plugin can only hand back the token it already gave us, so
      // fetch a new one, which needs a recent tap to open Google's window.
      // Google remembers the consent, so the window closes by itself.
      if (_justTapped) {
        try {
          a = await client.authorizeScopes(scopes);
        } catch (_) {
          a = null; // blocked or closed window: fall through to Reconnect
        }
      }
    } else {
      // Android renews silently.
      a = await client.authorizationForScopes(scopes);
    }
    if (a == null) {
      needsReconnect = true;
      notifyListeners();
      throw const DriveException(401, 'Tap Reconnect to keep using Google Drive.');
    }
    _keep(a);
    return a.accessToken;
  }

  /// Gets a fresh token from a button press (Reconnect). Unlike [connect] it
  /// does not ask for an account again.
  Future<void> reconnect() async {
    await _init();
    _keep(await GoogleSignIn.instance.authorizationClient.authorizeScopes(scopes));
    notifyListeners();
  }
}
