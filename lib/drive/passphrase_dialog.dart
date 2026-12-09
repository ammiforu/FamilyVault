import 'package:flutter/material.dart';

/// Asks for the sharing passphrase. With [create], asks twice.
Future<String?> askSharingPassphrase(BuildContext context, {required bool create}) {
  final a = TextEditingController();
  final b = TextEditingController();
  String error = '';
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(create ? 'Choose a sharing passphrase' : 'Sharing passphrase'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            create
                ? 'It protects your sharing key, which is saved encrypted in your Google Drive. You need it on a new phone. At least 10 characters.'
                : 'Enter the passphrase you chose for your sharing key.',
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: a,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Sharing passphrase', border: OutlineInputBorder()),
          ),
          if (create) ...[
            const SizedBox(height: 10),
            TextField(
              controller: b,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Confirm', border: OutlineInputBorder()),
            ),
          ],
          if (error.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(error, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 13)),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (create && a.text.length < 10) return setState(() => error = 'Use at least 10 characters.');
              if (create && a.text != b.text) return setState(() => error = 'The passphrases do not match.');
              if (a.text.isEmpty) return;
              Navigator.pop(ctx, a.text);
            },
            child: Text(create ? 'Create key' : 'Unlock'),
          ),
        ],
      ),
    ),
  );
}
