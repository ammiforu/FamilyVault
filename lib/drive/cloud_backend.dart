// Which cloud the app uses for backups, family sharing and the dead man's
// switch: the user's own Google Drive, or a FamilyVault (Supabase) server.

import 'package:shared_preferences/shared_preferences.dart';

import '../dead_mans_switch/supabase_switch.dart';
import '../dead_mans_switch/switch_backend.dart';
import '../dead_mans_switch/switch_controller.dart';
import '../sharing/supabase_sharing_backend.dart';
import 'drive_switch_backend.dart';
import 'family_cards.dart';
import 'google_drive_account.dart';

enum CloudBackend { googleDrive, familyVaultServer }

class CloudBackendSetting {
  static const _key = 'cloud_backend';

  /// Google Drive unless the user picked the server, or this build was made
  /// for a server and the user hasn't chosen yet (keeps existing setups as is).
  static Future<CloudBackend> load() async {
    final prefs = await SharedPreferences.getInstance();
    return switch (prefs.getString(_key)) {
      'googleDrive' => CloudBackend.googleDrive,
      'familyVaultServer' => CloudBackend.familyVaultServer,
      _ => SupabaseConfig.isSet ? CloudBackend.familyVaultServer : CloudBackend.googleDrive,
    };
  }

  static Future<void> save(CloudBackend b) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, b.name);
  }
}

/// Points the dead man's switch at the chosen cloud. Safe to call again
/// after the user changes the setting.
Future<void> connectSwitchToCloud([SwitchController? controller]) async {
  final c = controller ?? SwitchController.instance;
  if (await CloudBackendSetting.load() == CloudBackend.familyVaultServer) {
    if (c.backend is DriveSwitchBackend) {
      c.backend = const LocalOnlyBackend();
      c.sealer = const UnavailableSealer();
    }
    await connectSwitchToServer(c);
    return;
  }
  final account = GoogleDriveAccount.instance;
  await account.restore();
  if (c.backend is DriveSwitchBackend) return;
  c.backend = DriveSwitchBackend(account.vault, isSignedIn: () => account.isConnected);
  // Each recipient's public key comes from the family card they gave the
  // owner. People without a card are listed as not reachable yet.
  final cards = FamilyCardStore();
  c.sealer = SharingReleaseSealer(
    lookup: (email) async {
      final card = await cards.byEmail(email);
      return card == null ? null : (userId: card.email, publicKey: card.publicKey);
    },
    available: () => account.isConnected,
  );
}
