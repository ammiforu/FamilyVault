import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';

class ExpiryTimelineScreen extends StatelessWidget {
  const ExpiryTimelineScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final expiries = StorageService.instance.getUnifiedExpiries();
    final day = DateFormat('d MMM yy');
    final overdue = expiries.where((e) => e.daysLeft < 0).length;
    final soon = expiries.where((e) => e.daysLeft >= 0 && e.daysLeft <= 30).length;

    return LedgerPage(
      title: 'Everything that expires',
      kicker: 'ONE TIMELINE OF RENEWALS',
      children: [
        if (expiries.isNotEmpty)
          FigureStrip([
            ('Overdue', '$overdue', overdue > 0 ? l.wax : null),
            ('Within 30 days', '$soon', soon > 0 ? l.ochre : null),
            ('On the list', '${expiries.length}', null),
          ]),
        const SizedBox(height: 8),
        if (expiries.isEmpty)
          const EmptyNote('Nothing with a renewal date yet. Passports, policies, registrations and warranties show up here.')
        else
          for (var i = 0; i < expiries.length; i++)
            Builder(builder: (context) {
              final item = expiries[i];
              final color = item.daysLeft < 0 ? l.wax : (item.daysLeft <= 30 ? l.ochre : l.muted);
              final when = item.daysLeft < 0
                  ? '${-item.daysLeft} day${item.daysLeft == -1 ? '' : 's'} ago'
                  : item.daysLeft == 0
                      ? 'today'
                      : 'in ${item.daysLeft} day${item.daysLeft == 1 ? '' : 's'}';
              return LedgerRow(
                topRule: i == 0,
                lead: MonoLabel(day.format(item.date).toUpperCase(), color: color),
                leadWidth: 84,
                title: item.title,
                note: [item.category, item.subtitle].where((e) => e.trim().isNotEmpty).join(' · '),
                trailing: Text(when, style: TextStyle(fontSize: 13, color: color, fontFeatures: AppFonts.tabular)),
              );
            }),
      ],
    );
  }
}
