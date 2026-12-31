import 'dart:async';
import 'dart:convert';

import 'package:khatwa/core/time/damascus_time.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A mazayada session the device is holding **while it is open**: the
/// assignment it belongs to, when it began, and the pages the reader has shown
/// since (the additional reading after the wird, never its own pages).
///
/// A session is not a commitment. Nothing is sent to the server until it ends,
/// so the pages are known then and the record is written once, with the truth —
/// which is also why an interrupted session is harmless: the worst case is that
/// nothing was recorded, never that something wrong was.
class MazayadaSession {
  /// Creates a session.
  const MazayadaSession({
    required this.assignmentId,
    required this.groupId,
    required this.startedAt,
    required this.pages,
    this.firstPage = 0,
  });

  /// Decodes a stored session.
  factory MazayadaSession.fromJson(Map<String, Object?> json) =>
      MazayadaSession(
        assignmentId: json['assignmentId']! as String,
        groupId: json['groupId']! as String,
        startedAt: DateTime.parse(json['startedAt']! as String),
        pages: <int>[
          for (final page in json['pages']! as List<dynamic>)
            (page as num).toInt(),
        ],
        firstPage: (json['firstPage'] as num?)?.toInt() ?? 0,
      );

  /// Today's assignment the session belongs to.
  final String assignmentId;

  /// The group it belongs to (what the surfaces are invalidated by).
  final String groupId;

  /// When the member started reading beyond the wird.
  final DateTime startedAt;

  /// The page the member chose «مزايدة» on; pages below it are wird pages.
  final int firstPage;

  /// The pages that stayed on screen 25 seconds during the session, ascending
  /// and without duplicates: a page read twice is still one page.
  final List<int> pages;

  /// How many pages the session holds so far.
  int get count => pages.length;

  /// The same session with [page] counted (a page already in it changes
  /// nothing).
  MazayadaSession withPage(int page) {
    if (pages.contains(page)) return this;
    return MazayadaSession(
      assignmentId: assignmentId,
      groupId: groupId,
      startedAt: startedAt,
      pages: <int>[...pages, page]..sort(),
      firstPage: firstPage,
    );
  }

  /// Whether this session belongs to the Damascus day running now.
  bool get isToday =>
      DamascusTime.dayKey(startedAt) == DamascusTime.dayKey(DateTime.now());

  /// Encodes the session for local storage.
  Map<String, Object?> toJson() => <String, Object?>{
    'assignmentId': assignmentId,
    'groupId': groupId,
    'startedAt': startedAt.toIso8601String(),
    'pages': pages,
    'firstPage': firstPage,
  };
}

/// A session that ended without the server answering (offline, or a write that
/// did not land): kept with the key it was made with, so the retry is the same
/// session and never a second one.
class PendingMazayada {
  /// Creates a pending record.
  const PendingMazayada({required this.session, required this.idempotencyKey});

  /// Decodes a stored record.
  factory PendingMazayada.fromJson(Map<String, Object?> json) =>
      PendingMazayada(
        session: MazayadaSession.fromJson(
          json['session']! as Map<String, Object?>,
        ),
        idempotencyKey: json['idempotencyKey']! as String,
      );

  /// The session that was read.
  final MazayadaSession session;

  /// The key that makes a retry the same session.
  final String idempotencyKey;

  /// Encodes the record for local storage.
  Map<String, Object?> toJson() => <String, Object?>{
    'session': session.toJson(),
    'idempotencyKey': idempotencyKey,
  };
}

/// The device's own mazayada sessions (PRD §6.4, §15.4).
///
/// Two lists, and both are deliberately dumb: **the open one** (at most one,
/// the session being read now) and **the pending one** (read but not
/// recorded). The pending entries carry the key they were made with, so
/// replaying one is the same session — a repeated or late sync can never
/// double-count a page.
class MazayadaSessionStore {
  /// Creates a store over the given preferences.
  MazayadaSessionStore(this._preferences);

  final SharedPreferences _preferences;

  static const String _openKeyPrefix = 'mazayada_open_session:';
  static const String _pendingKey = 'mazayada_pending_sessions';

  /// The open session for [assignmentId], or null when there is none — or when
  /// the stored one belongs to a day that has ended. A session cannot cross
  /// midnight: the Damascus day owns it, so yesterday's is dropped instead of
  /// being recorded against today's assignment.
  ///
  /// The key carries the assignment, so a member's mazayada in one group can
  /// never be replaced by one started in another (owner's report, 2026-12-15:
  /// a single device-wide slot quietly dropped the session it was overwriting).
  MazayadaSession? readOpen(String assignmentId) {
    final key = '$_openKeyPrefix$assignmentId';
    final raw = _preferences.getString(key);
    if (raw == null) return null;
    MazayadaSession session;
    try {
      session = MazayadaSession.fromJson(
        jsonDecode(raw) as Map<String, Object?>,
      );
    } on Object {
      // A corrupted entry is dropped rather than wedging the reader.
      unawaited(_preferences.remove(key));
      return null;
    }
    if (!session.isToday) {
      unawaited(_preferences.remove(key));
      return null;
    }
    return session;
  }

  /// Every open session still held on this device (used only at cold start
  /// to close a session left open by a killed process). Expired/corrupt ones
  /// are removed by [readOpen].
  List<MazayadaSession> readAllOpen() {
    final out = <MazayadaSession>[];
    for (final key in _preferences.getKeys().toList()) {
      if (!key.startsWith(_openKeyPrefix)) continue;
      final assignmentId = key.substring(_openKeyPrefix.length);
      final session = readOpen(assignmentId);
      if (session != null) out.add(session);
    }
    return out;
  }

  /// Stores the open session, under its own assignment.
  Future<void> writeOpen(MazayadaSession session) => _preferences.setString(
    '$_openKeyPrefix${session.assignmentId}',
    jsonEncode(session.toJson()),
  );

  /// Forgets the open session of [assignmentId].
  Future<void> clearOpen(String assignmentId) =>
      _preferences.remove('$_openKeyPrefix$assignmentId');

  /// Forgets every open session and every queued one — sign-out, where all of
  /// it belongs to the account that just left.
  Future<void> clearAll() async {
    for (final key in _preferences.getKeys().toList()) {
      if (key.startsWith(_openKeyPrefix) || key == _pendingKey) {
        await _preferences.remove(key);
      }
    }
  }

  /// Sessions that were read but not recorded, oldest first.
  List<PendingMazayada> readPending() {
    final raw = _preferences.getStringList(_pendingKey) ?? const <String>[];
    final entries = <PendingMazayada>[];
    for (final item in raw) {
      try {
        entries.add(
          PendingMazayada.fromJson(jsonDecode(item) as Map<String, Object?>),
        );
      } on Object {
        // One corrupted entry is skipped; the rest still sync.
      }
    }
    return entries;
  }

  /// Adds a session that could not be recorded.
  Future<void> addPending(PendingMazayada pending) async {
    final raw = <String>[
      ..._preferences.getStringList(_pendingKey) ?? const <String>[],
      jsonEncode(pending.toJson()),
    ];
    await _preferences.setStringList(_pendingKey, raw);
  }

  /// Removes one queued session by its idempotency key (after it synced).
  Future<void> removePendingKey(String idempotencyKey) => writePending(
    readPending()
        .where((entry) => entry.idempotencyKey != idempotencyKey)
        .toList(),
  );

  /// Writes the queue back (the entries that are still waiting).
  Future<void> writePending(List<PendingMazayada> pending) =>
      _preferences.setStringList(_pendingKey, <String>[
        for (final entry in pending) jsonEncode(entry.toJson()),
      ]);
}
