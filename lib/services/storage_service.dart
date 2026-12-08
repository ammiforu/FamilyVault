import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/family_member.dart';
import '../models/health_record.dart';
import '../models/home_maintenance_task.dart';
import '../models/insurance_policy.dart';
import '../models/property_asset.dart';
import '../models/recurring_bill.dart';
import '../models/vault_item.dart';
import '../models/vehicle.dart';
import '../models/warranty_receipt.dart';
import '../models/wealth_account.dart';
import 'encryption_service.dart';

class StorageService {
  static const String _keyPinHash = 'master_pin_hash';
  static const String _keyHasSetup = 'vault_is_setup';
  static const String _keyWebBundle = 'family_vault_web_bundle_v2';
  static const String _vaultFileName = 'family_vault_bundle_v2.enc';

  static final StorageService instance = StorageService._internal();
  StorageService._internal();

  List<VaultItem> _items = [];
  List<WealthAccount> _wealthAccounts = [];
  List<Vehicle> _vehicles = [];
  List<PropertyAsset> _properties = [];
  List<WarrantyReceipt> _warranties = [];
  List<FamilyMember> _members = [];
  List<InsurancePolicy> _policies = [];
  List<RecurringBill> _bills = [];
  List<HealthRecord> _healthRecords = [];
  List<HomeMaintenanceTask> _maintenanceTasks = [];
  String _activeMemberId = '';
  Map<String, double> _exchangeRates = {'USD': 1.0};
  String _rentcastApiKey = '';
  String _marketcheckApiKey = '';
  String _defaultZipCode = '';

  String _currentSessionPin = '';

  List<VaultItem> get items => List.unmodifiable(_items);
  List<WealthAccount> get wealthAccounts => List.unmodifiable(_wealthAccounts);
  List<Vehicle> get vehicles => List.unmodifiable(_vehicles);
  List<PropertyAsset> get properties => List.unmodifiable(_properties);
  List<WarrantyReceipt> get warranties => List.unmodifiable(_warranties);
  List<FamilyMember> get members => List.unmodifiable(_members);
  List<InsurancePolicy> get policies => List.unmodifiable(_policies);
  List<RecurringBill> get bills => List.unmodifiable(_bills);
  List<HealthRecord> get healthRecords => List.unmodifiable(_healthRecords);
  List<HomeMaintenanceTask> get maintenanceTasks => List.unmodifiable(_maintenanceTasks);
  String get activeMemberId => _activeMemberId;
  Map<String, double> get exchangeRates => _exchangeRates;
  String get rentcastApiKey => _rentcastApiKey;
  String get marketcheckApiKey => _marketcheckApiKey;
  String get defaultZipCode => _defaultZipCode;

  Future<void> updateValuationApiKeys({
    required String rentcastKey,
    required String marketcheckKey,
    required String defaultZip,
  }) async {
    _rentcastApiKey = rentcastKey.trim();
    _marketcheckApiKey = marketcheckKey.trim();
    _defaultZipCode = defaultZip.trim();
    await saveVaultBundle();
  }

  Future<void> updateExchangeRates(Map<String, double> rates) async {
    if (rates.isNotEmpty) {
      _exchangeRates = rates;
      await saveVaultBundle();
    }
  }

  double _toUsd(double amount, String currency) {
    if (currency == 'USD') return amount;
    final rate = _exchangeRates[currency];
    if (rate == null || rate == 0) return amount;
    return amount / rate;
  }

  Future<void> clearAllDataAndStartFresh() async {
    await _initEmptyVault();
  }

  Future<void> _initEmptyVault() async {
    _items = [];
    _wealthAccounts = [];
    _vehicles = [];
    _properties = [];
    _warranties = [];
    _policies = [];
    _bills = [];
    _healthRecords = [];
    _maintenanceTasks = [];
    _members = [
      FamilyMember(
        id: 'member_primary',
        name: 'My Family',
        role: 'Admin',
        colorValue: 0xFF10B981,
        isCurrentUser: true,
      ),
    ];
    _activeMemberId = 'member_primary';
    await saveVaultBundle();
  }

  List<({String title, String subtitle, bool isUrgent, int tabIndex})> getUpcomingAlerts() {
    final alerts = <({String title, String subtitle, bool isUrgent, int tabIndex})>[];

    for (final v in _vehicles) {
      if (v.isOilChangeDue) {
        alerts.add((
          title: '${v.nickname}: Oil Change Due',
          subtitle: 'Current ${v.currentMileage} mi (due at ${v.oilChangeDueMileage} mi)',
          isUrgent: true,
          tabIndex: 3,
        ));
      }
      final regDays = v.daysUntilRegistrationExpires;
      if (regDays != null && regDays <= 45) {
        alerts.add((
          title: '${v.nickname}: Registration',
          subtitle: regDays < 0 ? 'Expired ${regDays.abs()} days ago' : 'Expires in $regDays days',
          isUrgent: regDays <= 14,
          tabIndex: 3,
        ));
      }
    }

    for (final w in _warranties) {
      final days = w.daysUntilWarrantyExpires;
      if (days >= 0 && days <= 45) {
        alerts.add((
          title: '${w.itemName}: Warranty',
          subtitle: 'Expires in $days days (${w.storeMerchant})',
          isUrgent: days <= 14,
          tabIndex: 5,
        ));
      }
    }

    for (final p in _properties) {
      if (p.propertyTaxDueDate != null) {
        final days = p.propertyTaxDueDate!.difference(DateTime.now()).inDays;
        if (days <= 60) {
          alerts.add((
            title: '${p.title}: Property Tax',
            subtitle: days < 0 ? 'Past due by ${days.abs()} days' : 'Due in $days days',
            isUrgent: days <= 15,
            tabIndex: 4,
          ));
        }
      }
    }

    for (final pol in _policies) {
      final days = pol.daysUntilNextPremium;
      if (days != null && days <= 30) {
        alerts.add((
          title: '${pol.provider}: ${pol.policyName}',
          subtitle: days < 0 ? 'Premium overdue by ${days.abs()} days' : 'Premium due in $days days',
          isUrgent: days <= 7,
          tabIndex: 6,
        ));
      }
    }

    for (final task in _maintenanceTasks) {
      if (task.daysUntilDue <= 14) {
        alerts.add((
          title: 'Home: ${task.taskName}',
          subtitle: task.isDue ? 'Overdue by ${task.daysUntilDue.abs()} days' : 'Due in ${task.daysUntilDue} days',
          isUrgent: task.isDue,
          tabIndex: 7,
        ));
      }
    }

    return alerts;
  }

  /// Unified Expiry Timeline across Passports/Docs, Vehicles, Insurance, Warranties & Maintenance.
  List<({String title, String category, String subtitle, DateTime date, int daysLeft})> getUnifiedExpiries() {
    final list = <({String title, String category, String subtitle, DateTime date, int daysLeft})>[];
    final now = DateTime.now();

    for (final v in _vehicles) {
      if (v.registrationExpiry != null) {
        list.add((
          title: '${v.nickname} Registration',
          category: 'Vehicle',
          subtitle: 'Plate ${v.licensePlate}',
          date: v.registrationExpiry!,
          daysLeft: v.registrationExpiry!.difference(now).inDays,
        ));
      }
      if (v.insuranceExpiry != null) {
        list.add((
          title: '${v.nickname} Auto Insurance',
          category: 'Vehicle',
          subtitle: v.insuranceCompany,
          date: v.insuranceExpiry!,
          daysLeft: v.insuranceExpiry!.difference(now).inDays,
        ));
      }
    }

    for (final w in _warranties) {
      list.add((
        title: '${w.itemName} Warranty',
        category: 'Warranty',
        subtitle: w.storeMerchant,
        date: w.warrantyExpiryDate,
        daysLeft: w.daysUntilWarrantyExpires,
      ));
    }

    for (final pol in _policies) {
      if (pol.nextPremiumDueDate != null) {
        list.add((
          title: '${pol.policyName} Premium',
          category: 'Insurance/LIC',
          subtitle: '${pol.provider} (${pol.policyNumber})',
          date: pol.nextPremiumDueDate!,
          daysLeft: pol.nextPremiumDueDate!.difference(now).inDays,
        ));
      }
      if (pol.maturityOrExpiryDate != null) {
        list.add((
          title: '${pol.policyName} Maturity/Expiry',
          category: 'Insurance/LIC',
          subtitle: pol.provider,
          date: pol.maturityOrExpiryDate!,
          daysLeft: pol.maturityOrExpiryDate!.difference(now).inDays,
        ));
      }
    }

    for (final p in _properties) {
      if (p.propertyTaxDueDate != null) {
        list.add((
          title: '${p.title} Property Tax',
          category: 'Property',
          subtitle: p.fullAddress,
          date: p.propertyTaxDueDate!,
          daysLeft: p.propertyTaxDueDate!.difference(now).inDays,
        ));
      }
    }

    for (final t in _maintenanceTasks) {
      list.add((
        title: t.taskName,
        category: 'Home Care',
        subtitle: t.area,
        date: t.nextDueDate,
        daysLeft: t.daysUntilDue,
      ));
    }

    list.sort((a, b) => a.daysLeft.compareTo(b.daysLeft));
    return list;
  }

  FamilyMember? get activeMember {
    try {
      return _members.firstWhere((m) => m.id == _activeMemberId);
    } catch (_) {
      return _members.isNotEmpty ? _members.first : null;
    }
  }

  void setActiveMember(String id) {
    _activeMemberId = id;
    for (final m in _members) {
      m.isCurrentUser = (m.id == id);
    }
    saveVaultBundle();
  }

  void setSessionPin(String pin) {
    _currentSessionPin = pin;
  }

  void clearSession() {
    _currentSessionPin = '';
  }

  Future<bool> isVaultConfigured() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyHasSetup) ?? false;
  }

  Future<void> setupMasterPin(String newPin) async {
    final prefs = await SharedPreferences.getInstance();
    final hash = EncryptionService.hashPin(newPin);
    await prefs.setString(_keyPinHash, hash);
    await prefs.setBool(_keyHasSetup, true);
    _currentSessionPin = newPin;

    if (_members.isEmpty) {
      await _initEmptyVault();
    } else {
      // Re-encrypt existing vault bundle with the new PIN
      await saveVaultBundle();
    }
  }

  Future<bool> verifyMasterPin(String enteredPin) async {
    final prefs = await SharedPreferences.getInstance();
    final hash = prefs.getString(_keyPinHash) ?? '';
    if (hash.isEmpty) return false;

    final isValid = EncryptionService.verifyPin(enteredPin, hash);
    if (isValid) {
      _currentSessionPin = enteredPin;
    }
    return isValid;
  }

  // NET WORTH CALCULATIONS
  double get totalAssets {
    double sum = 0.0;
    for (final a in _wealthAccounts) {
      if (!a.isLiability) sum += _toUsd(a.balance, a.currency);
    }
    for (final v in _vehicles) {
      sum += v.estimatedValue;
    }
    for (final p in _properties) {
      sum += p.estimatedMarketValue;
    }
    return sum;
  }

  double get totalLiabilities {
    double sum = 0.0;
    for (final a in _wealthAccounts) {
      if (a.isLiability) sum += _toUsd(a.balance, a.currency);
    }
    for (final p in _properties) {
      sum += p.mortgageRemaining;
    }
    return sum;
  }

  double get netWorth => totalAssets - totalLiabilities;

  Future<File> _getLocalBundleFile() async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/$_vaultFileName');
  }

  Future<void> loadVaultBundle() async {
    try {
      String encryptedContent = '';
      if (kIsWeb) {
        final prefs = await SharedPreferences.getInstance();
        encryptedContent = prefs.getString(_keyWebBundle) ?? '';
      } else {
        final file = await _getLocalBundleFile();
        if (!await file.exists()) {
          await _initEmptyVault();
          return;
        }
        encryptedContent = await file.readAsString();
      }

      if (encryptedContent.trim().isEmpty) {
        await _initEmptyVault();
        return;
      }

      final plainJson = EncryptionService.decryptPayload(encryptedContent, _currentSessionPin);
      if (plainJson.isEmpty) {
        await _initEmptyVault();
        return;
      }

      final Map<String, dynamic> data = json.decode(plainJson) as Map<String, dynamic>;

      _items = (data['items'] as List<dynamic>?)
              ?.map((e) => VaultItem.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      _wealthAccounts = (data['wealthAccounts'] as List<dynamic>?)
              ?.map((e) => WealthAccount.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      _vehicles = (data['vehicles'] as List<dynamic>?)
              ?.map((e) => Vehicle.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      _properties = (data['properties'] as List<dynamic>?)
              ?.map((e) => PropertyAsset.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      _warranties = (data['warranties'] as List<dynamic>?)
              ?.map((e) => WarrantyReceipt.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      _members = (data['members'] as List<dynamic>?)
              ?.map((e) => FamilyMember.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      _policies = (data['policies'] as List<dynamic>?)
              ?.map((e) => InsurancePolicy.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      _bills = (data['bills'] as List<dynamic>?)
              ?.map((e) => RecurringBill.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      _healthRecords = (data['healthRecords'] as List<dynamic>?)
              ?.map((e) => HealthRecord.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      _maintenanceTasks = (data['maintenanceTasks'] as List<dynamic>?)
              ?.map((e) => HomeMaintenanceTask.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];

      _activeMemberId = data['activeMemberId'] as String? ?? (_members.isNotEmpty ? _members.first.id : '');
      _rentcastApiKey = data['rentcastApiKey'] as String? ?? '';
      _marketcheckApiKey = data['marketcheckApiKey'] as String? ?? '';
      _defaultZipCode = data['defaultZipCode'] as String? ?? '';
      final savedRates = data['exchangeRates'] as Map<String, dynamic>?;
      if (savedRates != null && savedRates.isNotEmpty) {
        _exchangeRates = savedRates.map((k, v) => MapEntry(k, (v as num).toDouble()));
      }

      if (_members.isEmpty) {
        await _initEmptyVault();
      }
    } catch (_) {
      if (_members.isEmpty) {
        await _initEmptyVault();
      }
    }
  }

  Future<void> saveVaultBundle() async {
    try {
      final bundleMap = {
        'version': 2,
        'updatedAt': DateTime.now().toIso8601String(),
        'activeMemberId': _activeMemberId,
        'rentcastApiKey': _rentcastApiKey,
        'marketcheckApiKey': _marketcheckApiKey,
        'defaultZipCode': _defaultZipCode,
        'exchangeRates': _exchangeRates,
        'items': _items.map((e) => e.toJson()).toList(),
        'wealthAccounts': _wealthAccounts.map((e) => e.toJson()).toList(),
        'vehicles': _vehicles.map((e) => e.toJson()).toList(),
        'properties': _properties.map((e) => e.toJson()).toList(),
        'warranties': _warranties.map((e) => e.toJson()).toList(),
        'members': _members.map((e) => e.toJson()).toList(),
        'policies': _policies.map((e) => e.toJson()).toList(),
        'bills': _bills.map((e) => e.toJson()).toList(),
        'healthRecords': _healthRecords.map((e) => e.toJson()).toList(),
        'maintenanceTasks': _maintenanceTasks.map((e) => e.toJson()).toList(),
      };

      final jsonString = json.encode(bundleMap);
      final encryptedContent = EncryptionService.encryptPayload(jsonString, _currentSessionPin);
      if (kIsWeb) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_keyWebBundle, encryptedContent);
      } else {
        final file = await _getLocalBundleFile();
        await file.writeAsString(encryptedContent, flush: true);
      }
    } catch (_) {}
  }

  // CRUD FOR ALL CATEGORIES
  Future<void> addItem(VaultItem item) => addVaultItem(item);
  Future<void> updateItem(VaultItem item) => updateVaultItem(item);
  Future<void> deleteItem(String id) => deleteVaultItem(id);
  String exportToCsv() => exportAllToCsv();
  Future<int> importFromCsv(String content) => importSmartCsv(content);

  Future<void> toggleFavorite(String id) async {
    final idx = _items.indexWhere((it) => it.id == id);
    if (idx != -1) {
      _items[idx] = _items[idx].copyWith(isFavorite: !_items[idx].isFavorite);
      await saveVaultBundle();
    }
  }

  Future<void> addVaultItem(VaultItem item) async {
    _items.insert(0, item);
    await saveVaultBundle();
  }

  Future<void> updateVaultItem(VaultItem item) async {
    final idx = _items.indexWhere((it) => it.id == item.id);
    if (idx != -1) {
      _items[idx] = item;
      await saveVaultBundle();
    }
  }

  Future<void> deleteVaultItem(String id) async {
    _items.removeWhere((it) => it.id == id);
    await saveVaultBundle();
  }

  Future<void> addWealthAccount(WealthAccount account) async {
    _wealthAccounts.insert(0, account);
    await saveVaultBundle();
  }

  Future<void> updateWealthAccount(WealthAccount account) async {
    final idx = _wealthAccounts.indexWhere((a) => a.id == account.id);
    if (idx != -1) {
      _wealthAccounts[idx] = account;
      await saveVaultBundle();
    }
  }

  Future<void> deleteWealthAccount(String id) async {
    _wealthAccounts.removeWhere((a) => a.id == id);
    await saveVaultBundle();
  }

  Future<void> addVehicle(Vehicle vehicle) async {
    _vehicles.insert(0, vehicle);
    await saveVaultBundle();
  }

  Future<void> updateVehicle(Vehicle vehicle) async {
    final idx = _vehicles.indexWhere((v) => v.id == vehicle.id);
    if (idx != -1) {
      _vehicles[idx] = vehicle;
      await saveVaultBundle();
    }
  }

  Future<void> deleteVehicle(String id) async {
    _vehicles.removeWhere((v) => v.id == id);
    await saveVaultBundle();
  }

  Future<void> addProperty(PropertyAsset property) async {
    _properties.insert(0, property);
    await saveVaultBundle();
  }

  Future<void> updateProperty(PropertyAsset property) async {
    final idx = _properties.indexWhere((p) => p.id == property.id);
    if (idx != -1) {
      _properties[idx] = property;
      await saveVaultBundle();
    }
  }

  Future<void> deleteProperty(String id) async {
    _properties.removeWhere((p) => p.id == id);
    await saveVaultBundle();
  }

  Future<void> addWarranty(WarrantyReceipt warranty) async {
    _warranties.insert(0, warranty);
    await saveVaultBundle();
  }

  Future<void> updateWarranty(WarrantyReceipt warranty) async {
    final idx = _warranties.indexWhere((w) => w.id == warranty.id);
    if (idx != -1) {
      _warranties[idx] = warranty;
      await saveVaultBundle();
    }
  }

  Future<void> deleteWarranty(String id) async {
    _warranties.removeWhere((w) => w.id == id);
    await saveVaultBundle();
  }

  Future<void> addFamilyMember(FamilyMember member) async {
    _members.add(member);
    await saveVaultBundle();
  }

  Future<void> deleteFamilyMember(String id) async {
    if (_members.length <= 1) return;
    _members.removeWhere((m) => m.id == id);
    if (_activeMemberId == id) {
      _activeMemberId = _members.first.id;
    }
    await saveVaultBundle();
  }

  // INSURANCE / LIC / CLAIMS CRUD
  Future<void> addPolicy(InsurancePolicy policy) async {
    _policies.insert(0, policy);
    await saveVaultBundle();
  }

  Future<void> updatePolicy(InsurancePolicy policy) async {
    final idx = _policies.indexWhere((p) => p.id == policy.id);
    if (idx != -1) {
      _policies[idx] = policy;
      await saveVaultBundle();
    }
  }

  Future<void> deletePolicy(String id) async {
    _policies.removeWhere((p) => p.id == id);
    await saveVaultBundle();
  }

  // RECURRING BILLS CRUD
  Future<void> addBill(RecurringBill bill) async {
    _bills.insert(0, bill);
    await saveVaultBundle();
  }

  Future<void> updateBill(RecurringBill bill) async {
    final idx = _bills.indexWhere((b) => b.id == bill.id);
    if (idx != -1) {
      _bills[idx] = bill;
      await saveVaultBundle();
    }
  }

  Future<void> deleteBill(String id) async {
    _bills.removeWhere((b) => b.id == id);
    await saveVaultBundle();
  }

  // HEALTH RECORDS CRUD
  Future<void> addHealthRecord(HealthRecord record) async {
    _healthRecords.insert(0, record);
    await saveVaultBundle();
  }

  Future<void> updateHealthRecord(HealthRecord record) async {
    final idx = _healthRecords.indexWhere((r) => r.id == record.id);
    if (idx != -1) {
      _healthRecords[idx] = record;
      await saveVaultBundle();
    }
  }

  Future<void> deleteHealthRecord(String id) async {
    _healthRecords.removeWhere((r) => r.id == id);
    await saveVaultBundle();
  }

  // HOME MAINTENANCE CRUD
  Future<void> addMaintenanceTask(HomeMaintenanceTask task) async {
    _maintenanceTasks.insert(0, task);
    await saveVaultBundle();
  }

  Future<void> updateMaintenanceTask(HomeMaintenanceTask task) async {
    final idx = _maintenanceTasks.indexWhere((t) => t.id == task.id);
    if (idx != -1) {
      _maintenanceTasks[idx] = task;
      await saveVaultBundle();
    }
  }

  Future<void> markMaintenanceDone(String id) async {
    final idx = _maintenanceTasks.indexWhere((t) => t.id == id);
    if (idx != -1) {
      _maintenanceTasks[idx].lastCompletedDate = DateTime.now();
      await saveVaultBundle();
    }
  }

  Future<void> deleteMaintenanceTask(String id) async {
    _maintenanceTasks.removeWhere((t) => t.id == id);
    await saveVaultBundle();
  }

  // SMART GOOGLE SHEETS PARSER & CSV EXPORT
  String exportAllToCsv() {
    final List<List<dynamic>> rows = [
      ['SECTION', 'NAME / TITLE', 'CATEGORY / TYPE', 'MEMBER', 'VALUE / SECRET', 'EXTRA / ADDRESS', 'EXPIRY / DUE', 'NOTES'],
      ..._wealthAccounts.map((a) => ['WEALTH', a.institution, a.accountType.displayName, a.assignedMember, '\$${a.balance.toStringAsFixed(2)}', a.maskedNumber, '-', a.notes]),
      ..._vehicles.map((v) => ['VEHICLE', '${v.year} ${v.make} ${v.model}', 'Vehicle', v.assignedMember, '\$${v.estimatedValue.toStringAsFixed(0)}', 'Plate: ${v.licensePlate} | Mileage: ${v.currentMileage}', v.registrationExpiry?.toIso8601String().substring(0, 10) ?? '-', 'Oil due at: ${v.oilChangeDueMileage} mi']),
      ..._properties.map((p) => ['PROPERTY', p.title, p.propertyType, p.assignedMember, '\$${p.estimatedMarketValue.toStringAsFixed(0)}', p.fullAddress, p.propertyTaxDueDate?.toIso8601String().substring(0, 10) ?? '-', 'Mortgage: \$${p.mortgageRemaining.toStringAsFixed(0)}']),
      ..._warranties.map((w) => ['WARRANTY', w.itemName, w.category, w.assignedMember, '\$${w.price.toStringAsFixed(2)}', 'Store: ${w.storeMerchant} | S/N: ${w.serialNumber}', w.warrantyExpiryDate.toIso8601String().substring(0, 10), w.notes]),
      ..._items.map((i) => ['VAULT', i.title, i.category.displayName, i.assignedMember, i.password, '${i.username} | ${i.url}', i.expiryDate, i.notes]),
    ];

    return rows.map((row) => row.map((cell) {
      final str = cell?.toString() ?? '';
      if (str.contains(',') || str.contains('"') || str.contains('\n') || str.contains('\r')) {
        return '"${str.replaceAll('"', '""')}"';
      }
      return str;
    }).join(',')).join('\n');
  }

  Future<int> importSmartCsv(String csvContent) async {
    try {
      final lines = csvContent.split(RegExp(r'\r?\n'));
      if (lines.length <= 1) return 0;

      int count = 0;
      const uuid = Uuid();

      for (int i = 1; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty) continue;
        final row = _parseCsvLine(line);
        if (row.isEmpty || row[0].isEmpty) continue;

        final firstCol = row[0].toUpperCase();
        final title = row.length > 1 ? row[1] : row[0];
        final type = row.length > 2 ? row[2] : '';
        final member = row.length > 3 && row[3].isNotEmpty ? row[3] : 'Entire Family';
        final val = row.length > 4 ? row[4] : '';
        final extra = row.length > 5 ? row[5] : '';
        final expiry = row.length > 6 ? row[6] : '';
        final notes = row.length > 7 ? row[7] : '';

        if (firstCol.contains('WEALTH') || type.toLowerCase().contains('bank') || type.toLowerCase().contains('savings')) {
          final balance = double.tryParse(val.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
          _wealthAccounts.add(WealthAccount(
            id: uuid.v4(),
            institution: title,
            accountType: type.toLowerCase().contains('credit') ? AccountType.creditCard : AccountType.checking,
            accountName: type,
            balance: balance,
            assignedMember: member,
            notes: notes,
          ));
          count++;
        } else if (firstCol.contains('VEHICLE') || type.toLowerCase().contains('car') || type.toLowerCase().contains('vehicle')) {
          final price = double.tryParse(val.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
          _vehicles.add(Vehicle(
            id: uuid.v4(),
            nickname: title,
            make: title.split(' ').first,
            model: title,
            year: DateTime.now().year,
            assignedMember: member,
            estimatedValue: price,
            registrationExpiry: DateTime.tryParse(expiry),
          ));
          count++;
        } else if (firstCol.contains('PROPERTY') || type.toLowerCase().contains('home') || type.toLowerCase().contains('land')) {
          final price = double.tryParse(val.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
          _properties.add(PropertyAsset(
            id: uuid.v4(),
            title: title,
            propertyType: type.isNotEmpty ? type : 'Real Estate',
            fullAddress: extra,
            estimatedMarketValue: price,
            assignedMember: member,
            notes: notes,
          ));
          count++;
        } else if (firstCol.contains('WARRANTY') || type.toLowerCase().contains('receipt') || type.toLowerCase().contains('electronics')) {
          final price = double.tryParse(val.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
          _warranties.add(WarrantyReceipt(
            id: uuid.v4(),
            itemName: title,
            category: type.isNotEmpty ? type : 'Home',
            storeMerchant: extra.isNotEmpty ? extra : 'Retail',
            purchaseDate: DateTime.now(),
            price: price,
            assignedMember: member,
            notes: notes,
          ));
          count++;
        } else {
          // Standard Vault Item
          _items.add(VaultItem(
            id: uuid.v4(),
            title: title,
            category: VaultCategory.fromString(type),
            assignedMember: member,
            password: val,
            username: extra,
            expiryDate: expiry,
            notes: notes,
          ));
          count++;
        }
      }

      await saveVaultBundle();
      return count;
    } catch (_) {
      return 0;
    }
  }

  static List<String> _parseCsvLine(String line) {
    final fields = <String>[];
    final sb = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < line.length; i++) {
      final char = line[i];
      if (char == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          sb.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (char == ',' && !inQuotes) {
        fields.add(sb.toString().trim());
        sb.clear();
      } else {
        sb.write(char);
      }
    }
    fields.add(sb.toString().trim());
    return fields;
  }

  // CLOUD BACKUP ENCRYPTED BUNDLE (JSON EXPORT/IMPORT)
  String exportCloudBackupJson() {
    final bundleMap = {
      'app': 'FamilyVault',
      'version': 2,
      'exportedAt': DateTime.now().toIso8601String(),
      'members': _members.map((e) => e.toJson()).toList(),
      'wealthAccounts': _wealthAccounts.map((e) => e.toJson()).toList(),
      'vehicles': _vehicles.map((e) => e.toJson()).toList(),
      'properties': _properties.map((e) => e.toJson()).toList(),
      'warranties': _warranties.map((e) => e.toJson()).toList(),
      'policies': _policies.map((e) => e.toJson()).toList(),
      'bills': _bills.map((e) => e.toJson()).toList(),
      'healthRecords': _healthRecords.map((e) => e.toJson()).toList(),
      'maintenanceTasks': _maintenanceTasks.map((e) => e.toJson()).toList(),
      'items': _items.map((e) => e.toJson()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(bundleMap);
  }

  Future<bool> restoreCloudBackupJson(String jsonString) async {
    try {
      final data = json.decode(jsonString) as Map<String, dynamic>;
      if (!data.containsKey('app') && !data.containsKey('items')) return false;

      if (data.containsKey('items')) {
        _items = (data['items'] as List<dynamic>)
            .map((e) => VaultItem.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      if (data.containsKey('wealthAccounts')) {
        _wealthAccounts = (data['wealthAccounts'] as List<dynamic>)
            .map((e) => WealthAccount.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      if (data.containsKey('vehicles')) {
        _vehicles = (data['vehicles'] as List<dynamic>)
            .map((e) => Vehicle.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      if (data.containsKey('properties')) {
        _properties = (data['properties'] as List<dynamic>)
            .map((e) => PropertyAsset.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      if (data.containsKey('warranties')) {
        _warranties = (data['warranties'] as List<dynamic>)
            .map((e) => WarrantyReceipt.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      if (data.containsKey('members')) {
        _members = (data['members'] as List<dynamic>)
            .map((e) => FamilyMember.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      if (data.containsKey('policies')) {
        _policies = (data['policies'] as List<dynamic>)
            .map((e) => InsurancePolicy.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      if (data.containsKey('bills')) {
        _bills = (data['bills'] as List<dynamic>)
            .map((e) => RecurringBill.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      if (data.containsKey('healthRecords')) {
        _healthRecords = (data['healthRecords'] as List<dynamic>)
            .map((e) => HealthRecord.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      if (data.containsKey('maintenanceTasks')) {
        _maintenanceTasks = (data['maintenanceTasks'] as List<dynamic>)
            .map((e) => HomeMaintenanceTask.fromJson(e as Map<String, dynamic>))
            .toList();
      }

      await saveVaultBundle();
      return true;
    } catch (_) {
      return false;
    }
  }
}
