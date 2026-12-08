// Reads the current vault (read-only) into the flat list the switch uses.

import '../services/storage_service.dart';
import 'release_builder.dart';
import 'switch_models.dart';

class VaultRecordsAdapter {
  final StorageService storage;
  VaultRecordsAdapter([StorageService? storage])
      : storage = storage ?? StorageService.instance;

  String get ownerName {
    for (final m in storage.members) {
      if (m.isCurrentUser) return m.name;
    }
    return 'FamilyVault owner';
  }

  List<ReleasableRecord> records() {
    final out = <ReleasableRecord>[];
    void add(String kind, String id, String title, Map<String, dynamic> data) {
      out.add(ReleasableRecord(kind: kind, id: id, title: title, data: data));
    }

    for (final i in storage.items) {
      add(RecordKind.vault(i.category.name), i.id, i.title, i.toJson());
    }
    for (final p in storage.properties) {
      add(RecordKind.properties, p.id, p.title, p.toJson());
    }
    for (final a in storage.wealthAccounts) {
      add(RecordKind.wealthAccounts, a.id,
          '${a.institution} ${a.accountName}'.trim(), a.toJson());
    }
    for (final p in storage.policies) {
      add(RecordKind.insurancePolicies, p.id,
          p.policyName.isEmpty ? p.provider : p.policyName, p.toJson());
    }
    for (final v in storage.vehicles) {
      add(RecordKind.vehicles, v.id, v.nickname, v.toJson());
    }
    for (final h in storage.healthRecords) {
      add(RecordKind.healthRecords, h.id, h.memberName, h.toJson());
    }
    for (final b in storage.bills) {
      add(RecordKind.bills, b.id, b.name, b.toJson());
    }
    for (final w in storage.warranties) {
      add(RecordKind.warranties, w.id, w.itemName, w.toJson());
    }
    for (final t in storage.maintenanceTasks) {
      add(RecordKind.maintenanceTasks, t.id, t.taskName, t.toJson());
    }
    return out;
  }
}
