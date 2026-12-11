import 'package:flutter/material.dart';

import '../sharing/sharing_crypto.dart';
import 'family_cards.dart';

/// Asks for the old, separate sharing passphrase. Only needed once, for a
/// sharing key made before it moved into the vault.
Future<String?> askOldSharingPassphrase(BuildContext context) {
  final a = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Old sharing passphrase'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text(
          'Your sharing key was made with a separate sharing passphrase. Enter it one last time. '
          'After this your vault opens the sharing key by itself.',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: a,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Sharing passphrase', border: OutlineInputBorder()),
          onSubmitted: (_) => Navigator.pop(ctx, a.text),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, a.text), child: const Text('Unlock')),
      ],
    ),
  );
}

/// Opens this person's sharing key, asking for the old passphrase once if
/// needed, and offering a new key if the old one belongs to another vault.
/// With [create], makes a key when there is none. Returns null if the user
/// cancelled or there is no key. Throws [IdentityException] on failure.
Future<SharingIdentity?> openSharingKey(BuildContext context, DriveIdentity identity, {bool create = false}) async {
  try {
    return create ? await identity.unlockOrCreate() : await identity.unlock();
  } on IdentityNeedsPassphrase {
    if (!context.mounted) return null;
    final pass = await askOldSharingPassphrase(context);
    if (pass == null || pass.isEmpty) return null;
    return identity.unlockWithOldPassphrase(pass);
  } on IdentityException catch (e) {
    if (!context.mounted || !e.message.contains('different vault')) rethrow;
    final replace = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Make a new sharing key?'),
        content: const Text(
          'The sharing key in your Google Drive was made by a different vault, so this vault cannot open it. '
          'You can make a new one. Records shared with you before stay unreadable until people share them again, '
          'and your family needs your new card.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Make a new key')),
        ],
      ),
    );
    return replace == true ? identity.replaceKey() : null;
  }
}
