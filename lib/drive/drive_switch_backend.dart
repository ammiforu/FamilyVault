// Runs the dead man's switch from the owner's own Google Drive.
//
// The app writes the timing and the sealed packages into the owner's
// FamilyVault/switch folder. A small Google Apps Script that the owner copies
// into their own Google account (apps_script/FamilyVaultSwitch.gs) checks it
// every hour, emails the owner reminders, and when the grace period runs out
// shares each package with its person. Nobody but the owner runs anything.
//
// The packages are sealed to each recipient's public key before upload, so
// Google, and anyone who sees the files early, gets only ciphertext.

import 'dart:convert';
import 'dart:typed_data';

import '../dead_mans_switch/switch_backend.dart';
import '../dead_mans_switch/switch_models.dart';
import 'drive_vault.dart';

class DriveSwitchBackend implements SwitchBackend {
  DriveSwitchBackend(this.vault, {required this.isSignedIn, this.ownerName = ''});

  final DriveVault vault;
  final bool Function() isSignedIn;
  String ownerName;

  static const policyFile = 'familyvault-switch.json';
  static const heartbeatFile = 'heartbeat.json';
  static const releaseExt = '.fvrelease';

  SwitchPolicy? _policy;
  List<Map<String, dynamic>> _packages = [];

  @override
  bool get isConnected => isSignedIn();

  static Uint8List _encode(Object json) => Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(json)));

  /// What the Apps Script reads. Only timing, names, emails and file ids.
  Map<String, dynamic> policyDocument(SwitchPolicy p) => {
        'format': 'familyvault-switch',
        'version': 1,
        'ownerName': ownerName,
        'enabled': p.enabled,
        'checkInIntervalHours': p.checkInInterval.inHours,
        'gracePeriodHours': p.gracePeriod.inHours,
        'reminderLeadHours': p.reminderLeadTimes.map((d) => d.inHours).toList(),
        'graceReminderEveryHours': p.graceReminderEvery.inHours,
        'lastCheckIn': p.lastCheckIn?.toUtc().toIso8601String(),
        'packages': _packages,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      };

  bool _loaded = false;

  /// Picks up the package list written by an earlier run of the app, so a
  /// policy change doesn't forget packages that are already in Drive.
  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    final raw = await vault.readFile(await vault.switchFolder(), policyFile);
    if (raw != null) {
      try {
        final j = jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
        _packages = [
          for (final p in (j['packages'] as List<dynamic>? ?? const []))
            Map<String, dynamic>.from(p as Map),
        ];
        _policy ??= SwitchPolicy.fromJson(j);
      } catch (_) {
        // A damaged file is simply rewritten.
      }
    }
    _loaded = true;
  }

  Future<void> _writePolicy() async {
    final p = _policy;
    if (p == null) return;
    await vault.writeFile(await vault.switchFolder(), policyFile, _encode(policyDocument(p)));
  }

  @override
  Future<void> pushPolicy(SwitchPolicy policy) async {
    if (!isConnected) return;
    await _ensureLoaded();
    _policy = policy;
    await _writePolicy();
  }

  @override
  Future<void> recordCheckIn(DateTime at) async {
    if (!isConnected) return;
    await _ensureLoaded();
    _policy?.lastCheckIn = at;
    await vault.writeFile(await vault.switchFolder(), heartbeatFile,
        _encode({'lastCheckIn': at.toUtc().toIso8601String()}));
  }

  @override
  Future<void> escrowPackages(List<SealedPackage> packages) async {
    if (!isConnected) return;
    await _ensureLoaded();
    final folder = await vault.releaseFolder();
    final existing = await vault.drive.list(parentId: folder, folders: false);
    final written = <Map<String, dynamic>>[];
    for (final p in packages) {
      final name = '${p.contactId}$releaseExt';
      final old = existing.where((f) => f.name == name).toList();
      final f = await vault.drive.upload(
        name: name,
        parentId: folder,
        existingId: old.isEmpty ? null : old.first.id,
        bytes: _encode({
          'format': 'familyvault-release',
          'version': 1,
          'contactId': p.contactId,
          'recipientEmail': p.recipientEmail,
          'ciphertext': p.ciphertext,
          'wrappedKey': p.wrappedKey,
        }),
        mimeType: 'application/json',
      );
      written.add({'contactId': p.contactId, 'email': p.recipientEmail, 'fileId': f.id});
    }
    // Remove packages for people no longer on the list.
    final keep = packages.map((p) => '${p.contactId}$releaseExt').toSet();
    for (final f in existing) {
      if (!keep.contains(f.name)) await vault.drive.delete(f.id);
    }
    _packages = written;
    await _writePolicy();
  }

  @override
  Future<void> clearEscrow() async {
    if (!isConnected) return;
    await _ensureLoaded();
    final folder = await vault.releaseFolder();
    for (final f in await vault.drive.list(parentId: folder, folders: false)) {
      await vault.drive.delete(f.id);
    }
    _packages = [];
    await _writePolicy();
  }
}
