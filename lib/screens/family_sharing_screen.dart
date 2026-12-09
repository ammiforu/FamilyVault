import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../dead_mans_switch/switch_controller.dart';
import '../dead_mans_switch/vault_records_adapter.dart';
import '../sharing/friendly_error.dart';
import '../drive/cloud_backend.dart';
import '../drive/drive_family_screen.dart' show showDriveShareSheet;
import '../sharing/shareables.dart';
import '../sharing/sharing_backend.dart';
import '../sharing/sharing_crypto.dart';
import '../sharing/sharing_service.dart';
import '../sharing/supabase_sharing_backend.dart';

/// Sign in, unlock the sharing key, manage family members and invites, and
/// see records shared with you.
class FamilySharingScreen extends StatefulWidget {
  const FamilySharingScreen({super.key});

  @override
  State<FamilySharingScreen> createState() => _FamilySharingScreenState();
}

class _FamilySharingScreenState extends State<FamilySharingScreen> {
  final _svc = sharingService;
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _passphrase = TextEditingController();
  final _name = TextEditingController();
  final _inviteEmail = TextEditingController();

  bool _busy = false;
  bool _codeSent = false;
  bool? _hasKeys;
  String? _error;

  RemoteFamily? _family;
  List<RemoteMember> _members = [];
  /// Families you joined by invite, each with its members.
  List<(RemoteFamily, List<RemoteMember>)> _joined = [];
  List<RemoteInvite> _sentInvites = [];
  List<RemoteInvite> _myInvites = [];
  List<SharedRecordView> _sharedWithMe = [];
  List<SharedRecordView> _sharedByMe = [];
  String _mySafetyCode = '';

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    await SupabaseConfig.ensureInitialized();
    if (_svc.user != null) await _run(() async => _hasKeys = await _svc.hasKeys());
    if (_svc.isUnlocked) await _refresh();
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function() body) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await body();
    } catch (e) {
      _error = friendlyError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() => _run(() async {
        _family = await _svc.ensureMyFamily();
        _members = await _svc.backend.familyMembers(_family!.id);
        final me = _svc.user!.id;
        _joined = [
          for (final f in await _svc.backend.myFamilies())
            if (f.ownerId != me) (f, await _svc.backend.familyMembers(f.id)),
        ];
        _sentInvites = await _svc.backend.invitesSentFor(_family!.id);
        _myInvites = await _svc.backend.invitesForMe();
        _sharedWithMe = await _svc.sharedWithMe();
        _sharedByMe = await _svc.sharedByMe();
        _mySafetyCode = await _svc.mySafetyCode();
      });

  // ------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Family sharing'),
        actions: [
          if (_svc.isUnlocked) IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _refresh),
          if (_svc.user != null)
            IconButton(
              tooltip: 'Sign out',
              icon: const Icon(Icons.logout_rounded),
              onPressed: () => _run(() async {
                _svc.lock();
                await _svc.backend.signOut();
                _codeSent = false;
                _hasKeys = null;
                _code.clear();
                _email.clear();
              }),
            ),
        ],
      ),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            ..._body(context),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(BuildContext context) {
    if (!SupabaseConfig.isSet) {
      return const [
        Text('Sharing is not set up in this build.'),
        SizedBox(height: 8),
        Text('Build the app with --dart-define=SUPABASE_URL=... and '
            '--dart-define=SUPABASE_ANON_KEY=... (see docs/SHARING.md).'),
      ];
    }
    if (_svc.user == null) return _signIn();
    if (!_svc.isUnlocked) return _unlock();
    return _unlocked(context);
  }

  List<Widget> _signIn() => [
        const Text('Sign in with your email to share records with your family. '
            'Everything you share is encrypted on this device before it is uploaded.'),
        const SizedBox(height: 16),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Email'),
        ),
        if (_codeSent) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Code from the email'),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => _run(() async {
            if (!_codeSent) {
              await _svc.backend.sendSignInCode(_email.text);
              _codeSent = true;
            } else {
              await _svc.backend.verifySignInCode(_email.text, _code.text);
              _hasKeys = await _svc.hasKeys();
            }
          }),
          child: Text(_codeSent ? 'Sign in' : 'Email me a code'),
        ),
        if (_codeSent)
          TextButton(
            onPressed: () => setState(() {
              _codeSent = false;
              _code.clear();
              _error = null;
            }),
            child: const Text('Use a different email or get a new code'),
          ),
      ];

  List<Widget> _unlock() {
    final firstTime = _hasKeys == false;
    return [
      Text(firstTime
          ? 'Choose a sharing passphrase. It protects your sharing key and is needed on each new device. '
              'If you forget it, records shared with you cannot be recovered.'
          : 'Enter your sharing passphrase to unlock shared records.'),
      const SizedBox(height: 16),
      if (firstTime)
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Your name (shown to family)')),
      TextField(
        controller: _passphrase,
        obscureText: true,
        decoration: const InputDecoration(labelText: 'Sharing passphrase (10+ characters)'),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: () async {
          await _run(() => _svc.setUpOrUnlock(passphrase: _passphrase.text, displayName: _name.text.trim()));
          _passphrase.clear();
          if (_svc.isUnlocked) {
            await _refresh();
            _syncSwitch();
          }
        },
        child: Text(firstTime ? 'Create my sharing key' : 'Unlock'),
      ),
    ];
  }

  List<Widget> _unlocked(BuildContext context) {
    final theme = Theme.of(context);
    final me = _svc.user!;
    final isOwner = _family?.ownerId == me.id;
    return [
      Card(
        child: ListTile(
          leading: const Icon(Icons.verified_user_outlined),
          title: Text(me.email),
          subtitle: Text('Your safety code: $_mySafetyCode\n'
              'Family members can compare this with what their app shows for you.'
              '${SupabaseConfig.activeUrl != null ? '\nServer: ${SupabaseConfig.activeUrl}' : ''}'),
          isThreeLine: true,
        ),
      ),
      if (_myInvites.isNotEmpty) ...[
        _section(theme, 'Invitations for you'),
        for (final inv in _myInvites)
          Card(
            child: ListTile(
              leading: const Icon(Icons.mail_outline_rounded),
              title: const Text('You were invited to a family'),
              trailing: FilledButton(
                onPressed: () async {
                  await _run(() => _svc.backend.acceptInvite(inv.id));
                  await _refresh();
                },
                child: const Text('Join'),
              ),
            ),
          ),
      ],
      _section(theme, 'Family members'),
      for (final m in _members)
        Card(
          child: ListTile(
            leading: Icon(m.role == 'owner' ? Icons.star_rounded : Icons.person_outline_rounded),
            title: Text(Shareables.memberName(m) + (m.userId == me.id ? ' (you)' : '')),
            subtitle: FutureBuilder<String>(
              future: SharingCrypto.safetyCode(Uint8List.fromList(base64.decode(m.publicKey))),
              builder: (_, s) => Text('${m.email}\nSafety code: ${s.data ?? '...'}'),
            ),
            isThreeLine: true,
            trailing: isOwner && m.userId != me.id
                ? IconButton(
                    tooltip: 'Remove from family',
                    icon: const Icon(Icons.person_remove_outlined),
                    onPressed: () async {
                      await _run(() => _svc.backend.removeMember(_family!.id, m.userId));
                      await _refresh();
                    },
                  )
                : null,
          ),
        ),
      for (final inv in _sentInvites)
        Card(
          child: ListTile(
            leading: const Icon(Icons.hourglass_empty_rounded),
            title: Text(inv.email),
            subtitle: const Text('Invited, has not joined yet'),
            trailing: IconButton(
              tooltip: 'Cancel invite',
              icon: const Icon(Icons.close_rounded),
              onPressed: () async {
                await _run(() => _svc.backend.revokeInvite(inv.id));
                await _refresh();
              },
            ),
          ),
        ),
      if (isOwner) ...[
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _inviteEmail,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Invite by email'),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () async {
              await _run(() => _svc.backend.inviteByEmail(_family!.id, _inviteEmail.text));
              _inviteEmail.clear();
              await _refresh();
            },
            child: const Text('Invite'),
          ),
        ]),
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text('They join by signing in to FamilyVault with that email.', style: TextStyle(fontSize: 12)),
        ),
      ],
      for (final (fam, members) in _joined) ...[
        _section(theme, '${_nameIn(members, fam.ownerId) ?? 'A'}\'s family (you joined)'),
        for (final m in members)
          Card(
            child: ListTile(
              leading: Icon(m.role == 'owner' ? Icons.star_rounded : Icons.person_outline_rounded),
              title: Text(Shareables.memberName(m) + (m.userId == me.id ? ' (you)' : '')),
              subtitle: FutureBuilder<String>(
                future: SharingCrypto.safetyCode(Uint8List.fromList(base64.decode(m.publicKey))),
                builder: (_, s) => Text('${m.email}\nSafety code: ${s.data ?? '...'}'),
              ),
              isThreeLine: true,
            ),
          ),
      ],
      _section(theme, 'Shared with me'),
      if (_sharedWithMe.isEmpty) const Text('Nothing yet.'),
      for (final r in _sharedWithMe)
        Card(
          child: ListTile(
            leading: const Icon(Icons.folder_shared_outlined),
            title: Text(r.payload.title),
            subtitle: Text('${Shareables.typeLabel(r.payload.type)} from ${_ownerName(r.ownerId)}'),
            onTap: () => _showRecord(r),
          ),
        ),
      _section(theme, 'Shared by me'),
      if (_sharedByMe.isEmpty) const Text('Nothing yet.'),
      for (final r in _sharedByMe)
        Card(
          child: ListTile(
            leading: const Icon(Icons.share_outlined),
            title: Text(r.payload.title),
            subtitle: Text(Shareables.typeLabel(r.payload.type)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () async {
              await showShareSheet(context, r.payload);
              await _refresh();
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
            await showShareSheet(context, picked);
            await _refresh();
          }
        },
      ),
    ];
  }

  Widget _section(ThemeData theme, String title) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(title, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
      );

  String _ownerName(String uid) =>
      _nameIn([..._members, for (final (_, ms) in _joined) ...ms], uid) ?? 'a family member';

  static String? _nameIn(List<RemoteMember> members, String uid) {
    for (final m in members) {
      if (m.userId == uid) return Shareables.memberName(m);
    }
    return null;
  }

  /// A dead man's switch armed while signed out never reached the server;
  /// now that we're signed in, send it (and refresh the sealed packages).
  void _syncSwitch() {
    final vault = VaultRecordsAdapter();
    SwitchController.instance
        .syncWithServer(records: vault.records(), ownerName: vault.ownerName)
        .catchError((Object e) => debugPrint('Switch sync after sign-in failed: $e'));
  }

  Future<SharedPayload?> _pickLocalRecord() {
    final all = Shareables.allLocal();
    return showModalBottomSheet<SharedPayload>(
      context: context,
      builder: (ctx) => ListView(children: [
        const ListTile(title: Text('Pick a record to share')),
        if (all.isEmpty) const ListTile(title: Text('Add a record to your vault first.')),
        for (final p in all)
          ListTile(
            title: Text(p.title),
            subtitle: Text(Shareables.typeLabel(p.type)),
            onTap: () => Navigator.of(ctx).pop(p),
          ),
      ]),
    );
  }

  void _showRecord(SharedRecordView r) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        builder: (_, scroll) => ListView(controller: scroll, padding: const EdgeInsets.all(20), children: [
          Text(r.payload.title, style: Theme.of(ctx).textTheme.titleLarge),
          Text('Shared by ${_ownerName(r.ownerId)} (read only)'),
          const SizedBox(height: 12),
          for (final (label, value) in Shareables.displayRows(r.payload))
            ListTile(dense: true, title: Text(label), subtitle: SelectableText(value)),
        ]),
      ),
    );
  }
}

/// Lets the owner choose which family members get [payload]. Used from the
/// sharing screen and from an item's detail screen.
Future<void> showShareSheet(BuildContext context, SharedPayload payload) async {
  if (await CloudBackendSetting.load() == CloudBackend.googleDrive) {
    if (context.mounted) await showDriveShareSheet(context, payload);
    return;
  }
  final svc = sharingService;
  await SupabaseConfig.ensureInitialized();
  if (!context.mounted) return;
  if (!SupabaseConfig.isSet || svc.user == null || !svc.isUnlocked) {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FamilySharingScreen()));
    if (svc.user == null || !svc.isUnlocked || !context.mounted) return;
  }
  final family = await svc.ensureMyFamily();
  final members = (await svc.backend.familyMembers(family.id)).where((m) => m.userId != svc.user!.id).toList();
  final chosen = await svc.recipientsOf(payload);
  if (!context.mounted) return;

  await showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) => ListView(shrinkWrap: true, children: [
        ListTile(
          title: Text('Share "${payload.title}"'),
          subtitle: const Text('Only the people you tick can open it.'),
        ),
        if (members.isEmpty) const ListTile(title: Text('Invite family members first.')),
        for (final m in members)
          CheckboxListTile(
            value: chosen.contains(m.userId),
            title: Text(Shareables.memberName(m)),
            subtitle: Text(m.email),
            onChanged: (v) => setSheet(() => v == true ? chosen.add(m.userId) : chosen.remove(m.userId)),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            TextButton(
              onPressed: () async {
                try {
                  await svc.unshare(payload);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
                  }
                }
              },
              child: const Text('Stop sharing'),
            ),
            const Spacer(),
            FilledButton(
              onPressed: () async {
                String note;
                try {
                  await svc.share(payload, familyId: family.id, recipientIds: chosen);
                  note = chosen.length == 1 ? 'Shared with 1 person' : 'Shared with ${chosen.length} people';
                  if (ctx.mounted) Navigator.of(ctx).pop();
                } catch (e) {
                  note = friendlyError(e);
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note)));
                }
              },
              child: const Text('Save'),
            ),
          ]),
        ),
      ]),
    ),
  );
}
