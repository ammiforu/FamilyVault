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

    return Scaffold(
      appBar: AppBar(title: const Text('If I go quiet')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        children: [
          if (_c.isLocalOnly) _localOnlyBanner(theme),
          if (!_c.isLocalOnly && _c.unreachableContacts.isNotEmpty)
            Card(
              color: theme.colorScheme.errorContainer,
              margin: const EdgeInsets.only(bottom: 16),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  "Can't prepare a release for ${_c.unreachableContacts.join(', ')} yet. "
                  'Add their family card (Google Drive) or invite them in Family Sharing '
                  '(server). Their release is set up when you add them.',
                ),
              ),
            ),
          if (_c.lastSyncError != null)
            Card(
              color: theme.colorScheme.errorContainer,
              margin: const EdgeInsets.only(bottom: 16),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(_c.lastSyncError!),
              ),
            ),
          if (_c.lastEscrowError != null)
            Card(
              color: theme.colorScheme.errorContainer,
              margin: const EdgeInsets.only(bottom: 16),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text('Could not update the server: ${_c.lastEscrowError}'),
              ),
            ),
          _statusCard(theme, status),
          const SizedBox(height: 20),
          _sectionTitle(theme, 'Trusted people'),
          ...cfg.contacts.map((c) => _contactTile(theme, c)),
          OutlinedButton.icon(
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('Add trusted person'),
            onPressed: () => _editContact(null),
          ),
          const SizedBox(height: 20),
          _sectionTitle(theme, 'Timing'),
          _timingCard(theme, cfg.policy),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            icon: const Icon(Icons.visibility_outlined),
            label: const Text('Preview what each person would receive'),
            onPressed: _showPreview,
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            icon: const Icon(Icons.mark_email_unread_outlined),
            label: const Text('Someone left you records? Open them here'),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const OpenReleaseScreen())),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _sectionTitle(ThemeData theme, String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t,
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.primary)),
      );

  Widget _localOnlyBanner(ThemeData theme) => Card(
        color: theme.colorScheme.tertiaryContainer,
        margin: const EdgeInsets.only(bottom: 16),
        child: const Padding(
          padding: EdgeInsets.all(14),
          child: Text(
            'Not live yet. Your setup is saved and check-ins are tracked on this '
            'device, but nothing can be released until you connect Google Drive '
            '(Settings > Where your data is kept) or sign in to Family Sharing on '
            'a FamilyVault server.',
          ),
        ),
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
      return Column(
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
    Future<void> save() => _c.saveChanges();
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _dropdownRow('Check in every', p.checkInInterval.inDays, _intervals, (v) {
              p.checkInInterval = Duration(days: v);
              save();
            }),
            _dropdownRow('Grace period after a missed check-in', p.gracePeriod.inDays, _graces, (v) {
              p.gracePeriod = Duration(days: v);
              save();
            }),
            const SizedBox(height: 8),
            const Text('Remind me before it is due'),
            Wrap(
              spacing: 8,
              children: _leads.map((d) {
                final dur = Duration(days: d);
                final on = p.reminderLeadTimes.contains(dur);
                return FilterChip(
                  label: Text('$d day${d == 1 ? '' : 's'} before'),
                  selected: on,
                  onSelected: (sel) {
                    final list = [...p.reminderLeadTimes]..remove(dur);
                    if (sel) list.add(dur);
                    list.sort((a, b) => b.compareTo(a));
                    p.reminderLeadTimes = list;
                    save();
                  },
                );
              }).toList(),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Opening the vault counts as a check-in'),
              value: p.unlockCountsAsCheckIn,
              onChanged: (v) {
                p.unlockCountsAsCheckIn = v;
                save();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _dropdownRow(String label, int value, List<int> options, ValueChanged<int> onChanged) {
    final opts = options.contains(value) ? options : ([...options, value]..sort());
    return Row(
      children: [
        Expanded(child: Text(label)),
        DropdownButton<int>(
          value: value,
          items: opts
              .map((d) => DropdownMenuItem(value: d, child: Text('$d day${d == 1 ? '' : 's'}')))
              .toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ],
    );
  }

  Widget _contactTile(ThemeData theme, TrustedContact c) {
    final rule = _c.config.ruleFor(c.id);
    final count = const ReleaseBuilder().select(rule, _records()).length;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      child: ListTile(
        leading: CircleAvatar(child: Text(c.name.isEmpty ? '?' : c.name[0].toUpperCase())),
        title: Text(c.name.isEmpty ? 'Unnamed' : c.name),
        subtitle: Text([
          if (c.relationship.isNotEmpty) c.relationship,
          if (c.email.isNotEmpty) c.email else if (c.phone.isNotEmpty) c.phone,
          '$count record${count == 1 ? '' : 's'}',
        ].join(' · ')),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => _editContact(c),
      ),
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

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.contact == null ? 'Add trusted person' : 'Edit trusted person'),
        actions: [
          if (widget.contact != null)
            IconButton(
                tooltip: 'Remove', icon: const Icon(Icons.delete_outline), onPressed: _delete),
          TextButton(key: const Key('dms_contact_save'), onPressed: _save, child: const Text('Save')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(key: const Key('dms_contact_name'), controller: _name, decoration: const InputDecoration(labelText: 'Name')),
          TextField(key: const Key('dms_contact_email'), controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
          TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone (optional)')),
          TextField(controller: _relationship, decoration: const InputDecoration(labelText: 'Relationship (e.g. Spouse, Brother)')),
          const SizedBox(height: 20),
          Text('What they receive', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
          for (final kind in RecordKind.labels.keys)
            _kindSection(kind, byKind[kind] ?? const []),
          const SizedBox(height: 16),
          TextField(
            controller: _message,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: 'Personal message (optional)',
              hintText: 'Shown to them when they open what you left.',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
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
