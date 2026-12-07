import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/data/models/profile.dart';

void main() {
  test('Profile decodes snake_case and round-trips', () {
    final profile = Profile.fromJson(const {
      'id': 'u1',
      'display_name': 'Hassan',
      'avatar_url': null,
      'total_points_lifetime': 10,
    });

    expect(profile.displayName, 'Hassan');
    expect(profile.avatarUrl, isNull);
    expect(profile.totalPointsLifetime, 10);

    final json = profile.toJson();
    expect(json['display_name'], 'Hassan');
    expect(json['total_points_lifetime'], 10);
  });
}
