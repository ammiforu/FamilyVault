// Data model for the dead man's switch.
//
// Pure Dart (no Flutter imports) so the same code can run on a server that
// watches for missed check-ins while the owner's phone is offline.

/// Kinds of vault records an owner can choose to release.
///
/// `vault:<category>` keys map to [VaultCategory] names in the main app
/// (e.g. `vault:legal`, `vault:card`). The rest map to whole collections.
class RecordKind {
  static const properties = 'properties';
  static const wealthAccounts = 'wealthAccounts';
  static const vehicles = 'vehicles';
  static const insurancePolicies = 'policies';
  static const warranties = 'warranties';
  static const bills = 'bills';
  static const healthRecords = 'healthRecords';
  static const maintenanceTasks = 'maintenanceTasks';

  static String vault(String category) => 'vault:$category';

  /// Human labels, in the order the picker shows them.
  static const Map<String, String> labels = {
    'vault:legal': 'Wills & legal documents',
    'vault:document': 'Passports, visas & IDs',
    'vault:card': 'Banking & cards',
    'vault:login': 'Accounts & logins',
    'vault:emergency': 'Emergency (ICE) info',
    'vault:wifi': 'Wi-Fi & home codes',
    'vault:note': 'Secure notes',
    properties: 'Properties',
    wealthAccounts: 'Bank & investment accounts',
    insurancePolicies: 'Insurance policies',
    vehicles: 'Vehicles',
    healthRecords: 'Health records',
    bills: 'Recurring bills',
    warranties: 'Warranties & receipts',
    maintenanceTasks: 'Home maintenance',
  };

  static String labelFor(String kind) => labels[kind] ?? kind;
}

/// A person who receives records if the switch fires.
class TrustedContact {
  final String id;
  String name;
  String email;
  String phone;
  String relationship;

  /// Links to a FamilyMember / backend account when one exists.
  String? linkedAccountId;

  TrustedContact({
    required this.id,
    required this.name,
    this.email = '',
    this.phone = '',
    this.relationship = '',
    this.linkedAccountId,
  });

  bool get canBeReached => email.trim().isNotEmpty || phone.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'phone': phone,
        'relationship': relationship,
        'linkedAccountId': linkedAccountId,
      };

  factory TrustedContact.fromJson(Map<String, dynamic> j) => TrustedContact(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        email: j['email'] as String? ?? '',
        phone: j['phone'] as String? ?? '',
        relationship: j['relationship'] as String? ?? '',
        linkedAccountId: j['linkedAccountId'] as String?,
      );
}

/// What one contact receives.
class ReleaseRule {
  final String contactId;

  /// Whole kinds of records (see [RecordKind]).
  Set<String> recordKinds;

  /// Individual records, as `<kind>/<recordId>`, picked on top of [recordKinds].
  Set<String> recordRefs;

  /// Records explicitly held back even if their kind is selected.
  Set<String> excludedRefs;

  /// Optional letter shown to the recipient when they open the release.
  String personalMessage;

  ReleaseRule({
    required this.contactId,
    Set<String>? recordKinds,
    Set<String>? recordRefs,
    Set<String>? excludedRefs,
    this.personalMessage = '',
  })  : recordKinds = recordKinds ?? <String>{},
        recordRefs = recordRefs ?? <String>{},
        excludedRefs = excludedRefs ?? <String>{};

  bool get isEmpty => recordKinds.isEmpty && recordRefs.isEmpty;

  Map<String, dynamic> toJson() => {
        'contactId': contactId,
        'recordKinds': recordKinds.toList()..sort(),
        'recordRefs': recordRefs.toList()..sort(),
        'excludedRefs': excludedRefs.toList()..sort(),
        'personalMessage': personalMessage,
      };

  factory ReleaseRule.fromJson(Map<String, dynamic> j) => ReleaseRule(
        contactId: j['contactId'] as String? ?? '',
        recordKinds: _stringSet(j['recordKinds']),
        recordRefs: _stringSet(j['recordRefs']),
        excludedRefs: _stringSet(j['excludedRefs']),
        personalMessage: j['personalMessage'] as String? ?? '',
      );
}

Set<String> _stringSet(Object? v) =>
    (v as List<dynamic>?)?.map((e) => e.toString()).toSet() ?? <String>{};

/// Timing and state of the switch.
class SwitchPolicy {
  bool enabled;

  /// How often the owner must check in.
  Duration checkInInterval;

  /// Extra time after a missed check-in before records are released.
  Duration gracePeriod;

  /// Reminders sent this long before the check-in is due (e.g. 3 days, 1 day).
  List<Duration> reminderLeadTimes;

  /// During the grace period, remind again this often.
  Duration graceReminderEvery;

  /// Count opening the vault as a check-in.
  bool unlockCountsAsCheckIn;

  /// How long you have to say no when a trusted person asks for access now.
  /// Null means requests are off.
  Duration? emergencyWait;

  DateTime? lastCheckIn;
  DateTime? triggeredAt;
  DateTime? releasedAt;

  SwitchPolicy({
    this.enabled = false,
    this.checkInInterval = const Duration(days: 30),
    this.gracePeriod = const Duration(days: 7),
    List<Duration>? reminderLeadTimes,
    this.graceReminderEvery = const Duration(days: 1),
    this.unlockCountsAsCheckIn = true,
    this.emergencyWait,
    this.lastCheckIn,
    this.triggeredAt,
    this.releasedAt,
  }) : reminderLeadTimes =
            reminderLeadTimes ?? const [Duration(days: 3), Duration(days: 1)];

  /// Smallest values we accept, so a typo can't release everything in minutes.
  static const minInterval = Duration(days: 1);
  static const minGrace = Duration(days: 1);

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'checkInIntervalHours': checkInInterval.inHours,
        'gracePeriodHours': gracePeriod.inHours,
        'reminderLeadHours': reminderLeadTimes.map((d) => d.inHours).toList(),
        'graceReminderEveryHours': graceReminderEvery.inHours,
        'unlockCountsAsCheckIn': unlockCountsAsCheckIn,
        'emergencyWaitHours': emergencyWait?.inHours,
        'lastCheckIn': lastCheckIn?.toUtc().toIso8601String(),
        'triggeredAt': triggeredAt?.toUtc().toIso8601String(),
        'releasedAt': releasedAt?.toUtc().toIso8601String(),
      };

  factory SwitchPolicy.fromJson(Map<String, dynamic> j) => SwitchPolicy(
        enabled: j['enabled'] as bool? ?? false,
        checkInInterval:
            Duration(hours: j['checkInIntervalHours'] as int? ?? 30 * 24),
        gracePeriod: Duration(hours: j['gracePeriodHours'] as int? ?? 7 * 24),
        reminderLeadTimes: (j['reminderLeadHours'] as List<dynamic>?)
            ?.map((h) => Duration(hours: h as int))
            .toList(),
        graceReminderEvery:
            Duration(hours: j['graceReminderEveryHours'] as int? ?? 24),
        unlockCountsAsCheckIn: j['unlockCountsAsCheckIn'] as bool? ?? true,
        emergencyWait: j['emergencyWaitHours'] is int ? Duration(hours: j['emergencyWaitHours'] as int) : null,
        lastCheckIn: _date(j['lastCheckIn']),
        triggeredAt: _date(j['triggeredAt']),
        releasedAt: _date(j['releasedAt']),
      );
}

DateTime? _date(Object? v) =>
    v is String && v.isNotEmpty ? DateTime.tryParse(v) : null;

/// Everything the switch needs, saved as one document.
class SwitchConfig {
  SwitchPolicy policy;
  List<TrustedContact> contacts;
  List<ReleaseRule> rules;

  /// Reminders already sent, by key, so each fires once.
  Set<String> sentReminderKeys;

  SwitchConfig({
    SwitchPolicy? policy,
    List<TrustedContact>? contacts,
    List<ReleaseRule>? rules,
    Set<String>? sentReminderKeys,
  })  : policy = policy ?? SwitchPolicy(),
        contacts = contacts ?? [],
        rules = rules ?? [],
        sentReminderKeys = sentReminderKeys ?? <String>{};

  ReleaseRule ruleFor(String contactId) {
    for (final r in rules) {
      if (r.contactId == contactId) return r;
    }
    final r = ReleaseRule(contactId: contactId);
    rules.add(r);
    return r;
  }

  void removeContact(String contactId) {
    contacts.removeWhere((c) => c.id == contactId);
    rules.removeWhere((r) => r.contactId == contactId);
  }

  /// Problems that should block arming the switch.
  List<String> validate() {
    final problems = <String>[];
    if (policy.checkInInterval < SwitchPolicy.minInterval) {
      problems.add('Check-in interval must be at least 1 day.');
    }
    if (policy.gracePeriod < SwitchPolicy.minGrace) {
      problems.add('Grace period must be at least 1 day.');
    }
    final ew = policy.emergencyWait;
    if (ew != null && (ew < const Duration(days: 1) || ew > const Duration(days: 30))) {
      problems.add('The time you have to say no to an access request must be 1 to 30 days.');
    }
    if (contacts.isEmpty) {
      problems.add('Add at least one trusted person.');
    }
    for (final c in contacts) {
      if (!c.canBeReached) {
        problems.add('${c.name.isEmpty ? 'A contact' : c.name} needs an email or phone.');
      }
      final rule = rules.where((r) => r.contactId == c.id);
      if (rule.isEmpty || rule.first.isEmpty) {
        problems.add('Choose what ${c.name.isEmpty ? 'each contact' : c.name} receives.');
      }
    }
    return problems;
  }

  Map<String, dynamic> toJson() => {
        'version': 1,
        'policy': policy.toJson(),
        'contacts': contacts.map((c) => c.toJson()).toList(),
        'rules': rules.map((r) => r.toJson()).toList(),
        'sentReminderKeys': sentReminderKeys.toList()..sort(),
      };

  factory SwitchConfig.fromJson(Map<String, dynamic> j) => SwitchConfig(
        policy: j['policy'] is Map<String, dynamic>
            ? SwitchPolicy.fromJson(j['policy'] as Map<String, dynamic>)
            : null,
        contacts: (j['contacts'] as List<dynamic>?)
            ?.map((e) => TrustedContact.fromJson(e as Map<String, dynamic>))
            .toList(),
        rules: (j['rules'] as List<dynamic>?)
            ?.map((e) => ReleaseRule.fromJson(e as Map<String, dynamic>))
            .toList(),
        sentReminderKeys: _stringSet(j['sentReminderKeys']),
      );
}
