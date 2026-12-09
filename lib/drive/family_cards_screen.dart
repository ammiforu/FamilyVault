import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../dead_mans_switch/switch_controller.dart';
import '../dead_mans_switch/vault_records_adapter.dart';
import '../theme/app_theme.dart';
import 'family_cards.dart';
import 'google_drive_account.dart';
import 'passphrase_dialog.dart';
import 'scan_card_screen.dart';

/// Swap family cards so FamilyVault can seal records for each other without
/// a server. Each card is a public key plus a name and Google email.
class FamilyCardsScreen extends StatefulWidget {
  const FamilyCardsScreen({super.key});

  @override
  State<FamilyCardsScreen> createState() => _FamilyCardsScreenState();
}

class _FamilyCardsScreenState extends State<FamilyCardsScreen> {
  final _account = GoogleDriveAccount.instance;
  final _store = FamilyCardStore();
  FamilyCard? _mine;
  String? _mySafety;
  bool _hasKey = false;
  List<FamilyCard> _cards = [];
  final Map<String, String> _safety = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _snack(String text, {bool ok = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: ok ? context.ledger.moss : context.ledger.wax,
      behavior: SnackBarBehavior.floating,
    ));
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _account.restore();
      _cards = await _store.all();
      for (final c in _cards) {
        _safety[c.email] = await c.safetyCode();
      }
      if (_account.isConnected) {
        final pub = await _account.identity.publicKey();
        _hasKey = pub != null;
        if (pub != null) {
          String? index;
          try {
            index = await _account.sharing.ensureIndex();
          } catch (_) {
            // The card still works for the switch without it.
          }
          _mine = FamilyCard(
              name: VaultRecordsAdapter().ownerName, email: _account.email!, publicKey: pub, shareIndexId: index);
          _mySafety = await _mine!.safetyCode();
        }
      }
    } catch (e) {
      _error = 'Could not read Google Drive: $e';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _createKey() async {
    final pass = await askSharingPassphrase(context, create: true);
    if (pass == null) return;
    setState(() => _loading = true);
    try {
      await _account.identity.setUpOrUnlock(pass);
      _snack('Your sharing key is ready and saved, encrypted, in your Google Drive.');
    } catch (e) {
      _snack('$e', ok: false);
    }
    await _load();
  }

  /// Re-seals switch packages so a newly added person is included now rather
  /// than at the next check-in.
  Future<void> _refreshSwitch() async {
    final c = SwitchController.instance;
    if (!c.config.policy.enabled || c.isLocalOnly) return;
    final v = VaultRecordsAdapter();
    await c.escrow(v.records(), v.ownerName);
  }

  Future<void> _addCard() async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add a family card'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Paste the card text they sent you (it starts with FV1:), or scan the QR code on their phone.', style: TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            maxLines: 4,
            autofocus: true,
            decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'FV1:...'),
          ),
        ]),
        actions: [
          TextButton.icon(
            onPressed: () async {
              final scanned = await Navigator.of(ctx)
                  .push<String>(MaterialPageRoute(builder: (_) => const ScanCardScreen()));
              if (scanned != null && ctx.mounted) Navigator.pop(ctx, scanned);
            },
            icon: const Icon(Icons.qr_code_scanner_rounded),
            label: const Text('Scan QR'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Next')),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    final FamilyCard card;
    try {
      card = FamilyCard.decode(text);
    } on FormatException catch (e) {
      _snack(e.message, ok: false);
      return;
    }
    if (card.email == _account.email?.toLowerCase()) {
      _snack('That is your own card.', ok: false);
      return;
    }
    final code = await card.safetyCode();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add ${card.name.isEmpty ? card.email : card.name}?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(card.email),
          const SizedBox(height: 12),
          const Text('Safety code', style: TextStyle(fontSize: 12)),
          SelectableText(code, style: const TextStyle(fontFamily: 'IBMPlexMono', fontSize: 18)),
          const SizedBox(height: 12),
          const Text(
            'Ask them to read the safety code on their own phone (Family cards > My card). If it matches, the card really came from them.',
            style: TextStyle(fontSize: 13),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Codes match, add')),
        ],
      ),
    );
    if (ok != true) return;
    await _store.add(card);
    await _load();
    _snack('Added ${card.name.isEmpty ? card.email : card.name}.');
    try {
      await _refreshSwitch();
    } catch (_) {
      // Picked up at the next check-in.
    }
  }

  Future<void> _remove(FamilyCard c) async {
    await _store.remove(c.email);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Family cards')),
      floatingActionButton: _account.isConnected
          ? FloatingActionButton.extended(
              onPressed: _addCard,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Add a card'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
              const Text(
                'Swap cards once with each family member. FamilyVault uses them to lock records so only that person can open them, '
                'for example what the dead man\'s switch leaves them.',
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: context.ledger.wax)),
              ],
              const Divider(height: 32),
              Text('My card', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              if (!_account.isConnected)
                const Text('Connect Google Drive first (Settings > Where your data is kept).')
              else if (!_hasKey)
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: _createKey,
                    icon: const Icon(Icons.key_rounded),
                    label: const Text('Create my sharing key'),
                  ),
                )
              else if (_mine != null) ...[
                Center(
                  child: Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(8),
                    child: QrImageView(data: _mine!.encode(), size: 200),
                  ),
                ),
                const SizedBox(height: 8),
                Text('${_mine!.name} · ${_mine!.email}', textAlign: TextAlign.center),
                const SizedBox(height: 4),
                Text('Safety code: ${_mySafety ?? ''}',
                    textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'IBMPlexMono')),
                const SizedBox(height: 8),
                Center(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: _mine!.encode()));
                      _snack('Card copied. Send it to your family member.');
                    },
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copy my card'),
                  ),
                ),
              ],
              const Divider(height: 32),
              Text('Cards I have', style: theme.textTheme.titleMedium),
              if (_cards.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('None yet. Ask each person to send you their card.'),
                ),
              for (final c in _cards)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(c.name.isEmpty ? c.email : c.name),
                  subtitle: Text('${c.email}\nSafety code ${_safety[c.email] ?? ''}'),
                  isThreeLine: true,
                  trailing: IconButton(
                    tooltip: 'Remove',
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () => _remove(c),
                  ),
                ),
            ]),
    );
  }
}
