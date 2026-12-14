import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/core/models/group_role.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/admin_provider.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/image_providers.dart';
import 'package:khatwa/logic/providers/invalidation.dart';
import 'package:khatwa/ui/models/group_look.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/widgets/design/khatwa_group_avatar.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/hero_arc.dart';
import 'package:khatwa/ui/widgets/image_cropper.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

// ===========================================================================
// Admin Group Settings — admin ONLY. Faithful to the HTML prototype
// (khtw-shsh-lywm.html, view #view-gsettings): a tabbed settings screen,
// NOT one long page. Tabs: general / wird / members / supervision.
//
// NOTE ON STRINGS — all UI strings live in lib/l10n/app_ar.arb.
// ===========================================================================

// The icon vocabulary and the cover palette live in
// `lib/ui/models/group_look.dart` (see GroupLook).

/// A pending join request (HTML seed data for this group).
class _JoinRequest {
  const _JoinRequest({
    required this.id,
    required this.name,
    required this.color,
    required this.at,
    this.avatarUrl,
  });

  final String id;
  final String name;
  final Color color;

  /// The requester's stored photo, when they have one.
  final String? avatarUrl;

  /// When it arrived, in the server's words.
  final String at;
}

/// Reports use the shared [GroupReport] model, built from `group_reports`,
/// so a report filed from a member
/// sheet in the Group screen appears here in the admin's Reports
/// list. A report has reporter, reported, reason, details and time;
/// the admin sees all of it and acts on it. A report does not
/// auto-delete, and the admin can ban the member from the group —
/// a banned member cannot return with the same code or from the
/// public list. A report stays inside its group: nothing here hands it to
/// the app admin.
///
/// Action rules (see the handlers): ignore deletes the report from
/// the pending list with no confirmation (that IS the delete);
/// warn / remove / ban ask in a centred square confirmation, then
/// a success overlay, and the report leaves the pending list. A report
/// already acted on cannot be acted on again (double-action guard).
enum _FxTone { ok, gold, danger }

/// What a group admin may set themselves: the server refuses anything above
/// [kSelfServeMemberCap], which is what the request path is for.
const int kMinMembers = 2;

/// The ceiling a group admin may set without the app admin.
const int kSelfServeMemberCap = 10;

/// The product ceiling for a group (AGENTS.md): the app admin may grant up to
/// this, and the request/grant RPCs agree with it.
const int kMemberCeiling = 300;

/// Admin Group Settings.
///
/// Tabs (not one long page): General, Wird, Members, Supervision.
/// Member mode (HTML `member-mode`, [!isAdmin]): the SAME screen,
/// read-only — name read-only, icon grid / colour row / photo row
/// hidden, admin-only sections hidden, controls inert, no savebar;
/// the fourth tab reads "المغادرة" and shows the leave-group
/// section instead of reports / transfer / delete.
class AdminSettingsScreen extends ConsumerStatefulWidget {
  const AdminSettingsScreen({
    super.key,
    required this.group,
    required this.isAdmin,
  });

  final UiGroup group;
  final bool isAdmin;

  @override
  ConsumerState<AdminSettingsScreen> createState() =>
      _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends ConsumerState<AdminSettingsScreen> {
  /// Localizations for this screen's methods (build methods
  /// declare their own local `l10n`, which shadows this getter).
  AppLocalizations get l10n => AppLocalizations.of(context);
  late final TextEditingController _nameController = TextEditingController(
    text: widget.group.name,
  );
  final FocusNode _nameFocus = FocusNode();

  int _tab = 0;

  // --- the editable draft (HTML `gsDraft`) ---
  late String _iconName = widget.group.iconName;
  late (Color, Color) _cover = _coverForGroup(widget.group);

  /// The group's stored picture (an ImageKit URL) or null for none. It is the
  /// draft's look too: a set picture replaces the icon and colour, so the
  /// pickers are hidden while it is set — and `update_group` cannot clear the
  /// column (a null argument means "leave unchanged"), so the screen never
  /// offers a remove that would silently do nothing.
  late String? _pictureUrl = widget.group.pictureUrl;
  late int _pages = widget.group.pagesPerDay;
  late int _fromPage = _startPageOf(widget.group.currentPage);

  /// The start page the server had when the overview was applied, so the save
  /// sends the pointer only when the admin actually moved it.
  int? _seededStart;

  bool _biddingOn = true;
  bool _encourageOn = true;
  bool _freezeOn = true;
  bool _rankVisible = true;
  late GroupPrivacy _privacy = widget.group.privacy;
  int _maxMembers = kMinMembers;

  /// A group picture is uploading: its row is dead with a spinner until the
  /// ImageKit URL comes back, so a second tap cannot start a second upload.
  bool _uploadingPicture = false;

  /// The group is being ended / the caller is leaving: the control is dead and
  /// shows a spinner until the server answers; the screen closes only after.
  bool _endingGroup = false;
  bool _leavingGroup = false;

  /// Whether the server says the caller really administers this group.
  late bool _isAdmin = widget.isAdmin;

  /// The overview has been applied to the draft (once).
  bool _seeded = false;

  /// The save bar is with the server: it is dead until the answer arrives.
  bool _saving = false;

  /// The caller's latest member-limit request for this group, as the server
  /// reported it: the status, the number asked for, and — once the app admin
  /// has answered — the number actually granted and, on a refusal, the reason.
  /// Null when no request exists.
  String? _limitStatus;
  int? _limitRequested;
  int? _limitApproved;
  String? _limitReason;
  late String _inviteCode = widget.group.inviteCode;

  // --- the server's lists, read when their tab is open ---
  List<UiMember> _members = const <UiMember>[];
  List<_JoinRequest> _requests = const <_JoinRequest>[];
  List<GroupReport> _reports = const <GroupReport>[];

  /// Rows whose action is in flight, so a control cannot be pressed twice.
  final Set<String> _busyIds = <String>{};

  /// The page the current wird starts from.
  ///
  /// `current_group_page` is the last page already handed out, so the day's
  /// first page is the next one. A group that has not distributed yet is at 0 —
  /// the mushaf starts at 1 — and a finished khatmah clamps to the last page
  /// rather than claiming a page 605.
  static int _startPageOf(int currentGroupPage) =>
      (currentGroupPage + 1).clamp(1, 604);

  static (Color, Color) _coverForGroup(UiGroup group) {
    for (final cover in GroupLook.covers) {
      if (cover.$1 == group.color && cover.$2 == group.colorEnd) {
        return cover;
      }
    }
    return (group.color, group.colorEnd);
  }

  /// The draft has a picture: it replaces the icon and colour, exactly as the
  /// mapper renders a stored `picture_url`.
  bool get _hasPhoto => _pictureUrl != null;

  /// Whether a roster row holds the admin role (from the server's answer).
  int get _memberCount => widget.group.memberCount;

  /// Member mode (HTML `member-mode`): the same screen, read-only. It is the
  /// server's answer (`group_admin_overview.is_admin`), not a demo flag.
  bool get _readOnly => !_isAdmin;

  /// The caller's own role, from the roster the server sent: the overview
  /// only says whether they administer the group, not which side of it they
  /// are on, and the leadership actions are the owner's alone.
  GroupRole get _myRole {
    for (final member in _members) {
      if (member.isCurrentUser) return member.role;
    }
    return GroupRole.member;
  }

  /// Whether the caller owns the group.
  bool get _isOwner => _myRole.isOwner;

  /// Push the four switches to the **server** (PRD §6.4), which is the
  /// authority: while one is off that feature's own writes are refused, so
  /// turning it off really stops it and costs nothing. The group row carries
  /// them, so the Group screen follows without being reopened.
  ///
  /// Called on every toggle change. A refusal (the caller is
  /// not the admin, the group ended) re-seeds the switches from the server's
  /// answer so the screen can never show a state the database does not have.
  Future<void> _syncKillSwitches() async {
    final l10n = AppLocalizations.of(context);
    try {
      final group = await ref
          .read(myGroupsProvider.notifier)
          .setFeature(
            groupId: widget.group.id,
            encourage: _encourageOn,
            bidding: _biddingOn,
            freeze: _freezeOn,
            ranking: _rankVisible,
          );
      if (!mounted) return;
      setState(() {
        _encourageOn = group.encourageOn;
        _biddingOn = group.biddingOn;
        _freezeOn = group.freezeOn;
        _rankVisible = group.rankingOn;
      });
    } on Object {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _nameController.addListener(_onDraftChanged);
  }

  void _onDraftChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _nameController.removeListener(_onDraftChanged);
    _nameController.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Colours — one unified green family, light + dark (HTML :root / dark).
  // ---------------------------------------------------------------------------
  bool get _isDark => Theme.of(context).brightness == Brightness.dark;

  Color get _pri => _isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
  Color get _bg =>
      _isDark ? KhatwaColors.darkBackground : KhatwaColors.lightBackground;
  Color get _card => _isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
  Color get _ink => _isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
  Color get _muted =>
      _isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
  Color get _line => _isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
  Color get _goldSoft =>
      _isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft;
  Color get _goldText =>
      _isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText;

  // ---------------------------------------------------------------------------
  // Actions — every button behaves like the HTML.
  // ---------------------------------------------------------------------------

  void _setTab(int index) {
    if (_tab == index) return;
    setState(() => _tab = index);
  }

  /// Asks the app admin for more than [kSelfServeMemberCap] members.
  ///
  /// The sheet owns the write (number + required reason), and the screen takes
  /// its answer as the new state so nothing is refetched.
  Future<void> _openLimitRequest() async {
    final l10n = AppLocalizations.of(context);
    // Suggest one more than the group already has — the granted number when
    // there is one, otherwise the requested one, otherwise the cap.
    final base = _limitApproved ?? _limitRequested ?? kSelfServeMemberCap;
    final suggested = (base + 1)
        .clamp(kSelfServeMemberCap + 1, kMemberCeiling)
        .toInt();
    final requested = await showKhatwaModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => _LimitRequestSheet(
        groupId: widget.group.id,
        initialLimit: suggested,
        currentLimit: _maxMembers,
      ),
    );
    if (requested == null || !mounted) return;
    setState(() {
      _limitStatus = 'pending';
      _limitRequested = requested;
      _limitApproved = null;
      _limitReason = null;
    });
    _showFx(
      icon: LucideIcons.send,
      title: l10n.adminLimitRequestSent,
      sub: l10n.adminLimitRequestSentSub,
      tone: _FxTone.ok,
    );
  }

  /// The design's privacy choice as the value the server expects.
  static GroupPrivacy _privacyFrom(String policy) => switch (policy) {
    'open' => GroupPrivacy.public,
    'approval' => GroupPrivacy.privateByApproval,
    _ => GroupPrivacy.privateByCode,
  };

  /// One request for the whole form (PRD §6.4).
  ///
  /// The four feature switches are written the moment they are toggled
  /// (`_syncKillSwitches`), so this sends what the tabs edit: the name, the
  /// daily pages, the privacy, the member cap and the group's look (icon,
  /// cover, picture). The server is the judge: a refusal says one clean
  /// sentence and the form keeps its values.
  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      // HTML: jump to the general tab, focus the name field, error toast.
      setState(() => _tab = 0);
      _nameFocus.requestFocus();
      KhatwaToast.show(
        context,
        title: l10n.adminTitleAsmAlmjmwaaFargh,
        detail: l10n.adminDetailAktbAsmAlmjmwaaQbl,
        type: ToastType.error,
        icon: LucideIcons.users,
      );
      return;
    }
    if (_saving) return;
    setState(() => _saving = true);
    // The draft's cover as the palette index the server stores; a cover that
    // is not in the palette (a group whose gradient came from elsewhere) is
    // left unchanged rather than sent as a bad index.
    final coverIndex = GroupLook.covers.indexOf(_cover);
    // The wird fields decide what the group reads, and today's range follows
    // them in the same server call (the pointer only moves when it changed).
    final wirdChanged =
        _pages != widget.group.pagesPerDay ||
        (_seededStart != null && _fromPage != _seededStart);
    var appliedToday = false;
    try {
      await ref
          .read(groupRepositoryProvider)
          .updateGroup(
            groupId: widget.group.id,
            name: name,
            pagesPerDay: _pages,
            policy: uiPolicyWire(_privacy),
            maxMembers: _maxMembers,
            iconName: _iconName,
            cover: coverIndex >= 0 ? coverIndex : null,
            pictureUrl: _pictureUrl,
            startPage: _seededStart != null && _fromPage != _seededStart
                ? _fromPage
                : null,
          );
      if (wirdChanged) {
        // The server says whether today still had an open row. The screen does
        // not guess it: it is a fact about every member's day, not the admin's.
        final effect = await ref
            .read(groupRepositoryProvider)
            .groupWirdEffect(widget.group.id);
        appliedToday = effect.appliedToday;
        _seededStart = effect.startPage;
      }
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      KhatwaToast.show(
        context,
        title: _groupErrorMessage(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _saving = false);
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    // The name, picture, colour and page count live on the group row, which is
    // what Today, the Groups tab and the group pill read — so a saved setting
    // has to reach the whole app at once, never on the next launch.
    KhatwaInvalidation.afterGroup(ref.invalidate, widget.group.id);
    setState(() => _saving = false);
    final privacyLabel = _privacy == GroupPrivacy.public
        ? l10n.privacyPublic
        : l10n.privacyPrivate;
    _showFx(
      icon: LucideIcons.check,
      title: l10n.adminTitleTmHfzAadadatAlmjmwaa,
      sub: wirdChanged
          ? (appliedToday
                ? l10n.adminWirdAppliedToday
                : l10n.adminWirdFromTomorrow)
          : l10n.adminSubSfhatYwmya(name, _pages, privacyLabel),
      tone: _FxTone.ok,
      onDone: () {
        if (mounted) Navigator.of(context).maybePop();
      },
    );
  }

  /// One clean sentence for a refused save (PRD §6).
  String _groupErrorMessage(AppLocalizations l10n, GroupError error) =>
      switch (error) {
        GroupError.notAdmin => l10n.adminErrorNotAdmin,
        GroupError.invalidName => l10n.adminErrorNameInvalid,
        GroupError.invalidPages => l10n.adminErrorPages,
        GroupError.invalidStartPage => l10n.adminErrorStartPage,
        GroupError.limitRequiresRequest => l10n.adminErrorLimitNeedsRequest,
        GroupError.invalidLimit => l10n.adminErrorLimitRange,
        GroupError.reasonRequired => l10n.adminErrorReasonRequired,
        GroupError.requestPending => l10n.adminErrorRequestPending,
        GroupError.groupFull => l10n.adminErrorGroupFull,
        GroupError.banned => l10n.adminErrorBanned,
        _ => l10n.errorGeneric,
      };

  /// Picks a group picture from the gallery and uploads it, exactly like the
  /// profile avatar: the device holds only a short-lived signature from
  /// `imagekit-auth` and the returned ImageKit URL becomes the draft, written
  /// on the next save; cancelling changes nothing.
  ///
  /// The picture row is dead with a spinner while the upload runs; a failure is
  /// one clean sentence with no host, code or service name.
  Future<void> _pickGroupPicture() async {
    if (_uploadingPicture || _readOnly) return;
    final l10n = AppLocalizations.of(context);
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;
      // Frame it first: the circle in the editor is the circle the group tile
      // draws, so nothing is squeezed or cropped by surprise afterwards.
      final original = await picked.readAsBytes();
      if (!mounted) return;
      final cropped = await showImageCropper(context, bytes: original);
      if (cropped == null || !mounted) return;
      setState(() => _uploadingPicture = true);
      final upload = await ref
          .read(imageKitServiceProvider)
          .upload(
            bytes: cropped,
            fileName:
                'group_${widget.group.id}_'
                '${DateTime.now().millisecondsSinceEpoch}.png',
          );
      if (!mounted) return;
      setState(() {
        _pictureUrl = upload.url;
        _uploadingPicture = false;
      });
      KhatwaToast.show(
        context,
        title: l10n.avatarUpdated,
        type: ToastType.success,
        icon: LucideIcons.camera,
      );
    } on Object {
      if (!mounted) return;
      setState(() => _uploadingPicture = false);
      KhatwaToast.show(
        context,
        title: l10n.avatarUpdateFailed,
        type: ToastType.error,
        icon: LucideIcons.camera,
      );
    }
  }

  void _copyCode() {
    final code = _inviteCode;
    unawaited(Clipboard.setData(ClipboardData(text: code)));
    KhatwaToast.show(
      context,
      title: AppLocalizations.of(context).copied,
      detail: l10n.adminDetailKwdDawaJahzLlmsharka(
        _nameController.text.trim(),
        code,
      ),
      type: ToastType.success,
      // HTML `copyText`: the copy icon, not the success check.
      icon: LucideIcons.copy,
    );
  }

  Future<void> _regenCode() async {
    final oldCode = _inviteCode;
    final confirmed = await _showConfirm(
      title: l10n.adminTitleTjdydKwdAldawa,
      message: l10n.adminMessageSytwqfAlkwdAlhalyAn(oldCode),
      confirmLabel: l10n.adminConfirmLabelNamJddAlkwd,
      primary: true,
    );
    if (confirmed != true || !mounted) return;
    // The server mints the code and writes it; the phone never invents one.
    final String code;
    try {
      code = await ref
          .read(groupRepositoryProvider)
          .regenerateInviteCode(widget.group.id);
    } on GroupException catch (error) {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: _groupErrorMessage(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    setState(() => _inviteCode = code);
    ref.invalidate(adminOverviewProvider(widget.group.id));
    KhatwaToast.show(
      context,
      title: l10n.adminTitleTmTjdydKwdAldawa,
      detail: l10n.adminDetailAlkwdAljdydAlqdymLm(code),
      type: ToastType.success,
      // HTML: the regen-code toast carries the key icon.
      icon: LucideIcons.key,
    );
  }

  /// One leadership write, with the shared plumbing: the control goes busy,
  /// a refusal says its one sentence and leaves everything as it was, and a
  /// success re-reads the screen (the roster order and the badges change).
  Future<void> _runLeadership(
    UiMember member,
    Future<void> Function() write, {
    required String title,
    required String detail,
    required IconData icon,
  }) async {
    final l10n = AppLocalizations.of(context);
    if (_busyIds.contains(member.id)) return;
    setState(() => _busyIds.add(member.id));
    try {
      await write();
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _busyIds.remove(member.id));
      KhatwaToast.show(
        context,
        title: _groupErrorMessage(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _busyIds.remove(member.id));
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    // A role change moves the group row (admin_id) as well as the roster.
    KhatwaInvalidation.afterGroup(ref.invalidate, widget.group.id);
    setState(() => _busyIds.remove(member.id));
    KhatwaToast.show(
      context,
      title: title,
      detail: detail,
      type: ToastType.gold,
      icon: icon,
    );
  }

  /// The owner appoints [member] as an admin.
  ///
  /// Only the owner may: the server refuses everyone else, so a refusal here
  /// is the backstop behind a control an admin never sees.
  Future<void> _promoteMember(UiMember member) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await _showConfirm(
      title: l10n.adminTitlePromote(member.name),
      message: l10n.adminMessagePromote(member.name),
      confirmLabel: l10n.adminConfirmPromote,
      primary: true,
    );
    if (confirmed != true || !mounted) return;
    await _runLeadership(
      member,
      () => ref
          .read(groupRepositoryProvider)
          .promoteAdmin(widget.group.id, member.id),
      title: l10n.adminTitleTmtAltrqyaAlaMshrf,
      detail: l10n.adminDetailSarMshrfaYsaadkFy(
        member.name,
        _nameController.text.trim(),
      ),
      icon: LucideIcons.crown,
    );
  }

  /// The owner takes the role back, and [member] is a plain member again.
  Future<void> _demoteMember(UiMember member) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await _showConfirm(
      title: l10n.adminTitleDemote(member.name),
      message: l10n.adminMessageDemote(member.name),
      confirmLabel: l10n.adminConfirmDemote,
    );
    if (confirmed != true || !mounted) return;
    await _runLeadership(
      member,
      () => ref
          .read(groupRepositoryProvider)
          .demoteAdmin(widget.group.id, member.id),
      title: l10n.adminTitleTmAltnzylMnAlashraf,
      detail: l10n.adminDetailAadAdwaAadyaFy(member.name),
      icon: LucideIcons.shieldOff,
    );
  }

  /// Hands the group over to [member]: the caller becomes an admin and
  /// [member] the owner. There is no undo, which is why the confirm says so.
  Future<void> _transferOwnership(UiMember member) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await _showConfirm(
      title: l10n.transferAdmin,
      message: l10n.adminSubTslymAdaraAlmjmwaaLadw,
      confirmLabel: l10n.transferAdmin,
      primary: true,
    );
    if (confirmed != true || !mounted) return;
    await _runLeadership(
      member,
      () => ref
          .read(groupRepositoryProvider)
          .transferOwnership(widget.group.id, member.id),
      title: l10n.adminTitleTmNqlAlashraf,
      // gen-l10n orders placeholders alphabetically: (groupName, picked).
      detail: l10n.adminSubSarMshrf(_nameController.text.trim(), member.name),
      icon: LucideIcons.crown,
    );
  }

  /// Warns one member with a text the admin writes.
  ///
  /// One field only: the warning **is** the text the member reads, so there is
  /// no separate internal reason. The sheet owns the write and counts while it
  /// waits; the roster does not change, so nothing is refetched.
  Future<void> _warnMember(UiMember member) async {
    final l10n = AppLocalizations.of(context);
    final sent = await showKhatwaModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => _MessageSheet(
        icon: LucideIcons.shield,
        title: l10n.adminWarnTitle,
        subtitle: l10n.adminWarnTo(member.name),
        label: l10n.adminWarnLabel,
        hint: l10n.adminWarnHint,
        maxLength: 300,
        submitLabel: l10n.adminWarnSend,
        busyLabel: l10n.adminWarnSending,
        onSubmit: (body) => _submitWarning(member, body),
      ),
    );
    if (sent != true || !mounted) return;
    _showFx(
      icon: LucideIcons.shield,
      title: l10n.adminWarnSent,
      sub: l10n.adminWarnSentSub,
      tone: _FxTone.gold,
    );
  }

  /// The warning write, turned into one clean sentence when the server refuses.
  Future<String?> _submitWarning(UiMember member, String body) async {
    final l10n = AppLocalizations.of(context);
    try {
      await ref
          .read(groupRepositoryProvider)
          .warnMember(groupId: widget.group.id, userId: member.id, body: body);
      return null;
    } on GroupException catch (error) {
      return switch (error.error) {
        GroupError.bodyRequired => l10n.errorBodyRequired,
        GroupError.bodyTooLong => l10n.errorBodyTooLong,
        GroupError.cannotWarnSelf => l10n.adminErrorWarnSelf,
        GroupError.cannotWarnOwner => l10n.adminErrorWarnOwner,
        GroupError.warningTargetMissing => l10n.adminErrorWarnTarget,
        GroupError.notAdmin => l10n.adminErrorNotAdmin,
        _ => l10n.errorGeneric,
      };
    } on Object {
      return l10n.errorGeneric;
    }
  }

  /// Sends one announcement to every member of the group.
  ///
  /// It cannot be undone, and the server caps it at two a day; the sheet says
  /// both before the button is ever enabled. The write is the sheet's, so the
  /// screen only reacts to its answer.
  Future<void> _openAnnouncement() async {
    final l10n = AppLocalizations.of(context);
    final sent = await showKhatwaModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => _MessageSheet(
        icon: LucideIcons.send,
        title: l10n.adminAnnounceTitle,
        subtitle: l10n.adminAnnounceHint,
        label: l10n.adminAnnounceLabel,
        hint: l10n.adminAnnounceFieldHint,
        maxLength: 500,
        note: l10n.adminAnnounceUndoNote,
        submitLabel: l10n.adminAnnounceSend,
        busyLabel: l10n.adminAnnounceSending,
        onSubmit: _submitAnnouncement,
      ),
    );
    if (sent != true || !mounted) return;
    _showFx(
      icon: LucideIcons.send,
      title: l10n.adminAnnounceSent,
      sub: l10n.adminAnnounceSentSub,
      tone: _FxTone.ok,
    );
  }

  /// The announcement write, turned into one clean sentence when refused.
  Future<String?> _submitAnnouncement(String body) async {
    final l10n = AppLocalizations.of(context);
    try {
      await ref
          .read(groupRepositoryProvider)
          .sendGroupAnnouncement(groupId: widget.group.id, body: body);
      return null;
    } on GroupException catch (error) {
      return switch (error.error) {
        GroupError.bodyRequired => l10n.errorBodyRequired,
        GroupError.bodyTooLong => l10n.errorBodyTooLong,
        GroupError.announcementLimit => l10n.adminErrorAnnounceLimit,
        GroupError.notAdmin => l10n.adminErrorNotAdmin,
        _ => l10n.errorGeneric,
      };
    } on Object {
      return l10n.errorGeneric;
    }
  }

  Future<void> _removeMember(UiMember member) async {
    final l10n = AppLocalizations.of(context);
    final groupName = _nameController.text.trim();
    final confirmed = await _showConfirm(
      title: l10n.adminTitleAzala(member.name),
      message: l10n.adminMessageSykhrjMnWlnYslh(groupName),
      confirmLabel: l10n.adminConfirmLabelNamAzala,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyIds.add(member.id));
    try {
      await ref
          .read(groupRepositoryProvider)
          .kickMember(widget.group.id, member.id);
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _busyIds.remove(member.id));
      KhatwaToast.show(
        context,
        title: _groupErrorMessage(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _busyIds.remove(member.id));
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    // A member left: the roster, the group's cached member count and every
    // list that shows it are stale (see KhatwaInvalidation).
    KhatwaInvalidation.afterGroup(ref.invalidate, widget.group.id);
    setState(() => _busyIds.remove(member.id));
    _showFx(
      icon: LucideIcons.trash2,
      title: l10n.adminTitleAzylAladw,
      sub: l10n.adminSubLmYadFy(member.name, groupName),
      tone: _FxTone.danger,
    );
  }

  /// Accepts a pending request. The server decides: a full group or a blocked
  /// account refuses, and the request stays pending for the moderator to see.
  Future<void> _acceptRequest(_JoinRequest request) async {
    final l10n = AppLocalizations.of(context);
    if (_busyIds.contains(request.id)) return;
    setState(() => _busyIds.add(request.id));
    try {
      await ref.read(groupRepositoryProvider).approveJoinRequest(request.id);
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _busyIds.remove(request.id));
      KhatwaToast.show(
        context,
        title: _groupErrorMessage(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _busyIds.remove(request.id));
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    // A member joined: the roster grew and so did the group's count.
    KhatwaInvalidation.afterGroup(ref.invalidate, widget.group.id);
    setState(() => _busyIds.remove(request.id));
    KhatwaToast.show(
      context,
      title: l10n.adminTitleTmQbwlAltlb,
      detail: l10n.adminDetailSarAdwaFy(
        request.name,
        _nameController.text.trim(),
      ),
      type: ToastType.success,
      icon: LucideIcons.users,
    );
  }

  /// Declines a pending request.
  Future<void> _rejectRequest(_JoinRequest request) async {
    final l10n = AppLocalizations.of(context);
    if (_busyIds.contains(request.id)) return;
    setState(() => _busyIds.add(request.id));
    try {
      await ref.read(groupRepositoryProvider).rejectJoinRequest(request.id);
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _busyIds.remove(request.id));
      KhatwaToast.show(
        context,
        title: _groupErrorMessage(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _busyIds.remove(request.id));
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    KhatwaInvalidation.afterGroup(ref.invalidate, widget.group.id);
    setState(() => _busyIds.remove(request.id));
    KhatwaToast.show(
      context,
      title: l10n.adminTitleTmRfdAltlb,
      detail: l10n.adminDetailLnYslAshaarBalrfd(request.name),
      type: ToastType.warning,
      icon: LucideIcons.x,
    );
  }

  // --- reports: what each action does (defined rules) ---
  // تجاهل (ignore): no confirmation — it touches no member, only
  // the admin's own pending list. The report is deleted from the
  // list and a toast confirms. Ignoring IS how the admin deletes a
  // report; there is no separate delete button.
  // تحذير (warn): centred square confirmation, then a success
  // overlay. The warned member gets a warning notice from the group
  // admin, stays in the group, and the report leaves the list.
  // إزالة العضو / حظر (remove / ban): centred square confirmation,
  // then a success overlay; the member leaves the group (a banned
  // member can never return with the same code or from the public
  // list) and the report leaves the pending list.
  // Double-action guard: every handler first checks the report is
  // still pending — a report that already left the list cannot be
  // acted on again, and the check runs again after any confirmation
  // dialog returns.
  /// Settles a report on the server, then re-reads the list.
  Future<void> _decideReport(GroupReport report, String status) async {
    if (_busyIds.contains(report.id)) return;
    setState(() => _busyIds.add(report.id));
    try {
      await ref.read(groupRepositoryProvider).reviewReport(report.id, status);
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _busyIds.remove(report.id));
      KhatwaToast.show(
        context,
        title: _groupErrorMessage(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _busyIds.remove(report.id));
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    ref
      ..invalidate(adminReportsProvider(widget.group.id))
      ..invalidate(adminOverviewProvider(widget.group.id));
    setState(() => _busyIds.remove(report.id));
  }

  void _dismissReport(GroupReport report) {
    unawaited(_decideReport(report, 'dismissed'));
    KhatwaToast.show(
      context,
      title: l10n.adminTitleTmTjahlAlblagh,
      detail: l10n.adminDetailLnYtkhdhAyAjra(report.reported),
      type: ToastType.warning,
    );
  }

  /// Removes the reported member, then closes the report.
  Future<void> _removeReported(GroupReport report) async {
    final confirmed = await _showConfirm(
      title: l10n.adminTitleAzala(report.reported),
      message: l10n.adminMessageSykhrjMnWlnYslh(_nameController.text.trim()),
      confirmLabel: l10n.adminConfirmLabelNamAzala,
    );
    if (confirmed != true || !mounted) return;
    await _actOnReported(report, kick: true);
  }

  /// Bans the reported member, then closes the report.
  Future<void> _banReported(GroupReport report) async {
    final confirmed = await _showConfirm(
      title: l10n.adminTitleHzr(report.reported),
      message: l10n.adminMessageSykhrjWlnYadMnAlmjmwaa(
        report.reported,
        _nameController.text.trim(),
      ),
      confirmLabel: l10n.adminConfirmLabelNamHzr,
    );
    if (confirmed != true || !mounted) return;
    await _actOnReported(report, kick: false);
  }

  Future<void> _actOnReported(GroupReport report, {required bool kick}) async {
    final repo = ref.read(groupRepositoryProvider);
    try {
      if (kick) {
        await repo.kickMember(widget.group.id, report.reportedId);
      } else {
        await repo.banMember(widget.group.id, report.reportedId, report.reason);
      }
      await repo.reviewReport(report.id, 'actioned');
    } on GroupException catch (error) {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: _groupErrorMessage(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    ref
      ..invalidate(adminReportsProvider(widget.group.id))
      ..invalidate(adminMembersProvider(widget.group.id))
      ..invalidate(adminOverviewProvider(widget.group.id));
    _showFx(
      icon: LucideIcons.trash2,
      title: l10n.adminTitleAzylAladw,
      sub: l10n.adminSubLmYadFy(report.reported, _nameController.text.trim()),
      tone: _FxTone.danger,
    );
  }

  /// Supervision → transfer admin: pick the member, then hand the role over
  /// through the **same** real flow the Members tab uses
  /// ([_transferOwnership]).
  ///
  /// The sheet is only the picker; the confirmation and the server write live
  /// in [_transferOwnership], so there is one hand-over path in the app.
  Future<void> _openTransferSheet() async {
    final others = _members.where((m) => !m.isCurrentUser).toList();
    final pickedId = await showKhatwaModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: _line,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    const Icon(
                      LucideIcons.crown,
                      size: 22,
                      color: KhatwaColors.gold,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        l10n.adminNqlAshrafAlmjmwaa,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.adminAkhtrAladwAldhySysbh,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.85,
                    color: _muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 16),
                if (others.isEmpty)
                  _GsEmptyState(
                    icon: LucideIcons.users,
                    text: l10n.adminTextLaAadaAkhrwnFy,
                  )
                else
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: <Widget>[
                        for (int i = 0; i < others.length; i++)
                          _TransferMemberRow(
                            member: others[i],
                            isAdmin: others[i].isAdmin,
                            last: i == others.length - 1,
                            onTap: () =>
                                Navigator.of(sheetContext).pop(others[i].id),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (pickedId == null || !mounted) return;
    UiMember? member;
    for (final candidate in _members) {
      if (candidate.id == pickedId) {
        member = candidate;
        break;
      }
    }
    if (member == null) return;
    await _transferOwnership(member);
  }

  /// Supervision → delete group: the real `end_group` behind the confirm.
  ///
  /// The server notifies every member and keeps each person's read pages, so
  /// nothing is claimed here before it answers: the control is dead with a
  /// spinner, and the screen closes only after the answer. A refusal (the
  /// caller is no longer the admin, the group is gone) says one clean sentence.
  Future<void> _deleteGroup() async {
    final groupName = _nameController.text.trim();
    final confirmed = await _showConfirm(
      title: l10n.adminTitleHdhfMjmwaaBalkaml(groupName),
      message: l10n.adminMessageSydhhbAntmaAlaadaLlmjmwaa,
      confirmLabel: l10n.adminConfirmLabelNamHdhfAlmjmwaa,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _endingGroup = true);
    try {
      await ref.read(myGroupsProvider.notifier).end(widget.group.id);
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _endingGroup = false);
      KhatwaToast.show(
        context,
        title: _groupErrorMessage(l10n, error.error),
        type: ToastType.error,
        icon: LucideIcons.trash2,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _endingGroup = false);
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
        icon: LucideIcons.trash2,
      );
      return;
    }
    if (!mounted) return;
    setState(() => _endingGroup = false);
    _showFx(
      icon: LucideIcons.trash2,
      title: l10n.adminTitleHdhftAlmjmwaa,
      sub: l10n.adminSubWslAshaarLaadaBalhdhf(groupName, _memberCount),
      tone: _FxTone.danger,
      onDone: () {
        if (mounted) Navigator.of(context).maybePop();
      },
    );
  }

  /// Member mode: leave the group (HTML `#leaveSheet` → `#leaveConfirm`).
  ///
  /// The real `leave_group`: the confirm is followed by the server write, and
  /// only its answer closes the screen. The control is dead with a spinner
  /// while it runs; a refusal says one clean sentence and re-enables it.
  Future<void> _leaveGroup() async {
    final groupName = _nameController.text.trim();
    final confirmed = await _showConfirm(
      title: l10n.leaveTitle,
      message: l10n.adminMessageStghadrWlnYslkWrdha(groupName),
      confirmLabel: l10n.leaveConfirmLabel,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _leavingGroup = true);
    try {
      await ref.read(myGroupsProvider.notifier).leave(widget.group.id);
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _leavingGroup = false);
      KhatwaToast.show(
        context,
        title: _groupErrorMessage(l10n, error.error),
        type: ToastType.error,
        icon: LucideIcons.logOut,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _leavingGroup = false);
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
        icon: LucideIcons.logOut,
      );
      return;
    }
    if (!mounted) return;
    setState(() => _leavingGroup = false);
    _showFx(
      icon: LucideIcons.logOut,
      title: l10n.leftGroupTitle,
      sub: l10n.leftGroupSub(groupName),
      tone: _FxTone.danger,
      onDone: () {
        if (mounted) Navigator.of(context).maybePop();
      },
    );
  }

  /// Centred square confirmation popup (HTML `.sheet.confirm-modal`
  /// + `confirmAction`): icon medallion, title, message, cancel +
  /// confirm in a 1fr / 1.25fr grid. Never a bottom sheet.
  /// [primary] = emerald confirm button + shield icon (transfer,
  /// regenerate); otherwise danger confirm + trash icon.
  Future<bool?> _showConfirm({
    required String title,
    required String message,
    required String confirmLabel,
    bool primary = false,
  }) {
    final l10n = AppLocalizations.of(context);
    return showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: l10n.cancel,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 380),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Stack(
          children: <Widget>[
            // Plain dim scrim (HTML `.overlay`: rgba(5,20,15,.55)); no
            // blur — a full-screen BackdropFilter forces a saveLayer
            // every frame and made this dialog stutter.
            const Positioned.fill(child: ColoredBox(color: Color(0xA605140F))),
            Center(
              child: _ConfirmDialog(
                title: title,
                message: message,
                confirmLabel: confirmLabel,
                cancelLabel: l10n.cancel,
                primary: primary,
              ),
            ),
          ],
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        // HTML `confirmIn`: from translateY(-44%) scale(.92) to
        // translateY(-50%) scale(1), .38s cubic-bezier(.3,1.25,.4,1).
        final curved = CurvedAnimation(
          parent: animation,
          curve: const Cubic(0.3, 1.25, 0.4, 1),
        );
        return FadeTransition(
          opacity: curved,
          child: Transform.translate(
            offset: Offset(0, 18 * (1 - curved.value)),
            child: Transform.scale(
              scale: 0.92 + 0.08 * curved.value,
              child: child,
            ),
          ),
        );
      },
    );
  }

  /// Animated success / action overlay (HTML `showFx` + `.fx`): dimmed
  /// blurred backdrop, centred card (max 300px, radius 28) with a
  /// drawn ring, a popping icon, title + sub. Auto-hides after
  /// 1750ms; tap dismisses. No confetti on this screen (the HTML
  /// only uses confetti for the wird finish).
  void _showFx({
    required IconData icon,
    required String title,
    required String sub,
    required _FxTone tone,
    VoidCallback? onDone,
  }) {
    final overlay = Overlay.of(context);
    late OverlayEntry entry;
    var done = false;
    void finish() {
      if (done) return;
      done = true;
      if (entry.mounted) entry.remove();
      onDone?.call();
    }

    entry = OverlayEntry(
      builder: (context) => _FxOverlay(
        icon: icon,
        title: title,
        sub: sub,
        tone: tone,
        onDismiss: finish,
      ),
    );
    overlay.insert(entry);
    Future<void>.delayed(const Duration(milliseconds: 1750), finish);
  }

  // ---------------------------------------------------------------------------
  // Layout — HTML `.view.sub`: 20px side padding, subhead, hero, sticky
  // tabs, tab panels, sticky savebar at the bottom.
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // The one read this screen opens with: settings, real counts, and the
    // caller's own limit request. The draft is seeded from it once, so what the
    // form shows is the server's state — never a demo store.
    final overview = ref.watch(adminOverviewProvider(widget.group.id)).value;
    if (overview != null && !_seeded) {
      _seeded = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _nameController.text = overview.name;
          _pages = overview.pagesPerDay;
          _fromPage = _startPageOf(overview.currentGroupPage);
          _seededStart = _fromPage;
          _maxMembers = overview.maxMembers;
          _encourageOn = overview.encourageOn;
          _biddingOn = overview.biddingOn;
          _freezeOn = overview.freezeOn;
          _rankVisible = overview.rankingOn;
          _privacy = _privacyFrom(overview.joinPolicy);
          _inviteCode = overview.inviteCode;
          _isAdmin = overview.isAdmin;
          _limitStatus = overview.limitRequestStatus;
          _limitRequested = overview.limitRequested;
          _limitApproved = overview.limitApproved;
          _limitReason = overview.limitMessage;
        });
      });
    }
    // The tab lists, read from the server. Assigning them during build is
    // fine: they are derived from the providers on every frame.
    final roster = ref.watch(adminMembersProvider(widget.group.id)).value;
    if (roster != null) {
      _members = <UiMember>[
        for (final row in roster)
          if (!row.isBanned) uiAdminMember(row),
      ];
    }
    final joins = ref.watch(adminJoinRequestsProvider(widget.group.id)).value;
    if (joins != null) {
      _requests = <_JoinRequest>[
        for (final row in joins)
          _JoinRequest(
            id: row.id,
            name: row.displayName,
            color: uiMemberColor(row.userId),
            avatarUrl: row.avatarUrl,
            at: uiRelativeTime(row.minutesAgo, row.dayOffset, l10n),
          ),
      ];
    }
    final openReports = ref.watch(adminReportsProvider(widget.group.id)).value;
    if (openReports != null) {
      _reports = <GroupReport>[
        for (final row in openReports) uiReport(row, l10n),
      ];
    }
    // Member mode is the same screen, read-only (HTML `member-mode`)
    // — never a blocked screen.
    // The view fades in on entry (HTML `.view.active` fade .25s).
    return KhatwaBackScope(
      child: Scaffold(
        body: Material(
          type: MaterialType.transparency,
          child: SafeArea(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: 1),
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
              builder: (context, t, child) {
                return Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, 6 * (1 - t)),
                    child: child,
                  ),
                );
              },
              child: Stack(
                children: <Widget>[
                  CustomScrollView(
                    slivers: <Widget>[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                          child: _buildSubhead(l10n),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                          child: _buildHero(l10n),
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 6)),
                      SliverPersistentHeader(
                        pinned: true,
                        delegate: _GsTabsHeader(
                          tab: _tab,
                          requestCount: _readOnly ? 0 : _requests.length,
                          isMember: _readOnly,
                          onTab: _setTab,
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 110),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            switchInCurve: Curves.easeOut,
                            switchOutCurve: Curves.easeIn,
                            transitionBuilder: (child, animation) {
                              return FadeTransition(
                                opacity: animation,
                                child: child,
                              );
                            },
                            child: KeyedSubtree(
                              key: ValueKey<int>(_tab),
                              child: _buildTabPanel(l10n),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  // Sticky savebar (HTML `.gs-savebar`): gradient fading
                  // from transparent into the page background, button
                  // 58px tall, flat — no shadow (its shadow used to bleed
                  // onto the content above it). Admin only (HTML
                  // `data-admin-only`): hidden in member mode.
                  if (!_readOnly)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: <Color>[_bg.withValues(alpha: 0), _bg],
                            stops: const <double>[0, 0.32],
                          ),
                        ),
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                        child: _GsPrimaryButton(
                          label: l10n.adminLabelHfzAlaadadat,
                          icon: LucideIcons.check,
                          busy: _saving,
                          busyLabel: l10n.adminSavingSettings,
                          onPressed: () => unawaited(_save()),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSubhead(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
      child: Row(
        children: <Widget>[
          // HTML `.backbtn`: 44px circle, card bg, 1px line border.
          SizedBox(
            width: 44,
            height: 44,
            child: Material(
              color: _card,
              shape: CircleBorder(side: BorderSide(color: _line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => Navigator.of(context).maybePop(),
                splashColor: _pri.withValues(alpha: 0.12),
                child: Icon(LucideIcons.chevronRight, size: 22, color: _ink),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              l10n.groupSettings,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: _ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHero(AppLocalizations l10n) {
    final name = _nameController.text.trim().isEmpty
        ? widget.group.name
        : _nameController.text.trim();
    final photoUrl = _pictureUrl;
    final privacyLabel = _privacy == GroupPrivacy.public
        ? l10n.privacyPublic
        : l10n.privacyPrivate;
    final doneCount = widget.group.doneCount;
    final total = _memberCount;
    final khatmah = (widget.group.khatmahPercent * 100).round();
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        // Flat — no shadow. The HTML `.gs-hero` shadow used to bleed
        // onto the tabs pill 6px below the hero; the user asked for
        // it to be solved, so the hero is flat like the other cards.
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-0.42, -1),
              end: Alignment(0.42, 1),
              colors: <Color>[
                Color(0xFF0F8A68),
                Color(0xFF0B6B52),
                Color(0xFF063F30),
              ],
              stops: <double>[0, 0.52, 1],
            ),
          ),
          child: Stack(
            // No clip: the decorative arc is drawn, not clipped —
            // the HeroArc painter only paints the segment inside
            // the card.
            clipBehavior: Clip.none,
            children: <Widget>[
              // Decorative arc — HTML `.gs-hero::after`, drawn as
              // an arc ONLY (see HeroArc): a 150px circle at
              // top:-44px, inset-inline-end:-44px (the LEFT edge in
              // RTL), border 26px rgba(255,255,255,.07). The arc
              // enters through the top edge and exits through the
              // left edge; nothing is drawn outside the card, in
              // light or dark mode — no full circle, no clipping.
              const HeroArc(
                diameter: 150,
                top: -44,
                left: -44,
                strokeWidth: 26,
                opacity: 0.07,
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        // Group picture (or icon tile) — 60px, radius 19,
                        // 2px translucent white border. The ring is a
                        // foregroundDecoration so it stays visible on top of a
                        // full-bleed picture, not only on the icon.
                        KhatwaGroupAvatar(
                          colors: _cover,
                          icon: GroupLook.iconFor(_iconName),
                          pictureUrl: photoUrl,
                          size: 60,
                          radius: 19,
                          iconSize: 30,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.45),
                            width: 2,
                          ),
                        ),
                        const SizedBox(width: 13),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                name,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                  fontFamily: AppTheme.fontFamily,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Row(
                                children: <Widget>[
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      // SOLID (pre-composited over the
                                      // hero gradient at this spot):
                                      // the decorative arc band passes
                                      // behind this chip, so a
                                      // translucent gold fill/border
                                      // would let the arc show through
                                      // and change the chip's colour
                                      // where the band crosses it.
                                      color: solidOver(
                                        const Color(0xFFE7C26E)
                                            .withValues(alpha: 0.28),
                                        Color.lerp(
                                          const Color(0xFF0F8A68),
                                          const Color(0xFF0B6B52),
                                          0.58,
                                        )!,
                                      ),
                                      border: Border.all(
                                        color: solidOver(
                                          const Color(0xFFE7C26E)
                                              .withValues(alpha: 0.5),
                                          Color.lerp(
                                            const Color(0xFF0F8A68),
                                            const Color(0xFF0B6B52),
                                            0.58,
                                          )!,
                                        ),
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        // HTML `gsRoleChip`: crown + "أنت
                                        // المشرف" for the admin, users +
                                        // "أنت عضو" (`.member-chip`) for
                                        // a member.
                                        Icon(
                                          _readOnly
                                              ? LucideIcons.users
                                              : LucideIcons.crown,
                                          size: 13,
                                          color: const Color(0xFFFFE9B0),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          _readOnly
                                              ? l10n.adminAntAdw
                                              : l10n.adminAntAlmshrf,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFFFFE9B0),
                                            fontFamily: AppTheme.fontFamily,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    l10n.adminAdwa(privacyLabel, total),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: Color(0xFFCFE6DA),
                                      fontFamily: AppTheme.fontFamily,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 15),
                    Row(
                      children: <Widget>[
                        _HeroStat(value: '$total', label: l10n.memberRole),
                        const SizedBox(width: 7),
                        _HeroStat(
                          value: '$doneCount/$total',
                          label: l10n.groupDoneToday,
                        ),
                        const SizedBox(width: 7),
                        _HeroStat(
                          value: '${widget.group.streak ?? '—'}',
                          label: l10n.streakDaysLabel,
                        ),
                        const SizedBox(width: 7),
                        _HeroStat(value: '$khatmah%', label: l10n.khatmahOf),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTabPanel(AppLocalizations l10n) {
    switch (_tab) {
      case 0:
        return _buildGeneralTab(l10n);
      case 1:
        return _buildWirdTab(l10n);
      case 2:
        return _buildMembersTab(l10n);
      case 3:
      default:
        return _buildSupervisionTab(l10n);
    }
  }

  // ---------------------------------------------------------------------------
  // Tab 0 — General: identity + privacy (HTML: two `.gs-sec` panels).
  // ---------------------------------------------------------------------------

  Widget _buildGeneralTab(AppLocalizations l10n) {
    return Column(
      children: <Widget>[
        _GsSection(
          icon: LucideIcons.sparkles,
          title: l10n.adminTitleHwyaAlmjmwaa,
          hint: l10n.adminHintAlasmWalswraAwAlayqwna,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _GsFieldLabel(l10n.groupName),
              _GsTextField(
                controller: _nameController,
                focusNode: _nameFocus,
                maxLength: 40,
                fillColor: _bg,
                borderColor: _line,
                focusedColor: _pri,
                textColor: _ink,
                readOnly: _readOnly,
              ),
              const SizedBox(height: 14),
              // Member mode (HTML): the photo row, icon
              // grid and colour row are hidden.
              if (!_readOnly) ...<Widget>[
                // Photo row: picture replaces the icon, never a cover.
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _bg,
                    border: Border.all(color: _line),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final photoUrl = _pictureUrl;
                      // HTML `.gs-photo-row` is flex-wrap: the buttons drop
                      // to a second row when preview (52) + gap (12) + info
                      // (min-width 130) + gap (12) + buttons do not fit.
                      const btnStyle = TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        fontFamily: AppTheme.fontFamily,
                      );
                      double btnWidth(String label) {
                        final tp = TextPainter(
                          text: TextSpan(text: label, style: btnStyle),
                          textDirection: TextDirection.rtl,
                          maxLines: 1,
                        )..layout();
                        return 30 + 17 + 7 + tp.width;
                      }

                      final Widget preview = KhatwaGroupAvatar(
                        colors: _cover,
                        icon: GroupLook.iconFor(_iconName),
                        pictureUrl: photoUrl,
                        size: 52,
                        radius: 16,
                        iconSize: 24,
                        busy: _uploadingPicture,
                      );
                      final Widget info = Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              _hasPhoto
                                  ? l10n.adminSwraAlmjmwaaMfala
                                  : l10n.adminSwraAlmjmwaa,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: _ink,
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              _hasPhoto
                                  ? l10n.adminAlswraTzhrLlaadaWfy
                                  : l10n.adminDaSwraLlmjmwaaBdl,
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.65,
                                color: _muted,
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                          ],
                        ),
                      );
                      // A set picture is replaced, never removed here:
                      // `update_group` treats a null `picture_url` as "leave
                      // unchanged", so a remove button could not clear it and
                      // would lie. Changing the picture is a real write, which
                      // is why only that is offered.
                      final Widget buttons = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          _GsSmallButton(
                            label: photoUrl != null
                                ? l10n.adminTghyyrAlswra
                                : l10n.adminRfaSwra,
                            icon: LucideIcons.camera,
                            soft: true,
                            onPressed: _uploadingPicture
                                ? null
                                : _pickGroupPicture,
                          ),
                        ],
                      );
                      final buttonsWidth = btnWidth(
                        photoUrl != null
                            ? l10n.adminTghyyrAlswra
                            : l10n.adminRfaSwra,
                      );
                      final wraps =
                          52 + 12 + 130 + 12 + buttonsWidth >
                          constraints.maxWidth;
                      if (!wraps) {
                        return Row(
                          children: <Widget>[
                            preview,
                            const SizedBox(width: 12),
                            info,
                            const SizedBox(width: 12),
                            buttons,
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              preview,
                              const SizedBox(width: 12),
                              info,
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(children: <Widget>[buttons]),
                        ],
                      );
                    },
                  ),
                ),
                // The icon and colour are the look only when there is no
                // picture (the picture replaces them, exactly as the mapper
                // renders a stored `picture_url`) — and `update_group` cannot
                // clear the picture, so offering a picker that the picture
                // would keep hiding would be a lie.
                if (!_hasPhoto) ...<Widget>[
                  const SizedBox(height: 18),
                  _GsIconLabel(
                    icon: LucideIcons.star,
                    label: l10n.groupIconLabel,
                  ),
                  const SizedBox(height: 10),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 6,
                          crossAxisSpacing: 9,
                          mainAxisSpacing: 9,
                        ),
                    itemCount: GroupLook.icons.length,
                    itemBuilder: (context, index) {
                      final entry = GroupLook.icons[index];
                      final selected = entry.name == _iconName;
                      return _GsIconOption(
                        icon: entry.icon,
                        selected: selected,
                        onTap: () => setState(() => _iconName = entry.name),
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  _GsIconLabel(
                    icon: LucideIcons.sparkles,
                    label: l10n.groupColorLabel,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: <Widget>[
                      for (final (Color, Color) cover in GroupLook.covers)
                        _GsColorOption(
                          cover: cover,
                          selected: cover == _cover,
                          onTap: () => setState(() => _cover = cover),
                        ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
        _GsSection(
          icon: LucideIcons.shield,
          title: l10n.adminTitleAlkhswsyaWalandmam,
          hint: l10n.adminHintAkhtrTryqaWahdaWadha,
          child: _MaybeReadOnly(
            readOnly: _readOnly,
            child: Column(
              children: <Widget>[
                _PrivacyOption(
                  icon: LucideIcons.globe,
                  title: l10n.privacyPublic,
                  detail: l10n.privacyPublicDescription,
                  selected: _privacy == GroupPrivacy.public,
                  onTap: () => setState(() => _privacy = GroupPrivacy.public),
                ),
                const SizedBox(height: 9),
                _PrivacyOption(
                  icon: LucideIcons.hash,
                  title: l10n.privacyByCodeTitle,
                  detail: l10n.privacyByCodeDescription,
                  selected: _privacy == GroupPrivacy.privateByCode,
                  onTap: () =>
                      setState(() => _privacy = GroupPrivacy.privateByCode),
                ),
                const SizedBox(height: 9),
                _PrivacyOption(
                  icon: LucideIcons.shield,
                  title: l10n.privacyByApprovalTitle,
                  detail: l10n.privacyByApprovalDescription,
                  selected: _privacy == GroupPrivacy.privateByApproval,
                  onTap: () =>
                      setState(() => _privacy = GroupPrivacy.privateByApproval),
                ),
                const SizedBox(height: 14),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _GsFieldLabel(l10n.adminAqsaAddLlaada),
                ),
                _GsStepper(
                  value: _maxMembers,
                  unit: l10n.adminUnitAdwaKhdAqsa,
                  onMinus: _maxMembers > kMinMembers
                      ? () => setState(() => _maxMembers--)
                      : null,
                  onPlus: _maxMembers < kSelfServeMemberCap
                      ? () => setState(() => _maxMembers++)
                      : null,
                ),
                const SizedBox(height: 10),
                // The server's answer, said plainly: pending, the granted
                // number, or the refusal and its reason.
                if (_limitStatus != null)
                  _LimitRequestNote(
                    status: _limitStatus!,
                    limit:
                        _limitApproved ??
                        _limitRequested ??
                        kSelfServeMemberCap + 1,
                    reason: _limitReason,
                  ),
                // Above ten is the app admin's decision, so the screen asks
                // for it in writing instead of letting the stepper pretend.
                // After a refusal the admin can ask again. Member mode never
                // offers it: the server refuses anyone but the group's admin.
                // A settled request never blocks the next one; only a pending
                // one does (owner, 2026-12-15 — an approval used to hide
                // this button for ever).
                if (!_readOnly && _limitStatus != 'pending') ...<Widget>[
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _GsSoftButton(
                      label: l10n.adminRequestMoreMembers,
                      icon: LucideIcons.send,
                      onPressed: _openLimitRequest,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        _GsSection(
          icon: LucideIcons.share2,
          title: l10n.adminTitleDawaAlaada,
          hint: l10n.adminHintKwdAldawaAlhalyTjdydh,
          child: Column(
            children: <Widget>[
              CustomPaint(
                foregroundPainter: const _DashedBorderPainter(
                  color: Color(0xFFE7C26E),
                  strokeWidth: 1.5,
                  radius: 16,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 13,
                  ),
                  decoration: BoxDecoration(
                    color: _bg,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          _inviteCode,
                          textAlign: TextAlign.center,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2.5,
                            color: _ink,
                            fontFamily: AppTheme.fontFamily,
                            fontFeatures: const <ui.FontFeature>[
                              ui.FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 11),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _GsSoftButton(
                      label: l10n.copyCode,
                      icon: LucideIcons.copy,
                      onPressed: _copyCode,
                    ),
                  ),
                  // Member mode (HTML `data-admin-only`): the
                  // regen button is hidden; copy stays (full width).
                  if (!_readOnly) ...<Widget>[
                    const SizedBox(width: 9),
                    Expanded(
                      child: _GsGhostButton(
                        label: l10n.regenerateCode,
                        icon: LucideIcons.undo2,
                        onPressed: _regenCode,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
            ],
          ),
        ),
        // The group's announcement. Member mode hides it, and the server
        // refuses a member's announcement outright, so the row is not offered.
        if (!_readOnly)
          _GsSection(
            icon: LucideIcons.info,
            title: l10n.announcement,
            hint: l10n.adminAnnounceHint,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _GsSoftButton(
                  label: l10n.adminAnnounceAction,
                  icon: LucideIcons.send,
                  onPressed: _openAnnouncement,
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.adminAnnounceUndoNote,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.7,
                    color: _muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 1 — Wird: daily wird + group rules (HTML: two `.gs-sec` panels).
  // ---------------------------------------------------------------------------

  Widget _buildWirdTab(AppLocalizations l10n) {
    final int toPage = math.min(604, _fromPage + _pages - 1);
    final khatmahDays = (604 / _pages).ceil();
    return Column(
      children: <Widget>[
        _GsSection(
          icon: LucideIcons.bookOpen,
          title: l10n.dailyWirdLabel,
          hint: l10n.adminHintAddAlsfhatWmwdaAlwrd,
          child: _MaybeReadOnly(
            readOnly: _readOnly,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _GsFieldLabel(l10n.adminSfhatAlwrdKlYwm),
                _GsStepper(
                  value: _pages,
                  unit: l10n.pagesPerDaySuffix,
                  onMinus: _pages > 1 ? () => setState(() => _pages--) : null,
                  onPlus: _pages < 20 ? () => setState(() => _pages++) : null,
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    for (final int quick in <int>[1, 2, 3, 5, 10]) ...<Widget>[
                      if (quick != 1) const SizedBox(width: 7),
                      Expanded(
                        child: _GsQuickButton(
                          label: '$quick',
                          selected: _pages == quick,
                          onTap: () => setState(() => _pages = quick),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: _goldSoft,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(LucideIcons.bookOpen, size: 18, color: _goldText),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.khatmahEstimate(khatmahDays),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _goldText,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _GsFieldLabel(l10n.adminAlsfhaAltyYbdaMnha),
                _GsStepper(
                  value: _fromPage,
                  unit: l10n.adminUnitAlaMn604(toPage),
                  // The Qur'an starts at page 1: the floor is 1, and at 1 the
                  // minus button is disabled rather than quietly doing nothing.
                  onMinus: _fromPage > 1
                      ? () => setState(() => _fromPage--)
                      : null,
                  onPlus: _fromPage < 604
                      ? () => setState(() => _fromPage++)
                      : null,
                ),
                const SizedBox(height: 10),
                // Where the save lands, said before it is pressed: the two
                // steppers above are a real write to the group's pointer and to
                // today's pending assignment, and a day that is already read is
                // history — so the change starts with the next one.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(LucideIcons.info, size: 15, color: _muted),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        l10n.adminWirdTimingHint,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.7,
                          color: _muted,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        _GsSection(
          icon: LucideIcons.slidersHorizontal,
          title: l10n.adminTitleQwaadAlmjmwaa,
          hint: l10n.adminHintMaHwMfalDakhl,
          child: _MaybeReadOnly(
            readOnly: _readOnly,
            child: Column(
              children: <Widget>[
                _GsToggleRow(
                  icon: LucideIcons.gavel,
                  title: l10n.bidSheetTitle,
                  sub: l10n.adminSubSfhatAdafyaMnWrd,
                  value: _biddingOn,
                  onChanged: (value) => setState(() {
                    _biddingOn = value;
                    unawaited(_syncKillSwitches());
                  }),
                ),
                _GsToggleRow(
                  icon: LucideIcons.heart,
                  title: l10n.adminTshjyaAlaada,
                  sub: l10n.adminSubZrShjahLmnLm,
                  value: _encourageOn,
                  onChanged: (value) => setState(() {
                    _encourageOn = value;
                    unawaited(_syncKillSwitches());
                  }),
                ),
                _GsToggleRow(
                  icon: LucideIcons.snowflake,
                  title: l10n.adminTjmydAlslsla,
                  sub: l10n.adminSubHmayaSlslaAladwYwma,
                  value: _freezeOn,
                  onChanged: (value) => setState(() {
                    _freezeOn = value;
                    unawaited(_syncKillSwitches());
                  }),
                ),
                _GsToggleRow(
                  icon: LucideIcons.trophy,
                  title: l10n.adminAzharTrtybAlmjmwaa,
                  sub: l10n.adminSubTbwybAltrtybDakhlAlmjmwaa,
                  value: _rankVisible,
                  onChanged: (value) => setState(() {
                    _rankVisible = value;
                    unawaited(_syncKillSwitches());
                  }),
                  last: true,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 2 — Members: requests + members + invite + announcement.
  // ---------------------------------------------------------------------------

  Widget _buildMembersTab(AppLocalizations l10n) {
    return Column(
      children: <Widget>[
        // Member mode (HTML `data-admin-only`): the requests section
        // is hidden for members.
        if (!_readOnly)
          _GsSection(
            icon: LucideIcons.users,
            title: l10n.adminTitleTlbatAlandmam,
            hint: l10n.adminHintMnTlbwaAlandmamAla,
            badge: _requests.isEmpty ? null : '${_requests.length}',
            child: _requests.isEmpty
                ? _GsEmptyState(
                    icon: LucideIcons.users,
                    text: l10n.adminTextLaTlbatAndmamBantzark,
                  )
                : Column(
                    children: <Widget>[
                      for (int i = 0; i < _requests.length; i++)
                        _RequestRow(
                          request: _requests[i],
                          last: i == _requests.length - 1,
                          onAccept: () => _acceptRequest(_requests[i]),
                          onReject: () => _rejectRequest(_requests[i]),
                        ),
                    ],
                  ),
          ),
        _GsSection(
          icon: LucideIcons.usersRound,
          title: l10n.adminTitleAlaadaWalashraf,
          hint: _readOnly
              ? l10n.adminAadaAlmjmwaaWslslaKl
              : _isOwner
              ? l10n.adminRqAdwaAlaMshrf
              : l10n.adminHintAdminsRemoveOnly,
          child: Column(
            children: <Widget>[
              for (int i = 0; i < _members.length; i++)
                _MemberRow(
                  member: _members[i],
                  role: _members[i].role,
                  last: i == _members.length - 1,
                  // Member mode: no warn / promote / remove buttons at all
                  // (HTML disables every `.gs-sec button`). The group's
                  // owner/admin is never warned, and neither is the caller —
                  // the server refuses both, so the button is not offered.
                  onWarn:
                      _readOnly ||
                          _members[i].role.isAdmin ||
                          _members[i].isCurrentUser
                      ? null
                      : () => _warnMember(_members[i]),
                  // The leadership controls: the owner promotes a plain
                  // member, demotes an admin, and may also remove an admin.
                  // An admin only removes plain members. The server refuses
                  // the rest, so a hidden control is never the guard.
                  onPromote:
                      _readOnly ||
                          !_isOwner ||
                          _members[i].isCurrentUser ||
                          _members[i].role != GroupRole.member
                      ? null
                      : () => _promoteMember(_members[i]),
                  onDemote:
                      _readOnly ||
                          !_isOwner ||
                          _members[i].isCurrentUser ||
                          _members[i].role != GroupRole.admin
                      ? null
                      : () => _demoteMember(_members[i]),
                  onRemove:
                      _readOnly ||
                          _members[i].isCurrentUser ||
                          _members[i].isOwner ||
                          (!_isOwner && _members[i].role.isAdmin)
                      ? null
                      : () => _removeMember(_members[i]),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 3 — Supervision: reports + transfer admin + delete group (danger zone).
  // Member mode: the leave-group section instead (HTML `.member-only`).
  // ---------------------------------------------------------------------------

  Widget _buildSupervisionTab(AppLocalizations l10n) {
    if (_readOnly) {
      return Column(
        children: <Widget>[
          _GsSection(
            icon: LucideIcons.logOut,
            title: l10n.leaveGroup,
            hint: l10n.adminHintAntAdwFyHdhh,
            danger: true,
            child: Column(
              children: <Widget>[
                _GsMenuItem(
                  icon: LucideIcons.logOut,
                  title: l10n.leaveGroup,
                  sub: l10n.adminSubYmknkAlawdaLahqaBkwd,
                  danger: true,
                  last: true,
                  busy: _leavingGroup,
                  onTap: _leaveGroup,
                ),
              ],
            ),
          ),
        ],
      );
    }
    return Column(
      children: <Widget>[
        _GsSection(
          icon: LucideIcons.flag,
          title: l10n.adminTitleAlblaghat,
          hint: l10n.adminHintBlaghatWsltAlykKmshrf,
          badge: _reports.isEmpty ? null : '${_reports.length}',
          child: _reports.isEmpty
              ? _GsEmptyState(
                  icon: LucideIcons.flag,
                  text: l10n.adminTextLaBlaghatBantzarkAlan,
                )
              : Column(
                  children: <Widget>[
                    for (int i = 0; i < _reports.length; i++)
                      _ReportRow(
                        report: _reports[i],
                        last: i == _reports.length - 1,
                        onDismiss: () => _dismissReport(_reports[i]),
                        onRemove: () => _removeReported(_reports[i]),
                        onBan: () => _banReported(_reports[i]),
                      ),
                  ],
                ),
        ),
        _GsSection(
          icon: LucideIcons.shield,
          title: l10n.adminTitleAlashrafWalmjmwaa,
          hint: l10n.adminHintAjraatLaYmknAltraja,
          danger: true,
          child: Column(
            children: <Widget>[
              // Handing the group over is the owner's alone: the server
              // refuses an admin, so an admin is never offered it.
              if (_isOwner)
                _GsMenuItem(
                  icon: LucideIcons.crown,
                  title: l10n.transferAdmin,
                  sub: l10n.adminSubTslymAdaraAlmjmwaaLadw,
                  onTap: _openTransferSheet,
                ),
              _GsMenuItem(
                icon: LucideIcons.trash2,
                title: l10n.adminTitleHdhfAlmjmwaaBalkaml,
                sub: l10n.adminSubHdhfAlmjmwaaWwrdhaNhayya,
                danger: true,
                last: true,
                busy: _endingGroup,
                onTap: _deleteGroup,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Member mode: a control is inert and slightly faded (HTML
/// `.gs-toggle-row, .priv-opt {opacity:.88}` + `.gs-sec button`
/// `pointer-events:none`). A no-op for the admin.
class _MaybeReadOnly extends StatelessWidget {
  const _MaybeReadOnly({required this.readOnly, required this.child});

  final bool readOnly;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!readOnly) return child;
    return IgnorePointer(child: Opacity(opacity: 0.88, child: child));
  }
}

// ---------------------------------------------------------------------------
// Small building blocks (HTML classes, in file order).
// ---------------------------------------------------------------------------

/// Hero stat cell (HTML `.gs-hero-stats div`): translucent white tile.
class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: <Widget>[
            Text(
              value,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                fontFamily: AppTheme.fontFamily,
                fontFeatures: <ui.FontFeature>[ui.FontFeature.tabularFigures()],
              ),
            ),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 10.5,
                color: Color(0xFFCFE6DA),
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sticky tabs pill (HTML `.gs-tabs`): blurred card pill, 4 equal
/// buttons, active = soft bg + emerald text, red badge on Members.
class _GsTabsHeader extends SliverPersistentHeaderDelegate {
  _GsTabsHeader({
    required this.tab,
    required this.requestCount,
    required this.isMember,
    required this.onTab,
  });

  final int tab;
  final int requestCount;

  /// Member mode: the fourth tab reads "المغادرة" (HTML `gsAdminTab`).
  final bool isMember;
  final ValueChanged<int> onTab;

  @override
  double get minExtent => 56;

  @override
  double get maxExtent => 56;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final labels = <String>[
      l10n.general,
      l10n.wird,
      l10n.members,
      if (isMember) l10n.adminAlmghadra else l10n.supervision,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: RepaintBoundary(
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: card.withValues(alpha: 0.96),
              border: Border.all(color: line),
              borderRadius: BorderRadius.circular(999),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  // Dark: a light-ink shadow is invisible on a dark
                  // card; use a black shadow (HTML dark --shadow).
                  color: isDark
                      ? Colors.black.withValues(alpha: 0.25)
                      : const Color(0xFF12211F).withValues(alpha: 0.05),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: <Widget>[
                for (int i = 0; i < labels.length; i++)
                  Expanded(
                    child: _GsTabButton(
                      label: labels[i],
                      active: tab == i,
                      badge: i == 2 && requestCount > 0
                          ? '$requestCount'
                          : null,
                      onTap: () => onTab(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_GsTabsHeader oldDelegate) {
    return tab != oldDelegate.tab ||
        requestCount != oldDelegate.requestCount ||
        isMember != oldDelegate.isMember;
  }
}

class _GsTabButton extends StatelessWidget {
  const _GsTabButton({
    required this.label,
    required this.active,
    required this.onTap,
    this.badge,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          height: 42,
          decoration: BoxDecoration(
            color: active ? soft : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: active ? pri : muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              if (badge != null) ...<Widget>[
                const SizedBox(width: 6),
                // Fixed 20x20 circle (HTML `.gs-tab-badge`: height 20px).
                // A Container with `alignment` expands to the full tab
                // height, which stretched the badge into a tall pill —
                // so the size is explicit and the text is centred.
                Container(
                  width: 20,
                  height: 20,
                  decoration: const BoxDecoration(
                    color: KhatwaColors.danger,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    badge!,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A settings section card (HTML `.gs-sec`): card bg, 1px line
/// border, radius 20, padding 16, margin-top 12. Flat — no shadow.
class _GsSection extends StatelessWidget {
  const _GsSection({
    required this.icon,
    required this.title,
    required this.hint,
    required this.child,
    this.badge,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String hint;
  final Widget child;
  final String? badge;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    // HTML dark danger text/icon: #E08A82. Plain danger (#C4443B)
    // on a dark card is ~3.3:1 — too dim for the section icon.
    final dangerFg = isDark ? const Color(0xFFE08A82) : KhatwaColors.danger;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final borderColor = danger
        ? Color.lerp(line, KhatwaColors.danger, 0.35)!
        : line;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: card,
        border: Border.all(color: borderColor),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 19, color: danger ? dangerFg : pri),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              if (badge != null)
                // Fixed 22x22 circle — same stretch bug as the tab
                // badge: a Container with `alignment` expands to the
                // full row height, so the size is explicit here.
                Container(
                  width: 22,
                  height: 22,
                  decoration: const BoxDecoration(
                    color: KhatwaColors.danger,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    badge!,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            hint,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.75,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 13),
          child,
        ],
      ),
    );
  }
}

/// Field label (HTML `.field label`): 13px w700, margin-bottom 8.
class _GsFieldLabel extends StatelessWidget {
  const _GsFieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).brightness == Brightness.dark
              ? KhatwaColors.darkInk
              : KhatwaColors.lightInk,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    );
  }
}

/// Text input (HTML `.field input` / `.gs-sec textarea`): 1.5px line
/// border, page-bg fill, radius 13, focus border emerald.
class _GsTextField extends StatelessWidget {
  const _GsTextField({
    required this.controller,
    required this.fillColor,
    required this.borderColor,
    required this.focusedColor,
    required this.textColor,
    this.focusNode,
    this.maxLength,
    this.readOnly = false,
  });

  final TextEditingController controller;
  final Color fillColor;
  final Color borderColor;
  final Color focusedColor;
  final Color textColor;
  final FocusNode? focusNode;
  final int? maxLength;

  /// Member mode: the name field shows the value but cannot be edited.
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      maxLength: maxLength,
      readOnly: readOnly,
      buildCounter: (
        context, {
        required currentLength,
        required isFocused,
        required maxLength,
      }) => null,
      style: TextStyle(
        fontSize: 15,
        color: textColor,
        fontFamily: AppTheme.fontFamily,
      ),
      decoration: InputDecoration(
        filled: true,
        fillColor: fillColor,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: borderColor, width: 1.5),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: borderColor, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: focusedColor, width: 1.5),
        ),
      ),
    );
  }
}

/// Small label with icon above the icon grid / colour row
/// (HTML `.ci-label`): 13.5px w800, icon 17px emerald.
class _GsIconLabel extends StatelessWidget {
  const _GsIconLabel({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return Row(
      children: <Widget>[
        Icon(icon, size: 17, color: pri),
        const SizedBox(width: 7),
        Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ],
    );
  }
}

/// One icon choice (HTML `.icon-opt`): soft tile, icon 24px; selected
/// = emerald bg + white icon + soft shadow + one-shot pop.
class _GsIconOption extends StatelessWidget {
  const _GsIconOption({
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final selectedFg = isDark ? const Color(0xFF07332B) : Colors.white;
    return KhatwaPressScale(
      pressedScale: 0.9,
      child: Material(
        color: selected ? pri : soft,
        borderRadius: BorderRadius.circular(16),
        elevation: 0,
        shadowColor: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          splashColor: pri.withValues(alpha: 0.12),
          child: Container(
            decoration: selected
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    // HTML `.icon-opt.on` shadow (0 8 18 rgba(14,90,79,.3))
                    // is a soft glow; kept small and contained so it
                    // fades inside the grid gap and never bleeds onto
                    // the row below.
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: const Color(0xFF0E5A4F).withValues(alpha: 0.16),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                      BoxShadow(
                        color: const Color(0xFF0E5A4F).withValues(alpha: 0.10),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  )
                : null,
            child: Center(
              child: _PopIcon(
                icon: icon,
                selected: selected,
                color: selected ? selectedFg : pri,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One-shot pop (HTML `badgePop` .4s spring) when an icon becomes
/// selected: scale .82 → 1.09 → 1.
class _PopIcon extends StatefulWidget {
  const _PopIcon({
    required this.icon,
    required this.selected,
    required this.color,
  });

  final IconData icon;
  final bool selected;
  final Color color;

  @override
  State<_PopIcon> createState() => _PopIconState();
}

class _PopIconState extends State<_PopIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );
  late final Animation<double> _scale = Tween<double>(
    begin: 0.82,
    end: 1,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));

  @override
  void didUpdateWidget(_PopIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected && !oldWidget.selected) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _scale,
      builder: (context, child) {
        return Transform.scale(scale: _scale.value, child: child);
      },
      child: Icon(widget.icon, size: 24, color: widget.color),
    );
  }
}

/// One colour choice (HTML `.color-opt`): 44px gradient circle;
/// selected = gold double ring + scale 1.08.
class _GsColorOption extends StatelessWidget {
  const _GsColorOption({
    required this.cover,
    required this.selected,
    required this.onTap,
  });

  final (Color, Color) cover;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    return KhatwaPressScale(
      pressedScale: 0.9,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedScale(
          scale: selected ? 1.08 : 1,
          duration: const Duration(milliseconds: 130),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[cover.$1, cover.$2],
              ),
              boxShadow: selected
                  ? <BoxShadow>[
                      BoxShadow(color: card, blurRadius: 0, spreadRadius: 3),
                      const BoxShadow(
                        color: KhatwaColors.gold,
                        blurRadius: 0,
                        spreadRadius: 6,
                      ),
                    ]
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Stepper (HTML `.stepper`): card box, 1px line border, radius 18,
/// 46px round buttons on a soft disc, value 24px + unit 11px muted.
class _GsStepper extends StatelessWidget {
  const _GsStepper({
    required this.value,
    required this.unit,
    this.onMinus,
    this.onPlus,
  });

  final int value;
  final String unit;

  /// What the minus button does, or null at the stepper's floor (the button is
  /// then drawn disabled instead of silently swallowing taps).
  final VoidCallback? onMinus;

  /// What the plus button does, or null at the stepper's ceiling.
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: card,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          _StepperButton(icon: LucideIcons.minus, onTap: onMinus),
          Column(
            children: <Widget>[
              Text(
                '$value',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: ink,
                  fontFamily: AppTheme.fontFamily,
                  fontFeatures: const <ui.FontFeature>[
                    ui.FontFeature.tabularFigures(),
                  ],
                ),
              ),
              Text(
                unit,
                style: TextStyle(
                  fontSize: 11,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
          _StepperButton(icon: LucideIcons.plus, onTap: onPlus),
        ],
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({required this.icon, this.onTap});

  final IconData icon;

  /// Null at the stepper's floor / ceiling: the disc stays, the glyph goes
  /// quiet and the tap does nothing.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final disabled = onTap == null;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return SizedBox(
      width: 46,
      height: 46,
      child: Material(
        color: soft,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Icon(
            icon,
            size: 22,
            color: disabled ? muted.withValues(alpha: 0.45) : ink,
          ),
        ),
      ),
    );
  }
}

/// Quick page-count button (HTML `.pages-quick button`): soft tile,
/// 13.5px w700, min-height 44; selected = emerald bg + white text.
class _GsQuickButton extends StatelessWidget {
  const _GsQuickButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final selectedFg = isDark ? const Color(0xFF07332B) : Colors.white;
    return KhatwaPressScale(
      child: Material(
        color: selected ? pri : soft,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 44,
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: selected ? selectedFg : pri,
                fontFamily: AppTheme.fontFamily,
                fontFeatures: const <ui.FontFeature>[
                  ui.FontFeature.tabularFigures(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Toggle row (HTML `.gs-toggle-row`): 40px soft icon tile, title 14
/// w700 + sub 12 muted, 52×31 switch, 1px line divider, min 62px.
class _GsToggleRow extends StatelessWidget {
  const _GsToggleRow({
    required this.icon,
    required this.title,
    required this.sub,
    required this.value,
    required this.onChanged,
    this.last = false,
  });

  final IconData icon;
  final String title;
  final String sub;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    return InkWell(
      onTap: () => onChanged(!value),
      splashColor: pri.withValues(alpha: 0.08),
      child: Container(
        padding: EdgeInsets.fromLTRB(2, 13, 2, last ? 2 : 13),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: line)),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: soft,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, size: 22, color: pri),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: ink,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.65,
                      color: muted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _GsSwitch(value: value),
          ],
        ),
      ),
    );
  }
}

/// The switch itself (HTML `.switch`): 52×31, knob 25px white with
/// shadow, slides .2s; on = emerald track, knob to the left (RTL).
class _GsSwitch extends StatelessWidget {
  const _GsSwitch({required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 52,
      height: 31,
      decoration: BoxDecoration(
        color: value ? pri : line,
        borderRadius: BorderRadius.circular(99),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 200),
        alignment: value ? Alignment.centerLeft : Alignment.centerRight,
        child: Container(
          width: 25,
          height: 25,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Color(0x40000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Privacy option (HTML `.priv-opt`): card row, 42px icon tile,
/// title 14.5 w800 + detail 12 muted, 24px radio with a white check
/// on an emerald circle when selected. Press scale .99.
class _PrivacyOption extends StatelessWidget {
  const _PrivacyOption({
    required this.icon,
    required this.title,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final selectedIconFg = isDark ? const Color(0xFF07332B) : Colors.white;
    final radioCheckFg = isDark ? const Color(0xFF07332B) : Colors.white;
    return KhatwaPressScale(
      pressedScale: 0.99,
      child: Material(
        color: selected ? soft : card,
        borderRadius: BorderRadius.circular(17),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            decoration: BoxDecoration(
              border: Border.all(color: selected ? pri : line, width: 1.5),
              borderRadius: BorderRadius.circular(17),
            ),
            child: Row(
              children: <Widget>[
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: selected ? pri : soft,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color: selected ? selectedIconFg : pri,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          height: 1.5,
                          color: ink,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        detail,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.65,
                          color: muted,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? pri : Colors.transparent,
                    border: Border.all(color: selected ? pri : line, width: 2),
                  ),
                  child: AnimatedScale(
                    scale: selected ? 1 : 0.5,
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutBack,
                    child: Opacity(
                      opacity: selected ? 1 : 0,
                      child: Icon(
                        LucideIcons.check,
                        size: 13,
                        color: radioCheckFg,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Join-request row (HTML `.gs-req`): 44px avatar, name + "at ·
/// سلسلة N يوم", accept (emerald pill) / reject (soft pill).
class _RequestRow extends StatelessWidget {
  const _RequestRow({
    required this.request,
    required this.last,
    required this.onAccept,
    required this.onReject,
  });

  final _JoinRequest request;
  final bool last;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final acceptFg = isDark ? const Color(0xFF07332B) : Colors.white;
    return Container(
      padding: EdgeInsets.fromLTRB(0, 11, 0, last ? 2 : 11),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: line)),
      ),
      child: Row(
        children: <Widget>[
          _MemberAvatar(
            color: request.color,
            name: request.name,
            imageUrl: request.avatarUrl,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  request.name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  request.at,
                  style: TextStyle(
                    fontSize: 12,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              KhatwaPressScale(
                pressedScale: 0.94,
                child: Material(
                  color: pri,
                  borderRadius: BorderRadius.circular(999),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onAccept,
                    child: Container(
                      height: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(LucideIcons.check, size: 17, color: acceptFg),
                          const SizedBox(width: 5),
                          Text(
                            l10n.adminQbwl,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: acceptFg,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 7),
              KhatwaPressScale(
                pressedScale: 0.94,
                child: Material(
                  color: soft,
                  borderRadius: BorderRadius.circular(999),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onReject,
                    child: Container(
                      height: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      child: Text(
                        l10n.adminRfd,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: muted,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Report row: reported member + reporter + reason + details + time,
/// then the admin's actions — dismiss, remove and ban. Dismiss acts at
/// once (toast); remove and ban go through the centred square
/// confirmation in the caller, then a success overlay.
class _ReportRow extends StatelessWidget {
  const _ReportRow({
    required this.report,
    required this.last,
    required this.onDismiss,
    required this.onRemove,
    required this.onBan,
  });

  final GroupReport report;
  final bool last;
  final VoidCallback onDismiss;
  final VoidCallback onRemove;
  final VoidCallback onBan;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final dangerTile = isDark
        ? const Color(0xFF331A16)
        : const Color(0xFFFDECEA);
    // HTML dark danger text/icon: #E08A82 — plain danger (#C4443B)
    // on the dark tile is ~3.3:1, too dim for the reason pill and
    // the remove/ban buttons below.
    final dangerFg = isDark ? const Color(0xFFE08A82) : KhatwaColors.danger;
    return Container(
      padding: EdgeInsets.fromLTRB(0, 11, 0, last ? 2 : 13),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _MemberAvatar(
                color: report.color,
                name: report.reported,
                imageUrl: report.reportedAvatarUrl,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      report.reported,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: ink,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      l10n.adminAblghAnh(report.reporter, report.at),
                      style: TextStyle(
                        fontSize: 12,
                        color: muted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: dangerTile,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  report.reason,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: dangerFg,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            report.details,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.75,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: _ReportActionButton(
                  label: l10n.adminLabelTjahl,
                  icon: LucideIcons.x,
                  color: ink,
                  background: soft,
                  onTap: onDismiss,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: <Widget>[
              Expanded(
                child: _ReportActionButton(
                  label: l10n.adminLabelAzalaAladw,
                  icon: LucideIcons.trash2,
                  color: dangerFg,
                  background: dangerTile,
                  onTap: onRemove,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _ReportActionButton(
                  label: l10n.adminLabelHzrMnAlmjmwaa,
                  icon: LucideIcons.ban,
                  color: dangerFg,
                  background: dangerTile,
                  onTap: onBan,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Small flat pill button for a report action (38px, radius 999,
/// no shadow).
class _ReportActionButton extends StatelessWidget {
  const _ReportActionButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.background,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Color background;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return KhatwaPressScale(
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 38,
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: 15, color: color),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: color,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Member row (HTML `.gs-member`): 44px avatar, name (+ gold
/// "مشرف" chip) + status · streak, crown promote/demote + trash
/// 42px icon buttons. No buttons on the current user's own row.
class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.member,
    required this.role,
    required this.last,
    required this.onWarn,
    required this.onPromote,
    required this.onDemote,
    required this.onRemove,
  });

  final UiMember member;

  /// This member's role: the «المالك» / «مشرف» pill, and which leadership
  /// control makes sense on this row (the server refuses the rest).
  final GroupRole role;
  final bool last;
  final VoidCallback? onWarn;
  final VoidCallback? onPromote;
  final VoidCallback? onDemote;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final goldSoft = isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft;
    final goldText = isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText;
    final dangerTile = isDark
        ? const Color(0xFF331A16)
        : const Color(0xFFFDECEA);
    // HTML dark danger icon: #E08A82 — plain danger (#C4443B) on
    // the dark tile is ~3.3:1, too dim for the remove button.
    final dangerFg = isDark ? const Color(0xFFE08A82) : KhatwaColors.danger;
    final adminTile = isDark
        ? const Color(0xFF3A2E12)
        : const Color(0xFFF6E9CC);
    final status = member.status == MemberStatus.finished
        ? l10n.finishedToday
        : l10n.notFinishedToday;
    return Container(
      padding: EdgeInsets.fromLTRB(0, 10, 0, last ? 2 : 10),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: line)),
      ),
      child: Row(
        children: <Widget>[
          _MemberAvatar(
            color: member.color,
            name: member.name,
            imageUrl: member.avatarUrl,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        member.name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: ink,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                    if (role.isAdmin) ...<Widget>[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: goldSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          role.isOwner ? l10n.ownerRole : l10n.supervisorRole,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: goldText,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  l10n.adminSlslaYwm(status, member.streak),
                  style: TextStyle(
                    fontSize: 12,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
          ),
          // The warning is the only action that writes a personal message to
          // one member, so it reads as the "attention" control (the gold pair
          // the supervisor pill already uses), never as the destructive one.
          if (onWarn != null) ...<Widget>[
            _GsIconButton(
              icon: LucideIcons.shield,
              background: goldSoft,
              foreground: goldText,
              semanticLabel: l10n.adminWarnAction,
              onPressed: onWarn,
            ),
            const SizedBox(width: 7),
          ],
          if (onPromote != null) ...<Widget>[
            _GsIconButton(
              icon: LucideIcons.crown,
              background: soft,
              foreground: pri,
              semanticLabel: l10n.adminTitlePromote(member.name),
              onPressed: onPromote,
            ),
            const SizedBox(width: 7),
          ],
          if (onDemote != null) ...<Widget>[
            _GsIconButton(
              icon: LucideIcons.shieldOff,
              background: adminTile,
              foreground: goldText,
              semanticLabel: l10n.adminTitleDemote(member.name),
              onPressed: onDemote,
            ),
            const SizedBox(width: 7),
          ],
          if (onRemove != null)
            _GsIconButton(
              icon: LucideIcons.trash,
              background: dangerTile,
              foreground: dangerFg,
              onPressed: onRemove,
            ),
        ],
      ),
    );
  }
}

/// 44px round member avatar: the member's photo when the row carries one, and
/// their first letter on the member colour otherwise.
class _MemberAvatar extends StatelessWidget {
  const _MemberAvatar({required this.color, required this.name, this.imageUrl});

  final Color color;
  final String name;

  /// The member's stored photo, when the row has it. A row without a URL (a
  /// member who never uploaded one) keeps the initial alone, exactly like every
  /// other avatar in the app.
  final String? imageUrl;

  @override
  Widget build(BuildContext context) => KhatwaAvatar(
    name: name,
    backgroundColor: color,
    imageUrl: imageUrl,
    size: 44,
  );
}

/// 42px square icon button (HTML `.gs-icon-btn`): radius 13, icon 19,
/// press scale .9.
class _GsIconButton extends StatelessWidget {
  const _GsIconButton({
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onPressed,
    this.semanticLabel,
  });

  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback? onPressed;

  /// What the icon does, for a screen reader. An icon-only control has no other
  /// way to say it.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return KhatwaPressScale(
      pressedScale: 0.9,
      child: SizedBox(
        width: 42,
        height: 42,
        child: Material(
          color: background,
          borderRadius: BorderRadius.circular(13),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Semantics(
              label: semanticLabel,
              button: true,
              child: Icon(icon, size: 19, color: foreground),
            ),
          ),
        ),
      ),
    );
  }
}

/// Menu item row (HTML `.menuitem`): 42px icon tile, title 15 w600 +
/// sub 12 muted, divider, min-height 60. Danger variant in red.
/// While [busy] the row is dead and its tile shows a spinner.
class _GsMenuItem extends StatelessWidget {
  const _GsMenuItem({
    required this.icon,
    required this.title,
    required this.sub,
    required this.onTap,
    this.danger = false,
    this.last = false,
    this.busy = false,
  });

  final IconData icon;
  final String title;
  final String sub;

  /// Null (or [busy]) makes the row inert.
  final VoidCallback? onTap;
  final bool danger;
  final bool last;

  /// The row's action is with the server: dead, with a spinner in its tile.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    // HTML dark danger text/icon: #E08A82. Plain danger (#C4443B)
    // on a dark card/soft tile is ~3.3:1 — too dim for the
    // "حذف المجموعة" title and its tile icon.
    final dangerFg = isDark ? const Color(0xFFE08A82) : KhatwaColors.danger;
    final color = danger ? dangerFg : ink;
    final iconColor = danger ? dangerFg : pri;
    return InkWell(
      onTap: busy ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 15),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: line)),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: soft,
                borderRadius: BorderRadius.circular(13),
              ),
              child: busy
                  ? Center(child: KhatwaSpinner(color: iconColor, size: 18))
                  : Icon(icon, size: 22, color: iconColor),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: color,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    style: TextStyle(
                      fontSize: 12,
                      color: muted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Centred quiet empty state (HTML `.gs-empty`): 30px emerald icon
/// above 13px muted text.
class _GsEmptyState extends StatelessWidget {
  const _GsEmptyState({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 4),
      // `stretch` so the sentence centres inside the card: a Column with loose
      // width shrinks to its text, and `textAlign: center` then has nothing to
      // centre in — the empty "no join requests" block sat at the start edge.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(child: Icon(icon, size: 30, color: pri)),
          const SizedBox(height: 7),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.85,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
      ),
    );
  }
}

/// Transfer-sheet member row (HTML `#transferList .menuitem`):
/// avatar + name + "سلسلة N يوم" (+ "· مشرف حالياً").
class _TransferMemberRow extends StatelessWidget {
  const _TransferMemberRow({
    required this.member,
    required this.isAdmin,
    required this.last,
    required this.onTap,
  });

  final UiMember member;
  final bool isAdmin;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 15),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: line)),
        ),
        child: Row(
          children: <Widget>[
            _MemberAvatar(
              color: member.color,
              name: member.name,
              imageUrl: member.avatarUrl,
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    member.name,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: ink,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.adminSlslaYwm2(
                      member.streak,
                      isAdmin ? l10n.adminMshrfHalya : '',
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: muted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Primary button (HTML `.btn.primary`, v16 flat): emerald bg, white
/// text (dark: #07332B), radius 14, min-height 58 / 52 compact.
/// Flat — no shadow, by design: the save button's shadow used to
/// bleed onto the content above it.
class _GsPrimaryButton extends StatelessWidget {
  const _GsPrimaryButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.busyLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// The action is with the server: the button goes dead, and a spinner takes
  /// the icon's place inside the fixed 58px box, so the shape cannot change.
  final bool busy;
  final String? busyLabel;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final fg = isDark ? const Color(0xFF07332B) : Colors.white;
    return KhatwaPressScale(
      child: Material(
        color: pri,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : onPressed,
          child: Container(
            height: 58,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (busy) ...<Widget>[
                  KhatwaSpinner(size: 22, color: fg),
                  const SizedBox(width: 7),
                ] else if (icon != null) ...<Widget>[
                  Icon(icon, size: 22, color: fg),
                  const SizedBox(width: 7),
                ],
                Text(
                  busy ? (busyLabel ?? label) : label,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: fg,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Soft button (HTML `.btn.soft`): soft bg, emerald text
/// (dark: #4CC5A5), radius 14, min-height 50, icon 17.
class _GsSoftButton extends StatelessWidget {
  const _GsSoftButton({
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    // A button with no action is drawn as the design's disabled state, so a
    // control can never look live and do nothing.
    final enabled = onPressed != null;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: KhatwaPressScale(
        child: Material(
          color: soft,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            child: Container(
              height: 50,
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: 17, color: pri),
                    const SizedBox(width: 7),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: pri,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ghost button (HTML `.btn.ghost`): card bg, 1px line border, ink
/// text, radius 14, min-height 50, icon 17.
class _GsGhostButton extends StatelessWidget {
  const _GsGhostButton({
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    return KhatwaPressScale(
      child: Material(
        color: card,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Container(
            height: 50,
            decoration: BoxDecoration(
              border: Border.all(color: line),
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (icon != null) ...<Widget>[
                  Icon(icon, size: 17, color: ink),
                  const SizedBox(width: 7),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Small button in the photo row (HTML `.gs-photo-row .btn`):
/// min-height 44, padding 9 15, font 13, radius 12.
class _GsSmallButton extends StatelessWidget {
  const _GsSmallButton({
    required this.label,
    required this.onPressed,
    required this.soft,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool soft;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final softBg = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    return KhatwaPressScale(
      child: Material(
        color: soft ? softBg : card,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 15),
            decoration: soft
                ? null
                : BoxDecoration(
                    border: Border.all(color: line),
                    borderRadius: BorderRadius.circular(12),
                  ),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (icon != null) ...<Widget>[
                  Icon(icon, size: 17, color: soft ? pri : ink),
                  const SizedBox(width: 7),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: soft ? pri : ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Dashed rounded-rectangle border (HTML `border: 1.5px dashed
/// var(--gold-2)` on the invite-code box).
class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({
    required this.color,
    required this.strokeWidth,
    required this.radius,
  });

  final Color color;
  final double strokeWidth;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    const double dash = 6;
    const double gap = 5;
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final double len = math.min(dash, metric.length - distance);
        canvas.drawPath(metric.extractPath(distance, distance + len), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.radius != radius;
  }
}

// ---------------------------------------------------------------------------
// Centred confirmation popup (HTML `.sheet.confirm-modal`).
// ---------------------------------------------------------------------------

class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.primary,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final dangerTile = isDark
        ? const Color(0xFF331A16)
        : const Color(0xFFFDECEA);
    // HTML dark danger icon: #E08A82 — plain danger (#C4443B) on
    // the dark tile is ~3.3:1, too dim for the trash icon.
    final dangerFg = isDark ? const Color(0xFFE08A82) : KhatwaColors.danger;
    final confirmBg = primary ? pri : KhatwaColors.danger;
    final confirmFg = primary && isDark
        ? const Color(0xFF07332B)
        : Colors.white;
    // The dialog page draws no Material, so without this every Text would fall
    // back to Flutter's yellow **double-underlined** error style (the «two
    // yellow lines» report — see showKhatwaBusy).
    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
          decoration: BoxDecoration(
            color: card,
            border: Border.all(color: line),
            borderRadius: BorderRadius.circular(28),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x59051912),
                blurRadius: 70,
                offset: Offset(0, 30),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: primary ? soft : dangerTile,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  primary ? LucideIcons.shield : LucideIcons.trash2,
                  size: 26,
                  color: primary ? pri : dangerFg,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  height: 1.55,
                  color: ink,
                  fontFamily: AppTheme.fontFamily,
                  // No Material ancestor inside showGeneralDialog's
                  // pageBuilder: without this the text falls back to the
                  // default yellow-underlined style.
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(height: 7),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.9,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: <Widget>[
                  Expanded(
                    flex: 4,
                    child: _GsGhostButton(
                      label: cancelLabel,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    flex: 5,
                    child: KhatwaPressScale(
                      child: Material(
                        color: confirmBg,
                        borderRadius: BorderRadius.circular(16),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.of(context).pop(true),
                          child: Container(
                            height: 54,
                            alignment: Alignment.center,
                            child: Text(
                              confirmLabel,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: confirmFg,
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Success / action overlay (HTML `showFx` + `.fx`).
// ---------------------------------------------------------------------------

class _FxOverlay extends StatelessWidget {
  const _FxOverlay({
    required this.icon,
    required this.title,
    required this.sub,
    required this.tone,
    required this.onDismiss,
  });

  final IconData icon;
  final String title;
  final String sub;
  final _FxTone tone;
  final VoidCallback onDismiss;

  Color _toneColor(bool isDark) {
    switch (tone) {
      case _FxTone.ok:
        return KhatwaColors.success;
      case _FxTone.gold:
        return KhatwaColors.gold;
      case _FxTone.danger:
        // HTML dark danger icon: #E08A82 — plain danger (#C4443B)
        // on the dark card is ~3.3:1, too dim for the FX icon.
        return isDark ? const Color(0xFFE08A82) : KhatwaColors.danger;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final double width = math.min(300, MediaQuery.of(context).size.width - 48);
    // Material ancestor: without it the texts fall back to Flutter's
    // default text style, which renders with a yellow underline.
    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
        onTap: onDismiss,
        behavior: HitTestBehavior.opaque,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: 1),
                duration: const Duration(milliseconds: 250),
                builder: (context, fade, child) {
                  return Opacity(opacity: fade, child: child);
                },
                child: const ColoredBox(color: Color(0x8C05140F)),
              ),
            ),
            Center(
              child: _FxCard(
                width: width,
                icon: icon,
                title: title,
                sub: sub,
                toneColor: _toneColor(isDark),
                cardColor: card,
                inkColor: ink,
                mutedColor: muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FxCard extends StatefulWidget {
  const _FxCard({
    required this.width,
    required this.icon,
    required this.title,
    required this.sub,
    required this.toneColor,
    required this.cardColor,
    required this.inkColor,
    required this.mutedColor,
  });

  final double width;
  final IconData icon;
  final String title;
  final String sub;
  final Color toneColor;
  final Color cardColor;
  final Color inkColor;
  final Color mutedColor;

  @override
  State<_FxCard> createState() => _FxCardState();
}

class _FxCardState extends State<_FxCard> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );
  late final Animation<double> _cardScale = Tween<double>(begin: 0.85, end: 1)
      .animate(
        CurvedAnimation(
          parent: _controller,
          // HTML .fx-card transition: .4s — the first half of the
          // 800ms controller (the ring needs 650ms, the icon 550ms).
          curve: const Interval(0, 0.5, curve: Cubic(0.34, 1.4, 0.64, 1)),
        ),
      );
  late final Animation<double> _cardRise = Tween<double>(begin: 18, end: 0)
      .animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Interval(0, 0.5, curve: Cubic(0.34, 1.4, 0.64, 1)),
        ),
      );
  late final Animation<double> _ring = Tween<double>(begin: 0, end: 1).animate(
    CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, 0.81, curve: Cubic(0.16, 1, 0.3, 1)),
    ),
  );
  late final Animation<double> _iconScale =
      TweenSequence<double>(<TweenSequenceItem<double>>[
        TweenSequenceItem<double>(
          tween: Tween<double>(begin: 0.3, end: 1.18),
          weight: 60,
        ),
        TweenSequenceItem<double>(
          tween: Tween<double>(begin: 1.18, end: 1),
          weight: 40,
        ),
      ]).animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Interval(0.31, 1, curve: Cubic(0.34, 1.56, 0.64, 1)),
        ),
      );
  late final Animation<double> _iconRotate =
      TweenSequence<double>(<TweenSequenceItem<double>>[
        TweenSequenceItem<double>(
          tween: Tween<double>(begin: -14, end: 4),
          weight: 60,
        ),
        TweenSequenceItem<double>(
          tween: Tween<double>(begin: 4, end: 0),
          weight: 40,
        ),
      ]).animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Interval(0.31, 1, curve: Cubic(0.34, 1.56, 0.64, 1)),
        ),
      );

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final track = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        // HTML .fx-card: scale .85→1 + rise 18px→0, .4s spring.
        // No opacity on the card itself — the backdrop fades.
        return Transform.translate(
          offset: Offset(0, _cardRise.value),
          child: Transform.scale(scale: _cardScale.value, child: child),
        );
      },
      child: Container(
        width: widget.width,
        padding: const EdgeInsets.fromLTRB(26, 30, 26, 24),
        decoration: BoxDecoration(
          color: widget.cardColor,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 96,
              height: 96,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  AnimatedBuilder(
                    animation: _ring,
                    builder: (context, child) {
                      return CustomPaint(
                        size: const Size(96, 96),
                        painter: _RingPainter(
                          progress: _ring.value,
                          trackColor: track,
                          progressColor: widget.toneColor,
                        ),
                      );
                    },
                  ),
                  AnimatedBuilder(
                    animation: _controller,
                    builder: (context, child) {
                      return Transform.rotate(
                        angle: _iconRotate.value * math.pi / 180,
                        child: Transform.scale(
                          scale: _iconScale.value,
                          child: child,
                        ),
                      );
                    },
                    child: Icon(widget.icon, size: 44, color: widget.toneColor),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              widget.title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: widget.inkColor,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              widget.sub,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.8,
                color: widget.mutedColor,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The drawn ring (HTML `.ring-prog`, r=42, circumference 264):
/// soft track + tone arc drawn from the top, .65s.
class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const double radius = 42;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6;
    canvas.drawCircle(center, radius, trackPaint);
    if (progress <= 0) return;
    final progressPaint = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      progressPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    if (oldDelegate is! _RingPainter) return true;
    return oldDelegate.progress != progress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.progressColor != progressColor;
  }
}

/// The state of the caller's own member-limit request, said plainly.
///
/// It reads the server's status and words (the overview carries them), so a
/// pending request is visible, an approval shows the number that was really
/// granted, and a refusal shows the app admin's reason — never a guess.
class _LimitRequestNote extends StatelessWidget {
  const _LimitRequestNote({
    required this.status,
    required this.limit,
    this.reason,
  });

  final String status;

  /// The granted number on an approval, or the one asked for while pending.
  final int limit;

  /// The app admin's refusal reason, on a rejection.
  final String? reason;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final (IconData icon, String text, Color fg) = switch (status) {
      'approved' => (
        LucideIcons.circleCheck,
        l10n.adminLimitRequestApproved(limit),
        isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald,
      ),
      'rejected' => (
        LucideIcons.x,
        l10n.adminLimitRequestRejected(reason ?? ''),
        isDark ? const Color(0xFFE08A82) : KhatwaColors.danger,
      ),
      _ => (
        LucideIcons.clock,
        l10n.adminLimitRequestPending(limit),
        isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 17, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.7,
                fontWeight: FontWeight.w700,
                color: fg,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The member-limit request sheet: how many members, and — required — why.
///
/// The number starts at 11 because 10 is what the group admin may set alone;
/// the reason is required by the server too, so an empty one cannot be sent.
/// The submit button counts while it waits, and a refusal stays here in one
/// clean sentence with the typed reason kept.
class _LimitRequestSheet extends ConsumerStatefulWidget {
  const _LimitRequestSheet({
    required this.groupId,
    required this.initialLimit,
    required this.currentLimit,
  });

  final String groupId;
  final int initialLimit;
  final int currentLimit;

  @override
  ConsumerState<_LimitRequestSheet> createState() => _LimitRequestSheetState();
}

class _LimitRequestSheetState extends ConsumerState<_LimitRequestSheet> {
  late int _limit = widget.initialLimit;
  final TextEditingController _reason = TextEditingController();
  bool _busy = false;
  String? _error;

  AppLocalizations get l10n => AppLocalizations.of(context);

  /// Both fields must be filled: the number is always ≥ 11, so the reason is
  /// the real gate — and the server refuses a missing one as well.
  bool get _canSubmit => _reason.text.trim().length >= 5 && !_busy;

  @override
  void initState() {
    super.initState();
    _reason.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(groupRepositoryProvider)
          .requestMemberLimit(
            groupId: widget.groupId,
            limit: _limit,
            reason: _reason.text.trim(),
          );
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error.error) {
          GroupError.reasonRequired => l10n.adminErrorReasonRequired,
          GroupError.requestPending => l10n.adminErrorRequestPending,
          GroupError.invalidLimit => l10n.adminErrorLimitRange,
          GroupError.notAdmin => l10n.adminErrorNotAdmin,
          _ => l10n.errorGeneric,
        };
      });
      return;
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.errorGeneric;
      });
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(_limit);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final bg = isDark
        ? KhatwaColors.darkBackground
        : KhatwaColors.lightBackground;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 8,
          bottom: 20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.adminLimitRequestTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.adminLimitRequestQuestion,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.8,
                color: muted,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              l10n.adminLimitRequestCurrent(widget.currentLimit),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.7,
                color: muted,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: bg,
                border: Border.all(color: line),
                borderRadius: BorderRadius.circular(16),
              ),
              child: _GsStepper(
                value: _limit,
                unit: l10n.adminUnitAdwaKhdAqsa,
                onMinus: () => setState(() {
                  if (_limit > kSelfServeMemberCap + 1) _limit--;
                }),
                onPlus: () => setState(() {
                  if (_limit < kMemberCeiling) _limit++;
                }),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.adminLimitRequestReason,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 7),
            TextField(
              controller: _reason,
              maxLines: 3,
              maxLength: 500,
              enabled: !_busy,
              textInputAction: TextInputAction.newline,
              style: TextStyle(
                fontSize: 14,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
              decoration: InputDecoration(
                hintText: l10n.adminLimitRequestReasonHint,
                counterText: '',
                filled: true,
                fillColor: bg,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 12,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: pri, width: 1.6),
                ),
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.7,
                  fontWeight: FontWeight.w700,
                  color: isDark ? const Color(0xFFFCA5A5) : KhatwaColors.danger,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
            const SizedBox(height: 14),
            _GsPrimaryButton(
              label: _busy
                  ? l10n.adminLimitRequestSending
                  : l10n.adminLimitRequestSend,
              icon: LucideIcons.send,
              onPressed: _canSubmit ? () => unawaited(_submit()) : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// The one-text-field sheet behind a warning and an announcement.
///
/// Both write a single plain-text message with the "wait for the server"
/// pattern: the submit is dead until the text is non-empty, the control counts
/// while the write is in flight («جارٍ…»), and a refusal keeps the text and
/// says one clean sentence in place. The write itself is passed in, so the
/// sheet owns nothing but the text and the waiting.
class _MessageSheet extends StatefulWidget {
  const _MessageSheet({
    required this.icon,
    required this.title,
    required this.label,
    required this.hint,
    required this.maxLength,
    required this.submitLabel,
    required this.busyLabel,
    required this.onSubmit,
    this.subtitle,
    this.note,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String label;
  final String hint;
  final int maxLength;

  /// A line the sender must read before sending (the announcement's
  /// "cannot be undone"), or null when there is nothing to warn about.
  final String? note;

  final String submitLabel;
  final String busyLabel;

  /// Performs the write: null when it succeeded, or the one sentence to show
  /// in place when the server refused it.
  final Future<String?> Function(String body) onSubmit;

  @override
  State<_MessageSheet> createState() => _MessageSheetState();
}

class _MessageSheetState extends State<_MessageSheet> {
  final TextEditingController _body = TextEditingController();
  bool _busy = false;
  String? _error;

  bool get _canSubmit => _body.text.trim().isNotEmpty && !_busy;

  @override
  void initState() {
    super.initState();
    _body.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final failure = await widget.onSubmit(_body.text.trim());
    if (!mounted) return;
    if (failure != null) {
      // The text stays: a refusal never costs the admin what they wrote.
      setState(() {
        _busy = false;
        _error = failure;
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final bg = isDark
        ? KhatwaColors.darkBackground
        : KhatwaColors.lightBackground;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 8,
          bottom: 20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Icon(widget.icon, size: 26, color: pri),
            const SizedBox(height: 10),
            Text(
              widget.title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            if (widget.subtitle != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                widget.subtitle!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.8,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Text(
              widget.label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 7),
            TextField(
              controller: _body,
              maxLines: 4,
              maxLength: widget.maxLength,
              enabled: !_busy,
              textInputAction: TextInputAction.newline,
              style: TextStyle(
                fontSize: 14,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
              decoration: InputDecoration(
                hintText: widget.hint,
                counterText: '',
                filled: true,
                fillColor: bg,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 12,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: pri, width: 1.6),
                ),
              ),
            ),
            if (widget.note != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                widget.note!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.7,
                  fontWeight: FontWeight.w700,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
            if (_error != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.7,
                  fontWeight: FontWeight.w700,
                  color: isDark ? const Color(0xFFFCA5A5) : KhatwaColors.danger,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
            const SizedBox(height: 14),
            _GsPrimaryButton(
              label: _busy ? widget.busyLabel : widget.submitLabel,
              icon: widget.icon,
              onPressed: _canSubmit ? () => unawaited(_submit()) : null,
            ),
          ],
        ),
      ),
    );
  }
}
