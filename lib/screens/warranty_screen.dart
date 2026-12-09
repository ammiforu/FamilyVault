import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../models/warranty_receipt.dart';
import '../services/storage_service.dart';

class WarrantyScreen extends StatefulWidget {
  const WarrantyScreen({super.key});

  static Future<bool> showAddWarrantySheet(BuildContext context, [WarrantyReceipt? warranty]) async {
    final isEdit = warranty != null;
    final nameCtrl = TextEditingController(text: warranty?.itemName ?? '');
    final catCtrl = TextEditingController(text: warranty?.category ?? 'Electronics');
    final storeCtrl = TextEditingController(text: warranty?.storeMerchant ?? '');
    final priceCtrl = TextEditingController(text: warranty != null ? warranty.price.toStringAsFixed(2) : '');
    final monthsCtrl = TextEditingController(text: warranty?.warrantyPeriodMonths.toString() ?? '12');
    final serialCtrl = TextEditingController(text: warranty?.serialNumber ?? '');
    final receiptCtrl = TextEditingController(text: warranty?.receiptNumber ?? '');
    final memberCtrl = TextEditingController(text: warranty?.assignedMember ?? 'Entire Family');
    final notesCtrl = TextEditingController(text: warranty?.notes ?? '');

    DateTime purchaseDate = warranty?.purchaseDate ?? DateTime.now();
    String imagePath = warranty?.imagePath ?? '';
    final picker = ImagePicker();
    const popularStores = ['Amazon', 'Best Buy', 'Apple', 'Costco', 'Home Depot', 'Target', 'Walmart'];

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(12))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            left: 20,
            right: 20,
            top: 0,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SheetTitle(isEdit ? 'Edit receipt' : 'Add a receipt or warranty', onClose: () => Navigator.of(ctx).pop(false)),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'What you bought', hintText: 'e.g. TV, laptop, washing machine', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: popularStores.map((s) {
                    return ChoiceChip(
                      label: Text(s, style: const TextStyle(fontSize: 11)),
                      selected: storeCtrl.text.trim().toLowerCase() == s.toLowerCase(),
                      onSelected: (_) => setModalState(() => storeCtrl.text = s),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: storeCtrl,
                        decoration: const InputDecoration(labelText: 'Shop', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: priceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Price paid', prefixText: '\$ ', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text('Warranty ', style: TextStyle(fontSize: 13, color: context.ledger.muted)),
                    const SizedBox(width: 6),
                    ...[12, 24, 36, 60].map((m) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text('${m ~/ 12} yr', style: const TextStyle(fontSize: 11)),
                          selected: monthsCtrl.text == m.toString(),
                          onSelected: (_) => setModalState(() => monthsCtrl.text = m.toString()),
                        ),
                      );
                    }),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: const Text('Take a photo'),
                        onPressed: () async {
                          final file = await picker.pickImage(source: ImageSource.camera, imageQuality: 80);
                          if (file != null) setModalState(() => imagePath = file.path);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('From gallery'),
                        onPressed: () async {
                          final file = await picker.pickImage(source: ImageSource.gallery, imageQuality: 80);
                          if (file != null) setModalState(() => imagePath = file.path);
                        },
                      ),
                    ),
                  ],
                ),
                if (imagePath.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: kIsWeb
                        ? Image.network(imagePath, height: 110, width: double.infinity, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Text('Receipt photo attached'))
                        : Image.file(File(imagePath), height: 110, width: double.infinity, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Text('Receipt photo attached')),
                  ),
                ],
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Serial number, date and notes (optional)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                  children: [
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: serialCtrl, decoration: const InputDecoration(labelText: 'Serial number', border: OutlineInputBorder()))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: receiptCtrl, decoration: const InputDecoration(labelText: 'Order or receipt number', border: OutlineInputBorder()))),
                      ],
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.calendar_today_rounded, color: context.ledger.ink),
                      title: Text('Bought ${DateFormat.yMMMd().format(purchaseDate)}'),
                      trailing: TextButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: purchaseDate,
                            firstDate: DateTime(2015),
                            lastDate: DateTime.now(),
                          );
                          if (picked != null) setModalState(() => purchaseDate = picked);
                        },
                        child: const Text('Change'),
                      ),
                    ),
                    TextField(controller: catCtrl, decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder())),
                    const SizedBox(height: 8),
                    TextField(controller: memberCtrl, decoration: const InputDecoration(labelText: 'Whose it is', border: OutlineInputBorder())),
                    const SizedBox(height: 8),
                    TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder())),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                      child: Text(isEdit ? 'Save changes' : 'Save receipt'),
                    onPressed: () async {
                      if (nameCtrl.text.trim().isEmpty) return;
                      const uuid = Uuid();
                      final updated = WarrantyReceipt(
                        id: warranty?.id ?? uuid.v4(),
                        itemName: nameCtrl.text.trim(),
                        category: catCtrl.text.trim(),
                        storeMerchant: storeCtrl.text.trim().isEmpty ? 'Store' : storeCtrl.text.trim(),
                        purchaseDate: purchaseDate,
                        price: double.tryParse(priceCtrl.text) ?? 0.0,
                        warrantyPeriodMonths: int.tryParse(monthsCtrl.text) ?? 12,
                        serialNumber: serialCtrl.text.trim(),
                        receiptNumber: receiptCtrl.text.trim(),
                        assignedMember: memberCtrl.text.trim().isEmpty ? 'Entire Family' : memberCtrl.text.trim(),
                        notes: notesCtrl.text.trim(),
                        imagePath: imagePath,
                      );

                      if (isEdit) {
                        await StorageService.instance.updateWarranty(updated);
                      } else {
                        await StorageService.instance.addWarranty(updated);
                      }

                      if (ctx.mounted) Navigator.of(ctx).pop(true);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return saved ?? false;
  }

  @override
  State<WarrantyScreen> createState() => _WarrantyScreenState();
}

class _WarrantyScreenState extends State<WarrantyScreen> {
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
  String _searchQuery = '';

  void _copy(String text, String label) {
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied'), behavior: SnackBarBehavior.floating),
    );
  }


  Future<void> _add([WarrantyReceipt? w]) async {
    if (await WarrantyScreen.showAddWarrantySheet(context, w)) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final all = StorageService.instance.warranties;
    final warranties = all.where((w) {
      final q = _searchQuery.toLowerCase();
      if (q.isEmpty) return true;
      return w.itemName.toLowerCase().contains(q) ||
          w.storeMerchant.toLowerCase().contains(q) ||
          w.serialNumber.toLowerCase().contains(q) ||
          w.category.toLowerCase().contains(q);
    }).toList();

    final activeCount = all.where((w) => !w.isExpired).length;
    final totalValue = all.fold(0.0, (s, w) => s + w.price);
    final day = DateFormat('d MMM yyyy');

    return LedgerPage(
      title: 'Receipts & warranties',
      kicker: '${all.length} RECEIPT${all.length == 1 ? '' : 'S'} · $activeCount UNDER WARRANTY',
      actions: [FilledButton(onPressed: _add, child: const Text('Add'))],
      children: [
        FigureStrip([
          ('Still covered', '$activeCount', l.moss),
          ('Value of receipts', currencyFormat.format(totalValue), null),
        ]),
        const SizedBox(height: 16),
        if (all.isNotEmpty)
          TextField(
            decoration: InputDecoration(
              hintText: 'Search by item, shop or serial number',
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(() => _searchQuery = ''))
                  : null,
            ),
            onChanged: (val) => setState(() => _searchQuery = val),
          ),
        const SizedBox(height: 8),
        if (warranties.isEmpty)
          EmptyNote(
            all.isEmpty ? 'No receipts kept yet.' : 'Nothing matches that search.',
            actionLabel: all.isEmpty ? 'Add the first receipt' : null,
            onAction: all.isEmpty ? _add : null,
          )
        else
          for (var i = 0; i < warranties.length; i++)
            Builder(builder: (context) {
              final item = warranties[i];
              final daysLeft = item.daysUntilWarrantyExpires;
              final (text, color) = item.isExpired
                  ? ('Warranty ended ${day.format(item.warrantyExpiryDate)}', l.wax)
                  : daysLeft <= 30
                      ? ('Warranty ends in $daysLeft days', l.ochre)
                      : ('Covered until ${day.format(item.warrantyExpiryDate)}', l.moss);
              return Entry(
                topRule: i == 0,
                title: item.itemName,
                meta: [item.storeMerchant, item.category].where((e) => e.trim().isNotEmpty).join(' · '),
                figure: currencyFormat.format(item.price),
                menu: EntryMenu(
                  onEdit: () => _add(item),
                  onDelete: () async {
                    await StorageService.instance.deleteWarranty(item.id);
                    setState(() {});
                  },
                ),
                children: [
                  StatusWord(text, color),
                  const SizedBox(height: 10),
                  Facts(
                    [
                      ('Bought', day.format(item.purchaseDate)),
                      ('Serial no.', item.serialNumber),
                    ],
                    copyable: const {'Serial no.'},
                    onCopy: (label, value) => _copy(value, 'Serial number'),
                  ),
                  if (item.notes.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(item.notes, style: TextStyle(fontSize: 13, color: l.muted)),
                  ],
                ],
              );
            }),
      ],
    );
  }
}
