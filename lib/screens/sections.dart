import 'package:flutter/material.dart';

import '../services/storage_service.dart';
import '../legacy/legacy_guide_screen.dart';
import '../sync/sync_screen.dart';
import 'autofill_setup_screen.dart';
import 'backup_screen.dart';
import 'bank_link_screen.dart';
import 'bills_screen.dart';
import 'credit_score_screen.dart';
import 'emergency_screen.dart';
import 'expiry_timeline_screen.dart';
import 'family_view_screen.dart';
import 'health_screen.dart';
import 'insurance_screen.dart';
import 'maintenance_screen.dart';
import 'password_generator_screen.dart';
import 'password_health_screen.dart';
import 'password_import_screen.dart';
import 'profile_screen.dart';
import 'property_screen.dart';
import 'spreadsheet_screen.dart';
import 'vault_screen.dart';
import 'vehicle_screen.dart';
import 'warranty_screen.dart';
import 'wealth_screen.dart';

/// One place that lists what the vault holds, so the Ledger, the Vault index
/// and the desktop sidebar always agree on names, order and counts.
class VaultSection {
  final String title;
  final String note;
  final int Function(StorageService s)? count;
  final WidgetBuilder builder;

  const VaultSection(this.title, this.note, this.builder, {this.count});

  Future<void> open(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(builder: builder));
}

final vaultSections = <VaultSection>[
  VaultSection('Documents & logins', 'IDs, deeds, passwords, notes', (_) => const VaultScreen(), count: (s) => s.items.length),
  VaultSection('Homes & land', 'Properties on a map, tax dates, values', (_) => const PropertyScreen(), count: (s) => s.properties.length),
  VaultSection('Money', 'Bank, investment and loan accounts', (_) => const WealthScreen(), count: (s) => s.wealthAccounts.length),
  VaultSection('Credit scores', 'Scores and when to check again', (_) => const CreditScoreScreen(), count: (s) => s.latestCreditScores.length),
  VaultSection('Policies', 'Insurance and LIC, nominees, claims', (_) => const InsuranceScreen(), count: (s) => s.policies.length),
  VaultSection('Vehicles', 'Registration, insurance, service', (_) => const VehicleScreen(), count: (s) => s.vehicles.length),
  VaultSection(
    'Receipts & warranties',
    'Photos, serial numbers, coverage',
    (_) => const WarrantyScreen(),
    count: (s) => s.warranties.length,
  ),
  VaultSection('Bills', 'Recurring bills and subscriptions', (_) => const BillsScreen(), count: (s) => s.bills.length),
  VaultSection('Health', 'Blood groups, allergies, doctors, vaccines', (_) => const HealthScreen(), count: (s) => s.healthRecords.length),
  VaultSection('Home upkeep', 'Filters, alarms, servicing', (_) => const MaintenanceScreen(), count: (s) => s.maintenanceTasks.length),
  VaultSection('Emergency card', 'Who to call, medical alerts', (_) => const EmergencyScreen()),
];

final toolSections = <VaultSection>[
  VaultSection('If something happens', 'Checklist, wishes, letters, will outline', (_) => const LegacyGuideScreen()),
  VaultSection('Everything that expires', 'One timeline of renewals', (_) => const ExpiryTimelineScreen()),
  VaultSection('What my family sees', 'Who can open which records', (_) => const FamilyViewScreen()),
  VaultSection('Password health', 'Weak, reused and old passwords', (_) => const PasswordHealthScreen()),
  VaultSection('Autofill', 'Fill logins in other apps', (_) => const AutofillSetupScreen()),
  VaultSection('Import passwords', 'From Chrome / Google Password Manager', (_) => const PasswordImportScreen()),
  VaultSection('Link banks', 'Balances update themselves, read-only', (_) => const BankLinkScreen()),
  VaultSection('Import from a sheet', 'Google Sheets link or CSV', (_) => const SpreadsheetScreen()),
  VaultSection('Sync devices', 'Keep several phones in step via your Drive', (_) => const SyncScreen()),
  VaultSection('Backup & restore', 'Encrypted .fvbackup files', (_) => const BackupScreen()),
  VaultSection('Password generator', 'Strong random passwords', (_) => const PasswordGeneratorScreen()),
  VaultSection('Profiles on this device', 'Switch whose view you see', (_) => const ProfileScreen()),
];
