import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/vault_item.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';
import 'item_detail_screen.dart';

class EmergencyScreen extends StatefulWidget {
  const EmergencyScreen({super.key});

  @override
  State<EmergencyScreen> createState() => _EmergencyScreenState();
}

class _EmergencyScreenState extends State<EmergencyScreen> {
  void _copy(String text, String label) {
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied'), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _open([VaultItem? item]) async {
    final res = await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => item == null
            ? const ItemDetailScreen(initialCategory: VaultCategory.emergency)
            : ItemDetailScreen(item: item),
      ),
    );
    if (res == true) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final emergencyItems = StorageService.instance.items
        .where((it) => it.category == VaultCategory.emergency)
        .toList();

    return LedgerPage(
      title: 'Emergency card',
      kicker: 'IN CASE OF EMERGENCY',
      actions: [FilledButton(onPressed: _open, child: const Text('Add'))],
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Text(
            'Who to call first, and what a doctor needs to know. Keep it short enough to read on a bad day.',
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: l.muted),
          ),
        ),
        const SectionHead('Public numbers'),
        LedgerRow(
          topRule: true,
          lead: const Figure('911', size: 20),
          leadWidth: 140,
          title: 'Police, fire, ambulance',
          trailing: IconButton(
            tooltip: 'Copy',
            icon: Icon(Icons.copy_rounded, size: 16, color: l.muted),
            onPressed: () => _copy('911', 'Number'),
          ),
        ),
        LedgerRow(
          lead: const Figure('1-800-222-1222', size: 16),
          leadWidth: 140,
          title: 'Poison control',
          trailing: IconButton(
            tooltip: 'Copy',
            icon: Icon(Icons.copy_rounded, size: 16, color: l.muted),
            onPressed: () => _copy('1-800-222-1222', 'Number'),
          ),
        ),
        const SectionHead('Family contacts'),
        if (emergencyItems.isEmpty)
          EmptyNote('No emergency contacts yet.', actionLabel: 'Add who to call first', onAction: _open)
        else
          for (var i = 0; i < emergencyItems.length; i++)
            Builder(builder: (context) {
              final item = emergencyItems[i];
              Widget phone(String label, String value) => Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(children: [
                      SizedBox(width: 84, child: MonoLabel(label, size: 10.5)),
                      Expanded(child: Text(value, style: TextStyle(fontSize: 15, color: l.ink, fontFeatures: AppFonts.tabular))),
                      IconButton(
                        tooltip: 'Copy',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.copy_rounded, size: 16, color: l.muted),
                        onPressed: () => _copy(value, 'Phone number'),
                      ),
                    ]),
                  );
              return Entry(
                topRule: i == 0,
                title: item.title,
                meta: item.assignedMember.isEmpty ? null : 'For ${item.assignedMember}',
                onTap: () => _open(item),
                menu: IconButton(
                  tooltip: 'Edit',
                  icon: Icon(Icons.edit_outlined, size: 18, color: l.muted),
                  onPressed: () => _open(item),
                ),
                children: [
                  if (item.username.isNotEmpty) phone('PHONE', item.username),
                  if (item.password.isNotEmpty) phone('OTHER', item.password),
                  if (item.notes.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(item.notes, style: TextStyle(fontSize: 14, color: l.ink)),
                    ),
                ],
              );
            }),
      ],
    );
  }
}
