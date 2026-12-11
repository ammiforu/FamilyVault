// Emergency access "on request".
//
// The dead man's switch releases records when the owner goes silent. This is
// the other door: a trusted person who thinks something has happened can ask
// for access now. The owner then has a waiting period to say no. If the owner
// does nothing until the period ends, access is granted; if they approve, it
// is granted at once; if they deny, it is refused and the person must wait
// before asking again.
//
// Pure Dart with time passed in, like switch_engine.dart. The server job
// (supabase/migrations/*_emergency_access.sql) follows the same rules.

enum EmergencyStatus {
  /// Asked for; the owner can still deny.
  pending,

  /// The owner said yes before the wait ended.
  approved,

  /// The owner said no.
  denied,

  /// The wait ended with no answer, so access was given.
  granted,
}

class EmergencyRequest {
  final String id;

  /// The package this request is about; scopes history to one owner.
  final String escrowId;

  /// The trusted person's id in the owner's contact list.
  final String contactId;
  final String contactName;
  final DateTime requestedAt;
  final Duration wait;
  final EmergencyStatus status;
  final DateTime? decidedAt;

  const EmergencyRequest({
    required this.id,
    this.escrowId = '',
    required this.contactId,
    required this.requestedAt,
    required this.wait,
    this.contactName = '',
    this.status = EmergencyStatus.pending,
    this.decidedAt,
  });

  DateTime get grantsAt => requestedAt.add(wait);

  /// What the request means right now: a pending one whose wait has run out
  /// counts as granted even before the server job records it.
  EmergencyStatus statusAt(DateTime now) =>
      status == EmergencyStatus.pending && !now.isBefore(grantsAt) ? EmergencyStatus.granted : status;

  bool isOpenAt(DateTime now) => statusAt(now) == EmergencyStatus.pending;
  bool hasAccessAt(DateTime now) {
    final s = statusAt(now);
    return s == EmergencyStatus.approved || s == EmergencyStatus.granted;
  }

  Duration timeLeftAt(DateTime now) {
    final left = grantsAt.difference(now);
    return left.isNegative ? Duration.zero : left;
  }

  EmergencyRequest copyWith({EmergencyStatus? status, DateTime? decidedAt, String? contactName}) => EmergencyRequest(
        id: id,
        escrowId: escrowId,
        contactId: contactId,
        contactName: contactName ?? this.contactName,
        requestedAt: requestedAt,
        wait: wait,
        status: status ?? this.status,
        decidedAt: decidedAt ?? this.decidedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'escrowId': escrowId,
        'contactId': contactId,
        'contactName': contactName,
        'requestedAt': requestedAt.toUtc().toIso8601String(),
        'waitHours': wait.inHours,
        'status': status.name,
        'decidedAt': decidedAt?.toUtc().toIso8601String(),
      };

  factory EmergencyRequest.fromJson(Map<String, dynamic> j) => EmergencyRequest(
        id: j['id'] as String? ?? '',
        escrowId: j['escrowId'] as String? ?? '',
        contactId: j['contactId'] as String? ?? '',
        contactName: j['contactName'] as String? ?? '',
        requestedAt: DateTime.tryParse(j['requestedAt'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        wait: Duration(hours: j['waitHours'] as int? ?? 168),
        status: EmergencyStatus.values.asNameMap()[j['status']] ?? EmergencyStatus.pending,
        decidedAt: DateTime.tryParse(j['decidedAt'] as String? ?? ''),
      );
}

/// Why a person may not ask right now.
enum EmergencyBlock { none, off, alreadyOpen, recentlyDenied, alreadyHasAccess }

class EmergencyAccess {
  EmergencyAccess._();

  static const minWait = Duration(days: 1);
  static const maxWait = Duration(days: 30);
  static const defaultWait = Duration(days: 7);

  /// After a "no", the same person waits this long before asking again, so a
  /// request cannot be used to pester the owner.
  static const cooldownAfterDenial = Duration(days: 30);

  static Duration clampWait(Duration d) => d < minWait ? minWait : (d > maxWait ? maxWait : d);

  /// Checks [history] (every request this person has made to this owner).
  static EmergencyBlock canRequest({
    required Duration? ownerWait,
    required Iterable<EmergencyRequest> history,
    required DateTime now,
  }) {
    if (ownerWait == null) return EmergencyBlock.off;
    for (final r in history) {
      if (r.isOpenAt(now)) return EmergencyBlock.alreadyOpen;
      if (r.hasAccessAt(now)) return EmergencyBlock.alreadyHasAccess;
    }
    for (final r in history) {
      if (r.status == EmergencyStatus.denied && r.decidedAt != null && now.isBefore(r.decidedAt!.add(cooldownAfterDenial))) {
        return EmergencyBlock.recentlyDenied;
      }
    }
    return EmergencyBlock.none;
  }

  /// When a denied person may ask again, or null if they may now.
  static DateTime? askAgainAt(Iterable<EmergencyRequest> history, DateTime now) {
    DateTime? latest;
    for (final r in history) {
      if (r.status == EmergencyStatus.denied && r.decidedAt != null) {
        final until = r.decidedAt!.add(cooldownAfterDenial);
        if (until.isAfter(now) && (latest == null || until.isAfter(latest))) latest = until;
      }
    }
    return latest;
  }

  /// Answers a request. Only a still-open one can be answered; returns null
  /// if it already ended (the caller should refresh and show the real state).
  static EmergencyRequest? respond(EmergencyRequest r, {required bool approve, required DateTime now}) {
    if (!r.isOpenAt(now)) return null;
    return r.copyWith(status: approve ? EmergencyStatus.approved : EmergencyStatus.denied, decidedAt: now);
  }

  static String describeWait(Duration d) {
    if (d.inHours >= 48) return '${d.inDays} days';
    if (d.inHours >= 1) return '${d.inHours} hours';
    return '${d.inMinutes} minutes';
  }
}

/// What a trusted person sees: an owner who named them and allows requests.
class EmergencyOffer {
  final String escrowId;
  final String ownerName;
  final String ownerEmail;
  final Duration wait;
  const EmergencyOffer({required this.escrowId, required this.ownerName, required this.ownerEmail, required this.wait});
}

/// The server side of emergency access. Backends that cannot do this (local
/// only, or Google Drive, where the other person cannot write to your Drive)
/// simply do not implement it, and the screens say so.
abstract class EmergencyBackend {
  /// Requests the owner has received (owner's view).
  Future<List<EmergencyRequest>> incomingRequests();

  /// The owner answers a request.
  Future<void> respond(String requestId, {required bool approve});

  /// Owners who named me and allow requests (trusted person's view).
  Future<List<EmergencyOffer>> offers();

  /// Requests I have made.
  Future<List<EmergencyRequest>> myRequests();

  /// Ask an owner for access.
  Future<void> request(String escrowId);
}
