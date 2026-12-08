// Seams where the switch plugs into the server and the crypto layer.
//
// The switch can't rely on the owner's phone to release anything: if the
// owner is gone, so is the phone. So the real flow is:
//
//   1. While armed, the app seals each recipient's package with a fresh
//      content key, wraps that key for the recipient, and escrows both on the
//      server, hidden from the recipient ([SwitchBackend.escrowPackages]).
//   2. Every check-in is reported to the server ([SwitchBackend.recordCheckIn]).
//   3. A scheduled server job applies the same rules as [SwitchEngine]; when
//      the grace period runs out it marks the escrow released, and the
//      recipient can then fetch and open their package. The server never sees
//      plaintext.
//
// Until the backend (Supabase, from the family-sharing work) and the AES-GCM
// layer (from the encryption work) land, the defaults below keep everything
// on-device and refuse to produce an unencrypted package.

import 'release_builder.dart';
import 'switch_engine.dart';
import 'switch_models.dart';

/// A package encrypted for one recipient.
class SealedPackage {
  final String contactId;
  final String recipientEmail;

  /// AES-GCM ciphertext of [ReleasePackage.toJson].
  final List<int> ciphertext;

  /// Content key wrapped for the recipient (or null if the recipient has no
  /// key yet and the server must wait for them to accept an invite).
  final List<int>? wrappedKey;

  const SealedPackage({
    required this.contactId,
    required this.recipientEmail,
    required this.ciphertext,
    this.wrappedKey,
  });
}

abstract class ReleaseSealer {
  bool get isAvailable;
  Future<SealedPackage> seal(ReleasePackage package);
}

abstract class SwitchBackend {
  /// True once the owner is signed in to a server that can run the switch.
  bool get isConnected;

  Future<void> pushPolicy(SwitchPolicy policy);
  Future<void> recordCheckIn(DateTime at);

  /// Replaces everything escrowed for this owner.
  Future<void> escrowPackages(List<SealedPackage> packages);

  /// Removes escrowed packages (switch turned off).
  Future<void> clearEscrow();
}

abstract class ReminderNotifier {
  Future<void> send(ReminderDue reminder, SwitchStatus status);
}

/// Default until the server exists: nothing leaves the device.
class LocalOnlyBackend implements SwitchBackend {
  const LocalOnlyBackend();
  @override
  bool get isConnected => false;
  @override
  Future<void> pushPolicy(SwitchPolicy policy) async {}
  @override
  Future<void> recordCheckIn(DateTime at) async {}
  @override
  Future<void> escrowPackages(List<SealedPackage> packages) async {}
  @override
  Future<void> clearEscrow() async {}
}

/// Default until real encryption exists. Refuses rather than leaking.
class UnavailableSealer implements ReleaseSealer {
  const UnavailableSealer();
  @override
  bool get isAvailable => false;
  @override
  Future<SealedPackage> seal(ReleasePackage package) =>
      throw StateError('Release encryption is not set up yet.');
}

/// Keeps reminders in memory for the app to show as a banner.
class InAppReminderNotifier implements ReminderNotifier {
  final List<ReminderDue> pending = [];
  @override
  Future<void> send(ReminderDue reminder, SwitchStatus status) async {
    pending.add(reminder);
  }
}
