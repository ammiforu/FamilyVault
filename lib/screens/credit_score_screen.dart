import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/credit_score.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';

/// Credit scores written down by hand, with a reminder to look again.
/// No service gives scores out for free, so this keeps it to a 10-second
/// update: number, where you saw it, done.
class CreditScoreScreen extends StatefulWidget {
  const CreditScoreScreen({super.key});

  static const sources = ['Credit Karma', 'Bank or card app', 'Experian', 'Equifax', 'TransUnion', 'CIBIL'];

  static Future<bool> showEditSheet(BuildContext context, [CreditScore? existing, String? member]) async {
    final members = StorageService.instance.members.map((m) => m.name).where((n) => n.trim().isNotEmpty).toList();
    final memberCtrl = TextEditingController(text: existing?.member ?? member ?? (members.isNotEmpty ? members.first : ''));
    final scoreCtrl = TextEditingController(text: existing == null ? '' : '${existing.score}');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    var source = existing?.bureau ?? sources.first;
    var date = existing?.checkedOn ?? DateTime.now();
    var months = existing?.remindEveryMonths ?? 3;
    String? error;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              SheetTitle(existing == null ? 'Add a credit score' : 'Edit credit score', onClose: () => Navigator.of(ctx).pop(false)),
              const FieldLabel('Whose score'),
              if (members.length > 1)
                Wrap(spacing: 8, children: [
                  for (final m in members)
                    ChoiceChip(
                      label: Text(m),
                      selected: memberCtrl.text == m,
                      onSelected: (_) => setSheet(() => memberCtrl.text = m),
                    ),
                ]),
              const SizedBox(height: 8),
              TextField(controller: memberCtrl, decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder())),
              const SizedBox(height: 16),
              TextField(
                controller: scoreCtrl,
                autofocus: existing == null,
                keyboardType: TextInputType.number,
                style: const TextStyle(fontFamily: AppFonts.serif, fontSize: 24),
                decoration: InputDecoration(labelText: 'Score', hintText: 'e.g. 742', errorText: error, border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 16),
              const FieldLabel('Where you saw it'),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final s in sources)
                  ChoiceChip(label: Text(s, style: const TextStyle(fontSize: 12)), selected: source == s, onSelected: (_) => setSheet(() => source = s)),
              ]),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: Text('Checked on ${DateFormat.yMMMd().format(date)}')),
                TextButton(
                  onPressed: () async {
                    final d = await showDatePicker(context: ctx, initialDate: date, firstDate: DateTime(2000), lastDate: DateTime.now());
                    if (d != null) setSheet(() => date = d);
                  },
                  child: const Text('Change'),
                ),
              ]),
              const SizedBox(height: 8),
              const FieldLabel('Remind me to check again'),
              Wrap(spacing: 8, children: [
                for (final (m, label) in const [(0, 'Never'), (1, 'Monthly'), (3, 'Every 3 months'), (6, 'Every 6 months')])
                  ChoiceChip(label: Text(label, style: const TextStyle(fontSize: 12)), selected: months == m, onSelected: (_) => setSheet(() => months = m)),
              ]),
              const SizedBox(height: 16),
              TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'Notes (optional)', border: OutlineInputBorder())),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    final score = int.tryParse(scoreCtrl.text.trim());
                    if (score == null || score < 250 || score > 999) {
                      setSheet(() => error = 'Enter the 3-digit score, e.g. 742');
                      return;
                    }
                    await StorageService.instance.saveCreditScore(CreditScore(
                      id: existing?.id ?? 'cs_${DateTime.now().microsecondsSinceEpoch}',
                      member: memberCtrl.text.trim(),
                      bureau: source,
                      score: score,
                      checkedOn: date,
                      remindEveryMonths: months,
                      notes: notesCtrl.text.trim(),
                    ));
                    if (ctx.mounted) Navigator.of(ctx).pop(true);
                  },
                  child: const Text('Save'),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
    return saved ?? false;
  }

  @override
  State<CreditScoreScreen> createState() => _CreditScoreScreenState();
}

class _CreditScoreScreenState extends State<CreditScoreScreen> {
  Future<void> _edit([CreditScore? s, String? member]) async {
    if (await CreditScoreScreen.showEditSheet(context, s, member)) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final st = StorageService.instance;
    final latest = st.latestCreditScores;
    final history = st.creditScores.toList()..sort((a, b) => b.checkedOn.compareTo(a.checkedOn));
    final df = DateFormat.yMMMd();

    return LedgerPage(
      title: 'Credit scores',
      kicker: 'TYPED IN BY YOU · REMINDERS TO UPDATE',
      actions: [FilledButton(onPressed: _edit, child: const Text('Add'))],
      children: [
        const SizedBox(height: 8),
        Text(
          'Banks and score services don’t share scores with other apps for free. Check yours in Credit Karma or your '
          'card’s app, type the number here, and FamilyVault reminds you when it’s time to look again.',
          style: TextStyle(fontSize: 13.5, color: l.muted, height: 1.4),
        ),
        if (latest.isEmpty)
          EmptyNote('No scores yet.', actionLabel: 'Add the first one', onAction: _edit)
        else ...[
          const SectionHead('Latest'),
          for (var i = 0; i < latest.length; i++)
            Entry(
              topRule: i == 0,
              title: latest[i].member.isEmpty ? 'Score' : latest[i].member,
              meta: [
                latest[i].band,
                latest[i].bureau,
                'checked ${df.format(latest[i].checkedOn)}',
              ].where((e) => e.isNotEmpty).join(' · '),
              figure: '${latest[i].score}',
              figureColor: latest[i].score >= 670 ? l.moss : (latest[i].score >= 580 ? l.ochre : l.wax),
              menu: EntryMenu(
                onEdit: () => _edit(latest[i]),
                onDelete: () async {
                  await st.deleteCreditScore(latest[i].id);
                  setState(() {});
                },
              ),
              children: [
                Row(children: [
                  Expanded(
                    child: MonoLabel(latest[i].nextCheck == null
                        ? 'NO REMINDER'
                        : 'CHECK AGAIN ${df.format(latest[i].nextCheck!).toUpperCase()}'),
                  ),
                  TextButton(onPressed: () => _edit(null, latest[i].member), child: const Text('Update')),
                ]),
              ],
            ),
        ],
        if (history.length > latest.length) ...[
          const SectionHead('History'),
          for (var i = 0; i < history.length; i++)
            LedgerRow(
              topRule: i == 0,
              lead: MonoLabel(DateFormat('MMM yy').format(history[i].checkedOn).toUpperCase()),
              title: '${history[i].member} · ${history[i].score}',
              note: history[i].bureau,
              trailing: EntryMenu(
                onEdit: () => _edit(history[i]),
                onDelete: () async {
                  await st.deleteCreditScore(history[i].id);
                  setState(() {});
                },
              ),
            ),
        ],
      ],
    );
  }
}
