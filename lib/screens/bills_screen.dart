import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../models/recurring_bill.dart';
import '../services/storage_service.dart';

class BillsScreen extends StatefulWidget {
  const BillsScreen({super.key});

  static Future<bool> showAddBillSheet(BuildContext context, [RecurringBill? bill]) async {
    final isEdit = bill != null;
    final nameCtrl = TextEditingController(text: bill?.name ?? '');
    final amountCtrl = TextEditingController(text: bill != null ? bill.amount.toStringAsFixed(2) : '');
    final dueDayCtrl = TextEditingController(text: bill?.dueDayOfMonth.toString() ?? '1');
    final notesCtrl = TextEditingController(text: bill?.notes ?? '');
    String selectedCat = bill?.category ?? 'Utilities';
    String selectedFreq = bill?.frequency ?? 'Monthly';
    bool isAutoPay = bill?.isAutoPay ?? true;

    const cats = ['Housing', 'Utilities', 'Subscriptions', 'Insurance', 'Education', 'Other'];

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
                SheetTitle(isEdit ? 'Edit bill' : 'Add a recurring bill', onClose: () => Navigator.of(ctx).pop(false)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: cats.map((c) {
                    return ChoiceChip(
                      label: Text(c, style: const TextStyle(fontSize: 11)),
                      selected: selectedCat == c,
                      onSelected: (_) => setModalState(() => selectedCat = c),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. electricity, internet, rent', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: amountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Amount', prefixText: '\$ ', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: dueDayCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Due day (1–31)', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text('Every ', style: TextStyle(fontSize: 13, color: context.ledger.muted)),
                    ...['Monthly', 'Quarterly', 'Annual'].map((f) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(f, style: const TextStyle(fontSize: 11)),
                          selected: selectedFreq == f,
                          onSelected: (_) => setModalState(() => selectedFreq = f),
                        ),
                      );
                    }),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Paid automatically'),
                  value: isAutoPay,
                  onChanged: (v) => setModalState(() => isAutoPay = v),
                ),
                TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'Notes (account number, which card)', border: OutlineInputBorder())),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    child: Text(isEdit ? 'Save changes' : 'Save bill'),
                    onPressed: () async {
                      if (nameCtrl.text.trim().isEmpty) return;
                      const uuid = Uuid();
                      final updated = RecurringBill(
                        id: bill?.id ?? uuid.v4(),
                        name: nameCtrl.text.trim(),
                        category: selectedCat,
                        amount: double.tryParse(amountCtrl.text) ?? 0.0,
                        frequency: selectedFreq,
                        dueDayOfMonth: (int.tryParse(dueDayCtrl.text) ?? 1).clamp(1, 31),
                        isAutoPay: isAutoPay,
                        notes: notesCtrl.text.trim(),
                      );
                      if (isEdit) {
                        await StorageService.instance.updateBill(updated);
                      } else {
                        await StorageService.instance.addBill(updated);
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
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> {
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

  Future<void> _add([RecurringBill? b]) async {
    if (await BillsScreen.showAddBillSheet(context, b)) setState(() {});
  }

  String _ordinal(int d) {
    if (d >= 11 && d <= 13) return '${d}th';
    return switch (d % 10) { 1 => '${d}st', 2 => '${d}nd', 3 => '${d}rd', _ => '${d}th' };
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final bills = [...StorageService.instance.bills]..sort((a, b) => a.dueDayOfMonth.compareTo(b.dueDayOfMonth));
    final monthlyTotal = bills.fold(0.0, (s, b) => s + b.monthlyEquivalent);
    final annualTotal = monthlyTotal * 12;

    return LedgerPage(
      title: 'Bills',
      kicker: '${bills.length} RECURRING',
      actions: [FilledButton(onPressed: _add, child: const Text('Add'))],
      children: [
        FigureStrip([
          ('A month', currencyFormat.format(monthlyTotal), null),
          ('A year', currencyFormat.format(annualTotal), null),
        ]),
        const SectionHead('By due day'),
        if (bills.isEmpty)
          EmptyNote('No recurring bills recorded yet.', actionLabel: 'Add the first one', onAction: _add)
        else
          for (var i = 0; i < bills.length; i++)
            LedgerRow(
              topRule: i == 0,
              lead: MonoLabel(_ordinal(bills[i].dueDayOfMonth).toUpperCase()),
              title: bills[i].name,
              note: '${bills[i].category} · ${bills[i].frequency.toLowerCase()} · ${bills[i].isAutoPay ? 'paid automatically' : 'paid by hand'}',
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Figure(currencyFormat.format(bills[i].amount), size: 18),
                EntryMenu(
                  onEdit: () => _add(bills[i]),
                  onDelete: () async {
                    await StorageService.instance.deleteBill(bills[i].id);
                    setState(() {});
                  },
                ),
              ]),
            ),
        if (bills.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('Yearly and quarterly bills are spread across the months in the totals.',
                style: TextStyle(fontSize: 12.5, color: l.muted)),
          ),
      ],
    );
  }
}
