import 'dart:math' as math;

import '../models/vault_item.dart';

/// Offline password checks. Nothing here touches the network: the "known bad"
/// list below ships inside the app, and comparisons happen on the device.
enum PasswordIssue { weak, common, reused, old }

class PasswordFinding {
  final VaultItem item;
  final Set<PasswordIssue> issues;
  final int strength; // 0 (bad) .. 4 (great)
  final List<String> reusedWith; // titles of other items sharing this password

  const PasswordFinding(this.item, this.issues, this.strength, this.reusedWith);
}

class PasswordHealthReport {
  final List<PasswordFinding> findings; // only items with at least one issue
  final int checked;
  const PasswordHealthReport(this.findings, this.checked);

  Iterable<PasswordFinding> where(PasswordIssue i) => findings.where((f) => f.issues.contains(i));

  /// 0-100. Each affected password costs points in proportion to its share.
  int get score {
    if (checked == 0) return 100;
    var lost = 0.0;
    for (final f in findings) {
      var cost = 0.0;
      if (f.issues.contains(PasswordIssue.common)) {
        cost = 1;
      } else {
        if (f.issues.contains(PasswordIssue.weak)) cost += 0.7;
        if (f.issues.contains(PasswordIssue.reused)) cost += 0.5;
        if (f.issues.contains(PasswordIssue.old)) cost += 0.15;
      }
      lost += cost.clamp(0, 1);
    }
    return (100 * (1 - lost / checked)).round().clamp(0, 100);
  }
}

class PasswordHealth {
  /// A password older than this is flagged. Banks and email deserve a refresh.
  static const Duration maxAge = Duration(days: 365);

  /// Only these hold a password you type into a site or device.
  static bool isCheckable(VaultItem i) =>
      i.password.isNotEmpty && (i.category == VaultCategory.login || i.category == VaultCategory.wifi);

  static PasswordHealthReport analyze(Iterable<VaultItem> items, {DateTime? now}) {
    final today = now ?? DateTime.now();
    final list = items.where(isCheckable).toList();
    final byPassword = <String, List<VaultItem>>{};
    for (final i in list) {
      byPassword.putIfAbsent(i.password, () => []).add(i);
    }
    final findings = <PasswordFinding>[];
    for (final i in list) {
      final issues = <PasswordIssue>{};
      final strength = score(i.password, context: [i.title, i.username]);
      if (isCommon(i.password)) {
        issues.add(PasswordIssue.common);
      } else if (strength < 2) {
        issues.add(PasswordIssue.weak);
      }
      final twins = byPassword[i.password]!.where((o) => o.id != i.id).toList();
      if (twins.isNotEmpty) issues.add(PasswordIssue.reused);
      if (today.difference(i.updatedAt) > maxAge && i.category == VaultCategory.login) issues.add(PasswordIssue.old);
      if (issues.isNotEmpty) findings.add(PasswordFinding(i, issues, strength, [for (final t in twins) t.title]));
    }
    findings.sort((a, b) => _severity(b).compareTo(_severity(a)));
    return PasswordHealthReport(findings, list.length);
  }

  static int _severity(PasswordFinding f) =>
      (f.issues.contains(PasswordIssue.common) ? 8 : 0) +
      (f.issues.contains(PasswordIssue.weak) ? 4 : 0) +
      (f.issues.contains(PasswordIssue.reused) ? 2 : 0) +
      (f.issues.contains(PasswordIssue.old) ? 1 : 0);

  /// True when [p] is on the built-in list, with common tweaks undone
  /// (case, a trailing number or "!", and leetspeak such as p@ssw0rd).
  static bool isCommon(String p) {
    final lower = p.toLowerCase();
    if (_common.contains(lower)) return true;
    final tail = RegExp(r'[0-9!@#$%^&*._-]{1,4}$');
    final bare = lower.replaceFirst(tail, '');
    if (bare.length >= 4 && _common.contains(bare)) return true;
    final unleet = lower.split('').map((c) => _leet[c] ?? c).join();
    if (_common.contains(unleet)) return true;
    final trimmed = unleet.replaceFirst(RegExp(r'[0-9!@#$%^&*._-]{1,4}$'), '');
    return trimmed.length >= 4 && _common.contains(trimmed);
  }

  /// 0..4 from an entropy estimate that penalises patterns an attacker tries
  /// first: runs, sequences, keyboard rows, repeats and the account's own name.
  static int score(String p, {List<String> context = const []}) {
    if (p.isEmpty) return 0;
    final bits = entropyBits(p, context: context);
    if (bits < 28) return 0;
    if (bits < 40) return 1;
    if (bits < 60) return 2;
    if (bits < 80) return 3;
    return 4;
  }

  static double entropyBits(String p, {List<String> context = const []}) {
    var work = p.toLowerCase();
    for (final c in context) {
      for (final word in c.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((w) => w.length >= 4)) {
        work = work.replaceAll(word, '');
      }
    }
    if (work.isEmpty) return 0;
    final pool = _poolSize(p);
    var bits = 0.0;
    var i = 0;
    while (i < work.length) {
      final run = _patternLength(work, i);
      if (run >= 3) {
        bits += 5; // a pattern costs roughly "which pattern and how long"
        i += run;
      } else {
        bits += math.log(pool) / math.ln2;
        i++;
      }
    }
    // Few distinct characters is weaker than the pool suggests.
    final distinct = work.split('').toSet().length;
    if (distinct <= work.length ~/ 3) bits *= 0.6;
    return bits;
  }

  static int _poolSize(String p) {
    var pool = 0;
    if (RegExp(r'[a-z]').hasMatch(p)) pool += 26;
    if (RegExp(r'[A-Z]').hasMatch(p)) pool += 26;
    if (RegExp(r'[0-9]').hasMatch(p)) pool += 10;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(p)) pool += 33;
    return math.max(pool, 10);
  }

  /// Length of a repeat, an ascending/descending run or a keyboard-row run
  /// starting at [i]; 1 when there is none.
  static int _patternLength(String s, int i) {
    var best = 1;
    // same character repeated
    var n = 1;
    while (i + n < s.length && s[i + n] == s[i]) {
      n++;
    }
    best = math.max(best, n);
    // +1 / -1 runs
    for (final step in [1, -1]) {
      n = 1;
      while (i + n < s.length && s.codeUnitAt(i + n) - s.codeUnitAt(i + n - 1) == step) {
        n++;
      }
      best = math.max(best, n);
    }
    // keyboard rows, forwards or backwards
    for (final row in _rows) {
      for (final r in [row, row.split('').reversed.join()]) {
        final at = r.indexOf(s[i]);
        if (at < 0) continue;
        n = 1;
        while (i + n < s.length && at + n < r.length && r[at + n] == s[i + n]) {
          n++;
        }
        best = math.max(best, n);
      }
    }
    return best;
  }

  static const _rows = ['qwertyuiop', 'asdfghjkl', 'zxcvbnm', '1234567890'];
  static const _leet = {'@': 'a', '4': 'a', '3': 'e', '1': 'i', '!': 'i', '0': 'o', '\$': 's', '5': 's', '7': 't'};

  /// Frequently used passwords. Small on purpose: it catches the worst ones
  /// without bloating the app. Everything is lower case.
  static const Set<String> _common = {
    '123456', '123456789', '12345678', '1234567', '12345', '1234', '111111', '000000', '123123', '654321',
    '666666', '121212', '112233', '987654321', '1234567890', '123321', '555555', '777777', '888888', '999999',
    'password', 'password1', 'password123', 'passw0rd', 'p@ssw0rd', 'pass', 'passcode', 'letmein', 'welcome',
    'welcome1', 'admin', 'admin123', 'administrator', 'root', 'toor', 'login', 'master', 'secret', 'changeme',
    'qwerty', 'qwerty123', 'qwertyuiop', 'asdfgh', 'asdfghjkl', 'zxcvbnm', 'azerty', '1q2w3e', '1q2w3e4r',
    '1qaz2wsx', 'qazwsx', 'zaq12wsx', 'iloveyou', 'ilovegod', 'monkey', 'dragon', 'football', 'baseball',
    'basketball', 'soccer', 'hockey', 'princess', 'superman', 'batman', 'spiderman', 'starwars', 'pokemon',
    'sunshine', 'shadow', 'michael', 'jordan', 'jennifer', 'jessica', 'ashley', 'daniel', 'thomas',
    'charlie', 'robert', 'andrew', 'joshua', 'hunter', 'buster', 'killer', 'trustno1', 'abc123', 'abcd1234',
    'abcdef', 'abc12345', 'test', 'test123', 'testing', 'guest', 'user', 'default', 'hello', 'hello123',
    'freedom', 'whatever', 'nothing', 'cheese', 'banana', 'cookie', 'summer', 'winter', 'spring', 'autumn',
    'monday', 'friday', 'sunday', 'mustang', 'ferrari', 'porsche', 'mercedes', 'yankees', 'cowboys', 'liverpool',
    'chelsea', 'arsenal', 'barcelona', 'madrid', 'london', 'newyork', 'google', 'facebook', 'amazon', 'apple',
    'family', 'mother', 'father', 'sister', 'brother', 'baby', 'angel', 'love', 'lovely', 'loveyou', 'forever',
    'internet', 'computer', 'windows', 'linux', 'android', 'iphone', 'samsung', 'wifi', 'wireless', 'router',
    'home', 'house', 'mypassword', 'mypass', 'yourpassword', 'newpassword', 'temp', 'temp123', 'temporary',
    'access', 'flower', 'tigger', 'jesus', 'ranger', 'harley', 'merlin', 'matrix', 'orange', 'purple', 'silver',
    'golden', 'diamond', 'rainbow', 'lucky', 'happy', 'smile', 'music', 'guitar', 'soccer1', 'qwer1234',
    'q1w2e3r4', '1111', '2222', '0000', '1212', '2580', '7777', '1357', '2468', '147258369', '159753', '741852963',
    'aaaaaa', 'aaaaaaaa', 'zzzzzz', 'asdf', 'asdf1234', 'qwer', 'pass1234', 'pass123', 'welcome123', 'login123',
    'princess1', 'dragon1', 'monkey1', 'football1', 'baseball1', 'superman1', 'iloveyou1', 'sunshine1', 'master1',
    'shadow1', 'letmein1', 'trustno', 'starwars1', 'qwertyui', 'password12', 'password!', 'password01', 'p455w0rd',
  };
}
