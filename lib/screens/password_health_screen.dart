import 'package:flutter/material.dart';

import '../services/password_health.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';
import 'item_detail_screen.dart';

class PasswordHealthScreen extends StatefulWidget {
  const PasswordHealthScreen({super.key});

  @override
  State<PasswordHealthScreen> createState() => _PasswordHealthScreenState();
}

class _PasswordHealthScreenState extends State<PasswordHealthScreen> {
  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final report = PasswordHealth.analyze(StorageService.instance.items);
    String label(PasswordIssue i) => switch (i) {
          PasswordIssue.common => 'On the common-password list',
          PasswordIssue.weak => 'Easy to guess',
          PasswordIssue.reused => 'Used more than once',
          PasswordIssue.old => 'Not changed in a year',
        };
    return LedgerPage(
      title: 'Password health',
      kicker: 'CHECKED ON THIS DEVICE, NOTHING SENT',
      children: [
        if (report.checked == 0)
          const EmptyNote('No saved passwords yet. Logins and Wi-Fi entries with a password show up here.')
        else ...[
          FigureStrip([
            ('Score', '${report.score}', report.score >= 80 ? null : (report.score >= 50 ? l.ochre : l.wax)),
            ('Need attention', '${report.findings.length}', report.findings.isEmpty ? null : l.wax),
            ('Checked', '${report.checked}', null),
          ]),
          const SizedBox(height: 8),
          if (report.findings.isEmpty)
            const EmptyNote('Every saved password is strong, unique and recent.')
          else
            for (var i = 0; i < report.findings.length; i++)
              LedgerRow(
                topRule: i == 0,
                title: report.findings[i].item.title,
                note: [
                  for (final issue in PasswordIssue.values)
                    if (report.findings[i].issues.contains(issue))
                      issue == PasswordIssue.reused
                          ? 'Also used for ${report.findings[i].reusedWith.take(2).join(', ')}'
                          : label(issue),
                ].join(' · '),
                onTap: () async {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ItemDetailScreen(item: report.findings[i].item)));
                  if (mounted) setState(() {});
                },
              ),
        ],
      ],
    );
  }
}
