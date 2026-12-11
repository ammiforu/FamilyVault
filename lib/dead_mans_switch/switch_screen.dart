import 'emergency_access_screen.dart';
import 'package:flutter/material.dart';
import '../drive/open_release_screen.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'release_builder.dart';
import 'switch_controller.dart';
import 'switch_engine.dart';
import 'switch_models.dart';
import 'vault_records_adapter.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';

/// Owner's screen for the dead man's switch ("Legacy release").
class DeadMansSwitchScreen extends StatefulWidget {
  final SwitchController? controller;
  final List<ReleasableRecord> Function()? recordsSource;
  final String? ownerName;

  const DeadMansSwitchScreen({
    super.key,
    this.controller,
    this.recordsSource,
    this.ownerName,
  });

  @override
  State<DeadMansSwitchScreen> createState() => _DeadMansSwitchScreenState();
}

class _DeadMansSwitchScreenState extends State<DeadMansSwitchScreen> {
  late final SwitchController _c = widget.controller ?? SwitchController.instance;

  List<ReleasableRecord> _records() =>
      widget.recordsSource?.call() ?? VaultRecordsAdapter().records();
  String _owner() => widget.ownerName ?? VaultRecordsAdapter().ownerName;

  static const _intervals = [7, 14, 30, 60, 90, 180];
  static const _graces = [1, 3, 7, 14, 30];
  static const _leads = [14, 7, 3, 1];

  @override
  void initState() {
    super.initState();
    _c.addListener(_onChange);
    if (!_c.isLoaded) {
      _c.load().then((_) => _c.tick());
    } else {
      _c.tick();
    }
  }

  @override
  void dispose() {
    _c.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  void _snack(String msg) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));

  String _fmt(DateTime? d) =>
      d == null ? '—' : DateFormat('EEE d MMM yyyy, h:mm a').format(d.toLocal());

  String _days(Duration d) {
    if (d.isNegative) return '${_days(-d)} ago';
    if (d.inDays >= 1) return '${d.inDays} day${d.inDays == 1 ? '' : 's'}';
    if (d.inHours >= 1) return '${d.inHours} h';
    return '${d.inMinutes} min';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!_c.isLoaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final cfg = _c.config;
    final status = _c.status;

    final l = context.ledger;
    return Scaffold(
      body: SafeArea(
        child: ResponsiveContent(
          maxWidth: 760,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
            children: [
              const PageTitle('If I go quiet', kicker: 'THE SWITCH'),
              const SizedBox(height: 8),
              if (_c.isLocalOnly)
                _note(
                  l.ochre,
                  'Not live yet. Your setup is saved and check-ins are tracked on this '
                  'device, but nothing can be released until you connect Google Drive '
                  '(Settings > Where your data is kept) or sign in to Family Sharing on '
                  'a FamilyVault server.',
                ),
              if (!_c.isLocalOnly && _c.unreachableContacts.isNotEmpty)
                _note(
                  l.wax,
                  "Can't prepare a release for ${_c.unreachableContacts.join(', ')} yet. "
                  'Add their family card (Google Drive) or invite them in Family Sharing '
                  '(server). Their release is set up when you add them.',
                ),
              if (_c.lastSyncError != null) _note(l.wax, _c.lastSyncError!),
              if (_c.lastEscrowError != null) _note(l.wax, 'Could not update the server: ${_c.lastEscrowError}'),
              const SizedBox(height: 8),
              _statusCard(theme, status),
              SectionHead(
                'Trusted people',
                trailing: TextButton(onPressed: () => _editContact(null), child: const Text('Add trusted person')),
              ),
              if (cfg.contacts.isEmpty)
                const EmptyNote('Nobody yet. Add the people who should receive your records.')
              else
                for (var i = 0; i < cfg.contacts.length; i++) _contactTile(theme, cfg.contacts[i], first: i == 0),
              const SectionHead('Timing'),
              _timingCard(theme, cfg.policy),
              const SizedBox(height: 28),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: _showPreview,
                  child: const Text('Preview what each person would receive'),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const EmergencyAccessScreen())),
                  child: const Text('Emergency access: let someone ask now'),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const OpenReleaseScreen())),
                  child: const Text('Someone left you records? Open them here'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A note set off by a coloured rule on its left, not a box.
  Widget _note(Color color, String text) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(14, 4, 0, 4),
        decoration: BoxDecoration(border: Border(left: BorderSide(color: color, width: 2))),
        child: Text(text, style: TextStyle(fontSize: 14, height: 1.45, color: context.ledger.muted)),
      );

  Widget _statusCard(ThemeData theme, SwitchStatus s) {
    final l = context.ledger;
    final (label, color) = switch (s.phase) {
      SwitchPhase.disabled => ('Off', l.muted),
      SwitchPhase.healthy => ('Armed', l.moss),
      SwitchPhase.reminderWindow => ('Check-in due soon', l.ochre),
      SwitchPhase.overdue => ('Check-in missed: grace period', l.wax),
      SwitchPhase.triggered => ('Release triggered', l.wax),
      SwitchPhase.released => ('Released', l.wax),
    };
    final p = _c.config.policy;
    final armed = p.enabled && s.phase != SwitchPhase.released;
    final owner = _owner().trim();
    final day = DateFormat('d MMM');

    final head = Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(label,
              key: const Key('dms_status_label'),
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color)),
        ),
      ]),
    );

    if (!armed) {
      final text = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          head,
          const SizedBox(height: 6),
          Text(
            'If you stop checking in, the people you choose receive the '
            'records you picked for them. Opening the vault counts as a '
            'check-in.',
            style: theme.textTheme.bodyLarge?.copyWith(color: l.muted),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('dms_arm'),
            onPressed: _arm,
            child: const Text('Turn on'),
          ),
        ],
      );
      // The seal, not yet pressed: shown faded until the switch is on.
      final seal = WaxSeal(initial: owner.isEmpty ? 'F' : owner[0].toUpperCase(), label: 'UNSEALED', size: 112);
      return LayoutBuilder(
        builder: (_, c) => c.maxWidth >= 520
            ? Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Expanded(child: text),
                const SizedBox(width: 32),
                seal,
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Center(child: seal),
                const SizedBox(height: 20),
                text,
              ]),
      );
    }

    final lead = TextStyle(fontFamily: AppFonts.mono, fontSize: 12, color: l.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        head,
        const SizedBox(height: 24),
        Center(
          child: WaxSeal(
            key: const Key('dms_check_in'),
            initial: owner.isEmpty ? 'F' : owner[0].toUpperCase(),
            onPressed: () async {
              await _c.checkIn(records: _records(), ownerName: _owner());
              _snack('Checked in. Timer reset.');
            },
          ),
        ),
        const SizedBox(height: 18),
        if (p.lastCheckIn != null)
          Center(child: SignatureLine('${owner.isEmpty ? 'Signed' : owner}, ${day.format(p.lastCheckIn!.toLocal())}')),
        const SizedBox(height: 8),
        Center(
          child: Text(
            s.timeUntilDue == null
                ? 'Press the seal to check in'
                : 'Next check-in by ${day.format(s.dueAt!.toLocal())} (${_days(s.timeUntilDue!)})',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: l.muted, fontFeatures: AppFonts.tabular),
          ),
        ),
        const SizedBox(height: 20),
        LedgerRow(
          topRule: true,
          lead: Text('DUE', style: lead),
          title: 'Reminders to you, then a grace period',
          trailing: Text(_fmt(s.dueAt), style: TextStyle(fontSize: 12, color: l.muted)),
        ),
        LedgerRow(
          lead: Text('RELEASE', style: lead.copyWith(color: l.wax)),
          title: 'Trusted people receive their records',
          trailing: Text(_fmt(s.releaseAt), style: TextStyle(fontSize: 12, color: l.muted)),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(onPressed: _confirmDisarm, child: const Text('Turn off')),
        ),
      ],
    );
  }

  Future<void> _arm() async {
    final problems = await _c.arm(records: _records(), ownerName: _owner());
    if (!mounted) return;
    if (problems.isEmpty) {
      _snack('Switch is on. Check in at least every '
          '${_c.config.policy.checkInInterval.inDays} days.');
    } else {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Almost there'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: problems.map((e) => Text('• $e')).toList(),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );
    }
  }

  Future<void> _confirmDisarm() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Turn off the switch?'),
        content: const Text(
            'Nothing will be released while it is off. Your trusted people and choices are kept.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Turn off')),
        ],
      ),
    );
    if (ok == true) await _c.disarm();
  }

  Widget _timingCard(ThemeData theme, SwitchPolicy p) {
    final l = context.ledger;
    Future<void> save() => _c.saveChanges();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LedgerRow(
          topRule: true,
          title: 'Check in every',
          trailing: _dayPicker(p.checkInInterval.inDays, _intervals, (v) {
            p.checkInInterval = Duration(days: v);
            save();
          }),
        ),
        LedgerRow(
          title: 'Grace period after a missed check-in',
          trailing: _dayPicker(p.gracePeriod.inDays, _graces, (v) {
            p.gracePeriod = Duration(days: v);
            save();
          }),
        ),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: l.rule))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Remind me before it is due', style: TextStyle(fontSize: 15, color: l.ink)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 20,
                runSpacing: 4,
                children: _leads.map((d) {
                  final dur = Duration(days: d);
                  final on = p.reminderLeadTimes.contains(dur);
                  return _Tick(
                    label: '$d day${d == 1 ? '' : 's'} before',
                    on: on,
                    onChanged: (sel) {
                      final list = [...p.reminderLeadTimes]..remove(dur);
                      if (sel) list.add(dur);
                      list.sort((a, b) => b.compareTo(a));
                      p.reminderLeadTimes = list;
                      save();
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        LedgerRow(
          title: 'Opening the vault counts as a check-in',
          trailing: Switch(
            value: p.unlockCountsAsCheckIn,
            onChanged: (v) {
              p.unlockCountsAsCheckIn = v;
              save();
            },
          ),
        ),
      ],
    );
  }

  /// The chosen number of days, underlined; tap to pick another.
  Widget _dayPicker(int value, List<int> options, ValueChanged<int> onChanged) {
    final l = context.ledger;
    final opts = options.contains(value) ? options : ([...options, value]..sort());
    String fmt(int d) => '$d day${d == 1 ? '' : 's'}';
    return PopupMenuButton<int>(
      tooltip: 'Change',
      initialValue: value,
      onSelected: onChanged,
      itemBuilder: (_) => opts.map((d) => PopupMenuItem(value: d, child: Text(fmt(d)))).toList(),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(fmt(value),
              style: TextStyle(
                fontFamily: AppFonts.serif,
                fontSize: 19,
                color: l.ink,
                fontFeatures: AppFonts.tabular,
                decoration: TextDecoration.underline,
                decorationColor: l.ruleStrong,
              )),
          const SizedBox(width: 2),
          Icon(Icons.expand_more, size: 18, color: l.muted),
        ]),
      ),
    );
  }

  Widget _contactTile(ThemeData theme, TrustedContact c, {bool first = false}) {
    final rule = _c.config.ruleFor(c.id);
    final count = const ReleaseBuilder().select(rule, _records()).length;
    return LedgerRow(
      topRule: first,
      lead: Monogram(c.name.isEmpty ? '?' : c.name),
      leadWidth: 52,
      title: c.name.isEmpty ? 'Unnamed' : c.name,
      note: [
        if (c.relationship.isNotEmpty) c.relationship,
        if (c.email.isNotEmpty) c.email else if (c.phone.isNotEmpty) c.phone,
      ].join(' · '),
      trailing: MonoLabel('$count record${count == 1 ? '' : 's'}'),
      showChevron: true,
      onTap: () => _editContact(c),
    );
  }

  Future<void> _editContact(TrustedContact? existing) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TrustedContactEditor(
        controller: _c,
        contact: existing,
        records: _records(),
      ),
    ));
    if (mounted) setState(() {});
  }

  void _showPreview() {
    final pkgs = _c.preview(_records(), _owner());
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('If the switch fired now'),
        content: SizedBox(
          width: 420,
          child: pkgs.isEmpty
              ? const Text('Nobody would receive anything yet. Add a trusted person and choose their records.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final p in pkgs) ...[
                      Text(p.contact.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                      if (p.personalMessage.isNotEmpty)
                        Text('Message: "${p.personalMessage}"',
                            style: const TextStyle(fontStyle: FontStyle.italic)),
                      for (final e in p.byKind.entries)
                        Text('• ${RecordKind.labelFor(e.key)}: '
                            '${e.value.map((r) => r.title).join(', ')}'),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }
}

/// Add or edit one trusted person and choose what they receive.
class TrustedContactEditor extends StatefulWidget {
  final SwitchController controller;
  final TrustedContact? contact;
  final List<ReleasableRecord> records;

  const TrustedContactEditor({
    super.key,
    required this.controller,
    required this.contact,
    required this.records,
  });

  @override
  State<TrustedContactEditor> createState() => _TrustedContactEditorState();
}

class _TrustedContactEditorState extends State<TrustedContactEditor> {
  late final TrustedContact _contact = widget.contact == null
      ? TrustedContact(id: const Uuid().v4(), name: '')
      : TrustedContact.fromJson(widget.contact!.toJson());
  late final ReleaseRule _rule = widget.contact == null
      ? ReleaseRule(contactId: _contact.id)
      : ReleaseRule.fromJson(widget.controller.config.ruleFor(_contact.id).toJson());

  late final _name = TextEditingController(text: _contact.name);
  late final _email = TextEditingController(text: _contact.email);
  late final _phone = TextEditingController(text: _contact.phone);
  late final _relationship = TextEditingController(text: _contact.relationship);
  late final _message = TextEditingController(text: _rule.personalMessage);

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _relationship, _message]) {
      c.dispose();
    }
    super.dispose();
  }

  bool _isIncluded(ReleasableRecord r) =>
      (_rule.recordKinds.contains(r.kind) || _rule.recordRefs.contains(r.ref)) &&
      !_rule.excludedRefs.contains(r.ref);

  void _toggleRecord(ReleasableRecord r, bool on) {
    setState(() {
      if (_rule.recordKinds.contains(r.kind)) {
        on ? _rule.excludedRefs.remove(r.ref) : _rule.excludedRefs.add(r.ref);
      } else {
        on ? _rule.recordRefs.add(r.ref) : _rule.recordRefs.remove(r.ref);
      }
    });
  }

  void _toggleKind(String kind, bool on) {
    setState(() {
      if (on) {
        _rule.recordKinds.add(kind);
      } else {
        _rule.recordKinds.remove(kind);
      }
      // Reset per-record overrides for this kind.
      _rule.recordRefs.removeWhere((ref) => ref.startsWith('$kind/'));
      _rule.excludedRefs.removeWhere((ref) => ref.startsWith('$kind/'));
    });
  }

  Future<void> _save() async {
    _contact
      ..name = _name.text.trim()
      ..email = _email.text.trim()
      ..phone = _phone.text.trim()
      ..relationship = _relationship.text.trim();
    _rule.personalMessage = _message.text.trim();
    if (_contact.name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Add a name'), behavior: SnackBarBehavior.floating));
      return;
    }
    final cfg = widget.controller.config;
    final i = cfg.contacts.indexWhere((c) => c.id == _contact.id);
    if (i >= 0) {
      cfg.contacts[i] = _contact;
    } else {
      cfg.contacts.add(_contact);
    }
    cfg.rules
      ..removeWhere((r) => r.contactId == _contact.id)
      ..add(_rule);
    await widget.controller.saveChanges();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    widget.controller.config.removeContact(_contact.id);
    await widget.controller.saveChanges();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final byKind = <String, List<ReleasableRecord>>{};
    for (final r in widget.records) {
      byKind.putIfAbsent(r.kind, () => []).add(r);
    }

    return LedgerPage(
      title: widget.contact == null ? 'Add trusted person' : 'Edit trusted person',
      actions: [
        if (widget.contact != null)
          IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline), onPressed: _delete),
        const SizedBox(width: 4),
        FilledButton(key: const Key('dms_contact_save'), onPressed: _save, child: const Text('Save')),
      ],
      children: [
        const SizedBox(height: 12),
        TextField(key: const Key('dms_contact_name'), controller: _name, decoration: const InputDecoration(labelText: 'Name')),
        const SizedBox(height: 12),
        TextField(key: const Key('dms_contact_email'), controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
        const SizedBox(height: 12),
        TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone (optional)')),
        const SizedBox(height: 12),
        TextField(controller: _relationship, decoration: const InputDecoration(labelText: 'Relationship (e.g. spouse, brother)')),
        const SectionHead('What they receive', padding: EdgeInsets.only(top: 28, bottom: 4)),
        Text('Tick a whole kind to include future records of that kind too.', style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        for (final kind in RecordKind.labels.keys) _kindSection(kind, byKind[kind] ?? const []),
        const SizedBox(height: 20),
        TextField(
          controller: _message,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'Personal message (optional)',
            hintText: 'Shown to them when they open what you left.',
            alignLabelWithHint: true,
          ),
        ),
      ],
    );
  }

  Widget _kindSection(String kind, List<ReleasableRecord> items) {
    final whole = _rule.recordKinds.contains(kind);
    final picked = items.where(_isIncluded).length;
    final label = RecordKind.labelFor(kind);
    if (items.isEmpty) {
      return CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: const Text('Nothing saved yet; future records included'),
        value: whole,
        onChanged: (v) => _toggleKind(kind, v ?? false),
      );
    }
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      leading: Checkbox(
        tristate: true,
        value: whole && picked == items.length ? true : (picked == 0 ? false : null),
        onChanged: (_) => _toggleKind(kind, !whole),
      ),
      title: Text(label),
      subtitle: Text(whole
          ? 'All, including future ones${picked < items.length ? ' (${items.length - picked} held back)' : ''}'
          : '$picked of ${items.length} chosen'),
      children: items
          .map((r) => CheckboxListTile(
                dense: true,
                title: Text(r.title.isEmpty ? '(untitled)' : r.title),
                value: _isIncluded(r),
                onChanged: (v) => _toggleRecord(r, v ?? false),
              ))
          .toList(),
    );
  }
}

/// A plain tick box with a label, lighter than a chip.
class _Tick extends StatelessWidget {
  final String label;
  final bool on;
  final ValueChanged<bool> onChanged;

  const _Tick({required this.label, required this.on, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    return InkWell(
      onTap: () => onChanged(!on),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(on ? Icons.check_box_outlined : Icons.check_box_outline_blank, size: 18, color: on ? l.ink : l.muted),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 14, color: on ? l.ink : l.muted)),
        ]),
      ),
    );
  }
}
