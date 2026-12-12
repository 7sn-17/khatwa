import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/data/models/group.dart';
import 'package:khatwa/data/models/public_group.dart';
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

  group('the group look (one source for every screen)', () {
    test('keeps the icon and picture the group itself chose', () {
      // The bug this guards: the mapper used to pass `null` for the stored
      // icon, so the icon picked at creation was replaced by an id-derived
      // glyph everywhere `uiGroup` is used.
      final tile = uiGroup(
        group: _group(
          extra: <String, Object?>{
            'icon_name': 'sun',
            'cover': 1,
            'picture_url': 'https://example.com/g.jpg',
          },
        ),
        memberCount: 1,
        doneCount: 0,
      );
      expect(tile.iconName, 'sun');
      expect(tile.pictureUrl, 'https://example.com/g.jpg');
    });

    test('falls back to one stable icon when the group never chose', () {
      final a = uiGroup(group: _group(), memberCount: 1, doneCount: 0);
      final b = uiGroup(group: _group(), memberCount: 1, doneCount: 0);
      expect(a.iconName, b.iconName);
      expect(a.iconName, isNotEmpty);
      expect(a.pictureUrl, isNull);
    });

    test('discovery carries the same look as the group row', () {
      // Discover used to derive a random gradient + icon from the id because
      // `public_groups_list` returned neither; the same group then looked
      // different there than in Today and My Groups.
      final card = uiPublicGroup(
        PublicGroup.fromJson(<String, Object?>{
          'id': 'g1',
          'name': 'رفقة',
          'pages_per_day': 2,
          'member_count': 3,
          'is_member': false,
          'is_full': false,
          'cover': 1,
          'icon_name': 'sun',
          'picture_url': 'https://example.com/g.jpg',
        }),
      );
      expect(card.iconName, 'sun');
      expect(card.pictureUrl, 'https://example.com/g.jpg');
    });
  });
}
