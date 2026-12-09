import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../models/vehicle.dart';
import '../services/api_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';

class VehicleScreen extends StatefulWidget {
  const VehicleScreen({super.key});

  static Future<bool> showAddVehicleSheet(BuildContext context, [Vehicle? vehicle]) async {
    final isEdit = vehicle != null;
    final nickCtrl = TextEditingController(text: vehicle?.nickname ?? '');
    final makeCtrl = TextEditingController(text: vehicle?.make ?? '');
    final modelCtrl = TextEditingController(text: vehicle?.model ?? '');
    final yearCtrl = TextEditingController(text: vehicle?.year.toString() ?? DateTime.now().year.toString());
    final plateCtrl = TextEditingController(text: vehicle?.licensePlate ?? '');
    final vinCtrl = TextEditingController(text: vehicle?.vin ?? '');
    final mileageCtrl = TextEditingController(text: vehicle != null && vehicle.currentMileage > 0 ? vehicle.currentMileage.toString() : '');
    final oilMileageCtrl = TextEditingController(text: vehicle != null && vehicle.oilChangeDueMileage > 0 ? vehicle.oilChangeDueMileage.toString() : '');
    final insuranceCompanyCtrl = TextEditingController(text: vehicle?.insuranceCompany ?? '');
    final insurancePolicyCtrl = TextEditingController(text: vehicle?.insurancePolicyNumber ?? '');
    final valueCtrl = TextEditingController(text: vehicle != null && vehicle.estimatedValue > 0 ? vehicle.estimatedValue.toStringAsFixed(0) : '');
    final memberCtrl = TextEditingController(text: vehicle?.assignedMember ?? 'Entire Family');

    DateTime? regExpiry = vehicle?.registrationExpiry;
    const popularMakes = ['Toyota', 'Honda', 'Tesla', 'Ford', 'Hyundai', 'BMW', 'Mercedes', 'Kia'];
    List<String> availableModels = [];
    bool isDecodingVin = false;
    bool isFetchingModels = false;
    bool isFetchingLiveValue = false;
    bool userEditedPrice = isEdit;
    String decodedBodyClass = '';
    DateTime? lastValuationUpdated = vehicle?.lastValuationUpdated;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(12))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> fetchLiveVehicleValue() async {
            final key = StorageService.instance.marketcheckApiKey;
            if (key.isEmpty) {
              ScaffoldMessenger.of(ctx).showSnackBar(
                const SnackBar(
                  content: Text('Add your MarketCheck key in More → Security, appearance & APIs.'),
                  behavior: SnackBarBehavior.floating,
                ),
              );
              return;
            }
            setModalState(() => isFetchingLiveValue = true);
            final res = await ApiService.instance.fetchMarketCheckVehicleValue(
              apiKey: key,
              vin: vinCtrl.text,
              miles: int.tryParse(mileageCtrl.text),
              zip: StorageService.instance.defaultZipCode,
            );
            if (ctx.mounted) {
              setModalState(() {
                isFetchingLiveValue = false;
                if (res.success) {
                  valueCtrl.text = res.price.toStringAsFixed(0);
                  userEditedPrice = true;
                  lastValuationUpdated = DateTime.now();
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(
                      content: Text('MarketCheck value: \$${res.price.toStringAsFixed(0)}'),
                      backgroundColor: context.ledger.moss,
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                } else {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(content: Text(res.error), behavior: SnackBarBehavior.floating),
                  );
                }
              });
            }
          }

          void recalculateAutoPrice() {
            if (userEditedPrice) return;
            final make = makeCtrl.text.trim();
            final year = int.tryParse(yearCtrl.text) ?? DateTime.now().year;
            if (make.isEmpty) return;
            final est = ApiService.instance.estimateVehicleValue(
              make: make,
              model: modelCtrl.text.trim(),
              year: year,
              mileage: int.tryParse(mileageCtrl.text) ?? 0,
              bodyClass: decodedBodyClass,
            );
            valueCtrl.text = est.toStringAsFixed(0);
          }

          Future<void> loadModels() async {
            final make = makeCtrl.text.trim();
            final year = int.tryParse(yearCtrl.text) ?? DateTime.now().year;
            if (make.isEmpty) return;
            setModalState(() => isFetchingModels = true);
            final models = await ApiService.instance.fetchModelsForMakeYear(make, year);
            if (ctx.mounted) {
              setModalState(() {
                availableModels = models;
                isFetchingModels = false;
              });
            }
          }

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
                  SheetTitle(isEdit ? 'Edit vehicle' : 'Add a vehicle', onClose: () => Navigator.of(ctx).pop(false)),
                  const SizedBox(height: 8),

                  // 1. OPTIONAL 1-TAP VIN DECODER
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: vinCtrl,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'VIN (optional, fills in the rest)',
                            hintText: '17-char VIN',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: isDecodingVin
                            ? null
                            : () async {
                                setModalState(() => isDecodingVin = true);
                                final res = await ApiService.instance.decodeVin(vinCtrl.text);
                                if (ctx.mounted) {
                                  setModalState(() {
                                    isDecodingVin = false;
                                    if (res.success) {
                                      makeCtrl.text = res.make;
                                      modelCtrl.text = res.model;
                                      yearCtrl.text = res.year.toString();
                                      decodedBodyClass = res.bodyClass;
                                      userEditedPrice = false;
                                      recalculateAutoPrice();
                                      ScaffoldMessenger.of(ctx).showSnackBar(
                                        SnackBar(content: Text('Found ${res.year} ${res.make} ${res.model}'), behavior: SnackBarBehavior.floating),
                                      );
                                    } else {
                                      ScaffoldMessenger.of(ctx).showSnackBar(
                                        const SnackBar(content: Text('Could not read that VIN. Check it, or type the make and model below.'), behavior: SnackBarBehavior.floating),
                                      );
                                    }
                                  });
                                }
                              },
                        child: isDecodingVin
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('Decode VIN'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // 2. 1-TAP MAKE CHIPS
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: popularMakes.map((m) {
                      return ChoiceChip(
                        label: Text(m, style: const TextStyle(fontSize: 12)),
                        selected: makeCtrl.text.trim().toLowerCase() == m.toLowerCase(),
                        onSelected: (_) {
                          setModalState(() {
                            makeCtrl.text = m;
                            recalculateAutoPrice();
                          });
                          loadModels();
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),

                  Row(
                    children: [
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: yearCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setModalState(() => recalculateAutoPrice()),
                          decoration: const InputDecoration(labelText: 'Year', border: OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: makeCtrl,
                          onChanged: (_) => setModalState(() => recalculateAutoPrice()),
                          decoration: const InputDecoration(labelText: 'Make', border: OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: modelCtrl,
                          onChanged: (_) => setModalState(() => recalculateAutoPrice()),
                          decoration: InputDecoration(
                            labelText: 'Model',
                            border: const OutlineInputBorder(),
                            suffixIcon: isFetchingModels
                                ? const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),

                  // LIVE NHTSA MODEL SUGGESTION CHIPS
                  if (availableModels.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 34,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: availableModels.length > 25 ? 25 : availableModels.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (_, idx) {
                          final mod = availableModels[idx];
                          return ActionChip(
                            label: Text(mod, style: const TextStyle(fontSize: 12)),
                            onPressed: () => setModalState(() {
                              modelCtrl.text = mod;
                              recalculateAutoPrice();
                            }),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),

                  // 3. AUTO-ESTIMATED VALUE (EDITABLE BY USER!)
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: valueCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => userEditedPrice = true,
                          style: TextStyle(fontWeight: FontWeight.bold, color: context.ledger.moss),
                          decoration: const InputDecoration(
                            labelText: 'Value (rough estimate, editable)',
                            prefixText: '\$ ',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filledTonal(
                        tooltip: StorageService.instance.marketcheckApiKey.isNotEmpty
                            ? 'Fetch live value (MarketCheck)'
                            : 'Rough estimate (add a MarketCheck key in settings for live values)',
                        icon: isFetchingLiveValue
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : Icon(
                                StorageService.instance.marketcheckApiKey.isNotEmpty
                                    ? Icons.auto_graph_rounded
                                    : Icons.auto_awesome_rounded,
                              ),
                        onPressed: isFetchingLiveValue
                            ? null
                            : () {
                                if (StorageService.instance.marketcheckApiKey.isNotEmpty &&
                                    vinCtrl.text.trim().length == 17) {
                                  fetchLiveVehicleValue();
                                } else {
                                  setModalState(() {
                                    userEditedPrice = false;
                                    recalculateAutoPrice();
                                  });
                                }
                              },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  TextField(
                    controller: nickCtrl,
                    decoration: const InputDecoration(labelText: 'Nickname (auto-named if blank)', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 8),

                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Plate, mileage and insurance (optional)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                    children: [
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: TextField(controller: plateCtrl, decoration: const InputDecoration(labelText: 'Number plate', border: OutlineInputBorder()))),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: mileageCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => setModalState(() => recalculateAutoPrice()),
                              decoration: const InputDecoration(labelText: 'Mileage', border: OutlineInputBorder()),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(child: TextField(controller: oilMileageCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Next oil change (miles)', border: OutlineInputBorder()))),
                          const SizedBox(width: 10),
                          Expanded(child: TextField(controller: memberCtrl, decoration: const InputDecoration(labelText: 'Driver', border: OutlineInputBorder()))),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(child: TextField(controller: insuranceCompanyCtrl, decoration: const InputDecoration(labelText: 'Insurer', border: OutlineInputBorder()))),
                          const SizedBox(width: 10),
                          Expanded(child: TextField(controller: insurancePolicyCtrl, decoration: const InputDecoration(labelText: 'Policy number', border: OutlineInputBorder()))),
                        ],
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.event, color: context.ledger.ink),
                        title: Text(regExpiry != null ? 'Registration expires ${DateFormat.yMMMd().format(regExpiry!)}' : 'Registration expiry date'),
                        trailing: TextButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: regExpiry ?? DateTime.now().add(const Duration(days: 180)),
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2035),
                            );
                            if (picked != null) setModalState(() => regExpiry = picked);
                          },
                          child: const Text('Pick date'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      child: Text(isEdit ? 'Save changes' : 'Save vehicle'),
                      onPressed: () async {
                        if (makeCtrl.text.trim().isEmpty) return;
                        const uuid = Uuid();
                        final updated = Vehicle(
                          id: vehicle?.id ?? uuid.v4(),
                          nickname: nickCtrl.text.trim().isEmpty ? '${yearCtrl.text} ${makeCtrl.text} ${modelCtrl.text}'.trim() : nickCtrl.text.trim(),
                          make: makeCtrl.text.trim(),
                          model: modelCtrl.text.trim(),
                          year: int.tryParse(yearCtrl.text) ?? DateTime.now().year,
                          licensePlate: plateCtrl.text.trim(),
                          vin: vinCtrl.text.trim(),
                          currentMileage: int.tryParse(mileageCtrl.text) ?? 0,
                          oilChangeDueMileage: int.tryParse(oilMileageCtrl.text) ?? 0,
                          registrationExpiry: regExpiry,
                          insuranceCompany: insuranceCompanyCtrl.text.trim(),
                          insurancePolicyNumber: insurancePolicyCtrl.text.trim(),
                          assignedMember: memberCtrl.text.trim().isEmpty ? 'Entire Family' : memberCtrl.text.trim(),
                          estimatedValue: double.tryParse(valueCtrl.text.replaceAll(',', '')) ?? 0.0,
                          lastValuationUpdated: lastValuationUpdated,
                          logs: vehicle?.logs,
                        );

                        if (isEdit) {
                          await StorageService.instance.updateVehicle(updated);
                        } else {
                          await StorageService.instance.addVehicle(updated);
                        }

                        if (ctx.mounted) Navigator.of(ctx).pop(true);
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
  State<VehicleScreen> createState() => _VehicleScreenState();
}

class _VehicleScreenState extends State<VehicleScreen> {
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 0);
  bool _isSyncingValues = false;

  Future<void> _syncAllVehicleValues() async {
    final key = StorageService.instance.marketcheckApiKey;
    if (key.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add your MarketCheck key in More → Security, appearance & APIs.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final vehicles = StorageService.instance.vehicles;
    if (vehicles.isEmpty) return;

    setState(() => _isSyncingValues = true);
    int updatedCount = 0;
    for (final v in vehicles) {
      if (v.vin.trim().length != 17) continue;
      final res = await ApiService.instance.fetchMarketCheckVehicleValue(
        apiKey: key,
        vin: v.vin,
        miles: v.currentMileage,
        zip: StorageService.instance.defaultZipCode,
      );
      if (res.success) {
        v.estimatedValue = res.price;
        v.lastValuationUpdated = DateTime.now();
        await StorageService.instance.updateVehicle(v);
        updatedCount++;
      }
    }
    if (mounted) {
      setState(() => _isSyncingValues = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            updatedCount > 0
                ? 'Updated values for $updatedCount vehicle${updatedCount == 1 ? '' : 's'}.'
                : 'Could not update values. Each vehicle needs a 17-character VIN and an API key.',
          ),
          backgroundColor: updatedCount > 0 ? context.ledger.moss : context.ledger.wax,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _copy(String text, String label) {
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }


  void _showAddServiceLogDialog(Vehicle vehicle) {
    final typeCtrl = TextEditingController(text: 'Oil and filter change');
    final mileageCtrl = TextEditingController(text: vehicle.currentMileage.toString());
    final costCtrl = TextEditingController();
    final centerCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Log a service: ${vehicle.nickname}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: typeCtrl, decoration: const InputDecoration(labelText: 'What was done')),
              const SizedBox(height: 8),
              TextField(controller: mileageCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Mileage at the time')),
              const SizedBox(height: 8),
              TextField(controller: costCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Cost (\$)', prefixText: '\$ ')),
              const SizedBox(height: 8),
              TextField(controller: centerCtrl, decoration: const InputDecoration(labelText: 'Where')),
              const SizedBox(height: 8),
              TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'Notes (parts, warranty)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              const uuid = Uuid();
              final log = MaintenanceLog(
                id: uuid.v4(),
                serviceType: typeCtrl.text.trim(),
                date: DateTime.now(),
                mileage: int.tryParse(mileageCtrl.text) ?? vehicle.currentMileage,
                cost: double.tryParse(costCtrl.text) ?? 0.0,
                serviceCenter: centerCtrl.text.trim(),
                notes: notesCtrl.text.trim(),
              );

              vehicle.logs.insert(0, log);
              // Also update current vehicle mileage and next oil due
              final currentM = int.tryParse(mileageCtrl.text);
              if (currentM != null && currentM > vehicle.currentMileage) {
                vehicle.currentMileage = currentM;
              }
              if (typeCtrl.text.toLowerCase().contains('oil')) {
                vehicle.oilChangeDueMileage = (currentM ?? vehicle.currentMileage) + 5000;
              }
              await StorageService.instance.updateVehicle(vehicle);

              if (mounted) {
                Navigator.of(ctx).pop();
                setState(() {});
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Service logged'), behavior: SnackBarBehavior.floating),
                );
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _add([Vehicle? v]) async {
    if (await VehicleScreen.showAddVehicleSheet(context, v)) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final vehicles = StorageService.instance.vehicles;
    final total = vehicles.fold(0.0, (s, v) => s + v.estimatedValue);

    return LedgerPage(
      title: 'Vehicles',
      kicker: '${vehicles.length} RECORDED',
      actions: [
        IconButton(
          icon: _isSyncingValues
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.sync_rounded),
          tooltip: 'Update values (MarketCheck)',
          onPressed: _isSyncingValues ? null : _syncAllVehicleValues,
        ),
        const SizedBox(width: 4),
        FilledButton(onPressed: _add, child: const Text('Add')),
      ],
      children: [
        if (vehicles.isNotEmpty) FigureStrip([('Value of all vehicles', currencyFormat.format(total), null)]),
        const SizedBox(height: 8),
        if (vehicles.isEmpty)
          EmptyNote('No vehicles recorded yet.', actionLabel: 'Add the family car', onAction: _add)
        else
          for (var i = 0; i < vehicles.length; i++) _entry(vehicles[i], first: i == 0),
      ],
    );
  }

  Widget _entry(Vehicle v, {bool first = false}) {
    final l = context.ledger;
    final daysLeftReg = v.daysUntilRegistrationExpires;
    final regSoon = daysLeftReg != null && daysLeftReg <= 30;
    final day = DateFormat('d MMM yyyy');
    return Entry(
      topRule: first,
      title: v.nickname,
      meta: '${v.year} ${v.make} ${v.model}'.trim(),
      figure: currencyFormat.format(v.estimatedValue),
      menu: EntryMenu(
        onEdit: () => _add(v),
        onDelete: () async {
          await StorageService.instance.deleteVehicle(v.id);
          setState(() {});
        },
      ),
      children: [
        if (regSoon) ...[
          StatusWord(
            daysLeftReg < 0 ? 'Registration expired ${daysLeftReg.abs()} days ago' : 'Registration expires in $daysLeftReg days',
            daysLeftReg < 0 ? l.wax : l.ochre,
          ),
          const SizedBox(height: 6),
        ],
        if (v.isOilChangeDue) ...[
          StatusWord('Oil change due', l.wax),
          const SizedBox(height: 6),
        ],
        const SizedBox(height: 6),
        Facts(
          [
            ('Plate', v.licensePlate),
            ('Mileage', '${NumberFormat.decimalPattern().format(v.currentMileage)} mi'),
            if (v.oilChangeDueMileage > 0) ('Next oil change', '${NumberFormat.decimalPattern().format(v.oilChangeDueMileage)} mi'),
            if (v.registrationExpiry != null) ('Registration', day.format(v.registrationExpiry!)),
            if (v.insuranceCompany.isNotEmpty) ('Insurance', '${v.insuranceCompany}${v.insurancePolicyNumber.isNotEmpty ? ' · ${v.insurancePolicyNumber}' : ''}'),
            ('VIN', v.vin),
          ],
          copyable: const {'Plate', 'VIN'},
          onCopy: (label, value) => _copy(value, label),
        ),
        const SizedBox(height: 14),
        Row(children: [
          MonoLabel('SERVICE LOG · ${v.logs.length}'),
          const Spacer(),
          TextButton(onPressed: () => _showAddServiceLogDialog(v), child: const Text('Log a service')),
        ]),
        for (final log in v.logs)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              SizedBox(width: 96, child: MonoLabel(DateFormat('d MMM yy').format(log.date).toUpperCase())),
              Expanded(child: Text(log.serviceType, style: TextStyle(fontSize: 13.5, color: l.ink))),
              Text('\$${log.cost.toStringAsFixed(0)}', style: TextStyle(fontSize: 13.5, color: l.muted, fontFeatures: AppFonts.tabular)),
            ]),
          ),
      ],
    );
  }
}
