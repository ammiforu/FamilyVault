// App-side state for the dead man's switch: holds the config, persists it,
// records check-ins, raises reminders and talks to the backend seams.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/storage_service.dart';
import 'release_builder.dart';
import 'switch_backend.dart';
import 'switch_engine.dart';
import 'switch_models.dart';

/// Where the config is saved. Swappable for tests.
abstract class SwitchConfigStore {
  Future<SwitchConfig?> load();
  Future<void> save(SwitchConfig config);
}

/// Saves the config in SharedPreferences, encrypted with the vault data key
/// (AES-256-GCM), so trusted people's names, emails and the chosen records
/// cannot be read from the phone's storage without the passphrase.
///
/// Older versions saved it as plain JSON under [legacyKey]; the first load
/// after unlock moves it into the encrypted form and deletes the plain copy.
class PrefsSwitchConfigStore implements SwitchConfigStore {
  PrefsSwitchConfigStore({VaultSealer? sealer}) : sealer = sealer ?? const StorageVaultSealer();

  static const key = 'dead_mans_switch_config_v2';
  static const legacyKey = 'dead_mans_switch_config_v1';
  static const context = 'FamilyVault/dead-mans-switch/config/v2';

  final VaultSealer sealer;

  @override
  Future<SwitchConfig?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final sealed = prefs.getString(key);
    if (sealed != null && sealed.isNotEmpty) {
      final plain = await sealer.open(sealed, context);
      if (plain == null) throw const VaultLockedException();
      return SwitchConfig.fromJson(json.decode(plain) as Map<String, dynamic>);
    }
    final legacy = prefs.getString(legacyKey);
    if (legacy == null || legacy.isEmpty) return null;
    SwitchConfig config;
    try {
      config = SwitchConfig.fromJson(json.decode(legacy) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
    await save(config); // encrypted copy first, then drop the plain one
    await prefs.remove(legacyKey);
    return config;
  }

  @override
  Future<void> save(SwitchConfig config) async {
    final sealed = await sealer.seal(json.encode(config.toJson()), context);
    if (sealed == null) throw const VaultLockedException();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, sealed);
  }
}

/// Thrown when the switch settings are read or written while the vault is
/// locked: they are encrypted with the vault key.
class VaultLockedException implements Exception {
  const VaultLockedException();
  @override
  String toString() => 'The vault is locked';
}

/// Encrypts small strings with the vault key. Returns null while locked.
abstract class VaultSealer {
  Future<String?> seal(String plain, String context);
  Future<String?> open(String sealed, String context);
}

class StorageVaultSealer implements VaultSealer {
  const StorageVaultSealer();
  @override
  Future<String?> seal(String plain, String context) => StorageService.instance.sealWithVaultKey(plain, context);
  @override
  Future<String?> open(String sealed, String context) => StorageService.instance.openWithVaultKey(sealed, context);
}

class MemorySwitchConfigStore implements SwitchConfigStore {
  SwitchConfig? saved;
  @override
  Future<SwitchConfig?> load() async => saved == null
      ? null
      : SwitchConfig.fromJson(
          json.decode(json.encode(saved!.toJson())) as Map<String, dynamic>);
  @override
  Future<void> save(SwitchConfig config) async => saved = config;
}

class SwitchController extends ChangeNotifier {
  SwitchController({
    SwitchConfigStore? store,
    this.backend = const LocalOnlyBackend(),
    this.sealer = const UnavailableSealer(),
    ReminderNotifier? notifier,
    DateTime Function()? clock,
    this.engine = const SwitchEngine(),
    this.builder = const ReleaseBuilder(),
  })  : store = store ?? PrefsSwitchConfigStore(),
        notifier = notifier ?? InAppReminderNotifier(),
        _clock = clock ?? DateTime.now;

  /// Shared instance used by the app. Swap [backend]/[sealer] once the
  /// sharing and encryption layers are ready.
  static SwitchController instance = SwitchController();

  final SwitchConfigStore store;
  SwitchBackend backend;
  ReleaseSealer sealer;
  final ReminderNotifier notifier;
  final SwitchEngine engine;
  final ReleaseBuilder builder;
  final DateTime Function() _clock;

  SwitchConfig _config = SwitchConfig();
  bool _loaded = false;
  String? lastEscrowError;

  SwitchConfig get config => _config;
  bool get isLoaded => _loaded;
  SwitchStatus get status => engine.evaluate(_config.policy, _clock());

  /// True when nothing can actually be released yet (no server or crypto).
  bool get isLocalOnly => !backend.isConnected || !sealer.isAvailable;

  Future<void> load() async {
    try {
      _config = await store.load() ?? SwitchConfig();
    } on VaultLockedException {
      return; // try again after unlock; never save over the real settings
    } on VaultCryptoException {
      // Sealed by a vault that no longer exists (for example after a reset).
      _config = SwitchConfig();
    }
    _loaded = true;
    notifyListeners();
  }

  /// Drops the settings from memory when the vault locks. [load] reads them
  /// again after the next unlock.
  void unload() {
    _config = SwitchConfig();
    _loaded = false;
    lastEscrowError = null;
    notifyListeners();
  }

  Future<void> _persist() async {
    if (!_loaded) return; // settings not read yet (vault locked): don't overwrite them
    await store.save(_config);
    notifyListeners();
  }

  /// Saves edits made directly to [config] (contacts, rules, timing).
  Future<void> saveChanges() async {
    await _persist();
    if (_config.policy.enabled) await _pushToServer();
  }

  /// Turns the switch on, starting a fresh check-in cycle. Returns problems
  /// that block arming (empty list = armed).
  Future<List<String>> arm({List<ReleasableRecord>? records, String? ownerName}) async {
    final problems = _config.validate();
    if (problems.isNotEmpty) return problems;
    final p = _config.policy;
    p
      ..enabled = true
      ..triggeredAt = null
      ..releasedAt = null
      ..lastCheckIn = _clock();
    _config.sentReminderKeys.clear();
    await _persist();
    if (await _pushToServer()) await _reportCheckIn(p.lastCheckIn!);
    if (records != null) await escrow(records, ownerName ?? '');
    return const [];
  }

  Future<void> disarm() async {
    _config.policy
      ..enabled = false
      ..triggeredAt = null;
    _config.sentReminderKeys.clear();
    await _persist();
    if (await _pushToServer()) {
      try {
        await backend.clearEscrow();
      } catch (e) {
        lastSyncError = 'The switch is off here, but the server could not be updated yet.';
        debugPrint('Dead man\'s switch clear escrow failed: $e');
        notifyListeners();
      }
    }
  }

  /// "I'm OK." Resets the timer. Also cancels a trigger that hasn't released.
  Future<void> checkIn({List<ReleasableRecord>? records, String? ownerName}) async {
    final p = _config.policy;
    if (!p.enabled || p.releasedAt != null) return;
    final now = _clock();
    p
      ..lastCheckIn = now
      ..triggeredAt = null;
    _config.sentReminderKeys.clear();
    if (notifier is InAppReminderNotifier) {
      (notifier as InAppReminderNotifier).pending.clear();
    }
    await _persist();
    // Push the policy first: if the switch was armed before signing in, the
    // server has no row yet and the check-in alone would be rejected.
    if (await _pushToServer()) await _reportCheckIn(now);
    // Refresh escrow so recipients get the vault as it is today.
    if (records != null) await escrow(records, ownerName ?? '');
  }

  /// Last error talking to the server, shown on the switch screen.
  String? lastSyncError;

  /// Makes sure the server knows about an armed switch. Call after signing in
  /// to Family Sharing: a switch armed while signed out never reached it.
  Future<void> syncWithServer({List<ReleasableRecord>? records, String? ownerName}) async {
    if (!_loaded) await load();
    final p = _config.policy;
    if (!p.enabled || p.releasedAt != null || !backend.isConnected) return;
    if (await _pushToServer()) await _reportCheckIn(p.lastCheckIn ?? _clock());
    if (records != null) await escrow(records, ownerName ?? '');
  }

  Future<bool> _pushToServer() async {
    if (!backend.isConnected) return false;
    try {
      await backend.pushPolicy(_config.policy);
      lastSyncError = null;
      return true;
    } catch (e) {
      lastSyncError = 'Could not reach the server, your switch is only on this device for now.';
      debugPrint('Dead man\'s switch sync failed: $e');
      notifyListeners();
      return false;
    }
  }

  Future<void> _reportCheckIn(DateTime at) async {
    try {
      await backend.recordCheckIn(at);
    } catch (e) {
      lastSyncError = 'Your check-in was saved here but did not reach the server.';
      debugPrint('Dead man\'s switch check-in failed: $e');
      notifyListeners();
    }
  }

  /// Called when the owner unlocks the vault with their PIN.
  Future<void> onVaultUnlocked({List<ReleasableRecord>? records, String? ownerName}) async {
    if (!_loaded) await load();
    if (_config.policy.enabled && _config.policy.unlockCountsAsCheckIn) {
      await checkIn(records: records, ownerName: ownerName);
    } else {
      await tick();
    }
  }

  /// Sends due reminders and records a trigger. Call on app start/resume.
  /// The release itself happens on the server; see switch_backend.dart.
  Future<SwitchStatus> tick() async {
    final now = _clock();
    final p = _config.policy;
    final status = engine.evaluate(p, now);
    var changed = false;
    for (final r in engine.remindersToSend(p, now, _config.sentReminderKeys)) {
      await notifier.send(r, status);
      _config.sentReminderKeys.add(r.key);
      changed = true;
    }
    if (status.phase == SwitchPhase.triggered && p.triggeredAt == null) {
      p.triggeredAt = now;
      changed = true;
    }
    if (changed) await _persist();
    return status;
  }

  List<ReleasePackage> preview(List<ReleasableRecord> records, String ownerName) =>
      builder.build(
          config: _config, records: records, ownerName: ownerName, now: _clock());

  /// Names of trusted people the last escrow couldn't seal for.
  List<String> unreachableContacts = const [];

  /// Seals every recipient's package and escrows it on the server.
  /// No-op while local-only.
  Future<bool> escrow(List<ReleasableRecord> records, String ownerName) async {
    if (isLocalOnly) return false;
    try {
      final sealed = <SealedPackage>[];
      final unreachable = <String>[];
      for (final pkg in preview(records, ownerName)) {
        try {
          sealed.add(await sealer.seal(pkg));
        } on RecipientNotReachable catch (e) {
          unreachable.add(e.contactName);
        }
      }
      await backend.escrowPackages(sealed);
      unreachableContacts = unreachable;
      lastEscrowError = null;
      notifyListeners();
      return true;
    } catch (e) {
      lastEscrowError = 'the release packages could not be saved. They will be retried at your next check-in.';
      debugPrint('Dead man\'s switch escrow failed: $e');
      notifyListeners();
      return false;
    }
  }
}
