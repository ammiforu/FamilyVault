import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../models/vault_item.dart';
import '../screens/bills_screen.dart';
import '../screens/insurance_screen.dart';
import '../screens/item_detail_screen.dart';
import '../screens/property_screen.dart';
import '../screens/vehicle_screen.dart';
import '../screens/warranty_screen.dart';
import '../screens/wealth_screen.dart';
import '../scanner/scan_document_screen.dart';

class QuickAddMenu {
  static Future<bool> show(BuildContext context) async {
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final l = ctx.ledger;
        const items = [
          ('snap', 'Snap a document', 'Take a photo of a paper, card or ID'),
          ('scan', 'Scan pages to a PDF', 'Several pages in one encrypted PDF'),
          ('property', 'A home or land', 'Address, value, tax date'),
          ('bank', 'A bank or investment account', 'Balances, loans, cards'),
          ('insurance', 'An insurance or LIC policy', 'Policy, agent, nominee'),
          ('document', 'A document', 'Passport, will, deed, ID'),
          ('vehicle', 'A vehicle', 'Registration, insurance, service'),
          ('warranty', 'A receipt or warranty', 'Photo, serial number, expiry'),
          ('bill', 'A recurring bill', 'Monthly or yearly'),
          ('login', 'A login or Wi-Fi code', 'Passwords and PINs'),
          ('emergency', 'An emergency contact', 'Who to call first'),
        ];
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              children: [
                Text('Add to the vault', style: Theme.of(ctx).textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text('Pick what you are adding. You can fill in the rest later.', style: TextStyle(fontSize: 14, color: l.muted)),
                const SizedBox(height: 14),
                for (var i = 0; i < items.length; i++)
                  InkWell(
                    onTap: () => Navigator.of(ctx).pop(items[i].$1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        border: Border(
                          top: i == 0 ? BorderSide(color: l.rule) : BorderSide.none,
                          bottom: BorderSide(color: l.rule),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(items[i].$2, style: TextStyle(fontSize: 15, color: l.ink)),
                                Text(items[i].$3, style: TextStyle(fontSize: 13, color: l.muted)),
                              ],
                            ),
                          ),
                          Icon(Icons.add, size: 18, color: l.muted),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );

    if (result == null || !context.mounted) return false;

    switch (result) {
      case 'bank':
        return await WealthScreen.showAddAccountSheet(context);
      case 'property':
        return await PropertyScreen.showAddPropertySheet(context);
      case 'vehicle':
        return await VehicleScreen.showAddVehicleSheet(context);
      case 'warranty':
        return await WarrantyScreen.showAddWarrantySheet(context);
      case 'insurance':
        return await InsuranceScreen.showAddPolicySheet(context);
      case 'bill':
        return await BillsScreen.showAddBillSheet(context);
      case 'scan':
        return await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const ScanDocumentScreen())) ?? false;
      case 'snap':
        return await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => const ItemDetailScreen(initialCategory: VaultCategory.document, startWithPhoto: true),
              ),
            ) ??
            false;
      case 'document':
        return await Navigator.of(context).push<bool>(
              MaterialPageRoute(builder: (_) => const ItemDetailScreen(initialCategory: VaultCategory.document)),
            ) ??
            false;
      case 'login':
        return await Navigator.of(context).push<bool>(
              MaterialPageRoute(builder: (_) => const ItemDetailScreen(initialCategory: VaultCategory.login)),
            ) ??
            false;
      case 'emergency':
        return await Navigator.of(context).push<bool>(
              MaterialPageRoute(builder: (_) => const ItemDetailScreen(initialCategory: VaultCategory.emergency)),
            ) ??
            false;
      default:
        return false;
    }
  }
}
