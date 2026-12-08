// Builds the package each trusted person receives when the switch fires.
// Pure Dart: works from a flat list of records, whatever their source.

import 'switch_models.dart';

/// One record from the vault, flattened for release.
class ReleasableRecord {
  /// A [RecordKind] value, e.g. `properties` or `vault:legal`.
  final String kind;
  final String id;
  final String title;
  final Map<String, dynamic> data;

  const ReleasableRecord({
    required this.kind,
    required this.id,
    required this.title,
    required this.data,
  });

  String get ref => '$kind/$id';
}

/// What one contact gets.
class ReleasePackage {
  final TrustedContact contact;
  final String personalMessage;
  final List<ReleasableRecord> records;
  final String ownerName;
  final DateTime createdAt;

  const ReleasePackage({
    required this.contact,
    required this.personalMessage,
    required this.records,
    required this.ownerName,
    required this.createdAt,
  });

  bool get isEmpty => records.isEmpty && personalMessage.trim().isEmpty;

  Map<String, List<ReleasableRecord>> get byKind {
    final out = <String, List<ReleasableRecord>>{};
    for (final r in records) {
      out.putIfAbsent(r.kind, () => []).add(r);
    }
    return out;
  }

  /// The plaintext that gets sealed for the recipient. Never stored or sent
  /// unencrypted.
  Map<String, dynamic> toJson() => {
        'format': 'familyvault.release.v1',
        'from': ownerName,
        'to': {'name': contact.name, 'email': contact.email},
        'createdAt': createdAt.toUtc().toIso8601String(),
        'message': personalMessage,
        'records': records
            .map((r) => {
                  'kind': r.kind,
                  'kindLabel': RecordKind.labelFor(r.kind),
                  'id': r.id,
                  'title': r.title,
                  'data': r.data,
                })
            .toList(),
      };
}

class ReleaseBuilder {
  const ReleaseBuilder();

  /// Records selected by [rule], in the order of [all]. A record is included
  /// if its kind is selected or it is picked individually, and it isn't
  /// excluded.
  List<ReleasableRecord> select(ReleaseRule rule, List<ReleasableRecord> all) {
    return all
        .where((r) =>
            (rule.recordKinds.contains(r.kind) ||
                rule.recordRefs.contains(r.ref)) &&
            !rule.excludedRefs.contains(r.ref))
        .toList();
  }

  List<ReleasePackage> build({
    required SwitchConfig config,
    required List<ReleasableRecord> records,
    required String ownerName,
    required DateTime now,
  }) {
    final out = <ReleasePackage>[];
    for (final c in config.contacts) {
      final rule = config.rules.firstWhere(
        (r) => r.contactId == c.id,
        orElse: () => ReleaseRule(contactId: c.id),
      );
      final pkg = ReleasePackage(
        contact: c,
        personalMessage: rule.personalMessage,
        records: select(rule, records),
        ownerName: ownerName,
        createdAt: now,
      );
      if (!pkg.isEmpty) out.add(pkg);
    }
    return out;
  }
}
