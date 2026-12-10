import 'sharing_backend.dart';
import '../models/health_record.dart';
import '../models/home_maintenance_task.dart';
import '../models/insurance_policy.dart';
import '../models/property_asset.dart';
import '../models/recurring_bill.dart';
import '../models/vault_item.dart';
import '../models/vehicle.dart';
import '../models/warranty_receipt.dart';
import '../models/wealth_account.dart';
import '../services/storage_service.dart';
import 'supabase_sharing_backend.dart';
import 'sharing_service.dart';

/// One app-wide sharing service, backed by Supabase.
final SharingService sharingService = SharingService(SupabaseSharingBackend());

/// Local records that can be shared. Attachments are left out because they
/// are file paths on this device only.
class Shareables {
  static SharedPayload fromVaultItem(VaultItem item) {
    final data = item.toJson()..remove('attachmentPath');
    return SharedPayload(type: 'vault_item', localId: item.id, title: item.title, data: data);
  }

  static SharedPayload fromProperty(PropertyAsset p) =>
      SharedPayload(type: 'property', localId: p.id, title: p.title, data: p.toJson());

  static SharedPayload fromVehicle(Vehicle v) =>
      SharedPayload(type: 'vehicle', localId: v.id, title: _title(v.nickname, 'Vehicle'), data: v.toJson());

  static SharedPayload fromWealthAccount(WealthAccount a) => SharedPayload(
      type: 'wealth_account',
      localId: a.id,
      title: _title('${a.institution} ${a.accountName}', 'Account'),
      data: a.toJson()
        ..remove('linkId')
        ..remove('externalId'));

  static SharedPayload fromInsurance(InsurancePolicy p) {
    final data = p.toJson()
      ..remove('policyDocPath')
      ..remove('claimDocPath');
    return SharedPayload(
        type: 'insurance', localId: p.id, title: _title(p.policyName.isEmpty ? p.provider : p.policyName, 'Policy'), data: data);
  }

  static SharedPayload fromBill(RecurringBill b) =>
      SharedPayload(type: 'bill', localId: b.id, title: _title(b.name, 'Bill'), data: b.toJson());

  static SharedPayload fromHealth(HealthRecord h) =>
      SharedPayload(type: 'health', localId: h.id, title: _title(h.memberName, 'Health record'), data: h.toJson());

  static SharedPayload fromWarranty(WarrantyReceipt w) {
    final data = w.toJson()..remove('imagePath');
    return SharedPayload(type: 'warranty', localId: w.id, title: _title(w.itemName, 'Warranty'), data: data);
  }

  static SharedPayload fromMaintenance(HomeMaintenanceTask t) =>
      SharedPayload(type: 'maintenance', localId: t.id, title: _title(t.taskName, 'Home task'), data: t.toJson());

  static String _title(String s, String fallback) => s.trim().isEmpty ? fallback : s.trim();

  static List<SharedPayload> allLocal() {
    final st = StorageService.instance;
    return [
      ...st.items.map(fromVaultItem),
      ...st.properties.map(fromProperty),
      ...st.vehicles.map(fromVehicle),
      ...st.wealthAccounts.map(fromWealthAccount),
      ...st.policies.map(fromInsurance),
      ...st.bills.map(fromBill),
      ...st.healthRecords.map(fromHealth),
      ...st.warranties.map(fromWarranty),
      ...st.maintenanceTasks.map(fromMaintenance),
    ];
  }

  static String typeLabel(String type) => switch (type) {
        'vault_item' => 'Vault item',
        'property' => 'Property',
        'vehicle' => 'Vehicle',
        'wealth_account' => 'Bank or investment account',
        'insurance' => 'Insurance policy',
        'bill' => 'Recurring bill',
        'health' => 'Health record',
        'warranty' => 'Warranty or receipt',
        'maintenance' => 'Home maintenance',
        _ => 'Record',
      };

  /// Readable label/value rows for showing a received record.
  static List<(String, String)> displayRows(SharedPayload p) {
    const hidden = {'id', 'isFavorite', 'colorValue', 'isCurrentUser'};
    final rows = <(String, String)>[];
    p.data.forEach((k, v) {
      if (hidden.contains(k) || v == null) return;
      final s = v.toString();
      if (s.isEmpty || s == '0' || s == '0.0') return;
      rows.add((_label(k), s));
    });
    return rows;
  }

  static String _label(String key) {
    final spaced = key.replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}');
    return spaced[0].toUpperCase() + spaced.substring(1);
  }

  static String memberName(RemoteMember m) => m.displayName.isNotEmpty ? m.displayName : m.email;
}
