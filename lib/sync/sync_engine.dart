import 'dart:convert';

import 'package:crypto/crypto.dart';

/// One record's sync state: when it last changed, a fingerprint of its
/// content, and whether it was deleted. [data] is set only in the shared
/// file, never in a device's own bookkeeping.
class SyncEntry {
  const SyncEntry({required this.t, required this.h, this.del = false, this.data});

  /// Milliseconds since epoch of the last change. 0 = "from before syncing".
  final int t;
  final String h;
  final bool del;
  final Map<String, dynamic>? data;

  Map<String, dynamic> toJson() => {'t': t, 'h': h, if (del) 'x': 1, if (data != null) 'd': data};

  factory SyncEntry.fromJson(Map<String, dynamic> j) => SyncEntry(
        t: (j['t'] as num?)?.toInt() ?? 0,
        h: j['h'] as String? ?? '',
        del: j['x'] == 1,
        data: j['d'] is Map ? Map<String, dynamic>.from(j['d'] as Map) : null,
      );

  SyncEntry withoutData() => SyncEntry(t: t, h: h, del: del);
}

typedef SyncEntries = Map<String, Map<String, SyncEntry>>;

SyncEntries syncEntriesFromJson(Object? json) {
  final out = <String, Map<String, SyncEntry>>{};
  if (json is! Map) return out;
  for (final c in json.entries) {
    final inner = <String, SyncEntry>{};
    if (c.value is Map) {
      for (final e in (c.value as Map).entries) {
        if (e.value is Map) inner['${e.key}'] = SyncEntry.fromJson(Map<String, dynamic>.from(e.value as Map));
      }
    }
    out['${c.key}'] = inner;
  }
  return out;
}

Map<String, dynamic> syncEntriesToJson(SyncEntries e) => {
      for (final c in e.entries) c.key: {for (final r in c.value.entries) r.key: r.value.toJson()},
    };

/// What a merge produced.
class SyncMerge {
  SyncMerge({
    required this.records,
    required this.meta,
    required this.shared,
    required this.addedOrChanged,
    required this.removed,
    required this.remoteNeedsUpdate,
  });

  /// Merged records per collection, ready to put back into the vault.
  final Map<String, List<Map<String, dynamic>>> records;

  /// This device's bookkeeping after the merge (no record data).
  final SyncEntries meta;

  /// What to write to the shared file (with record data).
  final SyncEntries shared;

  /// Records this device gained or that were replaced by a newer copy.
  final int addedOrChanged;

  /// Records this device lost because another device deleted them.
  final int removed;

  /// True when the shared file is behind this device and should be rewritten.
  final bool remoteNeedsUpdate;

  bool get changedLocally => addedOrChanged > 0 || removed > 0;
}

/// Merges two copies of the vault record by record. The newest change to a
/// record wins; a deletion is remembered (a tombstone) so it reaches the
/// other devices instead of the record coming back. Pure Dart, no network.
class SyncEngine {
  /// How long a deletion is remembered. A device that has not synced for
  /// longer than this could bring a deleted record back.
  static const tombstoneKeep = Duration(days: 90);

  static String hashOf(Map<String, dynamic> record) =>
      sha256.convert(utf8.encode(json.encode(_canonical(record)))).toString().substring(0, 24);

  static Object? _canonical(Object? v) {
    if (v is Map) {
      final keys = v.keys.map((k) => '$k').toList()..sort();
      return {for (final k in keys) k: _canonical(v[k])};
    }
    if (v is List) return v.map(_canonical).toList();
    return v;
  }

  static SyncMerge merge({
    required Map<String, List<Map<String, dynamic>>> local,
    required SyncEntries localMeta,
    required SyncEntries remote,
    required DateTime now,
  }) {
    final nowMs = now.millisecondsSinceEpoch;
    // A device that never synced has no history, so it must not out-vote
    // newer edits already in the shared file.
    final neverSynced = localMeta.values.every((m) => m.isEmpty) && remote.values.any((m) => m.isNotEmpty);
    final cutoff = nowMs - tombstoneKeep.inMilliseconds;

    final records = <String, List<Map<String, dynamic>>>{};
    final metaOut = <String, Map<String, SyncEntry>>{};
    final sharedOut = <String, Map<String, SyncEntry>>{};
    var gained = 0, removed = 0;
    var needsUpdate = false;

    for (final coll in {...local.keys, ...remote.keys}) {
      final list = local[coll] ?? const <Map<String, dynamic>>[];
      final byId = <String, Map<String, dynamic>>{};
      final noId = <Map<String, dynamic>>[];
      for (final r in list) {
        final id = r['id'];
        if (id is String && id.isNotEmpty) {
          byId[id] = r;
        } else {
          noId.add(r);
        }
      }
      final meta = Map<String, SyncEntry>.of(localMeta[coll] ?? const {});

      // What changed on this device since the last sync.
      for (final e in byId.entries) {
        final h = hashOf(e.value);
        final m = meta[e.key];
        if (m == null || m.del || m.h != h) meta[e.key] = SyncEntry(t: neverSynced ? 0 : nowMs, h: h);
      }
      for (final id in meta.keys.toList()) {
        if (!byId.containsKey(id) && !meta[id]!.del) meta[id] = SyncEntry(t: nowMs, h: '', del: true);
      }

      final rem = remote[coll] ?? const <String, SyncEntry>{};
      final winners = <String, SyncEntry>{};
      final fromRemote = <String>{};
      for (final id in {...meta.keys, ...rem.keys}) {
        final l = meta[id];
        final r = rem[id];
        SyncEntry w;
        var remoteWon = false;
        if (l == null) {
          w = r!;
          remoteWon = true;
        } else if (r == null) {
          w = l;
        } else if (l.t != r.t) {
          remoteWon = r.t > l.t;
          w = remoteWon ? r : l;
        } else if (l.h == r.h && l.del == r.del) {
          w = l;
        } else {
          remoteWon = r.h.compareTo(l.h) > 0;
          w = remoteWon ? r : l;
        }
        if (w.t < cutoff && w.del) {
          if (r != null) needsUpdate = true;
          continue; // forget old tombstones
        }
        if (!w.del && remoteWon && w.data == null) continue; // damaged entry
        winners[id] = w;
        if (remoteWon) fromRemote.add(id);
        if (!remoteWon && (r == null || r.h != w.h || r.del != w.del)) needsUpdate = true;
      }

      final merged = <Map<String, dynamic>>[];
      final placed = <String>{};
      for (final r in list) {
        final id = r['id'];
        if (id is! String || id.isEmpty) continue;
        final w = winners[id];
        if (w == null) {
          merged.add(r); // a damaged shared entry never deletes anything here
          continue;
        }
        if (w.del) {
          if (fromRemote.contains(id)) removed++;
          continue;
        }
        placed.add(id);
        if (fromRemote.contains(id)) {
          gained++;
          merged.add(Map<String, dynamic>.from(w.data!));
        } else {
          merged.add(r);
        }
      }
      for (final e in winners.entries) {
        if (placed.contains(e.key) || e.value.del) continue;
        if (fromRemote.contains(e.key)) {
          gained++;
          merged.add(Map<String, dynamic>.from(e.value.data!));
        }
      }
      merged.addAll(noId);

      records[coll] = merged;
      metaOut[coll] = {for (final e in winners.entries) e.key: e.value.withoutData()};
      sharedOut[coll] = {
        for (final e in winners.entries)
          e.key: e.value.del
              ? e.value.withoutData()
              : SyncEntry(t: e.value.t, h: e.value.h, data: fromRemote.contains(e.key) ? e.value.data : byId[e.key]),
      };
    }
    return SyncMerge(
      records: records,
      meta: metaOut,
      shared: sharedOut,
      addedOrChanged: gained,
      removed: removed,
      remoteNeedsUpdate: needsUpdate || remote.isEmpty,
    );
  }
}
