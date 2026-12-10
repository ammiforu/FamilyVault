/// A credit score someone wrote down, with the date they checked it.
///
/// There is no free API for credit scores, so people copy the number from
/// their bank, card app or a free score site and the app reminds them when
/// it's time to look again.
class CreditScore {
  final String id;
  String member; // whose score, e.g. "Dad"
  String bureau; // Equifax, Experian, TransUnion, CIBIL, or where it was seen
  int score;
  DateTime checkedOn;
  int remindEveryMonths; // 0 = no reminder
  String notes;

  CreditScore({
    required this.id,
    required this.member,
    this.bureau = '',
    required this.score,
    DateTime? checkedOn,
    this.remindEveryMonths = 3,
    this.notes = '',
  }) : checkedOn = checkedOn ?? DateTime.now();

  /// When to check again, or null if no reminder is wanted.
  DateTime? get nextCheck {
    if (remindEveryMonths <= 0) return null;
    return DateTime(checkedOn.year, checkedOn.month + remindEveryMonths, checkedOn.day);
  }

  /// A plain word for the score on the common 300–850 (or CIBIL 300–900) scale.
  String get band {
    if (score >= 800) return 'Excellent';
    if (score >= 740) return 'Very good';
    if (score >= 670) return 'Good';
    if (score >= 580) return 'Fair';
    return 'Poor';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'member': member,
        'bureau': bureau,
        'score': score,
        'checkedOn': checkedOn.toIso8601String(),
        'remindEveryMonths': remindEveryMonths,
        'notes': notes,
      };

  factory CreditScore.fromJson(Map<String, dynamic> j) => CreditScore(
        id: j['id'] as String? ?? '',
        member: j['member'] as String? ?? '',
        bureau: j['bureau'] as String? ?? '',
        score: (j['score'] as num?)?.toInt() ?? 0,
        checkedOn: DateTime.tryParse(j['checkedOn'] as String? ?? '') ?? DateTime.now(),
        remindEveryMonths: (j['remindEveryMonths'] as num?)?.toInt() ?? 3,
        notes: j['notes'] as String? ?? '',
      );
}
