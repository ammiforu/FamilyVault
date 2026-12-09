import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../models/home_maintenance_task.dart';
import '../services/storage_service.dart';

class MaintenanceScreen extends StatefulWidget {
  const MaintenanceScreen({super.key});

  static Future<bool> showAddTaskSheet(BuildContext context, [HomeMaintenanceTask? task]) async {
    final isEdit = task != null;
    final nameCtrl = TextEditingController(text: task?.taskName ?? '');
    String selectedArea = task?.area ?? 'HVAC';
    int interval = task?.intervalMonths ?? 3;
    const areas = ['HVAC', 'Safety', 'Plumbing', 'Roof', 'Yard', 'Appliances'];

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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SheetTitle(isEdit ? 'Edit task' : 'Add a home upkeep task', onClose: () => Navigator.of(ctx).pop(false)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: areas.map((a) => ChoiceChip(
                  label: Text(a, style: const TextStyle(fontSize: 11)),
                  selected: selectedArea == a,
                  onSelected: (_) => setModalState(() => selectedArea = a),
                )).toList(),
              ),
              const SizedBox(height: 12),
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Task (e.g. replace the HVAC filter)', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text('Every ', style: TextStyle(fontSize: 13, color: context.ledger.muted)),
                  ...[1, 3, 6, 12].map((m) => Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('$m mo', style: const TextStyle(fontSize: 11)),
                      selected: interval == m,
                      onSelected: (_) => setModalState(() => interval = m),
                    ),
                  )),
                ],
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                    child: Text(isEdit ? 'Save changes' : 'Save task'),
                  onPressed: () async {
                    if (nameCtrl.text.trim().isEmpty) return;
                    const uuid = Uuid();
                    final updated = HomeMaintenanceTask(
                      id: task?.id ?? uuid.v4(),
                      taskName: nameCtrl.text.trim(),
                      area: selectedArea,
                      intervalMonths: interval,
                      lastCompletedDate: task?.lastCompletedDate ?? DateTime.now(),
                    );
                    if (isEdit) {
                      await StorageService.instance.updateMaintenanceTask(updated);
                    } else {
                      await StorageService.instance.addMaintenanceTask(updated);
                    }
                    if (ctx.mounted) Navigator.of(ctx).pop(true);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return saved ?? false;
  }

  @override
  State<MaintenanceScreen> createState() => _MaintenanceScreenState();
}

class _MaintenanceScreenState extends State<MaintenanceScreen> {
  Future<void> _add([HomeMaintenanceTask? t]) async {
    if (await MaintenanceScreen.showAddTaskSheet(context, t)) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final tasks = [...StorageService.instance.maintenanceTasks]..sort((a, b) => a.nextDueDate.compareTo(b.nextDueDate));
    final day = DateFormat('d MMM');

    return LedgerPage(
      title: 'Home upkeep',
      kicker: '${tasks.length} TASK${tasks.length == 1 ? '' : 'S'} · SOONEST FIRST',
      actions: [FilledButton(onPressed: _add, child: const Text('Add'))],
      children: [
        const SizedBox(height: 8),
        if (tasks.isEmpty)
          EmptyNote('No upkeep tasks yet. Filters, alarms and servicing go here.', actionLabel: 'Add the first one', onAction: _add)
        else
          for (var i = 0; i < tasks.length; i++)
            Builder(builder: (context) {
              final t = tasks[i];
              final days = t.daysUntilDue;
              final color = days <= 0 ? l.wax : (days <= 14 ? l.ochre : l.muted);
              return LedgerRow(
                topRule: i == 0,
                lead: MonoLabel(day.format(t.nextDueDate).toUpperCase(), color: color),
                leadWidth: 72,
                title: t.taskName,
                note: '${t.area} · every ${t.intervalMonths} month${t.intervalMonths == 1 ? '' : 's'} · '
                    '${days <= 0 ? 'due now' : 'in $days day${days == 1 ? '' : 's'}'}',
                onTap: () => _add(t),
                trailing: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 14)),
                  onPressed: () async {
                    await StorageService.instance.markMaintenanceDone(t.id);
                    setState(() {});
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Marked “${t.taskName}” done. Next one in ${t.intervalMonths} month${t.intervalMonths == 1 ? '' : 's'}.')),
                      );
                    }
                  },
                  child: const Text('Done'),
                ),
              );
            }),
      ],
    );
  }
}
