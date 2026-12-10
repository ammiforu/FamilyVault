import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models/wealth_account.dart';
import 'simplefin_client.dart' show SimpleFinException, SimpleFinResult;

/// Reads balances from Teller (https://teller.io) through FamilyVault's
/// small relay, which holds Teller's client certificate and stores nothing.
///
/// The person connects a bank on the relay's /connect page (Teller's own
/// sign-in window) and pastes the code it shows. The code holds a Teller
/// access token that stays inside their encrypted vault.
class TellerClient {
  TellerClient({http.Client? client, String? relayUrl})
      : _http = client ?? http.Client(),
        relay = Uri.parse(relayUrl ?? defaultRelay);
  final http.Client _http;
  final Uri relay;

  static const defaultRelay = String.fromEnvironment('TELLER_RELAY_URL', defaultValue: 'https://bank.maanyaventures.com');

  Uri get connectPage => relay.resolve('/connect');

  static bool looksLikeCode(String s) => s.trim().startsWith('teller:');

  /// Reads the pasted code: token, bank name and enrollment id.
  static ({String token, String bank}) decodeCode(String pasted) {
    try {
      final body = pasted.trim().substring('teller:'.length).replaceAll(RegExp(r'\s'), '');
      final j = json.decode(utf8.decode(base64.decode(base64.normalize(body)))) as Map<String, dynamic>;
      final t = j['t'] as String? ?? '';
      if (t.isEmpty) throw const FormatException();
      return (token: t, bank: j['b'] as String? ?? 'Bank');
    } catch (_) {
      throw const SimpleFinException('That code looks incomplete. Copy the whole code from the Connect page and try again.');
    }
  }

  Map<String, String> _auth(String token) => {'Authorization': 'Basic ${base64.encode(utf8.encode('$token:'))}'};

  Future<SimpleFinResult> fetchBalances(String token) async {
    final res = await _http.get(relay.resolve('/v1/accounts'), headers: _auth(token));
    _check(res);
    final accounts = <WealthAccount>[];
    final errors = <String>[];
    final list = (json.decode(res.body) as List<dynamic>).cast<Map<String, dynamic>>();
    await Future.wait(list.where((a) => a['status'] != 'closed').map((a) async {
      final id = '${a['id']}';
      try {
        final b = await _http.get(relay.resolve('/v1/accounts/$id/balances'), headers: _auth(token));
        _check(b);
        accounts.add(mapAccount(a, json.decode(b.body) as Map<String, dynamic>));
      } on SimpleFinException catch (e) {
        errors.add('${a['name']}: ${e.message}');
      }
    }));
    accounts.sort((x, y) => x.accountName.compareTo(y.accountName));
    return SimpleFinResult(accounts, errors);
  }

  static void _check(http.Response r) {
    if (r.statusCode == 200) return;
    String code = '';
    try {
      code = '${(json.decode(r.body) as Map)['error']?['code'] ?? ''}';
    } catch (_) {}
    if (r.statusCode == 401 || r.statusCode == 403 || code.startsWith('enrollment.disconnected')) {
      throw const SimpleFinException('Your bank asked to sign in again. Disconnect this bank and connect it again.');
    }
    if (r.statusCode == 429) throw const SimpleFinException('Too many refreshes. Try again in a minute.');
    if (r.statusCode == 502 || r.statusCode == 503 || r.statusCode == 504) {
      throw const SimpleFinException('The bank service isn’t answering right now. Try again later.');
    }
    throw SimpleFinException('The bank service said no (${r.statusCode}). Try again later.');
  }

  /// Maps a Teller account and its balances. Public for tests.
  static WealthAccount mapAccount(Map<String, dynamic> a, Map<String, dynamic> bal) {
    final type = '${a['type']}';
    final subtype = '${a['subtype']}';
    final accountType = switch ((type, subtype)) {
      ('credit', _) => AccountType.creditCard,
      (_, 'savings' || 'money_market' || 'certificate_of_deposit') => AccountType.savings,
      (_, 'treasury') => AccountType.investment,
      _ => AccountType.checking,
    };
    final ledger = double.tryParse('${bal['ledger'] ?? ''}');
    final available = double.tryParse('${bal['available'] ?? ''}');
    final inst = a['institution'] is Map ? '${(a['institution'] as Map)['name'] ?? ''}' : '';
    final currency = '${a['currency'] ?? 'USD'}';
    return WealthAccount(
      id: 'teller_${a['id']}',
      externalId: '${a['id']}',
      institution: inst.isEmpty ? 'Bank' : inst,
      accountName: '${a['name'] ?? 'Account'}',
      accountType: accountType,
      maskedNumber: '${a['last_four'] ?? ''}',
      balance: (ledger ?? available ?? 0).abs(),
      currency: currency.length == 3 ? currency.toUpperCase() : 'USD',
    );
  }
}
