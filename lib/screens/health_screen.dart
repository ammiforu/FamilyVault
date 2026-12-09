import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import '../models/health_record.dart';
import '../services/storage_service.dart';

class HealthScreen extends StatefulWidget {
  const HealthScreen({super.key});

  static Future<bool> showAddHealthSheet(BuildContext context, [HealthRecord? record]) async {
    final isEdit = record != null;
    final nameCtrl = TextEditingController(text: record?.memberName ?? '');
    final bloodCtrl = TextEditingController(text: record?.bloodGroup ?? 'O+');
    final allergiesCtrl = TextEditingController(text: record?.allergies ?? 'None');
    final medsCtrl = TextEditingController(text: record?.medications ?? 'None');
    final docCtrl = TextEditingController(text: record?.primaryDoctor ?? '');
    final phoneCtrl = TextEditingController(text: record?.doctorPhone ?? '');
    final immCtrl = TextEditingController(text: record?.immunizations ?? '');
    const bloodTypes = ['O+', 'O-', 'A+', 'A-', 'B+', 'B-', 'AB+', 'AB-'];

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
                SheetTitle(isEdit ? 'Edit health record' : 'Add a health record', onClose: () => Navigator.of(ctx).pop(false)),
                const SizedBox(height: 8),
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Whose record', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                const FieldLabel('Blood group'),
                Wrap(
                  spacing: 6,
                  children: bloodTypes.map((bt) {
                    return ChoiceChip(
                      label: Text(bt, style: const TextStyle(fontSize: 11)),
                      selected: bloodCtrl.text == bt,
                      onSelected: (_) => setModalState(() => bloodCtrl.text = bt),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(controller: allergiesCtrl, decoration: const InputDecoration(labelText: 'Allergies', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                TextField(controller: medsCtrl, decoration: const InputDecoration(labelText: 'Current medicines', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextField(controller: docCtrl, decoration: const InputDecoration(labelText: 'Doctor', border: OutlineInputBorder()))),
                    const SizedBox(width: 10),
                    Expanded(child: TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Doctor’s phone', border: OutlineInputBorder()))),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(controller: immCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Vaccinations', border: OutlineInputBorder())),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    child: Text(isEdit ? 'Save changes' : 'Save record'),
                    onPressed: () async {
                      if (nameCtrl.text.trim().isEmpty) return;
                      const uuid = Uuid();
                      final updated = HealthRecord(
                        id: record?.id ?? uuid.v4(),
                        memberName: nameCtrl.text.trim(),
                        bloodGroup: bloodCtrl.text.trim(),
                        allergies: allergiesCtrl.text.trim(),
                        medications: medsCtrl.text.trim(),
                        primaryDoctor: docCtrl.text.trim(),
                        doctorPhone: phoneCtrl.text.trim(),
                        immunizations: immCtrl.text.trim(),
                      );
                      if (isEdit) {
                        await StorageService.instance.updateHealthRecord(updated);
                      } else {
                        await StorageService.instance.addHealthRecord(updated);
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
  State<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends State<HealthScreen> {
  Future<void> _add([HealthRecord? r]) async {
    if (await HealthScreen.showAddHealthSheet(context, r)) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final records = StorageService.instance.healthRecords;
    bool has(String v) => v.trim().isNotEmpty && v.trim().toLowerCase() != 'none';

    return LedgerPage(
      title: 'Health',
      kicker: 'FOR WHOEVER HAS TO TAKE OVER',
      actions: [FilledButton(onPressed: _add, child: const Text('Add'))],
      children: [
        const SizedBox(height: 8),
        if (records.isEmpty)
          EmptyNote('No health records yet.', actionLabel: 'Add one for each person', onAction: _add)
        else
          for (var i = 0; i < records.length; i++)
            Entry(
              topRule: i == 0,
              title: records[i].memberName,
              meta: records[i].bloodGroup.isEmpty ? null : 'Blood group ${records[i].bloodGroup}',
              menu: EntryMenu(
                onEdit: () => _add(records[i]),
                onDelete: () async {
                  await StorageService.instance.deleteHealthRecord(records[i].id);
                  setState(() {});
                },
              ),
              children: [
                if (has(records[i].allergies)) ...[
                  StatusWord('Allergic to ${records[i].allergies}', l.wax),
                  const SizedBox(height: 10),
                ],
                Facts([
                  ('Medicines', has(records[i].medications) ? records[i].medications : 'None'),
                  ('Vaccinations', records[i].immunizations),
                  ('Doctor', records[i].primaryDoctor),
                ]),
                if (records[i].doctorPhone.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: TextButton(
                      onPressed: () => launchUrl(Uri.parse('tel:${records[i].doctorPhone}')),
                      child: Text('Call doctor · ${records[i].doctorPhone}'),
                    ),
                  ),
              ],
            ),
      ],
    );
  }
}
