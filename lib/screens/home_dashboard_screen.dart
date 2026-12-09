import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../dead_mans_switch/switch_controller.dart';
import '../dead_mans_switch/switch_engine.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../theme/appearance.dart';
import '../widgets/ledger.dart';
import '../widgets/quick_add_menu.dart';
import 'expiry_timeline_screen.dart';
import 'profile_screen.dart';
import 'property_screen.dart';
import 'search_screen.dart';
import 'sections.dart';
import 'spreadsheet_screen.dart';
import 'vehicle_screen.dart';
import 'wealth_screen.dart';

/// The Ledger: net worth, what is coming due, the switch, and an index.
class HomeDashboardScreen extends StatefulWidget {
  final ValueChanged<int> onNavigateTab;

  const HomeDashboardScreen({super.key, required this.onNavigateTab});

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  final _money = NumberFormat.currency(symbol: '\$', decimalDigits: 0);
  final _compact = NumberFormat.compactCurrency(symbol: '\$', decimalDigits: 1);
  bool _hide = false;
  final _switch = SwitchController.instance;

  @override
  void initState() {
    super.initState();
    _switch.addListener(_changed);
    if (!_switch.isLoaded) _switch.load();
  }

  @override
  void dispose() {
    _switch.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _push(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final storage = StorageService.instance;
    final l = context.ledger;
    final isWide = MediaQuery.of(context).size.width >= 840;
    final member = storage.activeMember;

    final isEmptyVault = storage.items.isEmpty &&
        storage.wealthAccounts.isEmpty &&
        storage.vehicles.isEmpty &&
        storage.properties.isEmpty &&
        storage.warranties.isEmpty &&
        storage.policies.isEmpty;

    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MonoLabel(DateFormat('EEE d MMM').format(DateTime.now()).toUpperCase()),
              const SizedBox(height: 4),
              Text(
                member == null ? 'Our family' : '${member.name}’s ledger',
                style: TextStyle(fontFamily: AppFonts.serif, fontStyle: FontStyle.italic, fontSize: 22, color: l.muted),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        if (!isWide)
          IconButton(
            tooltip: 'Add to vault',
            icon: const Icon(Icons.add),
            onPressed: () async {
              if (await QuickAddMenu.show(context)) setState(() {});
            },
          ),
        IconButton(
          key: const Key('ledger_search'),
          tooltip: 'Search the vault',
          icon: const Icon(Icons.search),
          onPressed: () => SearchScreen.open(context),
        ),
        IconButton(
          tooltip: Appearance.instance.isDark(context) ? 'Switch to light' : 'Switch to dark',
          icon: Icon(Appearance.instance.isDark(context) ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
          onPressed: () => Appearance.instance.toggle(context),
        ),
        IconButton(
          tooltip: 'Profiles',
          icon: Monogram(member?.name ?? 'F', size: 34),
          onPressed: () => _push(const ProfileScreen()),
        ),
      ],
    );

    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _netWorth(storage, l),
        if (isEmptyVault) _onboarding(l),
        _comingDue(storage, l),
      ],
    );

    final right = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _switchStrip(l),
        _index(storage, l),
      ],
    );

    return Scaffold(
      body: SafeArea(
        child: ResponsiveContent(
          child: RefreshIndicator(
            color: l.ink,
            onRefresh: () async => setState(() {}),
            child: ListView(
              padding: EdgeInsets.fromLTRB(isWide ? 40 : 24, 20, isWide ? 40 : 24, 40),
              children: [
                header,
                if (isWide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 6, child: left),
                      const SizedBox(width: 48),
                      Expanded(flex: 5, child: Padding(padding: const EdgeInsets.only(top: 28), child: right)),
                    ],
                  )
                else ...[
                  left,
                  right,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _netWorth(StorageService s, Ledger l) {
    final up = s.totalAssets;
    final owed = s.totalLiabilities;
    String m(double v) => _hide ? '••••' : (v.abs() >= 100000 ? _compact.format(v) : _money.format(v));
    return Container(
      padding: const EdgeInsets.only(top: 28, bottom: 18),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: l.rule))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Net worth, everything counted', style: TextStyle(fontSize: 13, color: l.muted))),
              IconButton(
                tooltip: _hide ? 'Show amounts' : 'Hide amounts',
                visualDensity: VisualDensity.compact,
                icon: Icon(_hide ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20, color: l.muted),
                onPressed: () => setState(() => _hide = !_hide),
              ),
            ],
          ),
          InkWell(
            onTap: () => _push(const WealthScreen()),
            child: AnimatedSwitcher(
              duration: AppMotion.of(context, AppMotion.base),
              child: Figure(_hide ? '\$ ••••••' : _money.format(s.netWorth), key: ValueKey(_hide), size: 52),
            ),
          ),
          const SizedBox(height: 10),
          DefaultTextStyle(
            style: TextStyle(fontSize: 13, color: l.muted, fontFeatures: AppFonts.tabular),
            child: Wrap(
              spacing: 20,
              runSpacing: 4,
              children: [
                Text.rich(TextSpan(text: 'Assets ', children: [TextSpan(text: m(up), style: TextStyle(color: l.ink))])),
                Text.rich(TextSpan(text: 'Owed ', children: [TextSpan(text: m(owed), style: TextStyle(color: l.ink))])),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _onboarding(Ledger l) {
    Widget add(String label, Future<bool> Function(BuildContext) open) => OutlinedButton(
          onPressed: () async {
            if (await open(context)) setState(() {});
          },
          child: Text(label),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('An empty ledger', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            'Start with what you would want your family to find first: the house, the bank, the car.',
            style: TextStyle(fontSize: 15, height: 1.5, color: l.muted),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              add('Add a home', PropertyScreen.showAddPropertySheet),
              add('Add an account', WealthScreen.showAddAccountSheet),
              add('Add a vehicle', VehicleScreen.showAddVehicleSheet),
              TextButton(onPressed: () => _push(const SpreadsheetScreen()), child: const Text('Import a sheet')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _comingDue(StorageService s, Ledger l) {
    final due = s.getUnifiedExpiries().where((e) => e.daysLeft >= -30 && e.daysLeft <= 90).take(5).toList();
    final fmt = DateFormat('dd MMM');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHead(
          'Coming due',
          trailing: TextButton(onPressed: () => _push(const ExpiryTimelineScreen()), child: const Text('All dates')),
        ),
        if (due.isEmpty)
          LedgerRow(topRule: true, title: 'Nothing due in the next 90 days.', titleStyle: TextStyle(fontSize: 15, color: l.muted))
        else
          for (var i = 0; i < due.length; i++)
            LedgerRow(
              topRule: i == 0,
              lead: MonoLabel(fmt.format(due[i].date).toUpperCase(), color: due[i].daysLeft <= 14 ? l.wax : l.muted),
              title: due[i].title,
              trailing: Text(
                due[i].daysLeft < 0
                    ? '${-due[i].daysLeft} days late'
                    : due[i].daysLeft == 0
                        ? 'today'
                        : '${due[i].daysLeft} days',
                style: TextStyle(fontSize: 13, color: due[i].daysLeft < 0 ? l.wax : l.muted, fontFeatures: AppFonts.tabular),
              ),
            ),
      ],
    );
  }

  Widget _switchStrip(Ledger l) {
    final st = _switch.isLoaded ? _switch.status : null;
    final p = _switch.isLoaded ? _switch.config.policy : null;
    final people = _switch.isLoaded ? _switch.config.contacts.length : 0;
    String title;
    String note;
    double progress = 0;
    final day = DateFormat('d MMM');
    switch (st?.phase) {
      case null:
      case SwitchPhase.disabled:
        title = 'Switch is off';
        note = 'Choose who gets what if you go quiet.';
      case SwitchPhase.released:
        title = 'Records released';
        note = 'Your trusted people have been sent their records.';
        progress = 1;
      case SwitchPhase.triggered:
        title = 'Release triggered';
        note = 'Open the switch to see what happens next.';
        progress = 1;
      case SwitchPhase.overdue:
        title = 'Check-in missed';
        note = 'Grace period ends ${day.format(st!.releaseAt!.toLocal())}. Check in now.';
        progress = 1;
      case SwitchPhase.reminderWindow:
      case SwitchPhase.healthy:
        title = st!.phase == SwitchPhase.healthy ? 'Switch armed' : 'Check-in due soon';
        note = 'Check in by ${day.format(st.dueAt!.toLocal())}. $people ${people == 1 ? 'person' : 'people'} trusted.';
        if (p?.lastCheckIn != null) {
          final used = st.now.difference(p!.lastCheckIn!).inMinutes / p.checkInInterval.inMinutes;
          progress = used.clamp(0.02, 1.0);
        }
    }
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Material(
        color: l.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4), side: BorderSide(color: l.ruleStrong)),
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: () => widget.onNavigateTab(3),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                SealRing(progress: progress, color: st?.needsAttention == true ? l.wax : l.ink),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: st?.needsAttention == true ? l.wax : l.ink)),
                      const SizedBox(height: 2),
                      Text(note, style: TextStyle(fontSize: 13, color: l.muted)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, size: 18, color: l.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _index(StorageService s, Ledger l) {
    final shown = vaultSections.where((v) => v.count != null).take(6).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHead('In the vault', trailing: TextButton(onPressed: () => widget.onNavigateTab(1), child: const Text('Everything'))),
        LayoutBuilder(builder: (context, c) {
          final w = (c.maxWidth - 24) / 2;
          return Wrap(
            spacing: 24,
            children: [
              for (final v in shown)
                SizedBox(
                  width: w,
                  child: LedgerRow(
                    title: v.title,
                    trailing: Text('${v.count!(s)}', style: TextStyle(fontSize: 15, color: l.muted, fontFeatures: AppFonts.tabular)),
                    onTap: () async {
                      await v.open(context);
                      if (mounted) setState(() {});
                    },
                  ),
                ),
            ],
          );
        }),
      ],
    );
  }
}
