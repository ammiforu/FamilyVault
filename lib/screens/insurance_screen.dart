import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import '../models/insurance_policy.dart';
import '../services/storage_service.dart';
import '../widgets/vault_image.dart';
import '../widgets/ledger.dart';

class InsuranceScreen extends StatefulWidget {
  const InsuranceScreen({super.key});

  static const List<String> _popularProviders = [
    'LIC of India',
    'HDFC Life',
    'ICICI Pru',
    'SBI Life',
    'MetLife',
    'Prudential',
    'New York Life',
    'BlueCross',
    'State Farm',
    'GEICO',
  ];

  static const List<String> _claimStatuses = [
    'Active Policy',
    'Claim Filed',
    'Under Review',
    'Settled',
  ];

  /// Sentence-case label for a stored claim status.
  static String statusLabel(String s) => switch (s) {
        'Active Policy' => 'Active',
        'Claim Filed' => 'Claim filed',
        'Under Review' => 'Under review',
        _ => s,
      };

  static Future<bool> showAddPolicySheet(BuildContext context, [InsurancePolicy? policy]) async {
    final isEdit = policy != null;
    final providerCtrl = TextEditingController(text: policy?.provider ?? '');
    final nameCtrl = TextEditingController(text: policy?.policyName ?? '');
    final numberCtrl = TextEditingController(text: policy?.policyNumber ?? '');
    final insuredCtrl = TextEditingController(text: policy?.insuredMember ?? 'Entire Family');
    final nomineeCtrl = TextEditingController(text: policy?.nomineeName ?? '');
    final coverageCtrl = TextEditingController(text: policy != null && policy.coverageAmount > 0 ? policy.coverageAmount.toStringAsFixed(0) : '');
    final premiumCtrl = TextEditingController(text: policy != null && policy.premiumAmount > 0 ? policy.premiumAmount.toStringAsFixed(0) : '');
    final agentNameCtrl = TextEditingController(text: policy?.agentName ?? '');
    final agentPhoneCtrl = TextEditingController(text: policy?.agentPhone ?? '');
    final agentEmailCtrl = TextEditingController(text: policy?.agentEmail ?? '');
    final agentCodeCtrl = TextEditingController(text: policy?.agentCode ?? '');
    final claimRefCtrl = TextEditingController(text: policy?.claimReferenceNumber ?? '');
    final notesCtrl = TextEditingController(text: policy?.notes ?? '');

    InsuranceType selectedType = policy?.type ?? InsuranceType.lifeLic;
    String selectedFreq = policy?.premiumFrequency ?? 'Annual';
    String selectedClaimStatus = policy?.claimStatus ?? 'Active Policy';
    DateTime? nextDue = policy?.nextPremiumDueDate;
    DateTime? maturityDate = policy?.maturityOrExpiryDate;
    String policyDocPath = policy?.policyDocPath ?? '';
    String claimDocPath = policy?.claimDocPath ?? '';
    final picker = ImagePicker();

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(12))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.92,
          maxChildSize: 0.96,
          minChildSize: 0.65,
          builder: (ctx, scrollCtrl) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              left: 20,
              right: 20,
              top: 0,
            ),
            child: ListView(
              controller: scrollCtrl,
              children: [
                SheetTitle(isEdit ? 'Edit policy' : 'Add an insurance or LIC policy', onClose: () => Navigator.of(ctx).pop(false)),
                const SizedBox(height: 8),

                // POLICY TYPE CHIPS
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: InsuranceType.values.map((t) {
                    return ChoiceChip(
                      label: Text(t.displayName, style: const TextStyle(fontSize: 11)),
                      selected: selectedType == t,
                      onSelected: (_) => setModalState(() => selectedType = t),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),

                // POPULAR PROVIDERS CHIPS
                const FieldLabel('Provider'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _popularProviders.map((p) {
                    return ChoiceChip(
                      label: Text(p, style: const TextStyle(fontSize: 11)),
                      selected: providerCtrl.text.trim().toLowerCase() == p.toLowerCase(),
                      onSelected: (_) => setModalState(() => providerCtrl.text = p),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),

                TextField(
                  controller: providerCtrl,
                  decoration: const InputDecoration(labelText: 'Company (or pick one above)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(labelText: 'Plan name', hintText: 'e.g. Jeevan Anand', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: numberCtrl,
                        decoration: const InputDecoration(labelText: 'Policy number', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: coverageCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Sum assured', prefixText: '\$ ', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: premiumCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Premium', prefixText: '\$ ', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: insuredCtrl,
                        decoration: const InputDecoration(labelText: 'Who is insured', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: nomineeCtrl,
                        decoration: const InputDecoration(labelText: 'Nominee', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // FREQUENCY CHIPS
                Row(
                  children: [
                    Text('Paid ', style: TextStyle(fontSize: 13, color: context.ledger.muted)),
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

                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.event_available_rounded, color: context.ledger.ochre),
                  title: Text(nextDue != null ? 'Next premium due ${DateFormat.yMMMd().format(nextDue!)}' : 'Next premium due date'),
                  trailing: TextButton(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: nextDue ?? DateTime.now().add(const Duration(days: 30)),
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2050),
                      );
                      if (picked != null) setModalState(() => nextDue = picked);
                    },
                    child: const Text('Pick date'),
                  ),
                ),

                // AGENT DETAILS EXPANSION
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  initiallyExpanded: agentNameCtrl.text.isNotEmpty || agentPhoneCtrl.text.isNotEmpty,
                  title: const Text('Agent (optional)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                  children: [
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: agentNameCtrl, decoration: const InputDecoration(labelText: 'Agent name', border: OutlineInputBorder()))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: agentCodeCtrl, decoration: const InputDecoration(labelText: 'Agent code', border: OutlineInputBorder()))),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: agentPhoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Agent phone', border: OutlineInputBorder()))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: agentEmailCtrl, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Agent email', border: OutlineInputBorder()))),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                ),

                // CLAIMS & DOCUMENTS EXPANSION
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  initiallyExpanded: selectedClaimStatus != 'Active Policy' || policyDocPath.isNotEmpty || claimDocPath.isNotEmpty,
                  title: const Text('Documents and claims (optional)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                  children: [
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: _claimStatuses.map((s) {
                        return ChoiceChip(
                          label: Text(InsuranceScreen.statusLabel(s), style: const TextStyle(fontSize: 12)),
                          selected: selectedClaimStatus == s,
                          onSelected: (_) => setModalState(() => selectedClaimStatus = s),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: claimRefCtrl,
                      decoration: const InputDecoration(labelText: 'Claim reference (if filed)', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.description_outlined, size: 18),
                            label: Text(policyDocPath.isEmpty ? 'Attach policy document' : 'Policy document attached'),
                            onPressed: () async {
                              final file = await picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
                              if (file == null) return;
                              final kept = await StorageService.instance.keepAttachment(file);
                              setModalState(() => policyDocPath = kept);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.assignment_outlined, size: 18),
                            label: Text(claimDocPath.isEmpty ? 'Attach claim document' : 'Claim document attached'),
                            onPressed: () async {
                              final file = await picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
                              if (file == null) return;
                              final kept = await StorageService.instance.keepAttachment(file);
                              setModalState(() => claimDocPath = kept);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.event, color: context.ledger.moss),
                      title: Text(maturityDate != null ? 'Matures or expires ${DateFormat.yMMMd().format(maturityDate!)}' : 'Maturity or expiry date'),
                      trailing: TextButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: maturityDate ?? DateTime.now().add(const Duration(days: 365 * 5)),
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2080),
                          );
                          if (picked != null) setModalState(() => maturityDate = picked);
                        },
                        child: const Text('Pick date'),
                      ),
                    ),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(labelText: 'Notes (where it is kept, riders)', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
                const SizedBox(height: 16),

                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    child: Text(isEdit ? 'Save changes' : 'Save policy'),
                    onPressed: () async {
                      if (providerCtrl.text.trim().isEmpty) return;
                      const uuid = Uuid();
                      final updated = InsurancePolicy(
                        id: policy?.id ?? uuid.v4(),
                        type: selectedType,
                        provider: providerCtrl.text.trim(),
                        policyName: nameCtrl.text.trim().isEmpty ? selectedType.displayName : nameCtrl.text.trim(),
                        policyNumber: numberCtrl.text.trim(),
                        insuredMember: insuredCtrl.text.trim().isEmpty ? 'Entire Family' : insuredCtrl.text.trim(),
                        nomineeName: nomineeCtrl.text.trim(),
                        coverageAmount: double.tryParse(coverageCtrl.text.replaceAll(',', '')) ?? 0.0,
                        premiumAmount: double.tryParse(premiumCtrl.text.replaceAll(',', '')) ?? 0.0,
                        premiumFrequency: selectedFreq,
                        nextPremiumDueDate: nextDue,
                        maturityOrExpiryDate: maturityDate,
                        agentName: agentNameCtrl.text.trim(),
                        agentPhone: agentPhoneCtrl.text.trim(),
                        agentEmail: agentEmailCtrl.text.trim(),
                        agentCode: agentCodeCtrl.text.trim(),
                        claimStatus: selectedClaimStatus,
                        claimReferenceNumber: claimRefCtrl.text.trim(),
                        policyDocPath: policyDocPath,
                        claimDocPath: claimDocPath,
                        notes: notesCtrl.text.trim(),
                      );

                      if (isEdit) {
                        await StorageService.instance.updatePolicy(updated);
                      } else {
                        await StorageService.instance.addPolicy(updated);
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
  State<InsuranceScreen> createState() => _InsuranceScreenState();
}

class _InsuranceScreenState extends State<InsuranceScreen> {
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 0);
  InsuranceType? _filterType;
  bool _onlyClaims = false;

  void _copy(String text, String label) {
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied'), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _add([InsurancePolicy? p]) async {
    if (await InsuranceScreen.showAddPolicySheet(context, p)) setState(() {});
  }

  Widget _filter(String label, bool on, VoidCallback onTap) {
    final l = context.ledger;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        margin: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: on ? l.ink : Colors.transparent, width: 1.5))),
        child: Text(label, style: TextStyle(fontSize: 14, color: on ? l.ink : l.muted, fontWeight: on ? FontWeight.w500 : FontWeight.w400)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final allPolicies = StorageService.instance.policies;
    final filtered = allPolicies.where((p) {
      if (_onlyClaims && p.claimStatus == 'Active Policy') return false;
      if (_filterType != null && p.type != _filterType) return false;
      return true;
    }).toList();

    final totalCoverage = allPolicies.fold(0.0, (s, p) => s + p.coverageAmount);
    final activeClaims = allPolicies.where((p) => p.claimStatus != 'Active Policy').length;
    final yearlyPremium = allPolicies.fold(0.0, (s, p) {
      final f = switch (p.premiumFrequency) { 'Monthly' => 12, 'Quarterly' => 4, _ => 1 };
      return s + p.premiumAmount * f;
    });

    return LedgerPage(
      title: 'Policies',
      kicker: '${allPolicies.length} POLIC${allPolicies.length == 1 ? 'Y' : 'IES'} · $activeClaims OPEN CLAIM${activeClaims == 1 ? '' : 'S'}',
      actions: [FilledButton(onPressed: _add, child: const Text('Add'))],
      children: [
        FigureStrip([
          ('Total cover', currencyFormat.format(totalCoverage), l.moss),
          ('Premiums a year', currencyFormat.format(yearlyPremium), null),
        ]),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            _filter('All', _filterType == null && !_onlyClaims, () => setState(() {
                  _filterType = null;
                  _onlyClaims = false;
                })),
            _filter('Claims', _onlyClaims, () => setState(() => _onlyClaims = !_onlyClaims)),
            for (final t in InsuranceType.values)
              _filter(t.displayName, _filterType == t, () => setState(() => _filterType = _filterType == t ? null : t)),
          ]),
        ),
        const SizedBox(height: 8),
        if (filtered.isEmpty)
          EmptyNote(
            allPolicies.isEmpty ? 'No policies recorded yet.' : 'Nothing matches this filter.',
            actionLabel: allPolicies.isEmpty ? 'Add a life, LIC or other policy' : null,
            onAction: allPolicies.isEmpty ? _add : null,
          )
        else
          for (var i = 0; i < filtered.length; i++) _entry(filtered[i], first: i == 0),
      ],
    );
  }

  Widget _entry(InsurancePolicy p, {bool first = false}) {
    final l = context.ledger;
    final hasClaim = p.claimStatus != 'Active Policy';
    final day = DateFormat('d MMM yyyy');
    return Entry(
      topRule: first,
      title: p.policyName,
      meta: '${p.provider} · ${p.type.displayName}',
      figure: currencyFormat.format(p.coverageAmount),
      menu: EntryMenu(
        onEdit: () => _add(p),
        onDelete: () async {
          await StorageService.instance.deletePolicy(p.id);
          setState(() {});
        },
      ),
      children: [
        StatusWord(InsuranceScreen.statusLabel(p.claimStatus), hasClaim ? l.ochre : l.moss),
        const SizedBox(height: 12),
        Facts(
          [
            ('Policy no.', p.policyNumber),
            ('Premium', '${currencyFormat.format(p.premiumAmount)} ${p.premiumFrequency.toLowerCase()}'),
            if (p.nextPremiumDueDate != null) ('Next due', day.format(p.nextPremiumDueDate!)),
            ('Insured', p.insuredMember),
            ('Nominee', p.nomineeName),
            ('Claim ref.', p.claimReferenceNumber),
            if (p.agentName.isNotEmpty) ('Agent', '${p.agentName}${p.agentCode.isNotEmpty ? ' (${p.agentCode})' : ''}'),
          ],
          copyable: const {'Policy no.', 'Claim ref.'},
          onCopy: (label, value) => _copy(value, label),
        ),
        if (p.agentPhone.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: TextButton(
              onPressed: () => launchUrl(Uri.parse('tel:${p.agentPhone}')),
              child: Text('Call agent · ${p.agentPhone}'),
            ),
          ),
        if (p.policyDocPath.isNotEmpty || p.claimDocPath.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              for (final (path, label) in [(p.policyDocPath, 'Policy document'), (p.claimDocPath, 'Claim document')])
                if (path.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Container(
                      decoration: BoxDecoration(border: Border.all(color: l.rule)),
                      child: VaultImage(path, height: 70, width: 100, fallbackLabel: label),
                    ),
                  ),
            ],
          ),
        ],
      ],
    );
  }
}
