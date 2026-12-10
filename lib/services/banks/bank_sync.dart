import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import '../../models/bank_link.dart';
import '../storage_service.dart';
import 'simplefin_client.dart';
import 'teller_client.dart';

/// Connects banks and refreshes their balances into the Money section.
class BankSync {
  BankSync({SimpleFinClient? simplefin, TellerClient? teller, StorageService? storage})
      : _sfin = simplefin ?? SimpleFinClient(),
        _teller = teller ?? TellerClient(),
        _storage = storage ?? StorageService.instance;
  final SimpleFinClient _sfin;
  final TellerClient _teller;
  final StorageService _storage;

  /// Connects whatever was pasted: a Teller code from the Connect page, or
  /// a SimpleFIN setup token.
  Future<(BankLink, int)> connect(String pasted) =>
      TellerClient.looksLikeCode(pasted) ? connectTeller(pasted) : connectSimpleFin(pasted);

  Future<(BankLink, int)> connectTeller(String pasted) async {
    final code = TellerClient.decodeCode(pasted);
    final link = BankLink(
      id: 'link_${DateTime.now().microsecondsSinceEpoch}',
      provider: 'teller',
      label: 'Teller · ${code.bank}',
      secret: code.token,
    );
    final added = await refresh(link, save: false);
    return (link, added);
  }

  /// Claims a SimpleFIN setup token, saves the link, and pulls balances.
  /// Returns the new link and how many accounts it added.
  Future<(BankLink, int)> connectSimpleFin(String pasted) async {
    final access = await _guard(() => _sfin.claim(pasted));
    final link = BankLink(
      id: 'link_${DateTime.now().microsecondsSinceEpoch}',
      provider: 'simplefin',
      label: 'SimpleFIN Bridge',
      secret: access,
    );
    await _storage.saveBankLink(link);
    final added = await refresh(link);
    return (link, added);
  }

  /// Pulls fresh balances for one link. Returns how many accounts were new.
  Future<int> refresh(BankLink link, {bool save = true}) async {
    try {
      final result = await _guard(() => switch (link.provider) {
            'simplefin' => _sfin.fetchBalances(link.secret),
            'teller' => _teller.fetchBalances(link.secret),
            _ => throw SimpleFinException('${link.providerName} isn’t set up in this version yet.'),
          });
      if (!save && result.accounts.isEmpty && result.errors.isNotEmpty) {
        throw SimpleFinException(result.errors.join(' '));
      }
      final added = await _storage.applyLinkedAccounts(link.id, result.accounts);
      final banks = {for (final a in result.accounts) a.institution}.toList()..sort();
      link
        ..lastSynced = DateTime.now()
        ..lastError = result.errors.join(' ')
        ..label = banks.isEmpty ? link.providerName : '${link.providerName} · ${banks.join(', ')}';
      await _storage.saveBankLink(link);
      return added;
    } on SimpleFinException catch (e) {
      link.lastError = e.message;
      if (save) await _storage.saveBankLink(link);
      rethrow;
    }
  }

  /// Refreshes every link; returns the errors, if any, by link label.
  Future<List<String>> refreshAll() async {
    final errors = <String>[];
    for (final link in _storage.bankLinks.toList()) {
      try {
        await refresh(link);
      } on SimpleFinException catch (e) {
        errors.add('${link.label}: ${e.message}');
      }
    }
    return errors;
  }

  static Future<T> _guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on SimpleFinException {
      rethrow;
    } on http.ClientException {
      throw const SimpleFinException(kIsWeb
          ? 'Your browser blocked the connection to the bank service. Use the Android app to connect or refresh banks.'
          : 'Couldn’t reach the bank service. Check your internet connection.');
    } on FormatException {
      throw const SimpleFinException('The bank service sent something unexpected. Try again later.');
    }
  }
}
