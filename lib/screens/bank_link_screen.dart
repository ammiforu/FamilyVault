import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/bank_link.dart';
import '../services/banks/bank_sync.dart';
import '../services/banks/simplefin_client.dart';
import '../services/banks/teller_client.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';

/// Connects banks for read-only balances. Bank sign-in happens on the
/// aggregator's own site; FamilyVault only ever holds a read-only key,
/// inside the encrypted vault on this device.
class BankLinkScreen extends StatefulWidget {
  const BankLinkScreen({super.key, this.sync});
  final BankSync? sync;

  @override
  State<BankLinkScreen> createState() => _BankLinkScreenState();
}

class _BankLinkScreenState extends State<BankLinkScreen> {
  late final BankSync _sync = widget.sync ?? BankSync();
  final _tokenCtrl = TextEditingController();
  bool _busy = false;
  String? _error;
  final Set<String> _refreshing = {};

  @override
  void dispose() {
    _tokenCtrl.dispose();
    super.dispose();
  }

  void _snack(String text, {bool ok = true}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: ok ? context.ledger.moss : context.ledger.wax, behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final (_, added) = await _sync.connect(_tokenCtrl.text);
      _tokenCtrl.clear();
      if (mounted) _snack(added == 1 ? 'Connected. 1 account added to Money.' : 'Connected. $added accounts added to Money.');
    } on SimpleFinException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh(BankLink link) async {
    setState(() => _refreshing.add(link.id));
    try {
      final added = await _sync.refresh(link);
      if (mounted) _snack(added > 0 ? 'Balances updated, $added new account${added == 1 ? '' : 's'}.' : 'Balances updated.');
    } on SimpleFinException catch (e) {
      if (mounted) _snack(e.message, ok: false);
    } finally {
      if (mounted) setState(() => _refreshing.remove(link.id));
    }
  }

  Future<void> _remove(BankLink link) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Disconnect?'),
        content: Text('The accounts stay in Money with their last balances, but stop updating. '
            'To fully revoke access, also remove the connection on ${link.providerName}’s site.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Disconnect')),
        ],
      ),
    );
    if (ok != true) return;
    await StorageService.instance.deleteBankLink(link.id);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final links = StorageService.instance.bankLinks;
    final df = DateFormat.yMMMd().add_jm();
    final body = TextStyle(fontSize: 14, color: l.ink, height: 1.4);

    return LedgerPage(
      title: 'Link banks',
      kicker: 'READ-ONLY BALANCES · NO BANK PASSWORDS HERE',
      children: [
        const SizedBox(height: 8),
        Text(
          'You sign in to your bank on the linking service’s own site, never in FamilyVault. The app only gets a '
          'read-only key that can see balances, not move money. The key stays inside your encrypted vault on this '
          'device and is never shared with family.',
          style: TextStyle(fontSize: 13.5, color: l.muted, height: 1.4),
        ),
        if (links.isNotEmpty) ...[
          const SectionHead('Connected'),
          for (var i = 0; i < links.length; i++)
            Entry(
              topRule: i == 0,
              title: links[i].label,
              meta: links[i].lastSynced == null ? 'not refreshed yet' : 'updated ${df.format(links[i].lastSynced!)}',
              children: [
                if (links[i].lastError.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(links[i].lastError, style: TextStyle(fontSize: 13, color: l.wax)),
                  ),
                Row(children: [
                  OutlinedButton.icon(
                    onPressed: _refreshing.contains(links[i].id) ? null : () => _refresh(links[i]),
                    icon: _refreshing.contains(links[i].id)
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.sync_rounded, size: 18),
                    label: const Text('Refresh'),
                  ),
                  const SizedBox(width: 8),
                  TextButton(onPressed: () => _remove(links[i]), child: const Text('Disconnect')),
                ]),
              ],
            ),
        ],
        const SectionHead('Connect a bank, free'),
        Text('Works with most US banks and cards, through Teller.', style: TextStyle(fontSize: 13, color: l.muted, height: 1.4)),
        const SizedBox(height: 10),
        Text('1. Open the Connect page, pick your bank and sign in there.', style: body),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => launchUrl(TellerClient().connectPage, mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('Open the Connect page'),
          ),
        ),
        const SizedBox(height: 12),
        Text('2. Tap “Copy code” when it says you’re connected, and paste it below.', style: body),
        const SizedBox(height: 16),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          title: Text('Bank not listed? Use SimpleFIN Bridge', style: TextStyle(fontSize: 14, color: l.ink)),
          children: [
            Text(
              'SimpleFIN covers more banks, brokerages and credit unions. It charges you about \$15 a year directly; '
              'FamilyVault adds nothing. Sign up, connect your banks there, then under “Apps” tap “New connection” '
              'and paste the setup token below.',
              style: TextStyle(fontSize: 13, color: l.muted, height: 1.4),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.parse(SimpleFinClient.createTokenUrl), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Open SimpleFIN Bridge'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _tokenCtrl,
          minLines: 1,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: 'Paste your code or setup token',
            errorText: _error,
            errorMaxLines: 4,
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: _busy ? null : _connect,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Connect'),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}
