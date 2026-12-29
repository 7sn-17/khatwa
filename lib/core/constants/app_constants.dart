import 'package:material_ui/material_ui.dart';

/// Fixed, public constants for the Khatwa app.
///
/// The direct download link is the ONLY GitHub link used for
/// share / update flows: one tap starts the APK download, with no
/// intermediate Release page in between.
class AppConstants {
  AppConstants._();

  static const String appNameAr = 'خطوة';
  static const String appNameEn = 'Step';
  static const String packageName = 'com.hasan.khatwa';
  static const String repoUrl = 'https://github.com/7sn-17/khatwa';

  /// The public website every share message and shared QR points to.
  static const String websiteUrl = 'https://7sn-17.github.io';

  /// Public legal pages on the landing site, in the device language.
  static String privacyPolicyUrl({required bool english}) =>
      english ? '$websiteUrl/en/privacy' : '$websiteUrl/privacy';

  /// Public terms page on the landing site, in the device language.
  static String termsOfUseUrl({required bool english}) =>
      english ? '$websiteUrl/en/terms' : '$websiteUrl/terms';

  /// Direct APK download of the latest release.
  ///
  /// Kept for the update flows; public share messages link the website so a
  /// reader can choose the right version for their phone.
  static const String directDownloadUrl =
      'https://github.com/7sn-17/khatwa/releases/latest/download/Khatwa.apk';

  /// The Telegram channel every release is posted to.
  ///
  /// A **door that is always open**, never an error path (owner, 2026-12-16d):
  /// `github.com` is blocked on some networks — Syria among them — and whether
  /// it works on the member's own connection is not knowable from here. So the
  /// update dialog names it beside «حدّث الآن», and the website's download
  /// block names it beside both architecture buttons. One constant, so the
  /// app, the site and the release automation say the same address.
  static const String telegramChannelUrl = 'https://t.me/khatwa_a';

  /// The invitation a member shares from the group sheet.
  ///
  /// One fixed message, off the l10n pipeline for the same reason as
  /// [referralShareAr]: it is read by someone who does not have the app yet, so
  /// it names the group, the code and where to get it — and it must read the
  /// same whatever language the sharer's app is in.
  static String shareInviteAr({
    required String groupName,
    required String inviteCode,
  }) =>
      'دعوة انضمام من صديقك الى مجموعة:\n'
      '*«$groupName»*\n'
      'لقراءة وِرد يومي من القرآن مع اصدقائك\n'
      'في تطبيق *خطوة*.\n'
      'كود المجموعة:\n'
      '$inviteCode\n'
      'لتحميل التطبيق:\n'
      '> $websiteUrl';

  /// The **one** invitation message the app shares — from Settings' «مشاركة
  /// التطبيق», from the invitation card and from the first-run question alike
  /// (owner, 2026-12-13: one message, one constant, no copy that drifts).
  ///
  /// Off the l10n pipeline on purpose: this is the message that leaves the app
  /// and lands in WhatsApp, so it must read the same whoever sends it — the
  /// sharer's own language has nothing to do with the reader's. The code is the
  /// sharer's and is never empty: the caller waits for it rather than sending a
  /// broken invitation (`AppConstants.referralShareAr`).
  static String referralShareAr({required String referralCode}) =>
      '🌿 *تطبيق خطوة - رفيقك لقراءة القرآن* 🌿\n'
      '\n'
      'تطبيق يساعدك على بناء عادة يومية لقراءة القرآن الكريم مع أصدقائك '
      'في مجموعات تفاعلية.\n'
      '\n'
      '✨ *أهم المزايا:*\n'
      '• وِرد يومي من القرآن الكريم مع مجموعاتك، ومتابعة الإنجاز والسلسلة.\n'
      '• المصحف كاملاً بخطوط واضحة مع التفسير والاستماع.\n'
      '• أذكار الصباح والمساء وأدعية يومية.\n'
      '• مواقيت الصلاة وتنبيهاتها.\n'
      '• لوحة ترتيب وشارات وإحصائيات تحفّزك على الاستمرار.\n'
      '\n'
      '✨ *انضم إليّ وابدأ رحلتك:*\n'
      'استخدم كود الدعوة الخاص بي: *$referralCode*\n'
      '\n'
      '🌐 *زُر موقعنا:*\n'
      '$websiteUrl\n';

  /// Contact rows shown on the About screen (the only contact info).
  static const String whatsappNumber = '+963 984 623 461';
  static const String whatsappUrl = 'https://wa.me/963984623461';
  static const String telegramHandle = 'DOVx3';
  static const String telegramUrl = 'https://t.me/DOVx3';

  /// Group rules (from the approved design spec).
  static const int minGroupSize = 2;
  static const int maxGroupSize = 10;
  static const int maxGroupsAsAdmin = 3;
  static const int maxGroupsAsMember = 5;
  static const int totalMushafPages = 604;

  /// The mushaf sweep's foreground-service notification.
  ///
  /// Off the l10n pipeline on purpose, exactly like [referralShareAr]: it is
  /// posted from the sweep, which has no `BuildContext`, and it says only what
  /// is happening — never a word about the connection.
  static const String mushafDownloadNotificationTitleAr = 'تحميل القرآن';

  /// The notification's body: how many page fonts of the mushaf are stored.
  static String mushafDownloadNotificationBodyAr(int installed, int total) =>
      '$installed من $total';

  /// The notification's body while the member has held the sweep: the shade
  /// then offers «متابعة» instead of «إيقاف مؤقت».
  static const String mushafDownloadPausedNotificationBodyAr =
      'التنزيل متوقف مؤقتاً';

  /// A group invite code is exactly four uppercase letters or digits (owner,
  /// 2026-12-13): short enough to read off a screen and type on a phone.
  static const int inviteCodeLength = 4;

  /// A personal invitation code is **four** characters from an alphabet with no
  /// confusables, so it can be read aloud — the same shape as a group's code
  /// (owner, 2026-12-13).
  static const int referralCodeLength = 4;

  /// What one successful invitation pays each side. The server owns the number
  /// (`referral_points()`); this is the app's display copy of it.
  static const int referralPointsEach = 5;

  /// Kept for the repo's existing callers/tests (same values as the
  /// previous constants file, different names).
  static const String timeZone = 'Asia/Damascus';
  static const int minGroupMembers = minGroupSize;
  static const int maxGroupMembers = maxGroupSize;
  static const int maxDisplayNameLength = 60;

  /// The points economy (owner, 2026-12-12): showing up is 10, a page is 1
  /// (capped at 10 by the server), early is +5 and the day's first three take
  /// 3/2/1 — so a full day is about 25 and the freeze costs 100 (about four
  /// days). These are the client's *display* copies; the server
  /// (`recompute_day_points`, `freeze_price()`) is the only authority.
  static const int pointsPerDay = 25;
  static const int freezeCostPoints = 100;

  /// How many full days the freeze progress bar draws (100 ÷ 25).
  static const int freezeProgressDays = 4;

  /// Encourage ("شجّعه") limit: max 2 per day, same sender to same recipient.
  static const int maxEncouragementsPerDay = 2;

  /// Quick page-count choices when creating a group.
  static const List<int> quickPageCounts = <int>[1, 2, 5, 10, 20];

  /// The 8 group colours offered in Create Group / Admin Settings.
  static const List<Color> groupColors = <Color>[
    Color(0xFF0E5A4F),
    Color(0xFFC08A2E),
    Color(0xFF2E7CC0),
    Color(0xFF7A4FA3),
    Color(0xFFC0392B),
    Color(0xFF1E8A4C),
    Color(0xFFE08A00),
    Color(0xFF5B6B7A),
  ];
}
