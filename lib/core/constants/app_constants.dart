/// Values fixed by `PRD.md`. Change here only after the PRD changes.
class AppConstants {
  AppConstants._();

  /// Server-side Syria time is the only time authority (PRD §7.3).
  static const String timeZone = 'Asia/Damascus';

  /// The mushaf is 100% local in the app (PRD §3.2, Appendix A).
  static const int totalMushafPages = 604;

  /// Minimum members required to create a group (PRD §6.1).
  static const int minGroupMembers = 2;

  /// Maximum members per group (PRD §6.1).
  static const int maxGroupMembers = 10;

  /// Maximum groups a user may administer (PRD §6.1).
  static const int maxGroupsAsAdmin = 3;

  /// Maximum groups a user may belong to (PRD §6.1).
  static const int maxGroupsAsMember = 5;

  /// Length of the numeric invite code (PRD §6.2).
  static const int inviteCodeLength = 6;

  /// Maximum length of an editable display name. Matches the `profiles`
  /// check constraint created in the Phase 1.1 migration.
  static const int maxDisplayNameLength = 60;
}
