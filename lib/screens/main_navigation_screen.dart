import '../drive/drive_status.dart';
import 'package:flutter/material.dart';
import '../dead_mans_switch/switch_controller.dart';
import '../drive/cloud_backend.dart';
import '../drive/drive_family_screen.dart';
import '../dead_mans_switch/switch_screen.dart';
import '../dead_mans_switch/vault_records_adapter.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../theme/appearance.dart';
import '../widgets/ledger.dart';
import '../widgets/phone_settings.dart';
import '../widgets/quick_add_menu.dart';
import 'home_dashboard_screen.dart';
import 'privacy_screen.dart';
import 'search_screen.dart';
import 'sections.dart';
import 'settings_screen.dart';

/// App shell. Five places: the Ledger (overview), the Vault (everything
/// stored), Family (sharing), the Switch, and More (tools and settings).
class MainNavigationScreen extends StatefulWidget {
  final VoidCallback? onThemeToggle;
  final bool isDarkMode;

  const MainNavigationScreen({
    super.key,
    this.onThemeToggle,
    this.isDarkMode = true,
  });

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    // Unlocking the vault counts as a dead man's switch check-in.
    final vault = VaultRecordsAdapter();
    connectSwitchToCloud().whenComplete(() => SwitchController.instance
        .onVaultUnlocked(records: vault.records(), ownerName: vault.ownerName));
    // A daily encrypted copy in the user's own Google Drive, if connected.
    DriveAutoBackup.maybeRun();
  }

  void _navigateToTab(int index) {
    setState(() => _currentIndex = index);
  }

  static const _destinations = [
    (label: 'Ledger', icon: Icons.notes_rounded),
    (label: 'Vault', icon: Icons.inventory_2_outlined),
    (label: 'Family', icon: Icons.people_outline_rounded),
    (label: 'Switch', icon: Icons.schedule_rounded),
    (label: 'More', icon: Icons.more_horiz_rounded),
  ];

  Widget _screen(int i) => switch (i) {
        0 => HomeDashboardScreen(onNavigateTab: _navigateToTab),
        1 => VaultIndexScreen(onChanged: () => setState(() {})),
        2 => const FamilyTab(),
        3 => const DeadMansSwitchScreen(),
        _ => MoreScreen(onThemeToggle: widget.onThemeToggle, isDarkMode: widget.isDarkMode),
      };

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final isWide = MediaQuery.of(context).size.width >= 840;

    final bodyContent = AnimatedSwitcher(
      duration: AppMotion.of(context, AppMotion.base),
      switchInCurve: AppMotion.ease,
      switchOutCurve: Curves.easeIn,
      child: KeyedSubtree(key: ValueKey(_currentIndex), child: _screen(_currentIndex)),
    );
    final body = Column(children: [const DriveReconnectBanner(), Expanded(child: bodyContent)]);

    if (isWide) {
      return Scaffold(
        body: Row(
          children: [
            Container(
              width: 232,
              decoration: BoxDecoration(color: l.paper, border: Border(right: BorderSide(color: l.rule))),
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 28, 24, 4),
                      child: Text('FamilyVault', style: Theme.of(context).textTheme.headlineSmall),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
                      child: Text(
                        StorageService.instance.activeMember?.name ?? 'My family',
                        style: TextStyle(fontFamily: AppFonts.serif, fontStyle: FontStyle.italic, fontSize: 16, color: l.muted),
                      ),
                    ),
                    for (var i = 0; i < _destinations.length; i++)
                      _SideItem(
                        label: _destinations[i].label,
                        icon: _destinations[i].icon,
                        selected: _currentIndex == i,
                        onTap: () => _navigateToTab(i),
                      ),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Add to vault'),
                          onPressed: () async {
                            if (await QuickAddMenu.show(context)) setState(() {});
                          },
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
                      child: MonoLabel('ENCRYPTED ON THIS DEVICE', size: 10.5),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(child: body),
          ],
        ),
      );
    }

    return Scaffold(
      body: body,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: l.rule))),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: _navigateToTab,
          destinations: _destinations
              .map((d) => NavigationDestination(icon: Icon(d.icon), label: d.label))
              .toList(),
        ),
      ),
    );
  }
}

class _SideItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _SideItem({required this.label, required this.icon, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: selected ? l.ink : Colors.transparent, width: 2)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: selected ? l.ink : l.muted),
            const SizedBox(width: 14),
            Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? l.ink : l.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The Vault tab: an index of everything stored, with counts.
class VaultIndexScreen extends StatelessWidget {
  final VoidCallback? onChanged;
  const VaultIndexScreen({super.key, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final storage = StorageService.instance;
    final l = context.ledger;
    final total = vaultSections.fold<int>(0, (n, s) => n + (s.count?.call(storage) ?? 0));
    return Scaffold(
      body: SafeArea(
        child: ResponsiveContent(
          maxWidth: 760,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
            children: [
              PageTitle(
                'The vault',
                actions: [
                  IconButton(
                    tooltip: 'Search the vault',
                    icon: const Icon(Icons.search),
                    onPressed: () => SearchScreen.open(context),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filled(
                    tooltip: 'Add to vault',
                    style: IconButton.styleFrom(backgroundColor: l.ink, foregroundColor: l.paper, minimumSize: const Size(44, 44)),
                    icon: const Icon(Icons.add),
                    onPressed: () async {
                      if (await QuickAddMenu.show(context)) onChanged?.call();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: MonoLabel('$total RECORDS · ENCRYPTED ON THIS DEVICE'),
              ),
              for (var i = 0; i < vaultSections.length; i++)
                LedgerRow(
                  topRule: i == 0,
                  title: vaultSections[i].title,
                  titleStyle: TextStyle(fontFamily: AppFonts.serif, fontSize: 20, color: l.ink),
                  note: vaultSections[i].note,
                  trailing: vaultSections[i].count == null
                      ? null
                      : Text('${vaultSections[i].count!(storage)}',
                          style: TextStyle(fontSize: 15, color: l.muted, fontFeatures: AppFonts.tabular)),
                  showChevron: true,
                  onTap: () async {
                    await vaultSections[i].open(context);
                    onChanged?.call();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The More tab: tools, then settings.
class MoreScreen extends StatelessWidget {
  final VoidCallback? onThemeToggle;
  final bool isDarkMode;

  const MoreScreen({super.key, this.onThemeToggle, this.isDarkMode = true});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ResponsiveContent(
          maxWidth: 760,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
            children: [
              const PageTitle('More'),
              const SectionHead('Tools'),
              for (var i = 0; i < toolSections.length; i++)
                LedgerRow(
                  topRule: i == 0,
                  title: toolSections[i].title,
                  note: toolSections[i].note,
                  showChevron: true,
                  onTap: () => toolSections[i].open(context),
                ),
              const SectionHead('Settings'),
              LedgerRow(
                topRule: true,
                title: 'Security, appearance & APIs',
                note: 'Passphrase, dark mode, valuation keys',
                showChevron: true,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => SettingsScreen(onThemeToggle: onThemeToggle ?? () {}, isDarkMode: isDarkMode),
                )),
              ),
              const PhoneSettings(),
              LedgerRow(
                key: const Key('more_privacy'),
                topRule: true,
                title: 'What leaves your phone',
                note: 'Privacy, in plain words',
                showChevron: true,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PrivacyScreen())),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 16, bottom: 6),
                child: Text('Appearance', style: TextStyle(fontSize: 15)),
              ),
              const AppearancePicker(),
              const Padding(
                padding: EdgeInsets.only(top: 20, bottom: 6),
                child: Text('Text size', style: TextStyle(fontSize: 15)),
              ),
              const TextSizePicker(),
            ],
          ),
        ),
      ),
    );
  }
}
