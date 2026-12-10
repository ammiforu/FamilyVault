/// A read-only connection to a bank aggregator that fills in balances.
///
/// [secret] is what lets the app read balances (a SimpleFIN access URL or a
/// Teller access token). It lives only inside the encrypted vault on the
/// device and in encrypted backups; it is never shared with family and
/// never sent to FamilyVault's server.
class BankLink {
  final String id;
  final String provider; // 'simplefin' or 'teller'
  String label; // e.g. "SimpleFIN (Chase, Amex)"
  String secret;
  DateTime? lastSynced;
  String lastError;

  BankLink({
    required this.id,
    required this.provider,
    required this.label,
    required this.secret,
    this.lastSynced,
    this.lastError = '',
  });

  String get providerName => switch (provider) {
        'simplefin' => 'SimpleFIN Bridge',
        'teller' => 'Teller',
        _ => provider,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'provider': provider,
        'label': label,
        'secret': secret,
        'lastSynced': lastSynced?.toIso8601String(),
        'lastError': lastError,
      };

  factory BankLink.fromJson(Map<String, dynamic> j) => BankLink(
        id: j['id'] as String? ?? '',
        provider: j['provider'] as String? ?? 'simplefin',
        label: j['label'] as String? ?? '',
        secret: j['secret'] as String? ?? '',
        lastSynced: DateTime.tryParse(j['lastSynced'] as String? ?? ''),
        lastError: j['lastError'] as String? ?? '',
      );
}
