import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/constants/app_constants.dart';

void main() {
  // Guards PRD-fixed values so an accidental edit fails CI.
  test('PRD constants stay fixed', () {
    expect(AppConstants.totalMushafPages, 604);
    expect(AppConstants.timeZone, 'Asia/Damascus');
    expect(AppConstants.minGroupMembers, 2);
    expect(AppConstants.maxGroupMembers, 10);
    expect(AppConstants.maxGroupsAsAdmin, 3);
    expect(AppConstants.maxGroupsAsMember, 5);
  });
}
