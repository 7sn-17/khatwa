import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/ui/models/notification_target.dart';

/// Where a tapped inbox row goes.
///
/// The rule matters because the wrong answer moves the member to a screen the
/// notice had nothing to do with — so it is decided here, in one pure function,
/// rather than inside a tap handler.
void main() {
  test("a group event opens that group's wird", () {
    final target = notificationTarget('friend_finished', groupId: 'g1');

    expect(target.groupId, 'g1');
    expect(target.openBoard, isFalse);
    expect(target.opensNothing, isFalse);
  });

  test('every group kind carries the group it names', () {
    const kinds = [
      'friend_finished',
      'friend_bid',
      'nudge',
      'member_joined',
      'member_left',
      'member_kicked',
      'member_banned',
      'join_requested',
      'join_approved',
      'join_rejected',
      'group_announcement',
      'member_warning',
      'wird',
      'khatmah_finished',
    ];

    for (final kind in kinds) {
      expect(
        notificationTarget(kind, groupId: 'g7').groupId,
        'g7',
        reason: kind,
      );
    }
  });

  test('a notice about «رأيك مسموع» opens that board', () {
    for (final kind in const [
      'suggestion_admin_reply',
      'suggestion_like',
      'admin_new_suggestion',
    ]) {
      final target = notificationTarget(kind, groupId: 'g1');
      expect(target.openBoard, isTrue, reason: kind);
      // The board is not a group's wird: the group must not drag it back.
      expect(target.groupId, isNull, reason: kind);
    }
  });

  test('a notice with no destination moves no one', () {
    for (final kind in const [
      'penalty',
      'app_warning',
      'app_announcement',
      'app_broadcast_push',
      'achievement',
      'referral_joined',
      'usage_alert',
      'afternoon',
    ]) {
      final target = notificationTarget(kind);
      expect(target.opensNothing, isTrue, reason: kind);
    }
  });

  test('a season announcement opens the live points ranking', () {
    final target = notificationTarget('season_announcement');
    expect(target.openRanking, isTrue);
    expect(target.opensNothing, isFalse);
  });

  test('a new-report notice opens the app-admin reports desk', () {
    for (final groupId in <String?>[null, 'g1']) {
      final target = notificationTarget('report_received', groupId: groupId);
      expect(target.openReports, isTrue);
      expect(target.openBoard, isFalse);
      expect(target.groupId, isNull);
      expect(target.opensNothing, isFalse);
    }
  });

  test('a group-less group event does not invent a group', () {
    // A stale row whose group is gone (the cascade nulls it) must not become
    // "whichever group is selected".
    expect(notificationTarget('friend_finished').opensNothing, isTrue);
  });

  test('points-deduction notices open the points source on deductions', () {
    for (final kind in const ['points_deduction', 'points_deduction_admin']) {
      final target = notificationTarget(kind, groupId: 'g1');
      expect(target.openPointsDeductions, isTrue, reason: kind);
      expect(target.groupId, isNull, reason: kind);
      expect(target.opensNothing, isFalse, reason: kind);
    }
  });

  test('a penalty inside a group still opens that group', () {
    final target = notificationTarget('penalty', groupId: 'g1');

    expect(target.groupId, 'g1');
    expect(target.openBoard, isFalse);
  });
}
