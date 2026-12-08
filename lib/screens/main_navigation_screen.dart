import 'package:flutter/material.dart';
import '../dead_mans_switch/switch_controller.dart';
import '../dead_mans_switch/supabase_switch.dart';
import '../dead_mans_switch/switch_screen.dart';
import '../dead_mans_switch/vault_records_adapter.dart';
import '../theme/app_theme.dart';
import '../widgets/quick_add_menu.dart';
import 'backup_screen.dart';
import 'bills_screen.dart';
import 'emergency_screen.dart';
import 'expiry_timeline_screen.dart';
import 'health_screen.dart';
import 'home_dashboard_screen.dart';
import 'insurance_screen.dart';
import 'maintenance_screen.dart';
import 'password_generator_screen.dart';
import 'profile_screen.dart';
import 'property_screen.dart';
import 'settings_screen.dart';
import 'spreadsheet_screen.dart';
import 'vault_screen.dart';
import 'vehicle_screen.dart';
import 'warranty_screen.dart';
import 'wealth_screen.dart';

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
    connectSwitchToServer().whenComplete(() => SwitchController.instance
        .onVaultUnlocked(records: vault.records(), ownerName: vault.ownerName));
  }

  void _navigateToTab(int index) {
    setState(() => _currentIndex = index);
  }

  static const _destinations = [
    (label: 'Home', icon: Icons.home_outlined, selectedIcon: Icons.home_rounded),
    (label: 'Vault', icon: Icons.shield_outlined, selectedIcon: Icons.shield_rounded),
    (label: 'Wealth', icon: Icons.account_balance_wallet_outlined, selectedIcon: Icons.account_balance_wallet_rounded),
    (label: 'Vehicles', icon: Icons.directions_car_outlined, selectedIcon: Icons.directions_car_rounded),
    (label: 'Map', icon: Icons.map_outlined, selectedIcon: Icons.map_rounded),
    (label: 'More', icon: Icons.grid_view_outlined, selectedIcon: Icons.grid_view_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isWide = MediaQuery.of(context).size.width >= 840;

    final screens = [
      HomeDashboardScreen(onNavigateTab: _navigateToTab),
      const VaultScreen(),
      const WealthScreen(),
      const VehicleScreen(),
      const PropertyScreen(),
      _buildMoreHubScreen(),
    ];

    final bodyContent = AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      switchInCurve: Curves.easeOut,
      child: KeyedSubtree(
        key: ValueKey(_currentIndex),
        child: screens[_currentIndex],
      ),
    );

    if (isWide) {
      return Scaffold(
        body: Row(
          children: [
            Container(
              width: 220,
              decoration: BoxDecoration(
                color: theme.navigationBarTheme.backgroundColor,
                border: Border(
                  right: BorderSide(
                    color: theme.dividerTheme.color ?? theme.colorScheme.outlineVariant,
                  ),
                ),
              ),
              child: SafeArea(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [AppTheme.forestPrimary, AppTheme.emeraldAccent],
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.shield_rounded, color: Colors.white, size: 20),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'FamilyVault',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, letterSpacing: -0.3),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Quick Add', style: TextStyle(fontWeight: FontWeight.w700)),
                          onPressed: () async {
                            if (await QuickAddMenu.show(context)) {
                              setState(() {});
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        itemCount: _destinations.length,
                        itemBuilder: (ctx, i) {
                          final d = _destinations[i];
                          final selected = _currentIndex == i;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: ListTile(
                              dense: true,
                              selected: selected,
                              selectedTileColor: theme.colorScheme.primary.withAlpha(24),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              leading: Icon(
                                selected ? d.selectedIcon : d.icon,
                                color: selected ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
                                size: 21,
                              ),
                              title: Text(
                                d.label,
                                style: TextStyle(
                                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                  color: selected ? theme.colorScheme.primary : theme.colorScheme.onSurface,
                                ),
                              ),
                              onTap: () => _navigateToTab(i),
                            ),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Icon(Icons.lock_rounded, size: 14, color: theme.colorScheme.primary),
                          const SizedBox(width: 6),
                          Text(
                            'Local Encrypted Vault',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(child: bodyContent),
          ],
        ),
      );
    }

    return Scaffold(
      body: bodyContent,
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: theme.dividerTheme.color ?? theme.colorScheme.outlineVariant,
            ),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: _navigateToTab,
          destinations: _destinations
              .map(
                (d) => NavigationDestination(
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selectedIcon),
                  label: d.label,
                ),
              )
              .toList(),
        ),
      ),
    );
  }

  Widget _buildMoreHubScreen() {
    final theme = Theme.of(context);
    final isWide = MediaQuery.of(context).size.width >= 760;

    final groups = [
      (
        title: 'Protection & Health',
        items: [
          _HubItem(
            title: 'Insurance, LIC & Claims',
            subtitle: 'Policies, nominees, agents & claims',
            icon: Icons.health_and_safety_rounded,
            color: const Color(0xFF6366F1),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const InsuranceScreen())),
          ),
          _HubItem(
            title: 'Family Health & Vaccines',
            subtitle: 'Blood groups, allergies & doctors',
            icon: Icons.favorite_rounded,
            color: const Color(0xFFEF4444),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HealthScreen())),
          ),
          _HubItem(
            title: 'Emergency ICE Hub',
            subtitle: 'Instant contacts & medical alerts',
            icon: Icons.medical_services_rounded,
            color: const Color(0xFFDC2626),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EmergencyScreen())),
          ),
          _HubItem(
            title: "Dead Man's Switch",
            subtitle: 'Release records to trusted people if you stop checking in',
            icon: Icons.timer_outlined,
            color: const Color(0xFF7C3AED),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DeadMansSwitchScreen())),
          ),
          _HubItem(
            title: 'Unified Expiry Timeline',
            subtitle: 'Upcoming renewals sorted soonest',
            icon: Icons.hourglass_bottom_rounded,
            color: const Color(0xFFF97316),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ExpiryTimelineScreen())),
          ),
        ],
      ),
      (
        title: 'Home, Bills & Warranties',
        items: [
          _HubItem(
            title: 'Recurring Bills & Subs',
            subtitle: 'Monthly burn rate & auto-pay',
            icon: Icons.repeat_rounded,
            color: const Color(0xFFEC4899),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BillsScreen())),
          ),
          _HubItem(
            title: 'Receipts & Warranties',
            subtitle: 'Receipt photos, serial #s & coverage',
            icon: Icons.receipt_long_rounded,
            color: const Color(0xFF14B8A6),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WarrantyScreen())),
          ),
          _HubItem(
            title: 'Home Care Schedule',
            subtitle: 'HVAC filters, alarms & upkeep',
            icon: Icons.handyman_rounded,
            color: const Color(0xFFF59E0B),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MaintenanceScreen())),
          ),
          _HubItem(
            title: 'Family Profiles & Sharing',
            subtitle: 'Switch members & manage roles',
            icon: Icons.people_alt_rounded,
            color: const Color(0xFF3B82F6),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfileScreen())),
          ),
        ],
      ),
      (
        title: 'Sync, Backup & Security',
        items: [
          _HubItem(
            title: 'Google Sheets & Grid View',
            subtitle: 'Sync live Sheets URL or CSV',
            icon: Icons.table_chart_rounded,
            color: const Color(0xFF22C55E),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SpreadsheetScreen())),
          ),
          _HubItem(
            title: 'Cloud Backup & Privacy',
            subtitle: 'Export/restore encrypted bundles',
            icon: Icons.cloud_sync_rounded,
            color: const Color(0xFF6366F1),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BackupScreen())),
          ),
          _HubItem(
            title: 'Password Generator',
            subtitle: 'Create strong randomized keys',
            icon: Icons.key_rounded,
            color: const Color(0xFFD97706),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PasswordGeneratorScreen())),
          ),
          _HubItem(
            title: 'Vault Security & APIs',
            subtitle: 'Master PIN, theme, live valuation keys',
            icon: Icons.settings_rounded,
            color: const Color(0xFF64748B),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => SettingsScreen(
                onThemeToggle: widget.onThemeToggle ?? () {},
                isDarkMode: widget.isDarkMode,
              ),
            )),
          ),
        ],
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tools & Hub'),
      ),
      body: ResponsiveContent(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: groups.map((group) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.title.toUpperCase(),
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (isWide)
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: group.items.length,
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        childAspectRatio: 3.1,
                      ),
                      itemBuilder: (_, idx) => _buildHubCard(group.items[idx], theme),
                    )
                  else
                    Column(
                      children: group.items
                          .map((item) => Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: _buildHubCard(item, theme),
                              ))
                          .toList(),
                    ),
                ],
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildHubCard(_HubItem item, ThemeData theme) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: item.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: item.color.withAlpha(28),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(item.icon, color: item.color, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _HubItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _HubItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}
