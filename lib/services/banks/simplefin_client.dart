import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models/wealth_account.dart';

/// Reads balances from SimpleFIN Bridge (https://beta-bridge.simplefin.org).
///
/// The person pays SimpleFIN directly (about \$15 a year), links their banks
/// on SimpleFIN's site, and pastes a one-time setup token here. The app
/// swaps that token for an access URL, keeps it inside the encrypted vault,
/// and asks for balances only. No FamilyVault server is involved.
///
/// Protocol: https://www.simplefin.org/protocol.html
class SimpleFinClient {
  SimpleFinClient({http.Client? client}) : _http = client ?? http.Client();
  final http.Client _http;

  /// Where people sign up and create a setup token.
  static const createTokenUrl = 'https://beta-bridge.simplefin.org/simplefin/create';

  /// Turns what the person pasted into an access URL. Accepts a setup token
  /// (base64 of a claim URL) or an access URL they already have.
  Future<String> claim(String pasted) async {
    final text = pasted.trim();
    if (text.isEmpty) throw const SimpleFinException('Paste the setup token from SimpleFIN first.');
    if (_looksLikeAccessUrl(text)) return text;

    String claimUrl;
    try {
      claimUrl = utf8.decode(base64.decode(base64.normalize(text.replaceAll(RegExp(r'\s'), ''))));
    } catch (_) {
      throw const SimpleFinException('That doesn’t look like a SimpleFIN setup token. Copy the whole token and try again.');
    }
    final uri = Uri.tryParse(claimUrl);
    if (uri == null || uri.scheme != 'https') {
      throw const SimpleFinException('That doesn’t look like a SimpleFIN setup token. Copy the whole token and try again.');
    }
    final res = await _http.post(uri, headers: {'Content-Length': '0'});
    if (res.statusCode == 403) {
      throw const SimpleFinException(
          'This token was already used or has expired. Make a new one on SimpleFIN. If you didn’t use it, disable it there, because someone else may have.');
    }
    if (res.statusCode != 200) throw SimpleFinException('SimpleFIN said no (${res.statusCode}). Try a new token.');
    final access = res.body.trim();
    if (!_looksLikeAccessUrl(access)) throw const SimpleFinException('SimpleFIN sent back something unexpected. Try a new token.');
    return access;
  }

  static bool _looksLikeAccessUrl(String s) {
    final u = Uri.tryParse(s);
    return u != null && u.scheme == 'https' && u.userInfo.contains(':');
  }

  /// Fetches balances only (no transactions).
  Future<SimpleFinResult> fetchBalances(String accessUrl) async {
    final u = Uri.parse(accessUrl);
    final auth = base64.encode(utf8.encode(Uri.decodeComponent(u.userInfo)));
    final base = u.replace(userInfo: '');
    final path = base.path.endsWith('/') ? '${base.path}accounts' : '${base.path}/accounts';
    final uri = base.replace(path: path, queryParameters: {'balances-only': '1'});
    final res = await _http.get(uri, headers: {'Authorization': 'Basic $auth'});
    if (res.statusCode == 403 || res.statusCode == 401) {
      throw const SimpleFinException('SimpleFIN no longer accepts this link. Remove it and connect again.');
    }
    if (res.statusCode == 402) throw const SimpleFinException('Your SimpleFIN subscription needs renewing.');
    if (res.statusCode != 200) throw SimpleFinException('SimpleFIN isn’t answering (${res.statusCode}). Try again later.');
    return parseAccounts(res.body);
  }

  /// Maps a SimpleFIN Account Set to accounts. Public for tests.
  static SimpleFinResult parseAccounts(String body) {
    final data = json.decode(body) as Map<String, dynamic>;
    final errors = <String>[
      for (final e in (data['errlist'] as List<dynamic>? ?? const [])) e is Map ? '${e['msg'] ?? e}' : '$e',
      for (final e in (data['errors'] as List<dynamic>? ?? const [])) '$e',
    ];
    final orgs = <String, String>{
      for (final c in (data['connections'] as List<dynamic>? ?? const []))
        if (c is Map) '${c['conn_id']}': '${c['org_name'] ?? c['name'] ?? ''}',
    };
    final accounts = <WealthAccount>[];
    for (final raw in (data['accounts'] as List<dynamic>? ?? const [])) {
      final a = raw as Map<String, dynamic>;
      final name = '${a['name'] ?? 'Account'}';
      final balance = double.tryParse('${a['balance'] ?? '0'}') ?? 0;
      final org = a['org'] is Map ? a['org'] as Map : const {};
      final inst = '${org['name'] ?? orgs['${a['conn_id']}'] ?? org['domain'] ?? 'Bank'}';
      final type = guessType(name, balance);
      final secs = int.tryParse('${a['balance-date'] ?? ''}');
      final currency = '${a['currency'] ?? 'USD'}';
      accounts.add(WealthAccount(
        id: 'sfin_${a['id']}',
        externalId: '${a['id']}',
        institution: inst.isEmpty ? 'Bank' : inst,
        accountName: name,
        accountType: type,
        maskedNumber: _lastDigits(name),
        balance: balance.abs(),
        currency: currency.length == 3 ? currency.toUpperCase() : 'USD',
        lastUpdated: secs == null ? DateTime.now() : DateTime.fromMillisecondsSinceEpoch(secs * 1000),
      ));
    }
    return SimpleFinResult(accounts, errors);
  }

  /// SimpleFIN gives no account type, so guess from the name; a negative
  /// balance means money owed.
  static AccountType guessType(String name, double balance) {
    final n = name.toLowerCase();
    bool has(List<String> w) => w.any(n.contains);
    if (has(['mortgage', 'home loan', 'heloc'])) return AccountType.mortgage;
    if (has(['loan', 'auto ', 'student'])) return AccountType.loan;
    if (has(['credit', 'card', 'visa', 'mastercard', 'amex', 'sapphire', 'freedom', 'platinum'])) return AccountType.creditCard;
    if (balance < 0) return AccountType.creditCard;
    if (has(['401', 'ira', 'roth', 'retire', '403b', 'pension'])) return AccountType.retirement;
    if (has(['brokerage', 'invest', 'stock', 'individual', 'trading'])) return AccountType.investment;
    if (has(['crypto', 'bitcoin', 'coinbase'])) return AccountType.crypto;
    if (has(['saving', 'money market', 'cd '])) return AccountType.savings;
    return AccountType.checking;
  }

  static String _lastDigits(String name) {
    final m = RegExp(r'(\d{4})\D*$').firstMatch(name);
    return m == null ? '' : m.group(1)!;
  }
}

class SimpleFinResult {
  final List<WealthAccount> accounts;
  final List<String> errors;
  const SimpleFinResult(this.accounts, this.errors);
}

class SimpleFinException implements Exception {
  final String message;
  const SimpleFinException(this.message);
  @override
  String toString() => message;
}
