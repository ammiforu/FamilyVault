import 'package:flutter/material.dart';

import '../dead_mans_switch/vault_records_adapter.dart';
import '../screens/family_sharing_screen.dart';
import '../sharing/shareables.dart';
import '../sharing/sharing_crypto.dart' show SharingIdentity;
import '../sharing/sharing_service.dart' show SharedPayload;
import '../theme/app_theme.dart';
import 'cloud_backend.dart';
import 'cloud_storage_screen.dart';
import 'drive_sharing.dart';
import 'family_cards.dart';
import 'family_cards_screen.dart';
import 'google_drive_account.dart';
import 'passphrase_dialog.dart';

/// The Family tab: Google Drive sharing or the server's Family Sharing,
/// whichever the user chose.
class FamilyTab extends StatefulWidget {
  const FamilyTab({super.key});

  @override
  State<FamilyTab> createState() => _FamilyTabState();
}

class _FamilyTabState extends State<FamilyTab> {
  CloudBackend? _backend;

  @override
  void initState() {
    super.initState();
    CloudBackendSetting.load().then((b) {
      if (mounted) setState(() => _backend = b);
    });
  }

  @override
  Widget build(BuildContext context) => switch (_backend) {
        null => const Scaffold(body: Center(child: CircularProgressIndicator())),
        CloudBackend.googleDrive => const DriveFamilyScreen(),
        CloudBackend.familyVaultServer => const FamilySharingScreen(),
      };
}

/// Family sharing through Google Drive: family cards, records shared with
/// me, records I share.
class DriveFamilyScreen extends StatefulWidget {
  const DriveFamilyScreen({super.key});

  @override
  State<DriveFamilyScreen> createState() => _DriveFamilyScreenState();
}

class _DriveFamilyScreenState extends State<DriveFamilyScreen> {
  final _account = GoogleDriveAccount.instance;
  bool _busy = false;
  String? _error;
  List<FamilyCard> _cards = [];
  List<DriveSharedRecord>? _withMe;
  List<String> _notes = [];
  List<({String title, String type, String localId, Set<String> emails})> _byMe = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _account.restore();
      _cards = await FamilyCardStore().all();
      _byMe = await _account.sharing.sharedByMe();
      SharingIdentity? me = _account.identity.unlocked;
      if (_account.isConnected && me == null) {
        try {
          me = await _account.identity.unlock(); // opens by itself with the vault
        } catch (_) {
          // Old passphrase key or another vault's key: the Unlock button handles it.
        }
      }
      if (_account.isConnected && me != null) {
        final r = await _account.sharing.sharedWithMe(me);
        _withMe = r.records;
        _notes = [
          for (final c in r.missingIndex)
            '${c.name.isEmpty ? c.email : c.name} has an older card. Ask them to send it again to see what they share.',
          if (r.failed.isNotEmpty) 'Could not reach the shares of ${r.failed.join(', ')}.',
        ];
      }
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _unlock() async {
    if (!await _account.identity.exists()) {
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FamilyCardsScreen()));
      return _load();
    }
    if (!mounted) return;
    try {
      await openSharingKey(context, _account.identity);
    } catch (e) {
      setState(() => _error = '$e');
      return;
    }
    await _load();
  }

  String _nameFor(String email) {
    for (final c in _cards) {
      if (c.email == email) return c.name.isEmpty ? c.email : c.name;
    }
    return email;
  }

  void _showRecord(DriveSharedRecord r) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        builder: (_, scroll) => ListView(controller: scroll, padding: const EdgeInsets.all(20), children: [
          Text(r.payload.title, style: Theme.of(ctx).textTheme.titleLarge),
          Text('Shared by ${r.from.name.isEmpty ? r.from.email : r.from.name} (read only)'),
          const SizedBox(height: 12),
          for (final (label, value) in Shareables.displayRows(r.payload))
            ListTile(dense: true, title: Text(label), subtitle: SelectableText(value)),
        ]),
      ),
    );
  }

  Future<SharedPayload?> _pickLocalRecord() {
    final all = Shareables.allLocal();
    return showModalBottomSheet<SharedPayload>(
      context: context,
      builder: (ctx) => ListView(children: [
        const ListTile(title: Text('Pick a record to share')),
        if (all.isEmpty) const ListTile(title: Text('Add a vault item or property first.')),
        for (final p in all)
          ListTile(
            title: Text(p.title),
            subtitle: Text(Shareables.typeLabel(p.type)),
            onTap: () => Navigator.of(ctx).pop(p),
          ),
      ]),
    );
  }

  Widget _section(ThemeData theme, String title) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(title, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Family'),
        actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _load)],
      ),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: TextStyle(color: context.ledger.wax)),
        if (!_account.isConnected) ...[
          const Text('Family sharing uses your Google Drive. Connect it first.'),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CloudStorageScreen()));
                await _load();
              },
              child: const Text('Connect Google Drive'),
            ),
          ),
        ] else ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.badge_outlined),
            title: Text('Family cards (${_cards.length})'),
            subtitle: const Text('Swap cards with each person you want to share with'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FamilyCardsScreen()));
              await _load();
            },
          ),
          _section(theme, 'Shared with me'),
          if (_account.identity.unlocked == null)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _unlock,
                icon: const Icon(Icons.lock_open_rounded),
                label: const Text('Open your sharing key'),
              ),
            )
          else if ((_withMe ?? []).isEmpty)
            const Text('Nothing yet.'),
          for (final r in _withMe ?? <DriveSharedRecord>[])
            Card(
              child: ListTile(
                leading: const Icon(Icons.folder_shared_outlined),
                title: Text(r.payload.title),
                subtitle: Text(
                    '${Shareables.typeLabel(r.payload.type)} from ${r.from.name.isEmpty ? r.from.email : r.from.name}'),
                onTap: () => _showRecord(r),
              ),
            ),
          for (final n in _notes) Padding(padding: const EdgeInsets.only(top: 6), child: Text(n, style: theme.textTheme.bodySmall)),
          _section(theme, 'Shared by me'),
          if (_byMe.isEmpty) const Text('Nothing yet.'),
          for (final r in _byMe)
            Card(
              child: ListTile(
                leading: const Icon(Icons.share_outlined),
                title: Text(r.title),
                subtitle: Text('${Shareables.typeLabel(r.type)} · ${r.emails.map(_nameFor).join(', ')}'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () async {
                  final local = Shareables.allLocal().where((p) => p.type == r.type && p.localId == r.localId);
                  if (local.isEmpty) {
                    setState(() => _error = 'That record is no longer on this device.');
                    return;
                  }
                  await showDriveShareSheet(context, local.first);
                  await _load();
                },
              ),
            ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            icon: const Icon(Icons.add_rounded),
            label: const Text('Share a record'),
            onPressed: () async {
              final picked = await _pickLocalRecord();
              if (picked != null && mounted) {
                await showDriveShareSheet(context, picked);
                await _load();
              }
            },
          ),
        ],
      ]),
    );
  }
}

/// Choose which family-card holders get [payload].
Future<void> showDriveShareSheet(BuildContext context, SharedPayload payload) async {
  final account = GoogleDriveAccount.instance;
  await account.restore();
  if (!context.mounted) return;
  if (!account.isConnected) {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CloudStorageScreen()));
    return;
  }
  final cards = await FamilyCardStore().all();
  final chosen = await account.sharing.recipientsOf(payload);
  final myName = VaultRecordsAdapter().ownerName;
  if (!context.mounted) return;
  String? error;
  bool saving = false;
  await showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) {
        Future<void> save(Set<String> emails) async {
          setSheet(() {
            saving = true;
            error = null;
          });
          try {
            await account.sharing.share(payload, emails, myName: myName);
            if (ctx.mounted) Navigator.of(ctx).pop();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(emails.isEmpty ? 'Stopped sharing' : 'Shared with ${emails.length} people')));
            }
          } catch (e) {
            setSheet(() {
              saving = false;
              error = '$e';
            });
          }
        }

        return ListView(shrinkWrap: true, children: [
          ListTile(
            title: Text('Share "${payload.title}"'),
            subtitle: const Text('Sealed in your Google Drive so only the people you tick can open it.'),
          ),
          if (cards.isEmpty)
            ListTile(
              title: const Text('Add family cards first.'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FamilyCardsScreen()));
              },
            ),
          for (final c in cards)
            CheckboxListTile(
              value: chosen.contains(c.email),
              title: Text(c.name.isEmpty ? c.email : c.name),
              subtitle: Text(c.email),
              onChanged: saving ? null : (v) => setSheet(() => v == true ? chosen.add(c.email) : chosen.remove(c.email)),
            ),
          if (error != null)
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error))),
          if (saving) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              TextButton(onPressed: saving ? null : () => save({}), child: const Text('Stop sharing')),
              const Spacer(),
              FilledButton(onPressed: saving ? null : () => save({...chosen}), child: const Text('Save')),
            ]),
          ),
        ]);
      },
    ),
  );
}
