import 'package:flutter/material.dart';

import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';
import 'item_detail_screen.dart';
import 'sections.dart';

/// One searchable record, whatever section it lives in.
class SearchHit {
  final String title;
  final String section;
  final String? match;
  final VoidCallback Function(BuildContext) open;

  SearchHit(this.title, this.section, this.match, this.open);
}

/// Fields that are never shown or matched in search results: secrets,
/// internal ids and file paths.
const _hiddenKeys = {
  'id',
  'password',
  'attachmentPath',
  'policyDocPath',
  'claimDocPath',
  'receiptImagePath',
  'photoPath',
  'imagePath',
  'colorValue',
  'latitude',
  'longitude',
  'createdAt',
  'updatedAt',
  'lastUpdated',
  'lastValuationUpdated',
  'isFavorite',
  'isAutoPay',
  'isCurrentUser',
};

const _titleKeys = ['title', 'itemName', 'policyName', 'nickname', 'accountName', 'name', 'taskName', 'memberName'];

/// Searches everything in the vault. Pure function, so it can be tested
/// without a widget tree.
List<SearchHit> searchVault(StorageService s, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  final hits = <SearchHit>[];

  void scan(String section, Iterable<Map<String, dynamic>> records, VoidCallback Function(BuildContext) Function(int) opener) {
    var i = 0;
    for (final r in records) {
      final index = i++;
      final title = _titleKeys.map((k) => r[k]).whereType<String>().firstWhere((t) => t.trim().isNotEmpty, orElse: () => 'Untitled');
      String? match;
      var found = title.toLowerCase().contains(q);
      if (!found) {
        for (final e in r.entries) {
          if (_hiddenKeys.contains(e.key) || e.value == null || e.value is List || e.value is Map) continue;
          final v = e.value.toString();
          if (v.toLowerCase().contains(q)) {
            found = true;
            match = v.length > 60 ? '${v.substring(0, 57)}…' : v;
            break;
          }
        }
      }
      if (found) hits.add(SearchHit(title, section, match, opener(index)));
    }
  }

  VoidCallback Function(BuildContext) Function(int) openSection(String title) =>
      (_) => (ctx) => () => vaultSections.firstWhere((v) => v.title == title).open(ctx);

  final items = s.items;
  scan('Documents & logins', items.map((e) => e.toJson()), (i) => (ctx) => () => Navigator.of(ctx).push(
        MaterialPageRoute(builder: (_) => ItemDetailScreen(item: items[i])),
      ));
  scan('Homes & land', s.properties.map((e) => e.toJson()), openSection('Homes & land'));
  scan('Money', s.wealthAccounts.map((e) => e.toJson()), openSection('Money'));
  scan('Policies', s.policies.map((e) => e.toJson()), openSection('Policies'));
  scan('Vehicles', s.vehicles.map((e) => e.toJson()), openSection('Vehicles'));
  scan('Receipts & warranties', s.warranties.map((e) => e.toJson()), openSection('Receipts & warranties'));
  scan('Bills', s.bills.map((e) => e.toJson()), openSection('Bills'));
  scan('Health', s.healthRecords.map((e) => e.toJson()), openSection('Health'));
  scan('Home upkeep', s.maintenanceTasks.map((e) => e.toJson()), openSection('Home upkeep'));
  return hits;
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchScreen()));

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final hits = searchVault(StorageService.instance, _query);
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          key: const Key('vault_search_field'),
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          style: TextStyle(fontFamily: AppFonts.sans, fontSize: 18, color: l.ink),
          decoration: InputDecoration(
            hintText: 'Search the whole vault',
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() {
                      _controller.clear();
                      _query = '';
                    }),
                  ),
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
      ),
      body: ResponsiveContent(
        child: _query.trim().isEmpty
            ? Container(
                alignment: Alignment.topLeft,
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Type a name, number, bank, doctor, plate or anything you saved. Passwords are never searched.',
                  style: TextStyle(color: l.muted, height: 1.5),
                ),
              )
            : hits.isEmpty
                ? Container(
                    alignment: Alignment.topLeft,
                    padding: const EdgeInsets.all(24),
                    child: Text('Nothing matches “${_query.trim()}”.', style: TextStyle(color: l.muted)),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                    itemCount: hits.length + 1,
                    itemBuilder: (context, i) {
                      if (i == 0) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: MonoLabel('${hits.length} FOUND'),
                        );
                      }
                      final h = hits[i - 1];
                      return LedgerRow(
                        title: h.title,
                        note: h.match == null ? h.section : '${h.section} · ${h.match}',
                        showChevron: true,
                        onTap: () async {
                          h.open(context)();
                        },
                      );
                    },
                  ),
      ),
    );
  }
}
