import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import '../models/property_asset.dart';
import '../services/api_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';

class PropertyScreen extends StatefulWidget {
  const PropertyScreen({super.key});

  static const List<String> _propertyTypes = [
    'Primary home',
    'Apartment or condo',
    'Land or plot',
    'Holiday home',
    'Rental property',
  ];

  static Future<bool> showAddPropertySheet(BuildContext context, [PropertyAsset? prop]) async {
    final isEdit = prop != null;
    final titleCtrl = TextEditingController(text: prop?.title ?? '');
    final addressCtrl = TextEditingController(text: prop?.fullAddress ?? '');
    final purchaseCtrl = TextEditingController(text: prop != null && prop.purchasePrice > 0 ? prop.purchasePrice.toStringAsFixed(0) : '');
    final valueCtrl = TextEditingController(text: prop != null && prop.estimatedMarketValue > 0 ? prop.estimatedMarketValue.toStringAsFixed(0) : '');
    final mortgageCtrl = TextEditingController(text: prop != null && prop.mortgageRemaining > 0 ? prop.mortgageRemaining.toStringAsFixed(0) : '');
    final sqFtCtrl = TextEditingController(text: prop != null && prop.squareFeet > 0 ? prop.squareFeet.toString() : '');
    final bedsCtrl = TextEditingController(text: prop != null && prop.bedrooms > 0 ? prop.bedrooms.toString() : '');
    final bathsCtrl = TextEditingController(text: prop != null && prop.bathrooms > 0 ? prop.bathrooms.toString() : '');
    final yearBuiltCtrl = TextEditingController(text: prop != null && prop.yearBuilt > 0 ? prop.yearBuilt.toString() : '');
    final parcelCtrl = TextEditingController(text: prop?.parcelNumber ?? '');
    final notesCtrl = TextEditingController(text: prop?.notes ?? '');
    final memberCtrl = TextEditingController(text: prop?.assignedMember ?? 'Entire Family');

    String selectedType = prop?.propertyType ?? 'Primary home';
    double? selectedLat = prop?.latitude ?? 30.2672;
    double? selectedLng = prop?.longitude ?? -97.7431;
    bool hasPickedLocation = prop?.latitude != null && prop?.longitude != null;

    List<AddressSuggestion> suggestions = [];
    bool isSearching = false;
    bool isFetchingOsm = false;
    bool isFetchingValue = false;
    bool noResultsFound = false;
    DateTime? lastValuationUpdated = prop?.lastValuationUpdated;
    Timer? debounce;
    final pickerMapController = MapController();

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(12))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> fetchLivePropertyValue() async {
            final key = StorageService.instance.rentcastApiKey;
            if (key.isEmpty) {
              ScaffoldMessenger.of(ctx).showSnackBar(
                const SnackBar(
                  content: Text('Add your RentCast key in More → Security, appearance & APIs.'),
                  behavior: SnackBarBehavior.floating,
                ),
              );
              return;
            }
            setModalState(() => isFetchingValue = true);
            final res = await ApiService.instance.fetchRentCastHomeValue(
              apiKey: key,
              address: addressCtrl.text,
              latitude: hasPickedLocation ? selectedLat : null,
              longitude: hasPickedLocation ? selectedLng : null,
              bedrooms: double.tryParse(bedsCtrl.text),
              bathrooms: double.tryParse(bathsCtrl.text),
              squareFeet: int.tryParse(sqFtCtrl.text),
            );
            if (ctx.mounted) {
              setModalState(() {
                isFetchingValue = false;
                if (res.success) {
                  valueCtrl.text = res.price.toStringAsFixed(0);
                  lastValuationUpdated = DateTime.now();
                  if (res.bedrooms > 0 && bedsCtrl.text.isEmpty) bedsCtrl.text = res.bedrooms.toString();
                  if (res.bathrooms > 0 && bathsCtrl.text.isEmpty) bathsCtrl.text = res.bathrooms.toString();
                  if (res.squareFeet > 0 && sqFtCtrl.text.isEmpty) sqFtCtrl.text = res.squareFeet.toString();
                  if (res.yearBuilt > 0 && yearBuiltCtrl.text.isEmpty) yearBuiltCtrl.text = res.yearBuilt.toString();
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(
                      content: Text('RentCast estimate: \$${res.price.toStringAsFixed(0)}'),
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

          Future<void> runSearch(String query) async {
            if (query.trim().length < 3) {
              setModalState(() {
                suggestions = [];
                isSearching = false;
                noResultsFound = false;
              });
              return;
            }
            setModalState(() {
              isSearching = true;
              noResultsFound = false;
            });
            final results = await ApiService.instance.searchAddresses(query);
            if (ctx.mounted) {
              setModalState(() {
                suggestions = results;
                isSearching = false;
                noResultsFound = results.isEmpty;
              });
            }
          }

          void onAddressChanged(String query) {
            debounce?.cancel();
            debounce = Timer(const Duration(milliseconds: 400), () => runSearch(query));
          }

          return DraggableScrollableSheet(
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
                  SheetTitle(isEdit ? 'Edit home or land' : 'Add a home or land', onClose: () => Navigator.of(ctx).pop(false)),
                  const SizedBox(height: 8),

                  // 1. PROPERTY TYPE CHIPS
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: _propertyTypes.map((t) {
                      return ChoiceChip(
                        label: Text(t, style: const TextStyle(fontSize: 12)),
                        selected: selectedType.toLowerCase() == t.toLowerCase(),
                        onSelected: (_) => setModalState(() => selectedType = t),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),

                  // 2. SEAMLESS ADDRESS SEARCH BAR + FIND BUTTON
                  TextField(
                    controller: addressCtrl,
                    onChanged: onAddressChanged,
                    onSubmitted: runSearch,
                    decoration: InputDecoration(
                      labelText: 'Search for the address',
                      hintText: 'Street, city or postcode',
                      prefixIcon: const Icon(Icons.search_rounded),
                      border: const OutlineInputBorder(),
                      suffixIcon: isSearching
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (addressCtrl.text.isNotEmpty)
                                  IconButton(
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () {
                                      addressCtrl.clear();
                                      setModalState(() {
                                        suggestions = [];
                                        noResultsFound = false;
                                      });
                                    },
                                  ),
                                TextButton(
                                  onPressed: () => runSearch(addressCtrl.text),
                                  child: const Text('Find'),
                                ),
                              ],
                            ),
                    ),
                  ),

                  if (noResultsFound)
                    Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        'No exact match. Add the city or postcode, or tap the map to drop a pin.',
                        style: TextStyle(fontSize: 11, color: context.ledger.ochre),
                      ),
                    ),

                  // SUGGESTIONS DROPDOWN
                  if (suggestions.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      decoration: BoxDecoration(
                        color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Theme.of(ctx).colorScheme.primary.withAlpha(110)),
                      ),
                      child: Column(
                        children: suggestions.map((s) {
                          return ListTile(
                            dense: true,
                            leading: Icon(Icons.location_on_rounded, color: context.ledger.wax, size: 20),
                            title: Text(s.displayName, style: const TextStyle(fontSize: 13)),
                            onTap: () async {
                              setModalState(() {
                                addressCtrl.text = s.displayName;
                                if (titleCtrl.text.trim().isEmpty) {
                                  titleCtrl.text = s.displayName.split(',').first.trim();
                                }
                                selectedLat = s.latitude;
                                selectedLng = s.longitude;
                                hasPickedLocation = true;
                                suggestions = [];
                                noResultsFound = false;
                                isFetchingOsm = true;
                              });
                              pickerMapController.move(LatLng(s.latitude, s.longitude), 15.5);
                              final osm = await ApiService.instance.fetchOsmBuildingDetails(s.latitude, s.longitude);
                              if (ctx.mounted) {
                                setModalState(() {
                                  isFetchingOsm = false;
                                  if (osm.squareFeet > 0 && sqFtCtrl.text.isEmpty) {
                                    sqFtCtrl.text = osm.squareFeet.toString();
                                  }
                                  if (osm.yearBuilt > 0 && yearBuiltCtrl.text.isEmpty) {
                                    yearBuiltCtrl.text = osm.yearBuilt.toString();
                                  }
                                });
                              }
                            },
                          );
                        }).toList(),
                      ),
                    ),
                  const SizedBox(height: 12),

                  // 3. INTERACTIVE MINI-MAP (TAP TO DROP PIN)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Or tap the map to drop a pin', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: context.ledger.muted)),
                      if (hasPickedLocation)
                        Text(
                          'Pinned (${selectedLat!.toStringAsFixed(4)}, ${selectedLng!.toStringAsFixed(4)})',
                          style: TextStyle(fontSize: 11, color: context.ledger.moss, fontWeight: FontWeight.bold),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      height: 185,
                      child: FlutterMap(
                        mapController: pickerMapController,
                        options: MapOptions(
                          initialCenter: LatLng(selectedLat!, selectedLng!),
                          initialZoom: hasPickedLocation ? 14.5 : 4.0,
                          onTap: (tapPosition, point) async {
                            setModalState(() {
                              selectedLat = point.latitude;
                              selectedLng = point.longitude;
                              hasPickedLocation = true;
                              isFetchingOsm = true;
                            });
                            final resolved = await ApiService.instance.reverseGeocode(point.latitude, point.longitude);
                            final osm = await ApiService.instance.fetchOsmBuildingDetails(point.latitude, point.longitude);
                            if (ctx.mounted) {
                              setModalState(() {
                                isFetchingOsm = false;
                                addressCtrl.text = resolved;
                                if (titleCtrl.text.trim().isEmpty) {
                                  titleCtrl.text = resolved.split(',').first.trim();
                                }
                                if (osm.squareFeet > 0 && sqFtCtrl.text.isEmpty) {
                                  sqFtCtrl.text = osm.squareFeet.toString();
                                }
                              });
                            }
                          },
                        ),
                        children: [
                          TileLayer(
                            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                            userAgentPackageName: 'com.familyvault.app.family_vault',
                          ),
                          if (hasPickedLocation)
                            MarkerLayer(
                              markers: [
                                Marker(
                                  point: LatLng(selectedLat!, selectedLng!),
                                  width: 40,
                                  height: 40,
                                  child: Icon(Icons.location_pin, color: context.ledger.wax, size: 40),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 4. NICKNAME + AUTO-DETECTED HOME DETAILS
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Name (filled in from the address)',
                      hintText: 'e.g. Our home, Parents’ house',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),

                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: sqFtCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: isFetchingOsm ? 'Looking up size…' : 'Size',
                            border: const OutlineInputBorder(),
                            suffixText: 'sq ft',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: bedsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Beds', border: OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: bathsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Baths', border: OutlineInputBorder()),
                        ),
                      ),
                    ],
                  ),
                  if (addressCtrl.text.trim().isNotEmpty)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        icon: const Icon(Icons.open_in_new_rounded, size: 15),
                        label: const Text('Look up size and value on Zillow', style: TextStyle(fontSize: 12)),
                        onPressed: () {
                          final slug = Uri.encodeComponent(addressCtrl.text.trim().replaceAll(' ', '-'));
                          launchUrl(Uri.parse('https://www.zillow.com/homes/${slug}_rb/'), mode: LaunchMode.externalApplication);
                        },
                      ),
                    ),
                  const SizedBox(height: 4),

                  // 5. PROGRESSIVE DISCLOSURE FOR FINANCIAL / DEED DETAILS
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Value and deed details (optional)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                    children: [
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: valueCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'Market value', prefixText: '\$ ', border: OutlineInputBorder()),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            tooltip: 'Fetch live value (RentCast)',
                            onPressed: isFetchingValue ? null : fetchLivePropertyValue,
                            icon: isFetchingValue
                                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.auto_graph_rounded),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: mortgageCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'Mortgage left', prefixText: '\$ ', border: OutlineInputBorder()),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: purchaseCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'Purchase price', prefixText: '\$ ', border: OutlineInputBorder()),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: parcelCtrl,
                              decoration: const InputDecoration(labelText: 'Parcel or deed number', border: OutlineInputBorder()),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: memberCtrl,
                        decoration: const InputDecoration(labelText: 'Owner', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: notesCtrl,
                        decoration: const InputDecoration(labelText: 'Notes (lot size, where the deed is kept)', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                  const SizedBox(height: 16),

                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      child: Text(isEdit ? 'Save changes' : 'Save home'),
                      onPressed: () async {
                        if (titleCtrl.text.trim().isEmpty && addressCtrl.text.trim().isEmpty) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(content: Text('Enter or pick an address first'), behavior: SnackBarBehavior.floating),
                          );
                          return;
                        }
                        const uuid = Uuid();
                        final updated = PropertyAsset(
                          id: prop?.id ?? uuid.v4(),
                          title: titleCtrl.text.trim().isEmpty ? addressCtrl.text.split(',').first.trim() : titleCtrl.text.trim(),
                          propertyType: selectedType,
                          fullAddress: addressCtrl.text.trim(),
                          latitude: hasPickedLocation ? selectedLat : null,
                          longitude: hasPickedLocation ? selectedLng : null,
                          purchasePrice: double.tryParse(purchaseCtrl.text) ?? 0.0,
                          estimatedMarketValue: double.tryParse(valueCtrl.text) ?? 0.0,
                          mortgageRemaining: double.tryParse(mortgageCtrl.text) ?? 0.0,
                          squareFeet: int.tryParse(sqFtCtrl.text) ?? 0,
                          bedrooms: double.tryParse(bedsCtrl.text) ?? 0.0,
                          bathrooms: double.tryParse(bathsCtrl.text) ?? 0.0,
                          yearBuilt: int.tryParse(yearBuiltCtrl.text) ?? 0,
                          parcelNumber: parcelCtrl.text.trim(),
                          assignedMember: memberCtrl.text.trim().isEmpty ? 'Entire Family' : memberCtrl.text.trim(),
                          notes: notesCtrl.text.trim(),
                          lastValuationUpdated: lastValuationUpdated,
                        );

                        if (isEdit) {
                          await StorageService.instance.updateProperty(updated);
                        } else {
                          await StorageService.instance.addProperty(updated);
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
  State<PropertyScreen> createState() => _PropertyScreenState();
}

class _PropertyScreenState extends State<PropertyScreen> {
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 0);
  final MapController _mainMapController = MapController();
  bool _showMap = true;
  bool _isSyncingValues = false;

  Future<void> _syncAllPropertyValues() async {
    final key = StorageService.instance.rentcastApiKey;
    if (key.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add your RentCast key in More → Security, appearance & APIs.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final properties = StorageService.instance.properties;
    if (properties.isEmpty) return;

    setState(() => _isSyncingValues = true);
    int updatedCount = 0;
    for (final p in properties) {
      final res = await ApiService.instance.fetchRentCastHomeValue(
        apiKey: key,
        address: p.fullAddress,
        latitude: p.latitude,
        longitude: p.longitude,
        bedrooms: p.bedrooms,
        bathrooms: p.bathrooms,
        squareFeet: p.squareFeet,
      );
      if (res.success) {
        p.estimatedMarketValue = res.price;
        p.lastValuationUpdated = DateTime.now();
        await StorageService.instance.updateProperty(p);
        updatedCount++;
      }
    }
    if (mounted) {
      setState(() => _isSyncingValues = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            updatedCount > 0
                ? 'Updated values for $updatedCount propert${updatedCount == 1 ? 'y' : 'ies'}.'
                : 'Could not update values. Check the addresses or the API key.',
          ),
          backgroundColor: updatedCount > 0 ? context.ledger.moss : context.ledger.wax,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _openExternalMapPin(PropertyAsset prop) async {
    Uri mapUri;
    if (prop.latitude != null && prop.longitude != null) {
      mapUri = Uri.parse('https://www.google.com/maps/search/?api=1&query=${prop.latitude},${prop.longitude}');
    } else {
      final encodedAddr = Uri.encodeComponent(prop.fullAddress);
      mapUri = Uri.parse('https://www.google.com/maps/search/?api=1&query=$encodedAddr');
    }

    try {
      await launchUrl(mapUri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        Clipboard.setData(ClipboardData(text: prop.fullAddress));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Address copied'), behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  void _focusPropertyOnMap(PropertyAsset prop) {
    if (prop.latitude != null && prop.longitude != null) {
      setState(() => _showMap = true);
      _mainMapController.move(LatLng(prop.latitude!, prop.longitude!), 14.0);
    } else {
      _openExternalMapPin(prop);
    }
  }

  Future<void> _add([PropertyAsset? p]) async {
    if (await PropertyScreen.showAddPropertySheet(context, p)) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final properties = StorageService.instance.properties;
    final totalRealEstateValue = properties.fold(0.0, (s, p) => s + p.estimatedMarketValue);
    final totalEquity = properties.fold(0.0, (s, p) => s + p.equity);
    final totalMortgage = properties.fold(0.0, (s, p) => s + p.mortgageRemaining);

    final pinnedProperties = properties.where((p) => p.latitude != null && p.longitude != null).toList();
    final initialCenter = pinnedProperties.isNotEmpty
        ? LatLng(pinnedProperties.first.latitude!, pinnedProperties.first.longitude!)
        : const LatLng(39.8283, -98.5795);

    return LedgerPage(
      title: 'Homes & land',
      kicker: '${properties.length} RECORDED · ${pinnedProperties.length} ON THE MAP',
      maxWidth: 900,
      actions: [
        IconButton(
          icon: _isSyncingValues
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.sync_rounded),
          tooltip: 'Update values (RentCast)',
          onPressed: _isSyncingValues ? null : _syncAllPropertyValues,
        ),
        IconButton(
          icon: Icon(_showMap ? Icons.view_list_rounded : Icons.map_outlined),
          tooltip: _showMap ? 'Hide map' : 'Show map',
          onPressed: () => setState(() => _showMap = !_showMap),
        ),
        const SizedBox(width: 4),
        FilledButton(onPressed: _add, child: const Text('Add')),
      ],
      children: [
        FigureStrip([
          ('Value', currencyFormat.format(totalRealEstateValue), null),
          ('Mortgages', currencyFormat.format(totalMortgage), totalMortgage > 0 ? l.wax : null),
          ('Equity', currencyFormat.format(totalEquity), l.moss),
        ]),
        if (_showMap) ...[
          const SizedBox(height: 20),
          Container(
            height: 240,
            decoration: BoxDecoration(border: Border.all(color: l.rule)),
            child: FlutterMap(
              mapController: _mainMapController,
              options: MapOptions(
                initialCenter: initialCenter,
                initialZoom: pinnedProperties.isNotEmpty ? 10.5 : 3.5,
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.familyvault.app.family_vault',
                ),
                MarkerLayer(
                  markers: pinnedProperties.map((p) {
                    return Marker(
                      point: LatLng(p.latitude!, p.longitude!),
                      width: 120,
                      height: 60,
                      child: GestureDetector(
                        onTap: () => _add(p),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              color: l.ink,
                              child: Text(
                                p.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: l.paper, fontSize: 10, fontWeight: FontWeight.w500),
                              ),
                            ),
                            Icon(Icons.location_pin, color: l.wax, size: 32),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ],
        const SectionHead('Recorded'),
        if (properties.isEmpty)
          EmptyNote('No homes or land recorded yet.', actionLabel: 'Add the first one', onAction: _add)
        else
          for (var i = 0; i < properties.length; i++) _entry(properties[i], first: i == 0),
      ],
    );
  }

  Widget _entry(PropertyAsset p, {bool first = false}) {
    final l = context.ledger;
    final hasPin = p.latitude != null && p.longitude != null;
    return Entry(
      topRule: first,
      title: p.title,
      meta: [
        p.propertyType,
        if (p.squareFeet > 0) '${NumberFormat.decimalPattern().format(p.squareFeet)} sq ft',
        if (p.bedrooms > 0) '${p.bedrooms.toStringAsFixed(p.bedrooms % 1 == 0 ? 0 : 1)} bed',
        if (p.bathrooms > 0) '${p.bathrooms.toStringAsFixed(p.bathrooms % 1 == 0 ? 0 : 1)} bath',
      ].join(' · '),
      figure: currencyFormat.format(p.estimatedMarketValue),
      menu: EntryMenu(
        onEdit: () => _add(p),
        onDelete: () async {
          await StorageService.instance.deleteProperty(p.id);
          setState(() {});
        },
      ),
      children: [
        if (p.fullAddress.isNotEmpty)
          Text(p.fullAddress, style: TextStyle(fontSize: 14, color: l.ink)),
        const SizedBox(height: 10),
        Facts([
          ('Mortgage', currencyFormat.format(p.mortgageRemaining)),
          ('Equity', currencyFormat.format(p.equity)),
          if (p.parcelNumber.isNotEmpty) ('Parcel', p.parcelNumber),
          if (p.assignedMember.isNotEmpty) ('Owner', p.assignedMember),
        ]),
        if (p.notes.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(p.notes, style: TextStyle(fontSize: 13, color: l.muted)),
        ],
        const SizedBox(height: 4),
        Wrap(spacing: 16, children: [
          if (hasPin) TextButton(onPressed: () => _focusPropertyOnMap(p), child: const Text('Show on map')),
          TextButton(onPressed: () => _openExternalMapPin(p), child: const Text('Directions')),
        ]),
      ],
    );
  }
}
