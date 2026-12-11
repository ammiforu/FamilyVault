import '../models/vault_item.dart';

/// Picks which saved logins fit the app or site asking for a password.
/// Pure code, no platform calls, so it can be tested without a phone.
class AutofillMatch {
  /// Best matches first. Empty when nothing fits (the picker then lists all).
  static List<VaultItem> forRequest(Iterable<VaultItem> items, {String? webDomain, String? packageName}) {
    final logins = items.where((i) => i.category == VaultCategory.login && i.password.isNotEmpty).toList();
    final scored = <(int, VaultItem)>[];
    final domain = _registrable(webDomain);
    final pkgWords = _packageWords(packageName);
    for (final i in logins) {
      var score = 0;
      final host = _registrable(_hostOf(i.url));
      if (domain != null && host != null && host == domain) score += 10;
      final title = i.title.toLowerCase();
      if (domain != null) {
        final name = domain.split('.').first;
        // Whole word only: a site called "gle.com" must not match "Google".
        if (name.length >= 3 && title.split(RegExp(r'[^a-z0-9]+')).contains(name)) score += 4;
      }
      for (final w in pkgWords) {
        if (title.contains(w) || (host?.contains(w) ?? false)) score += 3;
      }
      if (score > 0) scored.add((score, i));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final s in scored) s.$2];
  }

  static String? _hostOf(String url) {
    var u = url.trim();
    if (u.isEmpty) return null;
    if (!u.contains('://')) u = 'https://$u';
    final h = Uri.tryParse(u)?.host.toLowerCase();
    return (h == null || h.isEmpty) ? null : h;
  }

  /// "accounts.google.com" -> "google.com" (good enough without a public
  /// suffix list: it keeps two labels, or three for common "co.uk" styles).
  static String? _registrable(String? host) {
    if (host == null || host.isEmpty) return null;
    final parts = host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '').split('.');
    if (parts.length <= 2) return parts.join('.');
    const second = {'co', 'com', 'org', 'net', 'gov', 'ac'};
    final n = (parts[parts.length - 2].length <= 3 && second.contains(parts[parts.length - 2]) && parts.last.length == 2) ? 3 : 2;
    return parts.sublist(parts.length - n).join('.');
  }

  static List<String> _packageWords(String? pkg) {
    if (pkg == null) return const [];
    const noise = {'com', 'org', 'net', 'app', 'android', 'mobile', 'www', 'io', 'co', 'the', 'main', 'client'};
    return pkg.toLowerCase().split('.').where((w) => w.length >= 4 && !noise.contains(w)).toList();
  }
}
