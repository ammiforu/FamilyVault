import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cross_file/cross_file.dart';
import 'package:cryptography/cryptography.dart' show SecretKey;
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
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
import '../models/credit_score.dart';
import '../models/bank_link.dart';
import 'encryption_service.dart';
import 'vault_crypto.dart';

export 'vault_crypto.dart' show VaultCryptoException, PassphrasePolicy;

class StorageService {
  static const String _keyPinHash = 'master_pin_hash';
  static const String _keyHasSetup = 'vault_is_setup';
  static const String _keyKeyring = 'vault_keyring_v3';
  static const String _keyRecoveryKeyring = 'vault_recovery_keyring_v1';
  static const String _keyFailedAttempts = 'unlock_failed_attempts';
  static const String _keyLockedUntil = 'unlock_locked_until_ms';
  static const String _keyWebBundle = 'family_vault_web_bundle_v3';
  static const String _vaultFileName = 'family_vault_bundle_v3.enc';
  static const String _vaultContext = 'FamilyVault/vault/v3';
  // Old PIN + XOR format, read only once to migrate.
  static const String _keyLegacyWebBundle = 'family_vault_web_bundle_v2';
  static const String _legacyVaultFileName = 'family_vault_bundle_v2.enc';

  static final StorageService instance = StorageService._internal();
  StorageService._internal();

  List<VaultItem> _items = [];
  List<WealthAccount> _wealthAccounts = [];
  List<CreditScore> _creditScores = [];
  Map<String, dynamic> _syncMeta = {};
  DateTime? _lastSyncAt;
  Map<String, String> _legacyGuide = {};
  List<BankLink> _bankLinks = [];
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

  SecretKey? _dataKey;
  bool _legacyMigrationPending = false;

  /// True after opening with the recovery code, until a new passphrase is set.
  bool _needsNewPassphrase = false;
  bool get needsNewPassphrase => _needsNewPassphrase;

  /// Attachment paths in the last vault written to disk, so a photo that is
  /// removed or replaced can have its encrypted file deleted after the save.
  Set<String>? _savedAttachments;
  Future<void> _saveQueue = Future.value();

  List<VaultItem> get items => List.unmodifiable(_items);
  List<WealthAccount> get wealthAccounts => List.unmodifiable(_wealthAccounts);
  List<CreditScore> get creditScores => List.unmodifiable(_creditScores);

  /// Answers to the "if something happens" guide, by question id.
  Map<String, String> get legacyGuide => Map.unmodifiable(_legacyGuide);

  Future<void> setLegacyAnswer(String id, String answer) async {
    if (answer.trim().isEmpty) {
      _legacyGuide.remove(id);
    } else {
      _legacyGuide[id] = answer.trim();
    }
    await saveVaultBundle();
  }
  List<BankLink> get bankLinks => List.unmodifiable(_bankLinks);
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
    _creditScores = [];
    _syncMeta = {};
    _lastSyncAt = null;
    _legacyGuide = {};
    _bankLinks = [];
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

    for (final c in latestCreditScores) {
      final due = c.nextCheck;
      if (due == null) continue;
      list.add((
        title: '${c.member.isEmpty ? 'Credit' : c.member}’s credit score check',
        category: 'Credit',
        subtitle: 'Last ${c.score}${c.bureau.isEmpty ? '' : ' · ${c.bureau}'}',
        date: due,
        daysLeft: due.difference(now).inDays,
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

  // ---------------------------------------------------------------------------
  // SECURITY: passphrase, keyring, unlock throttling, legacy PIN migration
  // ---------------------------------------------------------------------------

  /// Which unlock screen to show.
  Future<VaultSecurityState> securityState() async {
    final prefs = await SharedPreferences.getInstance();
    if ((prefs.getString(_keyKeyring) ?? '').isNotEmpty) return VaultSecurityState.passphrase;
    if ((prefs.getString(_keyPinHash) ?? '').isNotEmpty) return VaultSecurityState.legacyPin;
    return VaultSecurityState.notSetUp;
  }

  Future<bool> isVaultConfigured() async =>
      (await securityState()) != VaultSecurityState.notSetUp;

  bool get isUnlocked => _dataKey != null;

  /// When the next unlock attempt is allowed, or null if allowed now.
  Future<DateTime?> unlockBlockedUntil() async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_keyLockedUntil) ?? 0;
    final until = DateTime.fromMillisecondsSinceEpoch(ms);
    return until.isAfter(DateTime.now()) ? until : null;
  }

  /// Wraps a passphrase/PIN check with brute-force throttling.
  /// The failure counter is bumped *before* the check, so killing the app
  /// mid-attempt does not give a free guess.
  Future<UnlockResult> _throttled(Future<bool> Function() attempt) async {
    final blocked = await unlockBlockedUntil();
    if (blocked != null) return UnlockResult.lockedOut(blocked);

    final prefs = await SharedPreferences.getInstance();
    final failures = (prefs.getInt(_keyFailedAttempts) ?? 0) + 1;
    await prefs.setInt(_keyFailedAttempts, failures);

    if (await attempt()) {
      await prefs.remove(_keyFailedAttempts);
      await prefs.remove(_keyLockedUntil);
      return const UnlockResult.success();
    }

    final delay = UnlockThrottle.delayAfter(failures);
    if (delay > Duration.zero) {
      final until = DateTime.now().add(delay);
      await prefs.setInt(_keyLockedUntil, until.millisecondsSinceEpoch);
      return UnlockResult.wrong(attemptsUsed: failures, lockedUntil: until);
    }
    return UnlockResult.wrong(attemptsUsed: failures);
  }

  /// First-time setup: creates a random data key protected by [passphrase],
  /// and a recovery code that also opens it. Returns the recovery code, which
  /// is shown once and never stored.
  Future<String> createVault(String passphrase) async {
    final (ring, dek) = await Keyring.create(passphrase);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyKeyring, ring.toJsonString());
    await prefs.setBool(_keyHasSetup, true);
    _dataKey = dek;
    final code = await _newRecoveryCode(dek);
    await _initEmptyVault();
    return code;
  }

  Future<String> _newRecoveryCode(SecretKey dek) async {
    final code = RecoveryCode.generate();
    final ring = await Keyring.wrap(dek, code);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyRecoveryKeyring, ring.toJsonString());
    return code;
  }

  /// Whether this vault has a recovery code.
  Future<bool> hasRecoveryCode() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_keyRecoveryKeyring) ?? '').isNotEmpty;
  }

  /// Makes a new recovery code for the open vault; the old one stops working.
  Future<String> makeNewRecoveryCode() async {
    final dek = _dataKey;
    if (dek == null) throw StateError('Vault is locked');
    return _newRecoveryCode(dek);
  }

  /// Opens the vault with the recovery code. Afterwards the user must choose
  /// a new passphrase ([setPassphraseAfterRecovery]).
  Future<UnlockResult> unlockWithRecoveryCode(String code) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyRecoveryKeyring) ?? '';
    if (raw.isEmpty) return const UnlockResult.wrong(attemptsUsed: 0);
    final ring = Keyring.fromJsonString(raw);
    final result = await _throttled(() async {
      if (!RecoveryCode.looksValid(code)) return false;
      try {
        _dataKey = await ring.unlock(RecoveryCode.normalize(code));
        return true;
      } on VaultCryptoException {
        return false;
      }
    });
    if (result.ok) {
      await loadVaultBundle();
      _needsNewPassphrase = true;
    }
    return result;
  }

  /// Sets a new passphrase for the open vault without the old one. Only
  /// allowed right after opening with the recovery code or a backup.
  Future<void> setPassphraseAfterRecovery(String newPassphrase) async {
    final dek = _dataKey;
    if (dek == null || !_needsNewPassphrase) throw StateError('Open the vault with the recovery code first');
    final ring = await Keyring.wrap(dek, newPassphrase);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyKeyring, ring.toJsonString());
    await prefs.setBool(_keyHasSetup, true);
    _needsNewPassphrase = false;
  }

  /// A key for one purpose (such as the sharing key in Drive), derived from
  /// the vault's data key. Null while locked. The same vault gives the same
  /// key on every device it is restored to.
  Future<SecretKey?> vaultSubKey(String purpose) async {
    final dek = _dataKey;
    return dek == null ? null : SubKeys.derive(dek, purpose);
  }

  /// Unlocks and loads the vault.
  Future<UnlockResult> unlock(String passphrase) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyKeyring) ?? '';
    if (raw.isEmpty) return const UnlockResult.wrong(attemptsUsed: 0);
    final ring = Keyring.fromJsonString(raw);

    final result = await _throttled(() async {
      try {
        _dataKey = await ring.unlock(passphrase);
        return true;
      } on VaultCryptoException {
        return false;
      }
    });
    if (result.ok) await loadVaultBundle();
    return result;
  }

  /// The open vault's data key, for fingerprint unlock to keep in the
  /// phone's hardware keystore. Null while locked.
  Future<List<int>?> currentDataKeyBytes() async => _dataKey?.extractBytes();

  /// Opens the vault with a data key kept by fingerprint unlock. Succeeds
  /// only if the key actually decrypts the saved vault; an empty or missing
  /// vault is refused so a stale key can never start a blank one.
  Future<bool> unlockWithDataKey(List<int> keyBytes) async {
    String encrypted = '';
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      encrypted = prefs.getString(_keyWebBundle) ?? '';
    } else {
      final file = await _getLocalBundleFile();
      if (await file.exists()) encrypted = await file.readAsString();
    }
    if (encrypted.trim().isEmpty) return false;
    final key = SecretKey(keyBytes);
    try {
      final plain = await VaultCrypto.decryptString(encrypted, key, context: _vaultContext);
      _dataKey = key;
      _applyBundleMap(json.decode(plain) as Map<String, dynamic>);
      _savedAttachments = _attachmentPaths();
      if (_members.isEmpty) await _initEmptyVault();
      _startAttachmentMigration();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Step 1 of upgrading an old PIN-protected vault: check the old PIN and
  /// read the old (weakly protected) data into memory.
  Future<UnlockResult> unlockLegacyPin(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    final hash = prefs.getString(_keyPinHash) ?? '';
    final result = await _throttled(() async => hash.isNotEmpty && EncryptionService.verifyPin(pin, hash));
    if (!result.ok) return result;

    String content = '';
    if (kIsWeb) {
      content = prefs.getString(_keyLegacyWebBundle) ?? '';
    } else {
      final f = await _legacyBundleFile();
      if (await f.exists()) content = await f.readAsString();
    }
    final plain = content.trim().isEmpty ? '' : EncryptionService.decryptPayload(content, pin);
    if (plain.isEmpty) {
      await _initEmptyVault(); // in memory only: nothing is written while locked
    } else {
      _applyBundleMap(json.decode(plain) as Map<String, dynamic>);
    }
    _legacyMigrationPending = true;
    return result;
  }

  /// Step 2: protect the data with a real passphrase and delete the old copy.
  Future<void> completeLegacyMigration(String newPassphrase) async {
    if (!_legacyMigrationPending) throw StateError('Old PIN not verified');
    final (ring, dek) = await Keyring.create(newPassphrase);
    _dataKey = dek;
    await _writeEncryptedBundle(); // new file first, so data is never lost
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyKeyring, ring.toJsonString());
    await prefs.setBool(_keyHasSetup, true);
    await prefs.remove(_keyPinHash);
    if (kIsWeb) {
      await prefs.remove(_keyLegacyWebBundle);
    } else {
      final f = await _legacyBundleFile();
      if (await f.exists()) await f.delete();
    }
    _legacyMigrationPending = false;
    _startAttachmentMigration();
  }

  /// Re-wraps the data key under a new passphrase. The vault file itself does
  /// not change. Returns a failed result if [currentPassphrase] is wrong.
  Future<UnlockResult> changePassphrase(String currentPassphrase, String newPassphrase) async {
    final prefs = await SharedPreferences.getInstance();
    final ring = Keyring.fromJsonString(prefs.getString(_keyKeyring)!);
    SecretKey? dek;
    final result = await _throttled(() async {
      try {
        dek = await ring.unlock(currentPassphrase);
        return true;
      } on VaultCryptoException {
        return false;
      }
    });
    if (!result.ok) return result;
    final newRing = await Keyring.wrap(dek!, newPassphrase);
    await prefs.setString(_keyKeyring, newRing.toJsonString());
    return result;
  }

  /// Locks the vault: forgets the key and drops decrypted data from memory.
  void clearSession() {
    _dataKey = null;
    _needsNewPassphrase = false;
    _attachmentMigration = null;
    _savedAttachments = null;
    _legacyMigrationPending = false;
    _items = [];
    _wealthAccounts = [];
    _creditScores = [];
    _syncMeta = {};
    _lastSyncAt = null;
    _legacyGuide = {};
    _bankLinks = [];
    _vehicles = [];
    _properties = [];
    _warranties = [];
    _members = [];
    _policies = [];
    _bills = [];
    _healthRecords = [];
    _maintenanceTasks = [];
    _rentcastApiKey = '';
    _marketcheckApiKey = '';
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

  Future<File> _legacyBundleFile() async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/$_legacyVaultFileName');
  }

  /// Loads and decrypts the vault. Throws if the stored data cannot be
  /// decrypted, instead of silently replacing it with an empty vault.
  Future<void> loadVaultBundle() async {
    final key = _dataKey;
    if (key == null) throw StateError('Vault is locked');

    String encryptedContent = '';
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      encryptedContent = prefs.getString(_keyWebBundle) ?? '';
    } else {
      final file = await _getLocalBundleFile();
      if (await file.exists()) encryptedContent = await file.readAsString();
    }

    if (encryptedContent.trim().isEmpty) {
      await _initEmptyVault();
      return;
    }

    final plainJson = await VaultCrypto.decryptString(encryptedContent, key, context: _vaultContext);
    _applyBundleMap(json.decode(plainJson) as Map<String, dynamic>);
    _savedAttachments = _attachmentPaths();
    if (_members.isEmpty) await _initEmptyVault();
    _startAttachmentMigration();
  }

  void _applyBundleMap(Map<String, dynamic> data) {
    _legacyGuide = {
      for (final e in ((data['legacyGuide'] as Map<String, dynamic>?) ?? const <String, dynamic>{}).entries) e.key: e.value.toString(),
    };
    _syncMeta = (data['syncMeta'] as Map?)?.cast<String, dynamic>() ?? {};
    _lastSyncAt = DateTime.tryParse('${data['lastSyncAt'] ?? ''}');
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
    _creditScores = (data['creditScores'] as List<dynamic>?)
            ?.map((e) => CreditScore.fromJson(e as Map<String, dynamic>))
            .toList() ??
        [];
    _bankLinks = (data['bankLinks'] as List<dynamic>?)
            ?.map((e) => BankLink.fromJson(e as Map<String, dynamic>))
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
  }

  Map<String, dynamic> _bundleMap() => {
        'version': 3,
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
        'creditScores': _creditScores.map((e) => e.toJson()).toList(),
        'legacyGuide': _legacyGuide,
        'syncMeta': _syncMeta,
        'lastSyncAt': _lastSyncAt?.toIso8601String(),
        'bankLinks': _bankLinks.map((e) => e.toJson()).toList(),
      };

  /// Encrypts and writes the vault. Writes are queued so two quick saves
  /// cannot interleave, and the file is replaced atomically.
  Future<void> saveVaultBundle() {
    final next = _saveQueue.then((_) => _writeEncryptedBundle()).catchError((Object e) {
      debugPrint('FamilyVault: save failed: $e');
    });
    _saveQueue = next;
    next.then((_) => onSaved?.call());
    return next;
  }

  /// Called after every save, e.g. to refresh expiry reminders.
  static void Function()? onSaved;

  Future<void> _writeEncryptedBundle() async {
    final key = _dataKey;
    if (key == null) return; // locked: never write plaintext or an empty vault
    final referenced = _attachmentPaths();
    final encryptedContent = await VaultCrypto.encryptString(
      json.encode(_bundleMap()),
      key,
      context: _vaultContext,
    );
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyWebBundle, encryptedContent);
    } else {
      final file = await _getLocalBundleFile();
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(encryptedContent, flush: true);
      await tmp.rename(file.path);
      final before = _savedAttachments;
      _savedAttachments = referenced;
      if (before != null) {
        for (final gone in before.difference(referenced)) {
          await _deleteKeptFile(gone);
        }
      }
    }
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

  /// Adds many vault items in one save (password import).
  Future<void> addVaultItems(List<VaultItem> items) async {
    if (items.isEmpty) return;
    _items.insertAll(0, items);
    await saveVaultBundle();
  }

  /// Replaces items in place by id (password import updates).
  Future<void> replaceVaultItems(List<VaultItem> items) async {
    for (final it in items) {
      final i = _items.indexWhere((e) => e.id == it.id);
      if (i >= 0) _items[i] = it;
    }
    await saveVaultBundle();
  }

  Future<void> saveCreditScore(CreditScore score) async {
    final i = _creditScores.indexWhere((e) => e.id == score.id);
    if (i >= 0) {
      _creditScores[i] = score;
    } else {
      _creditScores.insert(0, score);
    }
    await saveVaultBundle();
  }

  Future<void> deleteCreditScore(String id) async {
    _creditScores.removeWhere((e) => e.id == id);
    await saveVaultBundle();
  }

  /// The newest score per person, newest first.
  List<CreditScore> get latestCreditScores {
    final byMember = <String, CreditScore>{};
    for (final s in _creditScores) {
      final k = s.member.trim().toLowerCase();
      final cur = byMember[k];
      if (cur == null || s.checkedOn.isAfter(cur.checkedOn)) byMember[k] = s;
    }
    return byMember.values.toList()..sort((a, b) => b.checkedOn.compareTo(a.checkedOn));
  }

  Future<void> saveBankLink(BankLink link) async {
    final i = _bankLinks.indexWhere((e) => e.id == link.id);
    if (i >= 0) {
      _bankLinks[i] = link;
    } else {
      _bankLinks.add(link);
    }
    await saveVaultBundle();
  }

  /// Removes a link. Its accounts stay as ordinary manual accounts.
  Future<void> deleteBankLink(String id) async {
    _bankLinks.removeWhere((e) => e.id == id);
    for (final a in _wealthAccounts.where((a) => a.linkId == id)) {
      a.linkId = '';
      a.externalId = '';
    }
    await saveVaultBundle();
  }

  /// Merges balances from a linked bank: updates accounts already linked
  /// (keeping the person's own name, owner and notes), adds new ones.
  /// Returns how many accounts were added.
  Future<int> applyLinkedAccounts(String linkId, List<WealthAccount> fetched) async {
    var added = 0;
    for (final f in fetched) {
      final i = _wealthAccounts.indexWhere((a) => a.linkId == linkId && a.externalId == f.externalId);
      if (i >= 0) {
        final a = _wealthAccounts[i];
        a.balance = f.balance;
        a.currency = f.currency;
        a.lastUpdated = f.lastUpdated;
        if (a.maskedNumber.isEmpty) a.maskedNumber = f.maskedNumber;
      } else {
        _wealthAccounts.add(f..linkId = linkId);
        added++;
      }
    }
    await saveVaultBundle();
    return added;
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
      final records = _parseCsvRecords(csvContent);
      if (records.length <= 1) return 0;

      int count = 0;
      const uuid = Uuid();

      for (int i = 1; i < records.length; i++) {
        final row = records[i];
        if (row.isEmpty || row[0].isEmpty) continue;

        final firstCol = row[0].toUpperCase();
        // Files written by exportAllToCsv name their section exactly; trust
        // that over guessing from the type text ("Banking & cards" contains
        // "car"). Pasted sheets without a known section keep the guesses.
        const known = {'WEALTH', 'VEHICLE', 'PROPERTY', 'WARRANTY', 'VAULT'};
        final exact = known.contains(firstCol.trim());
        bool isSection(String name, bool guess) => exact ? firstCol.trim() == name : (firstCol.contains(name) || guess);
        final title = row.length > 1 ? row[1] : row[0];
        final type = row.length > 2 ? row[2] : '';
        final member = row.length > 3 && row[3].isNotEmpty ? row[3] : 'Entire Family';
        final val = row.length > 4 ? row[4] : '';
        final extra = row.length > 5 ? row[5] : '';
        final expiry = row.length > 6 ? row[6] : '';
        final notes = row.length > 7 ? row[7] : '';

        final lowType = type.toLowerCase();
        if (isSection('WEALTH', lowType.contains('bank') || lowType.contains('savings'))) {
          final balance = double.tryParse(val.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
          final kind = AccountType.values.where((t) => t.displayName.toLowerCase() == lowType).firstOrNull ??
              (lowType.contains('credit') ? AccountType.creditCard : AccountType.checking);
          if (_wealthAccounts.any((a) => a.institution == title && a.accountType == kind && a.balance == balance && a.assignedMember == member)) continue;
          _wealthAccounts.add(WealthAccount(
            id: uuid.v4(),
            institution: title,
            accountType: kind,
            accountName: type,
            balance: balance,
            assignedMember: member,
            notes: notes,
          ));
          count++;
        } else if (isSection('VEHICLE', RegExp(r'\b(cars?|vehicles?)\b').hasMatch(lowType))) {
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
        } else if (isSection('PROPERTY', RegExp(r'\b(home|land)\b').hasMatch(lowType))) {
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
        } else if (isSection('WARRANTY', lowType.contains('receipt') || lowType.contains('electronics'))) {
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
          final cat = VaultCategory.fromString(type);
          // Our own export writes "username | url" in one column; split it back.
          var user = extra;
          var link = '';
          final bar = exact ? extra.indexOf('|') : -1;
          if (bar >= 0) {
            user = extra.substring(0, bar).trim();
            link = extra.substring(bar + 1).trim();
          }
          if (_items.any((x) => x.title == title && x.category == cat && x.assignedMember == member && x.password == val && x.username == user)) continue;
          _items.add(VaultItem(
            id: uuid.v4(),
            title: title,
            category: cat,
            assignedMember: member,
            password: val,
            username: user,
            url: link,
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

  /// Splits CSV text into records. Quoted cells may contain commas, doubled
  /// quotes and line breaks; blank lines are skipped.
  static List<List<String>> _parseCsvRecords(String text) {
    final records = <List<String>>[];
    var fields = <String>[];
    final cell = StringBuffer();
    var inQuotes = false;
    void endCell() {
      fields.add(cell.toString().trim());
      cell.clear();
    }

    void endRecord() {
      endCell();
      if (fields.any((f) => f.isNotEmpty)) records.add(fields);
      fields = <String>[];
    }

    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          cell.write(ch);
        }
      } else if (ch == '"') {
        inQuotes = true;
      } else if (ch == ',') {
        endCell();
      } else if (ch == '\n' || ch == '\r') {
        if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        endRecord();
      } else {
        cell.write(ch);
      }
    }
    endRecord();
    return records;
  }


  // ---------------------------------------------------------------------------
  // DEVICE SYNC — see lib/sync. Records are exchanged with attachment paths
  // swapped for a name that is the same on every device.
  // ---------------------------------------------------------------------------

  /// Collections shared between devices. Bank links stay on the device that
  /// made them, and so do API keys and the active member.
  static const syncCollections = [
    'items', 'wealthAccounts', 'vehicles', 'properties', 'warranties', 'members',
    'policies', 'bills', 'healthRecords', 'maintenanceTasks', 'creditScores', 'legacyGuide',
  ];
  static const _syncPrefix = 'fvsync:';

  /// Bookkeeping the sync engine keeps between runs (ids, times, fingerprints).
  Map<String, dynamic> get syncMetaJson => _syncMeta;
  DateTime? get lastSyncAt => _lastSyncAt;

  static String? _syncNameOf(String path) {
    if (!path.endsWith(encryptedAttachmentSuffix)) return null;
    final name = path.split(RegExp(r'[\\/]')).last;
    return name.substring(0, name.length - encryptedAttachmentSuffix.length);
  }

  /// The records to share, with each stored photo or document named the same
  /// on every device. Also returns the file for each name.
  Future<({Map<String, List<Map<String, dynamic>>> records, Map<String, Uint8List> files})> syncSnapshot() async {
    final paths = {for (final p in _attachmentPaths()) p};
    final remap = <String, String>{};
    final files = <String, Uint8List>{};
    for (final p in paths) {
      final name = _syncNameOf(p);
      if (name == null) continue;
      try {
        files[name] = await readAttachment(p);
        remap['$p'] = '$_syncPrefix$name';
      } catch (_) {
        // A missing file stays a local path; the record still syncs.
      }
    }
    final b = _replacePaths(_bundleMap(), remap) as Map<String, dynamic>;
    final out = <String, List<Map<String, dynamic>>>{};
    for (final c in syncCollections) {
      if (c == 'legacyGuide') {
        out[c] = [for (final e in _legacyGuide.entries) {'id': e.key, 'answer': e.value}];
      } else {
        out[c] = [for (final r in (b[c] as List? ?? const [])) Map<String, dynamic>.from(r as Map)];
      }
    }
    return (records: out, files: files);
  }

  /// Puts merged records into the vault. [incoming] holds the files for
  /// names this device does not have yet.
  Future<void> applySync(
    Map<String, List<Map<String, dynamic>>> records,
    Map<String, dynamic> meta,
    Map<String, Uint8List> incoming,
  ) async {
    if (_dataKey == null) throw StateError('Vault is locked');
    final dir = kIsWeb ? null : await _attachmentsDir();
    final remap = <String, String>{};
    // Names already on this device.
    for (final p in _attachmentPaths()) {
      final n = _syncNameOf(p);
      if (n != null) remap['$_syncPrefix$n'] = p;
    }
    if (dir != null) {
      for (final e in incoming.entries) {
        final token = '$_syncPrefix${e.key}';
        final safe = e.key.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
        final file = File('${dir.path}/$safe$encryptedAttachmentSuffix');
        if (!await file.exists()) {
          await dir.create(recursive: true);
          final sealed = await VaultCrypto.encryptBytes(e.value, _dataKey!, aad: utf8.encode(_attachmentContext));
          final tmp = File('${file.path}.tmp');
          await tmp.writeAsBytes(sealed, flush: true);
          await tmp.rename(file.path);
        }
        remap[token] = file.path;
      }
    }
    final b = _bundleMap();
    for (final c in syncCollections) {
      final list = records[c];
      if (list == null) continue;
      if (c == 'legacyGuide') {
        b[c] = {for (final r in list) '${r['id']}': '${r['answer'] ?? ''}'};
      } else {
        b[c] = list;
      }
    }
    b['syncMeta'] = meta;
    b['lastSyncAt'] = DateTime.now().toIso8601String();
    _applyBundleMap(_replacePaths(b, remap) as Map<String, dynamic>);
    await saveVaultBundle();
  }

  /// Records that a sync finished with nothing to change locally.
  Future<void> markSynced(Map<String, dynamic> meta) async {
    _syncMeta = meta;
    _lastSyncAt = DateTime.now();
    await saveVaultBundle();
  }

  // ---------------------------------------------------------------------------
  // ENCRYPTED BACKUP FILE (.fvbackup) — vault data plus attached photos
  // ---------------------------------------------------------------------------

  /// Every attachment path referenced anywhere in the vault.
  Set<String> _attachmentPaths() => {
        for (final i in _items) if (i.attachmentPath.isNotEmpty) i.attachmentPath,
        for (final w in _warranties) if (w.imagePath.isNotEmpty) w.imagePath,
        for (final p in _policies) ...[
          if (p.policyDocPath.isNotEmpty) p.policyDocPath,
          if (p.claimDocPath.isNotEmpty) p.claimDocPath,
        ],
      };

  /// Builds an encrypted backup protected by [password]. The file can be
  /// restored on any device with just that password.
  Future<BackupExport> exportEncryptedBackup(String password) async {
    final (payload, included, missing) = await _backupPayload();
    final bytes = await EncryptedBackupFile.seal(payload, password);
    final stamp = DateTime.now().toIso8601String().substring(0, 10);
    return BackupExport(
      bytes: bytes,
      fileName: 'familyvault-backup-$stamp.fvbackup',
      photosIncluded: included,
      photosMissing: missing,
    );
  }

  /// Builds a backup that opens with the vault passphrase or the recovery
  /// code, with no separate password. Used for Google Drive backups.
  Future<BackupExport> exportKeyedBackup() async {
    final dek = _dataKey;
    if (dek == null) throw StateError('Vault is locked');
    final prefs = await SharedPreferences.getInstance();
    final keyring = prefs.getString(_keyKeyring) ?? '';
    if (keyring.isEmpty || _needsNewPassphrase) throw StateError('Choose a passphrase first');
    final recovery = prefs.getString(_keyRecoveryKeyring);
    final (payload, included, missing) = await _backupPayload();
    final bytes = await KeyedBackupFile.seal(payload,
        dataKey: dek, keyring: keyring, recoveryKeyring: (recovery ?? '').isEmpty ? null : recovery);
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '').substring(0, 15);
    return BackupExport(
      bytes: bytes,
      fileName: 'familyvault-backup-$stamp.fvbackup',
      photosIncluded: included,
      photosMissing: missing,
    );
  }

  /// Restores a backup made by [exportKeyedBackup], with the passphrase or
  /// recovery code it was made with. Works on a new phone (no vault yet) and
  /// replaces an open vault. The backup's own keys are kept, so the vault is
  /// the same vault as before: its passphrase and recovery code stay valid.
  Future<BackupRestore> restoreKeyedBackup(List<int> fileBytes, String secret) async {
    final opened = await KeyedBackupFile.open(fileBytes, secret);
    final data = json.decode(utf8.decode(opened.plain)) as Map<String, dynamic>;
    if (data['format'] != 'familyvault-backup') throw VaultCryptoException('Not a FamilyVault backup');
    final prefs = await SharedPreferences.getInstance();
    _dataKey = opened.dataKey;
    await prefs.setString(_keyKeyring, opened.keyring);
    if (opened.recoveryKeyring != null) {
      await prefs.setString(_keyRecoveryKeyring, opened.recoveryKeyring!);
    } else {
      await prefs.remove(_keyRecoveryKeyring);
    }
    await prefs.setBool(_keyHasSetup, true);
    await prefs.remove(_keyPinHash);
    // Opening with the recovery code means the passphrase was forgotten.
    _needsNewPassphrase = RecoveryCode.looksValid(secret) && opened.recoveryKeyring != null &&
        !await _opensKeyring(opened.keyring, secret);
    return _applyBackupPayload(data);
  }

  static Future<bool> _opensKeyring(String keyring, String secret) async {
    try {
      await Keyring.fromJsonString(keyring).unlock(secret);
      return true;
    } on VaultCryptoException {
      return false;
    }
  }

  Future<(List<int>, int, int)> _backupPayload() async {
    final attachments = <String, Map<String, String>>{};
    final missing = <String>[];
    for (final path in _attachmentPaths()) {
      try {
        final bytes = await _readAttachment(path);
        attachments[path] = {
          'name': _baseName(path),
          'data': base64.encode(bytes),
        };
      } catch (_) {
        missing.add(path);
      }
    }

    final payload = utf8.encode(json.encode({
      'app': 'FamilyVault',
      'format': 'familyvault-backup',
      'version': 3,
      'exportedAt': DateTime.now().toIso8601String(),
      'vault': _bundleMap(),
      'attachments': attachments,
    }));
    return (payload, attachments.length, missing.length);
  }

  /// Restores an encrypted backup, replacing the current vault contents.
  /// Throws [VaultCryptoException] on a wrong password or damaged file.
  Future<BackupRestore> restoreEncryptedBackup(List<int> fileBytes, String password) async {
    if (_dataKey == null) throw StateError('Vault is locked');
    if (KeyedBackupFile.isKeyed(fileBytes)) return restoreKeyedBackup(fileBytes, password);
    final plain = await EncryptedBackupFile.open(fileBytes, password);
    final data = json.decode(utf8.decode(plain)) as Map<String, dynamic>;
    if (data['format'] != 'familyvault-backup') {
      throw VaultCryptoException('Not a FamilyVault backup');
    }
    return _applyBackupPayload(data);
  }

  Future<BackupRestore> _applyBackupPayload(Map<String, dynamic> data) async {
    // Write photos back to disk and remember where they went.
    final attachments = (data['attachments'] as Map<String, dynamic>? ?? {});
    final remap = <String, String>{};
    for (final entry in attachments.entries) {
      final a = entry.value as Map<String, dynamic>;
      final bytes = base64.decode(a['data'] as String);
      remap[entry.key] = await _storeRestoredAttachment(a['name'] as String? ?? 'photo', bytes);
    }

    final vault = _replacePaths(data['vault'], remap) as Map<String, dynamic>;
    _applyBundleMap(vault);
    if (_members.isEmpty) {
      await _initEmptyVault();
    } else {
      await saveVaultBundle();
    }
    return BackupRestore(photosRestored: remap.length);
  }

  Future<List<int>> _readAttachment(String path) => readAttachment(path);

  /// Bytes of an attached photo or document, decrypted if it is one of the
  /// vault's encrypted files. Throws if it cannot be read.
  Future<Uint8List> readAttachment(String path) async {
    if (path.startsWith('data:')) return UriData.parse(path).contentAsBytes();
    final raw = await XFile(path).readAsBytes();
    if (!isEncryptedAttachment(path)) return raw;
    final key = _dataKey;
    if (key == null) throw StateError('Vault is locked');
    return VaultCrypto.decryptBytes(raw, key, aad: utf8.encode(_attachmentContext));
  }

  /// Attachment files on the device end in this and are AES-256-GCM
  /// ciphertext under the vault data key.
  static const String encryptedAttachmentSuffix = '.fvenc';
  static const String _attachmentContext = 'FamilyVault/attachment/v1';

  static bool isEncryptedAttachment(String path) => path.endsWith(encryptedAttachmentSuffix);

  /// Keeps a picked or camera photo inside the app's own folder, encrypted
  /// (the picker's copy lives in a cache that the phone may clear). The
  /// picker's own plaintext copy is deleted when it sits in the app cache.
  Future<String> keepAttachment(XFile file) async {
    final kept = await _storeRestoredAttachment(file.name, await file.readAsBytes());
    if (!kIsWeb) await _deleteIfAppOwned(file.path);
    return kept;
  }

  /// Keeps [bytes] (for example a scanned PDF) as an encrypted attachment and
  /// returns the path to store on the record.
  Future<String> keepAttachmentBytes(String name, List<int> bytes) => _storeRestoredAttachment(name, bytes);

  Future<String> _storeRestoredAttachment(String name, List<int> bytes) async {
    if (kIsWeb) {
      // GUESS: the web build has no app folder, so photos come back as
      // data: URIs kept inside the (encrypted) vault. Browser storage is
      // small (about 5 MB), so large photo sets may not fit on web.
      return UriData.fromBytes(bytes, mimeType: _mimeFor(name)).toString();
    }
    final key = _dataKey;
    if (key == null) throw StateError('Vault is locked');
    final dir = await _attachmentsDir();
    await dir.create(recursive: true);
    final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final file = File('${dir.path}/${const Uuid().v4()}_$safe$encryptedAttachmentSuffix');
    final sealed = await VaultCrypto.encryptBytes(bytes, key, aad: utf8.encode(_attachmentContext));
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(sealed, flush: true);
    await tmp.rename(file.path);
    return file.path;
  }

  Future<Directory> _attachmentsDir() async =>
      Directory('${(await getApplicationDocumentsDirectory()).path}/attachments');

  /// Deletes [path] only if it lives in this app's own documents or cache
  /// folder, so a photo in the phone's gallery is never touched.
  Future<void> _deleteIfAppOwned(String path) async {
    try {
      final roots = <String>[(await getApplicationDocumentsDirectory()).path];
      try {
        roots.add((await getTemporaryDirectory()).path);
      } catch (_) {}
      final abs = File(path).absolute.path;
      // Compare with one separator style: Windows paths can mix '/' and '\\'.
      String norm(String p) => p.replaceAll('\\', '/');
      if (!roots.any((r) => norm(abs).startsWith('${norm(r)}/'))) return;
      final f = File(abs);
      if (await f.exists()) await f.delete();
    } catch (e) {
      debugPrint('FamilyVault: could not remove plaintext copy: $e');
    }
  }

  Future<void>? _attachmentMigration;

  /// Encrypts photos saved by older versions as plain files, points the
  /// vault at the encrypted copies and deletes the plain ones. Safe to run
  /// more than once; files that are missing are left as they are.
  /// Returns how many files were encrypted.
  Future<int> encryptLegacyAttachments() async {
    final key = _dataKey;
    if (kIsWeb || key == null) return 0;
    final startedAt = DateTime.now();
    try {
      return await _encryptLegacyAttachments(key);
    } finally {
      if (identical(_dataKey, key)) await removeUnusedAttachmentFiles(olderThan: startedAt);
    }
  }

  /// Deletes encrypted files in the attachments folder that no record uses,
  /// for example a photo picked for a form that was then cancelled. Files
  /// written at or after [olderThan] are kept, so a photo being added right
  /// now is safe. Returns how many files were deleted.
  Future<int> removeUnusedAttachmentFiles({required DateTime olderThan}) async {
    if (kIsWeb || _dataKey == null) return 0;
    await _saveQueue; // the vault on disk must match what is in memory
    final dir = await _attachmentsDir();
    if (!await dir.exists()) return 0;
    // One separator style: Windows paths can mix '/' and '\\'.
    String norm(String p) => p.replaceAll('\\', '/');
    final used = {for (final p in _attachmentPaths()) norm(File(p).absolute.path)};
    var removed = 0;
    await for (final e in dir.list()) {
      if (e is! File) continue;
      final path = norm(e.absolute.path);
      final isOurs = path.endsWith(encryptedAttachmentSuffix) || path.endsWith('$encryptedAttachmentSuffix.tmp');
      if (!isOurs || used.contains(path)) continue;
      try {
        if ((await e.lastModified()).isBefore(olderThan)) {
          await e.delete();
          removed++;
        }
      } on PathNotFoundException {
        // Already gone (for example removed by a save that ran meanwhile).
      } catch (err) {
        debugPrint('FamilyVault: could not remove unused attachment: $err');
      }
    }
    return removed;
  }

  /// Deletes an encrypted file this app kept, once no record points at it.
  Future<void> _deleteKeptFile(String path) async {
    if (!isEncryptedAttachment(path) || _attachmentPaths().contains(path)) return;
    try {
      // One separator style: Windows paths can mix '/' and '\\'.
      String norm(String p) => p.replaceAll('\\', '/');
      final dir = norm((await _attachmentsDir()).absolute.path);
      final f = File(path).absolute;
      if (!norm(f.path).startsWith('$dir/')) return;
      if (await f.exists()) await f.delete();
    } catch (e) {
      debugPrint('FamilyVault: could not remove old attachment: $e');
    }
  }

  Future<int> _encryptLegacyAttachments(SecretKey key) async {
    final remap = <String, String>{};
    for (final path in _attachmentPaths()) {
      if (isEncryptedAttachment(path) || path.startsWith('data:') || path.startsWith('blob:') || path.startsWith('http')) {
        continue;
      }
      try {
        final f = File(path);
        if (!await f.exists()) continue;
        remap[path] = await _storeRestoredAttachment(_baseName(path), await f.readAsBytes());
      } catch (e) {
        debugPrint('FamilyVault: could not encrypt attachment: $e');
      }
    }
    if (remap.isEmpty) return 0;
    if (!identical(_dataKey, key)) return 0; // locked meanwhile: leave old files
    _applyBundleMap(_replacePaths(_bundleMap(), remap) as Map<String, dynamic>);
    await saveVaultBundle(); // vault points at the new files before old ones go
    for (final old in remap.keys) {
      await _deleteIfAppOwned(old);
    }
    return remap.length;
  }

  void _startAttachmentMigration() {
    _attachmentMigration ??= encryptLegacyAttachments().then((_) {}).whenComplete(() => _attachmentMigration = null);
  }

  /// Completes once the background photo encryption started at unlock is done.
  Future<void> get attachmentMigrationDone => _attachmentMigration ?? Future.value();

  /// Seals a small piece of app state (for example the dead man's switch
  /// settings) with the vault data key. Null while the vault is locked.
  Future<String?> sealWithVaultKey(String plain, String context) async {
    final key = _dataKey;
    if (key == null) return null;
    return VaultCrypto.encryptString(plain, key, context: context);
  }

  /// Opens what [sealWithVaultKey] produced. Null while locked; throws
  /// [VaultCryptoException] if it was sealed by another vault or changed.
  Future<String?> openWithVaultKey(String sealed, String context) async {
    final key = _dataKey;
    if (key == null) return null;
    return VaultCrypto.decryptString(sealed, key, context: context);
  }

  static Object? _replacePaths(Object? node, Map<String, String> remap) {
    if (node is String) return remap[node] ?? node;
    if (node is List) return node.map((e) => _replacePaths(e, remap)).toList();
    if (node is Map) return node.map((k, v) => MapEntry(k as String, _replacePaths(v, remap)));
    return node;
  }

  static String _baseName(String path) {
    if (path.startsWith('data:') || path.startsWith('blob:')) return 'photo.jpg';
    var name = path.split(RegExp(r'[\\/]')).last;
    if (name.endsWith(encryptedAttachmentSuffix)) {
      name = name.substring(0, name.length - encryptedAttachmentSuffix.length);
      // Drop the "<uuid>_" prefix added when the file was kept.
      final m = RegExp(r'^[0-9a-f-]{36}_(.+)$').firstMatch(name);
      if (m != null) name = m.group(1)!;
    }
    return name;
  }

  static String _mimeFor(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.pdf')) return 'application/pdf';
    if (n.endsWith('.webp')) return 'image/webp';
    if (n.endsWith('.heic')) return 'image/heic';
    return 'image/jpeg';
  }

  /// Restores an old unencrypted JSON backup made by earlier app versions.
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

enum VaultSecurityState { notSetUp, legacyPin, passphrase }

class UnlockResult {
  final bool ok;
  final int attemptsUsed;
  final DateTime? lockedUntil;

  const UnlockResult.success()
      : ok = true,
        attemptsUsed = 0,
        lockedUntil = null;
  const UnlockResult.wrong({required this.attemptsUsed, this.lockedUntil}) : ok = false;
  const UnlockResult.lockedOut(DateTime until)
      : ok = false,
        attemptsUsed = 0,
        lockedUntil = until;
}

class BackupExport {
  final Uint8List bytes;
  final String fileName;
  final int photosIncluded;
  final int photosMissing;
  const BackupExport({
    required this.bytes,
    required this.fileName,
    required this.photosIncluded,
    required this.photosMissing,
  });
}

class BackupRestore {
  final int photosRestored;
  const BackupRestore({required this.photosRestored});
}
