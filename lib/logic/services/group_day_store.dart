import 'dart:convert';

import 'package:khatwa/core/models/day_status.dart';
import 'package:khatwa/data/models/daily_assignment.dart';
import 'package:khatwa/data/models/group.dart';
import 'package:khatwa/data/models/group_bid.dart';
import 'package:khatwa/data/models/group_today_counts.dart';
import 'package:khatwa/data/models/group_member_day.dart';
import 'package:khatwa/data/models/week_day_summary.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The local cache the PRD asks for (PRD §15.4).
///
/// Today's wird, the group's day view and the caller's week strip are kept on
/// the device and read when a screen opens, so showing a screen never waits on
/// a request. They are refreshed when a Realtime event arrives or when the app
/// is opened — and only then.
class GroupDayStore {
  /// Creates a store over the app's preferences.
  GroupDayStore(this._preferences);

  final SharedPreferences _preferences;

  static const String _dayPrefix = 'cache_day_view_v1:';
  static const String _wirdPrefix = 'cache_today_wird_v1:';
  static const String _weekPrefix = 'cache_week_summary_v1:';
  static const String _groupsKey = 'cache_my_groups_v1';
  static const String _countsKey = 'cache_groups_today_v1';
  static const String _bidsPrefix = 'cache_group_bids_v1:';

  /// The cached day view for [groupId], or null when there is none.
  List<GroupMemberDay>? readDayView(String groupId) {
    final raw = _preferences.getString('$_dayPrefix$groupId');
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return [
        for (final row in decoded)
          GroupMemberDay.fromJson(row as Map<String, dynamic>),
      ];
    } on Object {
      return null;
    }
  }

  /// Replaces the cached day view.
  Future<void> writeDayView(String groupId, List<GroupMemberDay> members) =>
      _preferences.setString(
        '$_dayPrefix$groupId',
        jsonEncode([for (final member in members) member.toJson()]),
      );

  /// Applies one member's new status to the cached day view and returns the
  /// result, so a Realtime event needs no request (PRD §15.3, §15.4).
  Future<List<GroupMemberDay>> patchDayView(
    String groupId,
    String userId,
    DayStatus status,
  ) async {
    final current = readDayView(groupId);
    if (current == null) return const <GroupMemberDay>[];
    final patched = [
      for (final member in current)
        if (member.userId == userId)
          member.copyWith(status: status)
        else
          member,
    ];
    await writeDayView(groupId, patched);
    return patched;
  }

  /// Today's wird for [groupId], or null when it is not cached.
  DailyAssignment? readAssignment(String groupId) {
    final raw = _preferences.getString('$_wirdPrefix$groupId');
    if (raw == null) return null;
    try {
      return DailyAssignment.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  /// Replaces the cached wird; null clears it.
  Future<void> writeAssignment(String groupId, DailyAssignment? assignment) {
    final key = '$_wirdPrefix$groupId';
    if (assignment == null) return _preferences.remove(key);
    return _preferences.setString(key, jsonEncode(assignment.toJson()));
  }

  /// The cached week strip for [groupId], or null when there is none.
  List<WeekDaySummary>? readWeekSummary(String groupId) {
    final raw = _preferences.getString('$_weekPrefix$groupId');
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return [
        for (final row in decoded)
          WeekDaySummary.fromJson(row as Map<String, dynamic>),
      ];
    } on Object {
      return null;
    }
  }

  /// Replaces the cached week strip.
  Future<void> writeWeekSummary(String groupId, List<WeekDaySummary> days) =>
      _preferences.setString(
        '$_weekPrefix$groupId',
        jsonEncode([for (final day in days) day.toJson()]),
      );

  /// The caller's groups, cached for an offline launch.
  List<Group>? readMyGroups() {
    final raw = _preferences.getString(_groupsKey);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return <Group>[
        for (final row in decoded)
          Group.fromJson(Map<String, Object?>.from(row as Map)),
      ];
    } on Object {
      return null;
    }
  }

  /// Replaces the cached my-groups list.
  Future<void> writeMyGroups(List<Group> groups) => _preferences.setString(
    _groupsKey,
    jsonEncode([for (final group in groups) group.toJson()]),
  );

  /// Today's per-group counts, cached for offline headings.
  List<GroupTodayCounts>? readGroupsToday() {
    final raw = _preferences.getString(_countsKey);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return <GroupTodayCounts>[
        for (final row in decoded)
          GroupTodayCounts.fromJson(Map<String, Object?>.from(row as Map)),
      ];
    } on Object {
      return null;
    }
  }

  /// Replaces the cached per-group today counts.
  Future<void> writeGroupsToday(List<GroupTodayCounts> counts) =>
      _preferences.setString(
        _countsKey,
        jsonEncode([for (final row in counts) row.toJson()]),
      );

  /// Today's bids for [groupId], cached for offline bidders rows.
  List<GroupBid>? readGroupBids(String groupId) {
    final raw = _preferences.getString('$_bidsPrefix$groupId');
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return <GroupBid>[
        for (final row in decoded)
          GroupBid.fromJson(Map<String, Object?>.from(row as Map)),
      ];
    } on Object {
      return null;
    }
  }

  /// Replaces the cached bids for [groupId].
  Future<void> writeGroupBids(String groupId, List<GroupBid> bids) =>
      _preferences.setString(
        '$_bidsPrefix$groupId',
        jsonEncode([for (final bid in bids) bid.toJson()]),
      );

  /// Forgets everything cached, so the next account does not see the previous
  /// one's groups.
  Future<void> clear() async {
    for (final key in _preferences.getKeys().toList()) {
      if (key.startsWith(_dayPrefix) ||
          key.startsWith(_wirdPrefix) ||
          key.startsWith(_weekPrefix) ||
          key.startsWith(_bidsPrefix) ||
          key == _groupsKey ||
          key == _countsKey) {
        await _preferences.remove(key);
      }
    }
  }
}
