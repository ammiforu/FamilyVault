import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/vault_item.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';
import '../sharing/shareables.dart';
import 'family_sharing_screen.dart' show showShareSheet;
import 'item_detail_screen.dart';
import 'password_import_screen.dart';

class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key});

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  VaultCategory? _selectedCategory;
  String _searchQuery = '';
  bool _onlyFavorites = false;
  final Set<String> _revealedIds = {};

  void _copy(String text, String label) {
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied'),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _toggleReveal(String id) {
    setState(() {
      if (_revealedIds.contains(id)) {
        _revealedIds.remove(id);
      } else {
        _revealedIds.add(id);
      }
    });
  }

  List<VaultItem> _getFilteredItems() {
    return StorageService.instance.items.where((item) {
      if (_selectedCategory != null && item.category != _selectedCategory) {
        return false;
      }
      if (_onlyFavorites && !item.isFavorite) {
        return false;
      }
      final q = _searchQuery.toLowerCase();
      if (q.isNotEmpty) {
        final inTitle = item.title.toLowerCase().contains(q);
        final inUser = item.username.toLowerCase().contains(q);
        final inMember = item.assignedMember.toLowerCase().contains(q);
        final inNotes = item.notes.toLowerCase().contains(q);
        if (!inTitle && !inUser && !inMember && !inNotes) return false;
      }
      return true;
    }).toList();
  }

  Future<void> _open([VaultItem? item]) async {
    final res = await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => item == null ? ItemDetailScreen(initialCategory: _selectedCategory) : ItemDetailScreen(item: item)),
    );
    if (res == true) setState(() {});
  }

  Future<void> _importPasswords() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PasswordImportScreen()));
    if (mounted) setState(() {});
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
    final all = StorageService.instance.items;
    final items = _getFilteredItems();

    return LedgerPage(
      title: 'Documents & logins',
      kicker: '${all.length} RECORD${all.length == 1 ? '' : 'S'} · ENCRYPTED ON THIS DEVICE',
      actions: [
        IconButton(
          icon: Icon(_onlyFavorites ? Icons.star_rounded : Icons.star_outline_rounded),
          color: _onlyFavorites ? l.ochre : null,
          tooltip: _onlyFavorites ? 'Show all' : 'Show starred only',
          onPressed: () => setState(() => _onlyFavorites = !_onlyFavorites),
        ),
        IconButton(
          icon: const Icon(Icons.download_rounded),
          tooltip: 'Import passwords from Chrome / Google',
          onPressed: _importPasswords,
        ),
        const SizedBox(width: 4),
        FilledButton(onPressed: _open, child: const Text('Add')),
      ],
      children: [
        const SizedBox(height: 12),
        TextField(
          decoration: InputDecoration(
            hintText: 'Search logins, cards, IDs, Wi-Fi',
            prefixIcon: const Icon(Icons.search_rounded),
            isDense: true,
            suffixIcon: _searchQuery.isNotEmpty
                ? IconButton(icon: const Icon(Icons.clear, size: 18), onPressed: () => setState(() => _searchQuery = ''))
                : null,
          ),
          onChanged: (val) => setState(() => _searchQuery = val),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            _filter('All', _selectedCategory == null, () => setState(() => _selectedCategory = null)),
            for (final cat in VaultCategory.values)
              _filter(cat.displayName, _selectedCategory == cat,
                  () => setState(() => _selectedCategory = _selectedCategory == cat ? null : cat)),
          ]),
        ),
        const SizedBox(height: 8),
        if (all.isEmpty)
          EmptyNote('Saved passwords in Chrome? Bring them all in at once.',
              actionLabel: 'Import from Google Password Manager', onAction: _importPasswords),
        if (items.isEmpty)
          EmptyNote(
            all.isEmpty ? 'Nothing here yet. Passwords, cards, IDs and wills go here.' : 'Nothing matches.',
            actionLabel: all.isEmpty ? 'Add the first record' : null,
            onAction: all.isEmpty ? _open : null,
          )
        else
          for (var i = 0; i < items.length; i++) _entry(items[i], first: i == 0),
      ],
    );
  }

  Widget _entry(VaultItem item, {bool first = false}) {
    final l = context.ledger;
    final isRevealed = _revealedIds.contains(item.id);
    Widget line(String label, Widget value, List<Widget> actions) => Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(children: [
            SizedBox(width: 84, child: MonoLabel(label, size: 10.5)),
            Expanded(child: value),
            ...actions,
          ]),
        );
    IconButton small(IconData icon, String tip, VoidCallback onTap) => IconButton(
          icon: Icon(icon, size: 16, color: l.muted),
          visualDensity: VisualDensity.compact,
          tooltip: tip,
          onPressed: onTap,
        );
    return Entry(
      topRule: first,
      title: item.title,
      meta: [
        item.category.displayName,
        item.assignedMember,
        if (item.expiryDate.isNotEmpty) 'expires ${item.expiryDate}',
      ].where((e) => e.trim().isNotEmpty).join(' · '),
      onTap: () => _open(item),
      menu: IconButton(
        tooltip: item.isFavorite ? 'Unstar' : 'Star',
        icon: Icon(item.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded, color: item.isFavorite ? l.ochre : l.muted),
        onPressed: () async {
          await StorageService.instance.toggleFavorite(item.id);
          setState(() {});
        },
      ),
      children: [
        if (item.username.isNotEmpty)
          line('USERNAME', Text(item.username, style: TextStyle(fontSize: 14, color: l.ink), overflow: TextOverflow.ellipsis), [
            small(Icons.copy_rounded, 'Copy username', () => _copy(item.username, 'Username')),
          ]),
        if (item.password.isNotEmpty)
          line(
            'PASSWORD',
            Text(
              isRevealed ? item.password : '••••••••••',
              style: TextStyle(fontFamily: AppFonts.mono, fontSize: 14, color: l.ink, letterSpacing: isRevealed ? 0 : 2),
              overflow: TextOverflow.ellipsis,
            ),
            [
              small(isRevealed ? Icons.visibility_off_outlined : Icons.visibility_outlined, isRevealed ? 'Hide' : 'Show', () => _toggleReveal(item.id)),
              small(Icons.copy_rounded, 'Copy password', () => _copy(item.password, 'Password')),
              small(Icons.share_outlined, 'Share with family', () => showShareSheet(context, Shareables.fromVaultItem(item))),
            ],
          ),
        if (item.notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(item.notes, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: l.muted)),
          ),
      ],
    );
  }
}
