import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/app_theme.dart';
import '../widgets/ledger.dart';
import 'emergency_access.dart';
import 'switch_controller.dart';

/// Emergency access, both sides: what you allow as the owner, and what you can
/// ask for as someone a family member has named.
class EmergencyAccessScreen extends StatefulWidget {
  final SwitchController? controller;
  final DateTime Function()? clock;
  const EmergencyAccessScreen({super.key, this.controller, this.clock});

  @override
  State<EmergencyAccessScreen> createState() => _EmergencyAccessScreenState();
}

class _EmergencyAccessScreenState extends State<EmergencyAccessScreen> {
  late final SwitchController _c = widget.controller ?? SwitchController.instance;
  DateTime _now() => (widget.clock ?? DateTime.now)();

  static const _waits = [1, 3, 7, 14, 30];

  List<EmergencyRequest> _incoming = const [];
  List<EmergencyOffer> _offers = const [];
  List<EmergencyRequest> _mine = const [];
  bool _loading = true;
  String? _error;

  EmergencyBackend? get _backend => _c.backend is EmergencyBackend && _c.backend.isConnected ? _c.backend as EmergencyBackend : null;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (!_c.isLoaded) await _c.load();
    final b = _backend;
    if (b != null) {
      try {
        final r = await Future.wait([b.incomingRequests(), b.offers(), b.myRequests()]);
        _incoming = (r[0] as List<EmergencyRequest>).map(_named).toList();
        _offers = r[1] as List<EmergencyOffer>;
        _mine = r[2] as List<EmergencyRequest>;
        _error = null;
      } catch (e) {
        _error = 'Could not reach the server. Pull to try again.';
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  EmergencyRequest _named(EmergencyRequest r) {
    if (r.contactName.isNotEmpty) return r;
    for (final c in _c.config.contacts) {
      if (c.id == r.contactId) return r.copyWith(contactName: c.name);
    }
    return r;
  }

  Future<void> _answer(EmergencyRequest r, bool approve) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(approve ? 'Give ${r.contactName} access now?' : 'Say no to ${r.contactName}?'),
        content: Text(approve
            ? 'They will be able to open what you chose for them straight away. This cannot be undone.'
            : 'They will not get access, and cannot ask again for ${EmergencyAccess.cooldownAfterDenial.inDays} days.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(approve ? 'Give access' : 'Say no')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _backend?.respond(r.id, approve: approve);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('That request already ended. Refreshing.')));
    }
    await _refresh();
  }

  Future<void> _ask(EmergencyOffer o) async {
    final history = _mine.where((r) => r.escrowId == o.escrowId);
    final block = EmergencyAccess.canRequest(ownerWait: o.wait, history: history, now: _now());
    if (block != EmergencyBlock.none) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Ask ${o.ownerName} for access?'),
        content: Text('${o.ownerName} is told straight away and has ${EmergencyAccess.describeWait(o.wait)} to say no. '
            'If they do not answer, you get what they set aside for you.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ask')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _backend?.request(o.escrowId);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not send the request.')));
    }
    await _refresh();
  }

  String _state(EmergencyRequest r) {
    final now = _now();
    final fmt = DateFormat('d MMM');
    switch (r.statusAt(now)) {
      case EmergencyStatus.pending:
        final left = r.timeLeftAt(now);
        return 'Waiting. Access in ${left.inDays >= 1 ? '${left.inDays} day${left.inDays == 1 ? '' : 's'}' : '${left.inHours} hours'} unless refused';
      case EmergencyStatus.approved:
        return 'Approved ${fmt.format(r.decidedAt ?? r.requestedAt)}';
      case EmergencyStatus.denied:
        return 'Refused ${fmt.format(r.decidedAt ?? r.requestedAt)}';
      case EmergencyStatus.granted:
        return 'Access given ${fmt.format(r.grantsAt)}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final policy = _c.config.policy;
    final on = policy.emergencyWait != null;
    final now = _now();
    final open = _incoming.where((r) => r.isOpenAt(now)).toList();
    return LedgerPage(
      title: 'Emergency access',
      kicker: 'WHEN SOMEONE ASKS, NOT WHEN YOU GO QUIET',
      children: [
        if (_backend == null)
          Container(
            margin: const EdgeInsets.only(top: 8, bottom: 8),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(border: Border(left: BorderSide(color: l.ochre, width: 3))),
            child: Text(
              'This needs a FamilyVault server, because the other person has to reach you. '
              'Sign in to Family Sharing on one to use it. It does not work through Google Drive.',
              style: TextStyle(color: l.muted, height: 1.4),
            ),
          ),
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: TextStyle(color: l.wax))),
        const SectionHead('If someone asks me'),
        LedgerRow(
          topRule: true,
          title: 'Let trusted people ask for access now',
          note: 'You are told at once and can say no during the wait.',
          trailing: Switch(
            value: on,
            onChanged: (v) async {
              policy.emergencyWait = v ? EmergencyAccess.defaultWait : null;
              await _c.saveChanges();
              if (mounted) setState(() {});
            },
          ),
        ),
        if (on)
          LedgerRow(
            title: 'Time I have to say no',
            trailing: PopupMenuButton<int>(
              initialValue: policy.emergencyWait!.inDays,
              onSelected: (d) async {
                policy.emergencyWait = EmergencyAccess.clampWait(Duration(days: d));
                await _c.saveChanges();
                if (mounted) setState(() {});
              },
              itemBuilder: (_) => [for (final d in _waits) PopupMenuItem(value: d, child: Text('$d day${d == 1 ? '' : 's'}'))],
              child: Text('${policy.emergencyWait!.inDays} days ▾', style: TextStyle(fontFamily: AppFonts.serif, fontSize: 19, color: l.ink)),
            ),
          ),
        if (open.isNotEmpty) const SectionHead('Waiting for your answer'),
        for (var i = 0; i < open.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(border: Border(top: i == 0 ? BorderSide(color: l.rule) : BorderSide.none, bottom: BorderSide(color: l.rule))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${open[i].contactName.isEmpty ? 'Someone' : open[i].contactName} is asking for access', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(_state(open[i]), style: TextStyle(color: l.wax, fontSize: 13)),
              const SizedBox(height: 8),
              Row(children: [
                FilledButton(onPressed: () => _answer(open[i], false), child: const Text('Say no')),
                const SizedBox(width: 8),
                TextButton(onPressed: () => _answer(open[i], true), child: const Text('Give access now')),
              ]),
            ]),
          ),
        if (_incoming.any((r) => !r.isOpenAt(now))) const SectionHead('Earlier requests'),
        for (final r in _incoming.where((r) => !r.isOpenAt(now)))
          LedgerRow(title: r.contactName.isEmpty ? 'Someone' : r.contactName, note: _state(r)),
        const SectionHead('If I need to ask'),
        if (_loading)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
        else if (_offers.isEmpty && _mine.isEmpty)
          const EmptyNote('Nobody has named you with emergency access turned on.')
        else ...[
          for (var i = 0; i < _offers.length; i++)
            Builder(builder: (context) {
              final o = _offers[i];
              final history = _mine.where((r) => r.escrowId == o.escrowId).toList();
              final block = EmergencyAccess.canRequest(ownerWait: o.wait, history: history, now: now);
              final again = EmergencyAccess.askAgainAt(history, now);
              return LedgerRow(
                topRule: i == 0,
                title: o.ownerName,
                note: switch (block) {
                  EmergencyBlock.none => 'You can ask. They get ${EmergencyAccess.describeWait(o.wait)} to say no.',
                  EmergencyBlock.alreadyOpen => 'You have asked. Waiting for their answer.',
                  EmergencyBlock.recentlyDenied => 'They said no. You can ask again ${again == null ? 'later' : 'after ${DateFormat('d MMM').format(again)}'}.',
                  EmergencyBlock.alreadyHasAccess => 'You have access.',
                  EmergencyBlock.off => 'Requests are off.',
                },
                trailing: block == EmergencyBlock.none ? TextButton(onPressed: () => _ask(o), child: const Text('Ask')) : null,
              );
            }),
          if (_mine.isNotEmpty) const SectionHead('My requests'),
          for (final r in _mine) LedgerRow(title: _state(r), note: DateFormat('d MMM y').format(r.requestedAt)),
        ],
      ],
    );
  }
}
