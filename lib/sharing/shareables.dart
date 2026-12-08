import 'sharing_backend.dart';
import '../models/property_asset.dart';
import '../models/vault_item.dart';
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

  static List<SharedPayload> allLocal() => [
        ...StorageService.instance.items.map(fromVaultItem),
        ...StorageService.instance.properties.map(fromProperty),
      ];

  static String typeLabel(String type) => switch (type) {
        'vault_item' => 'Vault item',
        'property' => 'Property',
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
