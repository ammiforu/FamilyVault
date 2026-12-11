/// Finds the expiry or renewal date in text read from a scanned document, with
/// no outside service. It looks for dates near words like "expires" or "valid
/// until" and ignores birth and issue dates.
class ExpiryCandidate {
  final DateTime date;

  /// Higher is more likely. Only compare candidates from the same text.
  final int score;

  /// The words it was found next to, to show the person ("Date of expiry").
  final String label;
  const ExpiryCandidate(this.date, this.score, this.label);

  @override
  String toString() => 'ExpiryCandidate($date, $score, $label)';
}

class ExpiryDetector {
  ExpiryDetector._();

  static const _goodWords = [
    'expiry', 'expires', 'expiration', 'expire', 'exp date', 'exp.', 'valid until', 'valid thru', 'valid through',
    'valid to', 'valid till', 'good thru', 'good through', 'renew', 'renewal', 'due date', 'due by', 'date of expiry',
    'doe', 'exp', 'end date', 'expiration date', 'use by', 'best before',
  ];
  static const _badWords = [
    'birth', 'born', 'dob', 'd.o.b', 'issued', 'issue date', 'date of issue', 'doi', 'issuance', 'effective', 'start', 'from',
    'printed', 'signed', 'dated', 'purchase', 'since', 'member since',
  ];

  static const _months = {
    'jan': 1, 'january': 1, 'feb': 2, 'february': 2, 'mar': 3, 'march': 3, 'apr': 4, 'april': 4, 'may': 5,
    'jun': 6, 'june': 6, 'jul': 7, 'july': 7, 'aug': 8, 'august': 8, 'sep': 9, 'sept': 9, 'september': 9,
    'oct': 10, 'october': 10, 'nov': 11, 'november': 11, 'dec': 12, 'december': 12,
  };

  /// All plausible expiry dates in [text], best first. [dayFirst] says how to
  /// read 03/04/2027 when it could be either (true = 3 April).
  static List<ExpiryCandidate> find(String text, {DateTime? now, bool dayFirst = false}) {
    final today = now ?? DateTime.now();
    final lower = text.toLowerCase();
    final found = <ExpiryCandidate>[];

    for (final m in _allDates(lower, dayFirst)) {
      final d = m.date;
      if (d.year < today.year - 1 || d.year > today.year + 40) continue;
      final before = lower.substring((m.start - 40).clamp(0, lower.length), m.start);
      // Only look back to the start of the line so another field's label does not leak in.
      final line = before.contains('\n') ? before.substring(before.lastIndexOf('\n') + 1) : before;
      var score = 0;
      String label = '';
      for (final w in _goodWords) {
        final at = line.lastIndexOf(w);
        if (at >= 0) {
          final near = line.length - at - w.length; // characters between word and date
          final s = 60 - near.clamp(0, 40);
          if (s > score) {
            score = s;
            label = w;
          }
        }
      }
      final bad = _badWords.any((w) => RegExp('(^|[^a-z])${RegExp.escape(w)}').hasMatch(line));
      if (bad && score == 0) continue;
      if (bad) score -= 30;
      if (score <= 0) {
        // No keyword. A bare future date is only a weak guess.
        if (!d.isAfter(today)) continue;
        score = 5;
      }
      if (m.cardStyle && score < 40) score = 40; // MM/YY on a card is almost always expiry
      if (d.isBefore(today)) score -= 15; // already past: probably not what to remind about
      found.add(ExpiryCandidate(d, score, label));
    }
    found.sort((a, b) => b.score.compareTo(a.score));
    // One entry per date.
    final seen = <DateTime>{};
    return [for (final c in found) if (seen.add(c.date)) c];
  }

  static ExpiryCandidate? best(String text, {DateTime? now, bool dayFirst = false}) {
    final all = find(text, now: now, dayFirst: dayFirst);
    return all.isEmpty || all.first.score < 20 ? null : all.first;
  }

  /// Passport and ID machine-readable zone: line 2 of a TD3 passport has
  /// birth date, sex, then expiry as YYMMDD. Returns null if not found.
  static DateTime? fromMrz(String text, {DateTime? now}) {
    final today = now ?? DateTime.now();
    for (final raw in text.split(RegExp(r'[\r\n]+'))) {
      final line = raw.replaceAll(' ', '').toUpperCase();
      final m = RegExp(r'(\d{6})\d[MF<](\d{6})\d').firstMatch(line);
      if (m == null || line.length < 28) continue;
      final y = int.parse(m.group(2)!.substring(0, 2));
      final mo = int.parse(m.group(2)!.substring(2, 4));
      final da = int.parse(m.group(2)!.substring(4, 6));
      if (mo < 1 || mo > 12 || da < 1 || da > 31) continue;
      final year = 2000 + y; // passports expire within ~10 years; no one-digit century issue until 2100
      final d = DateTime(year, mo, da);
      if (d.year >= today.year - 1 && d.year <= today.year + 20) return d;
    }
    return null;
  }

  static Iterable<_Hit> _allDates(String s, bool dayFirst) sync* {
    // 2027-12-31, 2027/12/31
    for (final m in RegExp(r'(?<!\d)(20\d{2})[-/.](\d{1,2})[-/.](\d{1,2})(?!\d)').allMatches(s)) {
      final d = _make(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
      if (d != null) yield _Hit(d, m.start);
    }
    // 31/12/2027, 12/31/2027, 31.12.27
    for (final m in RegExp(r'(?<![\d/.-])(\d{1,2})[/.-](\d{1,2})[/.-](\d{4}|\d{2})(?![\d])').allMatches(s)) {
      final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
      var y = int.parse(m.group(3)!);
      if (y < 100) y += 2000;
      DateTime? d;
      if (a > 12 && b <= 12) {
        d = _make(y, b, a);
      } else if (b > 12 && a <= 12) {
        d = _make(y, a, b);
      } else {
        d = dayFirst ? _make(y, b, a) : _make(y, a, b);
      }
      if (d != null) yield _Hit(d, m.start);
    }
    // 31 Dec 2027, 31 December 2027, 31-DEC-27
    for (final m in RegExp(r'(?<!\d)(\d{1,2})(?:st|nd|rd|th)?[ \-.]*([a-z]{3,9})\.?[ \-,.]*(\d{4}|\d{2})(?!\d)').allMatches(s)) {
      final mo = _months[m.group(2)!];
      if (mo == null) continue;
      var y = int.parse(m.group(3)!);
      if (y < 100) y += 2000;
      final d = _make(y, mo, int.parse(m.group(1)!));
      if (d != null) yield _Hit(d, m.start);
    }
    // Dec 31, 2027 / December 31 2027
    for (final m in RegExp(r'(?<![a-z])([a-z]{3,9})\.? (\d{1,2})(?:st|nd|rd|th)?,? (\d{4})(?!\d)').allMatches(s)) {
      final mo = _months[m.group(1)!];
      if (mo == null) continue;
      final d = _make(int.parse(m.group(3)!), mo, int.parse(m.group(2)!));
      if (d != null) yield _Hit(d, m.start);
    }
    // Dec 2027 / 12/2027 (month only: last day of the month)
    for (final m in RegExp(r'(?<![\d/])(0?[1-9]|1[0-2])/(20\d{2})(?!\d)').allMatches(s)) {
      yield _Hit(_endOfMonth(int.parse(m.group(2)!), int.parse(m.group(1)!)), m.start);
    }
    for (final m in RegExp(r'(?<![a-z])([a-z]{3,9})\.? (20\d{2})(?!\d)').allMatches(s)) {
      final mo = _months[m.group(1)!];
      if (mo != null) yield _Hit(_endOfMonth(int.parse(m.group(2)!), mo), m.start);
    }
    // Card style 12/27
    for (final m in RegExp(r'(?<![\d/.-])(0[1-9]|1[0-2])/(\d{2})(?![\d/])').allMatches(s)) {
      yield _Hit(_endOfMonth(2000 + int.parse(m.group(2)!), int.parse(m.group(1)!)), m.start, cardStyle: true);
    }
  }

  static DateTime _endOfMonth(int y, int m) => DateTime(y, m + 1, 0);

  static DateTime? _make(int y, int m, int d) {
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final dt = DateTime(y, m, d);
    return dt.month == m ? dt : null; // rejects 31 Feb
  }
}

class _Hit {
  final DateTime date;
  final int start;
  final bool cardStyle;
  const _Hit(this.date, this.start, {this.cardStyle = false});
}
