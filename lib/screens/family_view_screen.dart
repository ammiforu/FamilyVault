import 'package:flutter/material.dart';

import '../sharing/sharing_backend.dart';
import '../sharing/sharing_service.dart';
import '../sharing/shareables.dart';
import '../sharing/supabase_sharing_backend.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';

/// Groups what I have shared by the person who can open it. Pure so it can
/// be tested without a server.
Map<String, List<String>> groupSharedByPerson(
  List<SharedRecordView> mine,
  Map<String, Set<String>> recipientsByRecord,
) {
  final out = <String, List<String>>{};
  for (final r in mine) {
    for (final uid in recipientsByRecord[r.recordId] ?? const <String>{}) {
      out.putIfAbsent(uid, () => []).add(r.payload.title);
    }
  }
  for (final list in out.values) {
    list.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }
  return out;
}

/// "What my family will see": for each family member, the records they can
/// open right now. Everything is decrypted on this phone to build the list.
class FamilyViewScreen extends StatefulWidget {
  const FamilyViewScreen({super.key});

  @override
  State<FamilyViewScreen> createState() => _FamilyViewScreenState();
}

class _FamilyViewScreenState extends State<FamilyViewScreen> {
  final _svc = sharingService;
  bool _loading = true;
  String? _problem;
  List<RemoteMember> _members = [];
  Map<String, List<String>> _byPerson = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await SupabaseConfig.ensureInitialized();
      if (_svc.user == null || !_svc.isUnlocked) {
        _problem = 'Open the Family tab and sign in to Family Sharing first. Until then nothing is shared, so your family sees nothing.';
        return;
      }
      final family = await _svc.ensureMyFamily();
      _members = (await _svc.backend.familyMembers(family.id)).where((m) => m.userId != _svc.user!.id).toList();
      final mine = await _svc.sharedByMe();
      final recipients = <String, Set<String>>{};
      for (final r in mine) {
        recipients[r.recordId] = await _svc.recipientsOf(r.payload);
      }
      _byPerson = groupSharedByPerson(mine, recipients);
    } catch (_) {
      _problem = 'Could not reach your family server. Check your connection and try again.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final muted = TextStyle(fontSize: 14, height: 1.5, color: l.muted);

    final children = <Widget>[
      Text(
        'Each person sees only what you shared with them. Everything else stays locked on your phone.',
        style: muted,
      ),
    ];

    if (_loading) {
      children.add(const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())));
    } else if (_problem != null) {
      children.add(Padding(padding: const EdgeInsets.only(top: 20), child: Text(_problem!, style: TextStyle(color: l.ink, height: 1.5))));
    } else if (_members.isEmpty) {
      children.add(Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Text('No one else is in your family yet. Invite someone from the Family tab.', style: TextStyle(color: l.ink)),
      ));
    } else {
      for (final m in _members) {
        final titles = _byPerson[m.userId] ?? const <String>[];
        final name = m.displayName.isNotEmpty ? m.displayName : m.email;
        children.add(SectionHead(name, trailing: MonoLabel('${titles.length} SHARED')));
        if (titles.isEmpty) {
          children.add(Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text('Nothing yet.', style: muted)));
        } else {
          for (var i = 0; i < titles.length; i++) {
            children.add(LedgerRow(topRule: i == 0, lead: Icon(Icons.lock_open_outlined, size: 18, color: l.moss), leadWidth: 32, title: titles[i]));
          }
        }
      }
    }

    children.addAll([
      const SectionHead('If you go quiet'),
      Text(
        'The switch can release more to your trusted people later. See exactly what each would get in Switch, under “Preview what each person would receive”.',
        style: muted,
      ),
    ]);

    return Scaffold(
      appBar: AppBar(title: const Text('What my family sees')),
      body: ResponsiveContent(
        maxWidth: 760,
        child: RefreshIndicator(
          onRefresh: () async {
            setState(() {
              _loading = true;
              _problem = null;
            });
            await _load();
          },
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 8, 24, 40), children: children),
        ),
      ),
    );
  }
}
