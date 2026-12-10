import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/data/models/group.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';

Group _group({Map<String, Object?> extra = const <String, Object?>{}}) =>
    Group.fromJson(<String, Object?>{
      'id': 'g1',
      'name': 'رفقة',
      'type': 'private',
      'invite_code': '392718',
      'pages_per_day': 2,
      'current_group_page': 10,
      'admin_id': 'u1',
      'status': 'active',
      ...extra,
    });

void main() {
  group('the group streak', () {
    test('is decoded from the group row', () {
      expect(_group(extra: {'group_streak': 7}).groupStreak, 7);
    });

    test('is null when the server did not send it', () {
      // Null is what keeps the card honest: it draws nothing, rather than a 0
      // that nothing measured.
      expect(_group().groupStreak, isNull);
    });

    test('is 0 only when the server really says 0', () {
      expect(_group(extra: {'group_streak': 0}).groupStreak, 0);
    });
  });

  group('the group tile', () {
    test('shows the group streak the row carries', () {
      final tile = uiGroup(
        group: _group(extra: {'group_streak': 4}),
        memberCount: 3,
        doneCount: 2,
      );
      expect(tile.streak, 4);
      expect(tile.memberCount, 3);
      expect(tile.doneCount, 2);
    });

    test('has no streak at all when the row carries none', () {
      final tile = uiGroup(group: _group(), memberCount: 1, doneCount: 0);
      expect(tile.streak, isNull);
    });
  });
}
