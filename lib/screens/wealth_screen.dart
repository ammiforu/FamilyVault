import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../models/wealth_account.dart';
import '../services/api_service.dart';
import '../services/banks/bank_sync.dart';
import 'bank_link_screen.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';

class WealthScreen extends StatefulWidget {
  const WealthScreen({super.key});

  static const List<String> _popularBanks = [
    'Chase',
    'Bank of America',
    'Wells Fargo',
    'Fidelity',
    'Vanguard',
    'Capital One',
    'Citi',
    'Charles Schwab',
    'Amex',
    'HDFC Bank',
    'ICICI Bank',
    'SBI',
  ];

  static const List<String> _currencies = ['USD', 'EUR', 'GBP', 'INR', 'CAD', 'AUD'];

  static Future<bool> showAddAccountSheet(BuildContext context, [WealthAccount? account]) async {
    final isEdit = account != null;
    final instCtrl = TextEditingController(text: account?.institution ?? '');
    final nameCtrl = TextEditingController(text: account?.accountName ?? '');
    final numberCtrl = TextEditingController(text: account?.maskedNumber ?? '');
    final balanceCtrl = TextEditingController(
      text: account != null ? account.balance.toStringAsFixed(2) : '',
    );
    final notesCtrl = TextEditingController(text: account?.notes ?? '');
    final memberCtrl = TextEditingController(text: account?.assignedMember ?? 'Entire Family');

    var selectedType = account?.accountType ?? AccountType.checking;
    var selectedCurrency = account?.currency ?? 'USD';

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final members = StorageService.instance.members.map((m) => m.name).toList();
          final memberOptions = ['Entire Family', ...members.where((m) => m != 'Entire Family')];

          return Padding(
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
                  SheetTitle(isEdit ? 'Edit account' : 'Add a bank or account', onClose: () => Navigator.of(ctx).pop(false)),

                  // 1-TAP POPULAR BANK PICKER
                  const FieldLabel('Bank or institution'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: _popularBanks.map((bank) {
                      final isSelected = instCtrl.text.trim().toLowerCase() == bank.toLowerCase();
                      return ChoiceChip(
                        label: Text(bank, style: const TextStyle(fontSize: 12)),
                        selected: isSelected,
                        onSelected: (_) => setModalState(() => instCtrl.text = bank),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: instCtrl,
                    onChanged: (_) => setModalState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Name',
                      hintText: 'Or type it, e.g. a local credit union',
                      prefixIcon: Icon(Icons.account_balance_rounded),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 1-TAP ACCOUNT TYPE CHIPS
                  const FieldLabel('Kind of account'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: AccountType.values.map((t) {
                      final isSelected = selectedType == t;
                      return ChoiceChip(
                        label: Text(t.displayName, style: const TextStyle(fontSize: 12)),
                        selected: isSelected,
                        selectedColor: t.isLiability ? context.ledger.wax.withAlpha(60) : context.ledger.moss.withAlpha(60),
                        onSelected: (_) => setModalState(() => selectedType = t),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),

                  // BALANCE + CURRENCY
                  const FieldLabel('Balance'),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: balanceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          style: const TextStyle(fontFamily: AppFonts.serif, fontSize: 22),
                          decoration: InputDecoration(
                            labelText: selectedType.isLiability ? 'Amount owed' : 'Current balance',
                            hintText: '0.00',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 1,
                        child: DropdownButtonFormField<String>(
                          value: _currencies.contains(selectedCurrency) ? selectedCurrency : 'USD',
                          decoration: const InputDecoration(
                            labelText: 'Currency',
                            border: OutlineInputBorder(),
                          ),
                          items: _currencies.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                          onChanged: (val) {
                            if (val != null) setModalState(() => selectedCurrency = val);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // OPTIONAL EXTRA DETAILS (COLLAPSED BY DEFAULT FOR CLEAN UX)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('More details (optional)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                    children: [
                      const SizedBox(height: 8),
                      TextField(
                        controller: nameCtrl,
                        decoration: InputDecoration(
                          labelText: 'Nickname (named for you if blank)',
                          hintText: '${instCtrl.text.isEmpty ? "Bank" : instCtrl.text} ${selectedType.displayName}',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: numberCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Last 4 digits',
                          hintText: '•••• 1234',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: 6,
                          children: memberOptions.map((m) {
                            return ChoiceChip(
                              label: Text(m, style: const TextStyle(fontSize: 11)),
                              selected: memberCtrl.text == m,
                              onSelected: (_) => setModalState(() => memberCtrl.text = m),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: notesCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Notes (interest rate, purpose)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                  const SizedBox(height: 16),

                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      child: Text(isEdit ? 'Save changes' : 'Save account'),
                      onPressed: () async {
                        if (instCtrl.text.trim().isEmpty) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(content: Text('Pick or type the bank first'), behavior: SnackBarBehavior.floating),
                          );
                          return;
                        }
                        final balance = double.tryParse(balanceCtrl.text.replaceAll(',', '')) ?? 0.0;
                        const uuid = Uuid();
                        final autoName = nameCtrl.text.trim().isEmpty
                            ? '${instCtrl.text.trim()} ${selectedType.displayName}'
                            : nameCtrl.text.trim();

                        final newAcc = WealthAccount(
                          id: account?.id ?? uuid.v4(),
                          institution: instCtrl.text.trim(),
                          accountType: selectedType,
                          accountName: autoName,
                          maskedNumber: numberCtrl.text.trim(),
                          balance: balance,
                          currency: selectedCurrency,
                          assignedMember: memberCtrl.text.trim().isEmpty ? 'Entire Family' : memberCtrl.text.trim(),
                          notes: notesCtrl.text.trim(),
                        );

                        if (isEdit) {
                          await StorageService.instance.updateWealthAccount(newAcc);
                        } else {
                          await StorageService.instance.addWealthAccount(newAcc);
                        }

                        if (ctx.mounted) {
                          Navigator.of(ctx).pop(true);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    return saved ?? false;
  }

  @override
  State<WealthScreen> createState() => _WealthScreenState();
}

class _WealthScreenState extends State<WealthScreen> {
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 0);
  bool _isSyncing = false;

  Future<void> _refreshSyncRates() async {
    setState(() => _isSyncing = true);
    final rates = await ApiService.instance.fetchExchangeRates(base: 'USD');
    if (rates != null && rates.isNotEmpty) {
      await StorageService.instance.updateExchangeRates(rates);
    }
    if (StorageService.instance.bankLinks.isNotEmpty) {
      final errors = await BankSync().refreshAll();
      if (mounted) {
        setState(() => _isSyncing = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(errors.isEmpty ? 'Bank balances and exchange rates updated.' : errors.join('\n')),
          backgroundColor: errors.isEmpty ? context.ledger.moss : context.ledger.wax,
          behavior: SnackBarBehavior.floating,
        ));
      }
      return;
    }
    if (mounted) {
      setState(() => _isSyncing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            rates != null && rates.isNotEmpty
                ? 'Exchange rates updated (${rates.length} currencies).'
                : 'Could not reach the exchange-rate server. Check your connection.',
          ),
          backgroundColor: rates != null && rates.isNotEmpty ? context.ledger.moss : context.ledger.wax,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _openLinks() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BankLinkScreen()));
    if (mounted) setState(() {});
  }

  Future<void> _add([WealthAccount? a]) async {
    if (await WealthScreen.showAddAccountSheet(context, a)) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final storage = StorageService.instance;
    final totalAssets = storage.totalAssets;
    final totalLiabilities = storage.totalLiabilities;
    final netWorth = storage.netWorth;
    final accounts = storage.wealthAccounts;

    return LedgerPage(
      title: 'Money',
      kicker: '${accounts.length} ACCOUNT${accounts.length == 1 ? '' : 'S'} · USD',
      actions: [
        IconButton(
          icon: _isSyncing
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.sync_rounded),
          tooltip: StorageService.instance.bankLinks.isEmpty ? 'Update exchange rates' : 'Update bank balances and exchange rates',
          onPressed: _isSyncing ? null : _refreshSyncRates,
        ),
        IconButton(
          icon: const Icon(Icons.account_balance_outlined),
          tooltip: 'Link banks for automatic balances',
          onPressed: _openLinks,
        ),
        const SizedBox(width: 4),
        FilledButton(onPressed: _add, child: const Text('Add')),
      ],
      children: [
        const SizedBox(height: 12),
        const MonoLabel('NET WORTH, EVERYTHING COUNTED'),
        const SizedBox(height: 6),
        Figure(currencyFormat.format(netWorth), size: 44),
        FigureStrip([
          ('Assets', currencyFormat.format(totalAssets), l.moss),
          ('Owed', currencyFormat.format(totalLiabilities), totalLiabilities > 0 ? l.wax : null),
        ]),
        const SectionHead('Where it sits'),
        _buildAssetProgressBar(
          realEstate: storage.properties.fold(0.0, (s, p) => s + p.estimatedMarketValue),
          liquid: storage.wealthAccounts.where((a) => a.accountType == AccountType.checking || a.accountType == AccountType.savings).fold(0.0, (s, a) => s + a.balance),
          investments: storage.wealthAccounts.where((a) => a.accountType == AccountType.investment || a.accountType == AccountType.retirement).fold(0.0, (s, a) => s + a.balance),
          vehicles: storage.vehicles.fold(0.0, (s, v) => s + v.estimatedValue),
          total: totalAssets > 0 ? totalAssets : 1.0,
        ),
        const SectionHead('Accounts'),
        if (accounts.isEmpty)
          EmptyNote('No accounts recorded yet.', actionLabel: 'Add the first one', onAction: _add),
        if (accounts.isEmpty || storage.bankLinks.isEmpty)
          EmptyNote('Tired of typing balances? Link your banks and they update themselves.',
              actionLabel: 'Link banks', onAction: _openLinks),
        if (accounts.isNotEmpty)
          for (var i = 0; i < accounts.length; i++) _entry(accounts[i], first: i == 0),
      ],
    );
  }

  Widget _entry(WealthAccount acc, {bool first = false}) {
    final l = context.ledger;
    final isDebt = acc.isLiability;
    final symbol = acc.currency == 'USD' ? '\$' : '${acc.currency} ';
    return Entry(
      topRule: first,
      title: acc.institution,
      meta: [
        acc.accountName,
        if (acc.maskedNumber.isNotEmpty) '···· ${acc.maskedNumber.replaceAll(RegExp(r'[^0-9]'), '')}',
        acc.assignedMember,
        if (acc.isLinked) 'linked · ${DateFormat.MMMd().format(acc.lastUpdated)}',
      ].where((e) => e.trim().isNotEmpty).join(' · '),
      figure: '${isDebt ? '−' : ''}$symbol${NumberFormat.decimalPattern().format(acc.balance.round())}',
      figureColor: isDebt ? l.wax : null,
      menu: EntryMenu(
        onEdit: () => _add(acc),
        onDelete: () async {
          await StorageService.instance.deleteWealthAccount(acc.id);
          setState(() {});
        },
      ),
      children: [
        if (acc.notes.isNotEmpty) Text(acc.notes, style: TextStyle(fontSize: 13, color: l.muted)),
      ],
    );
  }

  Widget _buildAssetProgressBar({
    required double realEstate,
    required double liquid,
    required double investments,
    required double vehicles,
    required double total,
  }) {
    final l = context.ledger;
    final parts = [
      ('Homes & land', realEstate / total, l.ink),
      ('Investments', investments / total, l.muted),
      ('Cash', liquid / total, l.moss),
      ('Vehicles', vehicles / total, l.ochre),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 8,
          decoration: BoxDecoration(color: l.rule),
          child: Row(
            children: [
              for (final p in parts)
                if (p.$2 > 0) Expanded(flex: (p.$2.clamp(0.0, 1.0) * 1000).round().clamp(1, 1000), child: Container(color: p.$3)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 20,
          runSpacing: 8,
          children: [
            for (final p in parts)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 8, height: 8, color: p.$3),
                const SizedBox(width: 6),
                Text('${p.$1} ', style: TextStyle(fontSize: 13, color: l.ink)),
                Text('${(p.$2.clamp(0.0, 1.0) * 100).toStringAsFixed(0)}%',
                    style: TextStyle(fontSize: 13, color: l.muted, fontFeatures: AppFonts.tabular)),
              ]),
          ],
        ),
      ],
    );
  }
}
