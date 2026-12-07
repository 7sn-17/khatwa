/// Values fixed by `PRD.md`. Change here only after the PRD changes.
class AppConstants {
  AppConstants._();

  /// Server-side Syria time is the only time authority for the whole app
  /// (PRD §7.3). Never use the device clock to decide a reading day.
  static const String timeZone = 'Asia/Damascus';

  /// The mushaf is 100% local in the app (PRD §3.2, Appendix A).
  static const int totalMushafPages = 604;

  static const int minGroupMembers = 2;
  static const int maxGroupMembers = 10;
  static const int maxGroupsAsAdmin = 3;
  static const int maxGroupsAsMember = 5;

  static const int inviteCodeLength = 6;
}
