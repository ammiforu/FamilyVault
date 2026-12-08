import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/quick_add_menu.dart';
import 'bills_screen.dart';
import 'expiry_timeline_screen.dart';
import 'insurance_screen.dart';
import 'maintenance_screen.dart';
import 'profile_screen.dart';
import 'property_screen.dart';
import 'spreadsheet_screen.dart';
import 'vehicle_screen.dart';
import 'warranty_screen.dart';
import 'wealth_screen.dart';

class HomeDashboardScreen extends StatefulWidget {
  final ValueChanged<int> onNavigateTab;

  const HomeDashboardScreen({super.key, required this.onNavigateTab});

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 0);
  bool _hideNetWorth = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final storage = StorageService.instance;
    final activeMember = storage.activeMember;
    final alerts = storage.getUpcomingAlerts();
    final isWide = MediaQuery.of(context).size.width >= 840;

    final isEmptyVault = storage.items.isEmpty &&
        storage.wealthAccounts.isEmpty &&
        storage.vehicles.isEmpty &&
        storage.properties.isEmpty &&
        storage.warranties.isEmpty;

    final leftColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildNetWorthCard(storage),
        const SizedBox(height: 16),
        _buildGlanceCard(storage, theme),
        if (isEmptyVault) ...[
          const SizedBox(height: 16),
          _buildOnboardingCard(theme),
        ],
      ],
    );

    final rightColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Quick Actions', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 12),
        _buildQuickActionsGrid(theme),
        const SizedBox(height: 20),
        _buildAlertsSection(alerts, theme),
      ],
    );

    return Scaffold(
      body: SafeArea(
        child: ResponsiveContent(
          child: RefreshIndicator(
            onRefresh: () async => setState(() {}),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: [
                // HEADER
                Row(
                  children: [
                    if (!isWide) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [AppTheme.forestPrimary, AppTheme.emeraldAccent],
                          ),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(Icons.shield_rounded, color: Colors.white, size: 20),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isWide ? 'Family Overview' : 'FamilyVault',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                            ),
                          ),
                          Text(
                            'Active profile: ${activeMember?.name ?? "My Family"}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (!isWide) ...[
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                        onPressed: () async {
                          if (await QuickAddMenu.show(context)) {
                            setState(() {});
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                    ],
                    InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const ProfileScreen()),
                        );
                        setState(() {});
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: theme.cardTheme.color,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: theme.dividerTheme.color ?? theme.colorScheme.outlineVariant,
                          ),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 13,
                              backgroundColor: Color(activeMember?.colorValue ?? 0xFF0F766E),
                              child: Text(
                                (activeMember?.name.isNotEmpty ?? false) ? activeMember!.name[0] : 'F',
                                style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.bold),
                              ),
                            ),
                            if (isWide) ...[
                              const SizedBox(width: 8),
                              Text(
                                activeMember?.name ?? 'My Family',
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                if (isWide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 6, child: leftColumn),
                      const SizedBox(width: 20),
                      Expanded(flex: 5, child: rightColumn),
                    ],
                  )
                else ...[
                  leftColumn,
                  const SizedBox(height: 22),
                  rightColumn,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNetWorthCard(StorageService storage) {
    final assets = storage.totalAssets;
    final debts = storage.totalLiabilities;
    final total = assets + debts;
    final assetRatio = total > 0 ? (assets / total).clamp(0.0, 1.0) : 1.0;

    return GestureDetector(
      onTap: () => widget.onNavigateTab(2),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF0F3D3E), Color(0xFF0F766E), Color(0xFF059669)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F766E).withAlpha(55),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'FAMILY NET WORTH',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                  ),
                ),
                Row(
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => setState(() => _hideNetWorth = !_hideNetWorth),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(30),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Icon(
                          _hideNetWorth ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                          color: Colors.white,
                          size: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(30),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.lock_rounded, color: Colors.white, size: 12),
                          SizedBox(width: 4),
                          Text('Encrypted', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              _hideNetWorth ? '••••••••' : currencyFormat.format(storage.netWorth),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 38,
                fontWeight: FontWeight.w900,
                letterSpacing: -1.0,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 6,
                child: Row(
                  children: [
                    Expanded(
                      flex: (assetRatio * 100).round().clamp(1, 100),
                      child: Container(color: const Color(0xFF6EE7B7)),
                    ),
                    if (debts > 0)
                      Expanded(
                        flex: ((1 - assetRatio) * 100).round().clamp(1, 100),
                        child: Container(color: const Color(0xFFFCA5A5)),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _heroMetric(
                    'Total Assets',
                    _hideNetWorth ? '••••••' : currencyFormat.format(assets),
                    Icons.arrow_upward_rounded,
                    const Color(0xFF6EE7B7),
                  ),
                ),
                Container(width: 1, height: 28, color: Colors.white24),
                const SizedBox(width: 16),
                Expanded(
                  child: _heroMetric(
                    'Total Debts',
                    _hideNetWorth ? '••••••' : currencyFormat.format(debts),
                    Icons.arrow_downward_rounded,
                    const Color(0xFFFCA5A5),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGlanceCard(StorageService storage, ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _statBadge('${storage.items.length}', 'Docs', () => widget.onNavigateTab(1), theme),
            _statBadge('${storage.wealthAccounts.length}', 'Accounts', () => widget.onNavigateTab(2), theme),
            _statBadge('${storage.vehicles.length}', 'Vehicles', () => widget.onNavigateTab(3), theme),
            _statBadge('${storage.properties.length}', 'Homes', () => widget.onNavigateTab(4), theme),
            _statBadge('${storage.warranties.length}', 'Receipts', () {
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WarrantyScreen()));
            }, theme),
          ],
        ),
      ),
    );
  }

  Widget _buildOnboardingCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.rocket_launch_rounded, color: theme.colorScheme.primary, size: 20),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Set up your Family Vault',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Your vault is clean and ready. Start by adding your first real account, home, vehicle, or importing a Google Sheet.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.account_balance_rounded, size: 16),
                  label: const Text('Add Bank'),
                  onPressed: () async {
                    if (await WealthScreen.showAddAccountSheet(context)) setState(() {});
                  },
                ),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.home_work_rounded, size: 16),
                  label: const Text('Pin Home'),
                  onPressed: () async {
                    if (await PropertyScreen.showAddPropertySheet(context)) setState(() {});
                  },
                ),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.directions_car_rounded, size: 16),
                  label: const Text('Add Vehicle'),
                  onPressed: () async {
                    if (await VehicleScreen.showAddVehicleSheet(context)) setState(() {});
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.table_chart_rounded, size: 16),
                  label: const Text('Import Sheet'),
                  onPressed: () async {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SpreadsheetScreen()));
                    setState(() {});
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActionsGrid(ThemeData theme) {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 1.08,
      children: [
        _quickTile('Map & Homes', Icons.map_rounded, const Color(0xFF8B5CF6), () => widget.onNavigateTab(4), theme),
        _quickTile('Life / LIC', Icons.health_and_safety_rounded, const Color(0xFF6366F1), () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const InsuranceScreen()));
          setState(() {});
        }, theme),
        _quickTile('Vehicles', Icons.directions_car_rounded, const Color(0xFFF59E0B), () => widget.onNavigateTab(3), theme),
        _quickTile('Receipts', Icons.receipt_long_rounded, const Color(0xFF14B8A6), () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WarrantyScreen()));
          setState(() {});
        }, theme),
        _quickTile('Bills & Subs', Icons.repeat_rounded, const Color(0xFFEC4899), () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BillsScreen()));
          setState(() {});
        }, theme),
        _quickTile('Sheets Sync', Icons.table_chart_rounded, const Color(0xFF22C55E), () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SpreadsheetScreen()));
          setState(() {});
        }, theme),
      ],
    );
  }

  Widget _buildAlertsSection(
    List<({String title, String subtitle, bool isUrgent, int tabIndex})> alerts,
    ThemeData theme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Upcoming Alerts (${alerts.length})', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ExpiryTimelineScreen())),
              child: const Text('Full Timeline →', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (alerts.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.emeraldAccent.withAlpha(28),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.check_circle_rounded, color: AppTheme.emeraldAccent, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'All caught up! No urgent renewals, oil changes, or warranty expirations.',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          ...alerts.map((a) {
            final alertColor = a.isUrgent ? Colors.redAccent : Colors.amber;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: alertColor.withAlpha(28),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      a.isUrgent ? Icons.priority_high_rounded : Icons.notifications_active_rounded,
                      color: alertColor,
                      size: 20,
                    ),
                  ),
                  title: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  subtitle: Text(a.subtitle, style: const TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    if (a.tabIndex == 5) {
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WarrantyScreen()));
                    } else if (a.tabIndex == 6) {
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const InsuranceScreen()));
                    } else if (a.tabIndex == 7) {
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MaintenanceScreen()));
                    } else {
                      widget.onNavigateTab(a.tabIndex);
                    }
                  },
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _heroMetric(String label, String val, IconData icon, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          val,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: 17,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _quickTile(String label, IconData icon, Color color, VoidCallback onTap, ThemeData theme) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withAlpha(26),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statBadge(String count, String label, VoidCallback onTap, ThemeData theme) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          children: [
            Text(
              count,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 19,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
