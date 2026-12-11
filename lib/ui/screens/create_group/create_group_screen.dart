import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/image_providers.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The 24 group icons from the HTML prototype (`GROUP_ICONS`),
/// in the prototype's order. The string name is stored on the
/// [UiGroup] as [UiGroup.iconName].
const List<({String name, IconData icon})> _groupIcons =
    <({String name, IconData icon})>[
      (name: 'sunrise', icon: LucideIcons.sunrise),
      (name: 'moon', icon: LucideIcons.moon),
      (name: 'star', icon: LucideIcons.star),
      (name: 'flame', icon: LucideIcons.flame),
      (name: 'book-open', icon: LucideIcons.bookOpen),
      (name: 'users-round', icon: LucideIcons.usersRound),
      (name: 'house', icon: LucideIcons.house),
      (name: 'shield', icon: LucideIcons.shield),
      (name: 'crown', icon: LucideIcons.crown),
      (name: 'footprints', icon: LucideIcons.footprints),
      (name: 'bookmark', icon: LucideIcons.bookmark),
      (name: 'sun', icon: LucideIcons.sun),
      (name: 'globe', icon: LucideIcons.globe),
      (name: 'heart', icon: LucideIcons.heart),
      (name: 'leaf', icon: LucideIcons.leaf),
      (name: 'sprout', icon: LucideIcons.sprout),
      (name: 'waves', icon: LucideIcons.waves),
      (name: 'mountain', icon: LucideIcons.mountain),
      (name: 'feather', icon: LucideIcons.feather),
      (name: 'gem', icon: LucideIcons.gem),
      (name: 'compass', icon: LucideIcons.compass),
      (name: 'sparkles', icon: LucideIcons.sparkles),
      (name: 'flower', icon: LucideIcons.flower),
      (name: 'bird', icon: LucideIcons.bird),
    ];

IconData _iconForName(String name) {
  for (final entry in _groupIcons) {
    if (entry.name == name) return entry.icon;
  }
  return LucideIcons.users;
}

/// Privacy choices on the Create Group screen, matching the
/// prototype's three always-visible options.
enum _PrivacyChoice { public, invite, approval }

/// One privacy option, exactly as the prototype renders it:
/// icon, title, description, the hint shown under the section
/// title when it is selected, and the note shown under the
/// create button when it is selected.
class _PrivacyOption {
  const _PrivacyOption({
    required this.choice,
    required this.icon,
    required this.title,
    required this.description,
    required this.hint,
    required this.note,
  });

  final _PrivacyChoice choice;
  final IconData icon;

  // privacyByApprovalTitle, privacyPublicDesc / privacyByCodeDesc /
  // privacyByApprovalDesc, privacyPublicHint / privacyByCodeHint /
  // privacyByApprovalHint, privacyPublicNote / privacyByCodeNote /
  // privacyByApprovalNote — these strings have no key in
  // app_ar.arb yet (see the file doc comment), so the exact
  // prototype wording is used here until the keys are added.
  final String title;
  final String description;
  final String hint;
  final String note;
}

List<_PrivacyOption> _privacyOptions(AppLocalizations l10n) => <_PrivacyOption>[
  _PrivacyOption(
    choice: _PrivacyChoice.public,
    icon: LucideIcons.globe,
    title: l10n.privacyPublic,
    description: l10n.privacyPublicDescription,
    hint: l10n.privacyPublicHint,
    note: l10n.privacyPublicNote,
  ),
  _PrivacyOption(
    choice: _PrivacyChoice.invite,
    icon: LucideIcons.hash,
    title: l10n.privacyByCodeTitle,
    description: l10n.privacyByCodeDescription,
    hint: l10n.privacyByCodeHint,
    note: l10n.privacyByCodeNote,
  ),
  _PrivacyOption(
    choice: _PrivacyChoice.approval,
    icon: LucideIcons.shield,
    title: l10n.privacyByApprovalTitle,
    description: l10n.privacyByApprovalDescription,
    hint: l10n.privacyByApprovalHint,
    note: l10n.privacyByApprovalNote,
  ),
];

/// Quick page-count choices (HTML `#pagesQuick`): 1, 2, 3, 5, 10.
const List<int> _quickPages = <int>[1, 2, 3, 5, 10];

/// The dark text used on light-green selected surfaces in dark
/// mode (HTML `#07332B` on `--pri: #4CC5A5`).
const Color _darkOnPri = Color(0xFF07332B);

/// Create Group, faithful to the HTML prototype (`#view-create`).
///
/// * One identity card: a 78px avatar tile (gradient colour or
///   uploaded picture — the picture replaces the icon, never a
///   cover/background) beside the group-name field, then the
///   24-icon grid, the 8-colour row, and the upload / remove
///   picture buttons. No separate live-preview card at the top,
///   no duplication.
/// * Daily wird: a − / + stepper (1–20), quick choices
///   1 / 2 / 3 / 5 / 10, and the gold khatmah estimate.
/// * Privacy: three clear, always-visible rows (public / invite
///   code / admin approval) — no morphing card, no hidden option.
/// * Create: flat emerald button; success is the centred `.fx`
///   popup with confetti for 2s (no toast), then [onCreated] is
///   called and the screen pops.
///
/// Strings: every string that already has a key in
/// `lib/l10n/app_ar.arb`/`app_en.arb` uses it, including the new
/// `groupCreatedInviteCodeSub`. The remaining prototype strings
/// have no key yet, so their exact prototype wording is inlined
/// here and marked `l10n:`; the full list of keys to add is in
/// the final report.
class CreateGroupScreen extends ConsumerStatefulWidget {
  const CreateGroupScreen({super.key, required this.onCreated});

  final ValueChanged<UiGroup> onCreated;

  @override
  ConsumerState<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends ConsumerState<CreateGroupScreen> {
  final TextEditingController _nameController = TextEditingController();
  final FocusNode _nameFocus = FocusNode();

  String _iconName = 'sunrise';
  int _coverIndex = 0;
  _PrivacyChoice _privacy = _PrivacyChoice.invite;
  int _pages = 5;
  String? _pictureUrl;

  bool _showNameError = false;

  /// Bumped whenever the avatar changes so its pop animation
  /// (HTML `avatarPop`) replays.
  int _avatarPopKey = 0;

  /// The create success overlay (HTML `.fx`) is showing.
  bool _showFx = false;

  /// The server is creating the group: the button is disabled and counting.
  bool _creating = false;

  /// A picture is uploading: the avatar and its buttons are dead until the
  /// ImageKit URL comes back, so a second tap cannot start a second upload.
  bool _uploadingPicture = false;

  /// The real invite code the server minted for the created group, kept for
  /// the success popup so it can show it. Empty until the create answers.
  String _createdInviteCode = '';

  /// The server's refusal, shown under the button in one clean sentence.
  String? _error;

  _PrivacyOption _selectedPrivacy(AppLocalizations l10n) =>
      _privacyOptions(l10n).firstWhere((o) => o.choice == _privacy);

  (Color, Color) get _cover => kGroupCovers[_coverIndex];

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _bumpAvatarPop() => _avatarPopKey++;

  void _selectIcon(String name) {
    setState(() {
      _iconName = name;
      _pictureUrl = null;
      _bumpAvatarPop();
    });
  }

  void _selectCover(int index) {
    setState(() {
      _coverIndex = index;
      _pictureUrl = null;
      _bumpAvatarPop();
    });
  }

  /// Picks a picture from the gallery and uploads it, exactly like the profile
  /// avatar: the device holds only a short-lived signature from `imagekit-auth`
  /// and the app keeps the returned ImageKit URL, which is stored on the group
  /// when this form is created. Cancelling changes nothing.
  ///
  /// The avatar and both picture buttons are dead with a spinner while the
  /// upload runs, so a second tap cannot start a second upload; a failure is
  /// one clean sentence with no host, code or service name.
  Future<void> _pickPicture() async {
    if (_uploadingPicture || _creating || _showFx) return;
    final l10n = AppLocalizations.of(context);
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;
      setState(() => _uploadingPicture = true);
      final bytes = await picked.readAsBytes();
      final upload = await ref
          .read(imageKitServiceProvider)
          .upload(
            bytes: bytes,
            fileName: 'group_${DateTime.now().millisecondsSinceEpoch}.jpg',
          );
      if (!mounted) return;
      setState(() {
        _pictureUrl = upload.url;
        _uploadingPicture = false;
        _bumpAvatarPop();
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

  void _removePicture() {
    setState(() {
      _pictureUrl = null;
      _bumpAvatarPop();
    });
  }

  void _setPages(int pages) {
    setState(() => _pages = pages.clamp(1, 20));
  }

  GroupPrivacy get _groupPrivacy => switch (_privacy) {
    _PrivacyChoice.public => GroupPrivacy.public,
    _PrivacyChoice.invite => GroupPrivacy.privateByCode,
    _PrivacyChoice.approval => GroupPrivacy.privateByApproval,
  };

  /// The success popup's one line, chosen by the privacy the owner picked.
  ///
  /// A private-by-code group shows the **real** invite code the server minted
  /// (the design's whole point: the code is how friends get in); an
  /// approval-only group just says requests will arrive, and a public one
  /// points at sharing. `name` is what the owner typed.
  String _createdDetail(AppLocalizations l10n) {
    final name = _nameController.text.trim();
    return switch (_privacy) {
      _PrivacyChoice.invite => l10n.groupCreatedInviteCodeSub(
        name,
        _createdInviteCode,
      ),
      _PrivacyChoice.approval => l10n.groupCreatedInviteSub(name),
      _PrivacyChoice.public => l10n.groupCreatedApprovalSub(name),
    };
  }

  /// Creates the group on the server, then celebrates.
  ///
  /// The button is disabled and shows «جارٍ الإنشاء…» for the whole round trip,
  /// so a second tap cannot create a second group, and the success popup is
  /// shown **only after** the server answered: a refused create (three groups
  /// as admin, a bad name) says its one clean sentence under the button and
  /// leaves the form exactly as it was filled. The popup is the HTML's
  /// `showFx({…, ms: 2000})`; the screen pops itself after it and the caller
  /// opens the group it receives.
  Future<void> _create(AppLocalizations l10n) async {
    if (_creating || _showFx) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _showNameError = true);
      _nameFocus.requestFocus();
      return;
    }
    final (type, joinPolicy) = groupTypeAndPolicy(_groupPrivacy);
    setState(() {
      _creating = true;
      _error = null;
    });
    try {
      final created = await ref
          .read(myGroupsProvider.notifier)
          .create(
            name: name,
            pagesPerDay: _pages,
            type: type,
            joinPolicy: joinPolicy,
            iconName: _iconName,
            cover: _coverIndex,
            pictureUrl: _pictureUrl,
          );
      if (!mounted) return;
      // The group is real now: its id, its invite code, its look and its pages
      // all come back from the server (the create wrote the icon, cover and
      // picture with one update_group). The counts are the server's truth for a
      // group created a second ago: one member, nobody finished.
      final group = uiGroup(group: created, memberCount: 1, doneCount: 0);
      setState(() {
        _createdInviteCode = group.inviteCode;
        _creating = false;
        _showFx = true;
      });
      await Future<void>.delayed(const Duration(milliseconds: 2000));
      if (!mounted) return;
      widget.onCreated(group);
      Navigator.of(context).maybePop();
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _error = switch (error.error) {
          GroupError.tooManyAdminGroups => l10n.errorTooManyAdminGroups,
          GroupError.tooManyGroups => l10n.errorTooManyGroups,
          GroupError.invalidName => l10n.groupNameRequired,
          _ => l10n.errorGeneric,
        };
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _error = l10n.errorGeneric;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final card = isDark ? KhatwaColors.darkCard : Colors.white;
    final bg = isDark
        ? KhatwaColors.darkBackground
        : KhatwaColors.lightBackground;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;

    return KhatwaBackScope(
      child: Scaffold(
        body: Stack(
          children: <Widget>[
            // HTML `.view.active`: fade + 8px rise, .3s.
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: 1),
              duration: const Duration(milliseconds: 300),
              curve: const Cubic(0.16, 1, 0.3, 1),
              builder: (context, t, child) {
                return Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, 8 * (1 - t)),
                    child: child,
                  ),
                );
              },
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  14 + MediaQuery.paddingOf(context).top,
                  16,
                  34,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _Subhead(
                      title: l10n.createGroup,
                      onBack: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(height: 12),
                    _IdentityCard(
                      nameController: _nameController,
                      nameFocus: _nameFocus,
                      showNameError: _showNameError,
                      onNameChanged: (_) {
                        // Typing clears the error (HTML removes
                        // `aria-invalid` + hides the message).
                        if (_showNameError) {
                          setState(() => _showNameError = false);
                        }
                      },
                      nameLabel: l10n.groupName,
                      icon: _iconForName(_iconName),
                      cover: _cover,
                      pictureUrl: _pictureUrl,
                      avatarPopKey: _avatarPopKey,
                      onAvatarTap: _pickPicture,
                      onIconSelected: _selectIcon,
                      selectedIconName: _pictureUrl == null ? _iconName : null,
                      onCoverSelected: _selectCover,
                      selectedCoverIndex: _pictureUrl == null
                          ? _coverIndex
                          : null,
                      onUploadTap: _pickPicture,
                      onRemoveTap: _removePicture,
                      uploadingPicture: _uploadingPicture,
                      pri: pri,
                      soft: soft,
                      line: line,
                      card: card,
                      bg: bg,
                      ink: ink,
                      muted: muted,
                      isDark: isDark,
                    ),
                    const SizedBox(height: 12),
                    _WirdCard(
                      pages: _pages,
                      onPagesChanged: _setPages,
                      pri: pri,
                      soft: soft,
                      line: line,
                      card: card,
                      ink: ink,
                      muted: muted,
                      isDark: isDark,
                    ),
                    const SizedBox(height: 12),
                    _PrivacyCard(
                      selected: _selectedPrivacy(l10n),
                      onSelected: (choice) => setState(() => _privacy = choice),
                      pri: pri,
                      soft: soft,
                      line: line,
                      card: card,
                      ink: ink,
                      muted: muted,
                      isDark: isDark,
                    ),
                    const SizedBox(height: 16),
                    KhatwaPressScale(
                      child: Material(
                        color: pri,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: const ValueKey<String>('create-confirm'),
                          onTap: (_creating || _showFx)
                              ? null
                              : () => unawaited(_create(l10n)),
                          child: SizedBox(
                            height: 58,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                if (_creating)
                                  KhatwaSpinner(
                                    size: 18,
                                    color: isDark ? _darkOnPri : Colors.white,
                                  )
                                else
                                  Icon(
                                    LucideIcons.users,
                                    size: 20,
                                    color: isDark ? _darkOnPri : Colors.white,
                                  ),
                                const SizedBox(width: 7),
                                Text(
                                  _creating ? l10n.creating : l10n.createGroup,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: isDark ? _darkOnPri : Colors.white,
                                    fontFamily: AppTheme.fontFamily,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.8,
                            color: KhatwaColors.danger,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                      child: Text(
                        _selectedPrivacy(l10n).note,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.8,
                          color: muted,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_showFx)
              _CreateFx(title: l10n.groupCreated, detail: _createdDetail(l10n)),
          ],
        ),
      ),
    );
  }
}

/// Sub-screen header (HTML `.subhead`): 44px round back button
/// with a chevron-right (RTL back) + the 24px bold title.
class _Subhead extends StatelessWidget {
  const _Subhead({required this.title, required this.onBack});

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : Colors.white;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 8),
      child: Row(
        children: <Widget>[
          KhatwaPressScale(
            child: Material(
              color: card,
              shape: CircleBorder(side: BorderSide(color: line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onBack,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(LucideIcons.chevronRight, size: 22, color: ink),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                // HTML h3 line box is 29px.
                height: 1.21,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The identity card (HTML `.create-identity`): avatar tile +
/// name field, icon grid, colour row, upload / remove buttons.
/// Card background, 1px line border, radius 20, padding 16.
class _IdentityCard extends StatelessWidget {
  const _IdentityCard({
    required this.nameController,
    required this.nameFocus,
    required this.showNameError,
    required this.onNameChanged,
    required this.nameLabel,
    required this.icon,
    required this.cover,
    required this.pictureUrl,
    required this.avatarPopKey,
    required this.onAvatarTap,
    required this.onIconSelected,
    required this.selectedIconName,
    required this.onCoverSelected,
    required this.selectedCoverIndex,
    required this.onUploadTap,
    required this.onRemoveTap,
    required this.uploadingPicture,
    required this.pri,
    required this.soft,
    required this.line,
    required this.card,
    required this.bg,
    required this.ink,
    required this.muted,
    required this.isDark,
  });

  final TextEditingController nameController;
  final FocusNode nameFocus;
  final bool showNameError;
  final ValueChanged<String> onNameChanged;
  final String nameLabel;
  final IconData icon;
  final (Color, Color) cover;
  final String? pictureUrl;
  final int avatarPopKey;
  final VoidCallback onAvatarTap;
  final ValueChanged<String> onIconSelected;
  final String? selectedIconName;
  final ValueChanged<int> onCoverSelected;
  final int? selectedCoverIndex;
  final VoidCallback onUploadTap;
  final VoidCallback onRemoveTap;

  /// A picture is uploading: the avatar and the two picture buttons are dead
  /// and show a spinner until the ImageKit URL comes back.
  final bool uploadingPicture;
  final Color pri;
  final Color soft;
  final Color line;
  final Color card;
  final Color bg;
  final Color ink;
  final Color muted;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: card,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              _AvatarTile(
                key: const ValueKey<String>('create-avatar'),
                icon: icon,
                cover: cover,
                pictureUrl: pictureUrl,
                popKey: avatarPopKey,
                onTap: uploadingPicture ? null : onAvatarTap,
                uploading: uploadingPicture,
                card: card,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      nameLabel,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        // HTML label line box is 16px.
                        height: 1.14,
                        color: ink,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Stack(
                      children: <Widget>[
                        SizedBox(
                          height: 54,
                          child: TextField(
                            controller: nameController,
                            focusNode: nameFocus,
                            inputFormatters: <TextInputFormatter>[
                              LengthLimitingTextInputFormatter(40),
                            ],
                            style: TextStyle(
                              fontSize: 15,
                              color: ink,
                              fontFamily: AppTheme.fontFamily,
                            ),

                            decoration: InputDecoration(
                              hintText: l10n.groupNameExample,
                              hintStyle: TextStyle(
                                fontSize: 15,
                                color: muted,
                                fontFamily: AppTheme.fontFamily,
                              ),
                              filled: true,
                              fillColor: bg,
                              contentPadding: const EdgeInsetsDirectional.only(
                                start: 16,
                                end: 58,
                                top: 15,
                                bottom: 15,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(13),
                                borderSide: BorderSide(color: line, width: 1.5),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(13),
                                borderSide: BorderSide(
                                  // HTML dark danger: #E08A82 — plain
                                  // danger (#C4443B) on the dark input
                                  // is too dim for the error state.
                                  color: showNameError
                                      ? (isDark
                                            ? const Color(0xFFE08A82)
                                            : KhatwaColors.danger)
                                      : line,
                                  width: 1.5,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(13),
                                borderSide: BorderSide(color: pri, width: 1.5),
                              ),
                            ),
                            onChanged: onNameChanged,
                          ),
                        ),
                        PositionedDirectional(
                          end: 14,
                          top: 0,
                          bottom: 0,
                          child: IgnorePointer(
                            child: Center(
                              child: _NameCount(
                                controller: nameController,
                                muted: muted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (showNameError) ...<Widget>[
                      const SizedBox(height: 8),

                      Text(
                        l10n.groupNameEmptyError,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          // HTML dark danger text: #E08A82 — plain
                          // danger (#C4443B) on the dark card is ~3.3:1.
                          color: isDark
                              ? const Color(0xFFE08A82)
                              : KhatwaColors.danger,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _SectionLabel(
            icon: LucideIcons.sparkles,

            label: l10n.groupIconLabel,
            pri: pri,
            ink: ink,
          ),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _groupIcons.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 6,
              mainAxisSpacing: 9,
              // HTML tiles are 48px wide: `aspect-ratio: 1` +
              // `min-height: 48px` lets them overflow their 46.5px
              // grid columns by 1.5px. A 7.5px cross gap gives the
              // same 48px tiles here.
              crossAxisSpacing: 7.5,
              mainAxisExtent: 48,
            ),
            itemBuilder: (context, index) {
              final entry = _groupIcons[index];
              final selected = entry.name == selectedIconName;
              return KhatwaPressScale(
                pressedScale: 0.9,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: ValueKey<String>('icon-${entry.name}'),
                    onTap: () => onIconSelected(entry.name),
                    borderRadius: BorderRadius.circular(16),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      decoration: BoxDecoration(
                        color: selected ? pri : soft,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: selected
                            ? <BoxShadow>[
                                // HTML `.icon-opt.on`: `0 8px 18px
                                // rgba(14,90,79,.3)` — exact values.
                                // NOTE: in golden tests this renders
                                // hard-edged because the test framework
                                // disables shadow blur
                                // (`debugDisableShadows`); on a real
                                // device it blurs exactly like the
                                // prototype. Do not retune it for the
                                // golden — that would deviate from the
                                // HTML in production.
                                const BoxShadow(
                                  color: Color(0x4D0E5A4F),
                                  offset: Offset(0, 8),
                                  blurRadius: 18,
                                ),
                              ]
                            : null,
                      ),
                      child: Center(
                        child: selected
                            ? TweenAnimationBuilder<double>(
                                key: ValueKey<String>('icon-pop-${entry.name}'),
                                tween: Tween<double>(begin: 0, end: 1),
                                duration: const Duration(milliseconds: 400),
                                curve: const Cubic(0.34, 1.56, 0.64, 1),
                                builder: (context, t, child) {
                                  return Transform.scale(
                                    scale: 0.6 + 0.4 * t,
                                    child: child,
                                  );
                                },
                                child: Icon(
                                  entry.icon,
                                  size: 24,
                                  color: isDark ? _darkOnPri : Colors.white,
                                ),
                              )
                            : Icon(entry.icon, size: 24, color: pri),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 18),
          _SectionLabel(
            icon: LucideIcons.star,

            label: l10n.groupColorLabel,
            pri: pri,
            ink: ink,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              for (int i = 0; i < kGroupCovers.length; i++)
                _ColorOption(
                  index: i,
                  gradient: kGroupCovers[i],
                  selected: i == selectedCoverIndex,
                  card: card,
                  onTap: () => onCoverSelected(i),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Expanded(
                child: _PhotoButton(
                  label: l10n.uploadPictureInstead,
                  icon: LucideIcons.camera,
                  filled: true,
                  pri: pri,
                  soft: soft,
                  line: line,
                  card: card,
                  ink: ink,
                  onTap: uploadingPicture ? null : onUploadTap,
                ),
              ),
              if (pictureUrl != null) ...<Widget>[
                const SizedBox(width: 9),
                Expanded(
                  child: _PhotoButton(
                    label: l10n.removePicture,
                    icon: LucideIcons.trash2,
                    filled: false,
                    pri: pri,
                    soft: soft,
                    line: line,
                    card: card,
                    ink: ink,
                    onTap: uploadingPicture ? null : onRemoveTap,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// The `n/40` counter inside the name field (HTML `.name-count`).
class _NameCount extends StatelessWidget {
  const _NameCount({required this.controller, required this.muted});

  final TextEditingController controller;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, child) {
        return Text(
          '${controller.text.length}/40',
          style: TextStyle(
            fontSize: 11.5,
            color: muted,
            fontFamily: AppTheme.fontFamily,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        );
      },
    );
  }
}

/// Avatar tile (HTML `.ci-avatar`): 78px, radius 24, gradient
/// colour or uploaded picture, white 38px icon, gold camera
/// badge at the bottom inline-end corner. Tapping it opens the
/// picture picker. Pops (HTML `avatarPop`) when it changes.
/// While a picture uploads it is dead and shows a scrim + spinner.
class _AvatarTile extends StatelessWidget {
  const _AvatarTile({
    super.key,
    required this.icon,
    required this.cover,
    required this.pictureUrl,
    required this.popKey,
    required this.onTap,
    required this.uploading,
    required this.card,
  });

  final IconData icon;
  final (Color, Color) cover;
  final String? pictureUrl;
  final int popKey;

  /// Null while an upload is running, so the tile cannot be tapped again.
  final VoidCallback? onTap;
  final bool uploading;
  final Color card;

  @override
  Widget build(BuildContext context) {
    return KhatwaPressScale(
      pressedScale: 0.95,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: SizedBox(
            width: 78,
            height: 78,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                TweenAnimationBuilder<double>(
                  key: ValueKey<int>(popKey),
                  tween: Tween<double>(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 400),
                  curve: const Cubic(0.34, 1.56, 0.64, 1),
                  builder: (context, t, child) {
                    final scale = t < 0.55
                        ? 0.82 + 0.27 * (t / 0.55)
                        : 1.09 - 0.09 * ((t - 0.55) / 0.45);
                    return Transform.scale(scale: scale, child: child);
                  },
                  child: Container(
                    width: 78,
                    height: 78,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[cover.$1, cover.$2],
                      ),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Stack(
                      children: <Widget>[
                        if (pictureUrl != null)
                          Positioned.fill(
                            child: KhatwaImage(
                              url: pictureUrl!,
                              fit: BoxFit.cover,
                              radius: BorderRadius.circular(24),
                              memCacheWidth: 234,
                              placeholder: const SizedBox.shrink(),
                              errorWidget: const SizedBox.shrink(),
                            ),
                          ),
                        if (pictureUrl == null)
                          Center(
                            child: Icon(icon, size: 38, color: Colors.white),
                          ),
                        if (uploading)
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0x66000000),
                                borderRadius: BorderRadius.circular(24),
                              ),
                              child: const Center(
                                child: KhatwaSpinner(
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  bottom: -7,
                  left: -7,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: KhatwaColors.gold,
                      shape: BoxShape.circle,
                      border: Border.all(color: card, width: 3),
                    ),
                    child: const Icon(
                      LucideIcons.camera,
                      size: 15,
                      color: Color(0xFF3D2C05),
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

/// Small label with a pri-coloured icon (HTML `.ci-label`).
class _SectionLabel extends StatelessWidget {
  const _SectionLabel({
    required this.icon,
    required this.label,
    required this.pri,
    required this.ink,
  });

  final IconData icon;
  final String label;
  final Color pri;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 17, color: pri),
        const SizedBox(width: 7),
        Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            // HTML `.ci-label` line box is 17px.
            height: 1.26,
            color: ink,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ],
    );
  }
}

/// One colour choice (HTML `.color-opt`): 44px circle with the
/// gradient; when selected, a gold ring (3px card + 6px gold)
/// and scale 1.08. No check icon inside.
class _ColorOption extends StatelessWidget {
  const _ColorOption({
    required this.index,
    required this.gradient,
    required this.selected,
    required this.card,
    required this.onTap,
  });

  final int index;
  final (Color, Color) gradient;
  final bool selected;
  final Color card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return KhatwaPressScale(
      pressedScale: 0.9,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey<String>('color-$index'),
          onTap: onTap,
          customBorder: const CircleBorder(),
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
                  colors: <Color>[gradient.$1, gradient.$2],
                ),
                boxShadow: selected
                    ? <BoxShadow>[
                        // Paint order: the gold ring first, the card
                        // ring on top — like CSS `0 0 0 3px card,
                        // 0 0 0 6px gold`, this leaves a 3px card gap
                        // and a 3px gold band.
                        const BoxShadow(
                          color: KhatwaColors.gold,
                          blurRadius: 0,
                          spreadRadius: 6,
                        ),
                        BoxShadow(color: card, blurRadius: 0, spreadRadius: 3),
                      ]
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Upload / remove picture button (HTML `.ci-photo-row .btn`):
/// soft (upload) or ghost (remove), 48px, radius 14.
class _PhotoButton extends StatelessWidget {
  const _PhotoButton({
    required this.label,
    required this.icon,
    required this.filled,
    required this.pri,
    required this.soft,
    required this.line,
    required this.card,
    required this.ink,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool filled;
  final Color pri;
  final Color soft;
  final Color line;
  final Color card;
  final Color ink;

  /// Null while a picture upload is running, so the button is dead.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final background = filled ? soft : card;
    final foreground = filled ? pri : ink;
    return KhatwaPressScale(
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 48,
            decoration: filled
                ? null
                : BoxDecoration(
                    border: Border.all(color: line),
                    borderRadius: BorderRadius.circular(14),
                  ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 18, color: foreground),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: foreground,
                      fontFamily: AppTheme.fontFamily,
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

/// Daily wird section (HTML `.create-sec` + `.stepper` +
/// `.pages-quick` + `.khatmah-est`).
class _WirdCard extends StatelessWidget {
  const _WirdCard({
    required this.pages,
    required this.onPagesChanged,
    required this.pri,
    required this.soft,
    required this.line,
    required this.card,
    required this.ink,
    required this.muted,
    required this.isDark,
  });

  final int pages;
  final ValueChanged<int> onPagesChanged;
  final Color pri;
  final Color soft;
  final Color line;
  final Color card;
  final Color ink;
  final Color muted;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final goldSoft = isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft;
    final goldText = isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText;
    final days = (AppConstants.totalMushafPages / pages).ceil();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: card,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            l10n.dailyWirdLabel,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              // HTML section label line box is 17px.
              height: 1.21,
              color: ink,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 4),

          Text(
            l10n.dailyWirdHint,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.7,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: card,
              border: Border.all(color: line),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                _StepperButton(
                  key: const ValueKey<String>('pages-minus'),
                  label: '−',
                  background: soft,
                  foreground: ink,
                  onTap: () => onPagesChanged(pages - 1),
                ),
                Column(
                  children: <Widget>[
                    Text(
                      '$pages',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        // HTML `.sval b` line box is 27px; without
                        // this the number renders 34px tall and the
                        // stepper grows 4px.
                        height: 1.13,
                        color: ink,
                        fontFamily: AppTheme.fontFamily,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),

                    Text(
                      l10n.pagesPerDaySuffix,
                      style: TextStyle(
                        fontSize: 11,
                        // HTML `.sval span` line box is ~13px.
                        height: 1.18,
                        color: muted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ],
                ),
                _StepperButton(
                  key: const ValueKey<String>('pages-plus'),
                  label: '+',
                  background: soft,
                  foreground: ink,
                  onTap: () => onPagesChanged(pages + 1),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _quickPages.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 5,
              mainAxisSpacing: 7,
              crossAxisSpacing: 7,
              // HTML buttons are 44px tall (`min-height: 44px`).
              mainAxisExtent: 44,
            ),
            itemBuilder: (context, index) {
              final count = _quickPages[index];
              final selected = count == pages;
              return KhatwaPressScale(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => onPagesChanged(count),
                    borderRadius: BorderRadius.circular(12),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      height: 44,
                      decoration: BoxDecoration(
                        color: selected ? pri : soft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '$count',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? (isDark ? _darkOnPri : Colors.white)
                              : pri,
                          fontFamily: AppTheme.fontFamily,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: goldSoft,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              children: <Widget>[
                Icon(LucideIcons.bookOpen, size: 18, color: goldText),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.khatmahEstimate(days),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      // HTML estimate is 2 lines in a 52px box
                      // (11px padding each side): 15px per line.
                      height: 1.15,
                      color: goldText,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // The HTML estimate is a <p>, whose default 1em bottom
          // margin adds 13px below it inside the section.
          const SizedBox(height: 13),
        ],
      ),
    );
  }
}

/// Round stepper button (HTML `.sbtn`): 46px, soft background.
class _StepperButton extends StatelessWidget {
  const _StepperButton({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return KhatwaPressScale(
      pressedScale: 0.93,
      child: Material(
        color: background,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 46,
            height: 46,
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: foreground,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Privacy section (HTML `.create-sec` + `.priv-options`):
/// three full-width rows, always visible. The selected row has
/// a pri border + soft background; its icon tile fills pri and
/// its radio fills pri with a white check (dark: `#07332B`).
class _PrivacyCard extends StatelessWidget {
  const _PrivacyCard({
    required this.selected,
    required this.onSelected,
    required this.pri,
    required this.soft,
    required this.line,
    required this.card,
    required this.ink,
    required this.muted,
    required this.isDark,
  });

  final _PrivacyOption selected;
  final ValueChanged<_PrivacyChoice> onSelected;
  final Color pri;
  final Color soft;
  final Color line;
  final Color card;
  final Color ink;
  final Color muted;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: card,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            l10n.privacyLabel,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              // HTML section label line box is 17px.
              height: 1.21,
              color: ink,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            selected.hint,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.7,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 12),
          Column(
            children: <Widget>[
              for (
                int i = 0;
                i < _privacyOptions(l10n).length;
                i++
              ) ...<Widget>[
                if (i > 0) const SizedBox(height: 9),
                _PrivacyOptionRow(
                  key: ValueKey<String>(
                    'privacy-${_privacyOptions(l10n)[i].choice.name}',
                  ),
                  option: _privacyOptions(l10n)[i],
                  selected: _privacyOptions(l10n)[i].choice == selected.choice,
                  onTap: () => onSelected(_privacyOptions(l10n)[i].choice),
                  pri: pri,
                  soft: soft,
                  line: line,
                  card: card,
                  ink: ink,
                  muted: muted,
                  isDark: isDark,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _PrivacyOptionRow extends StatelessWidget {
  const _PrivacyOptionRow({
    super.key,
    required this.option,
    required this.selected,
    required this.onTap,
    required this.pri,
    required this.soft,
    required this.line,
    required this.card,
    required this.ink,
    required this.muted,
    required this.isDark,
  });

  final _PrivacyOption option;
  final bool selected;
  final VoidCallback onTap;
  final Color pri;
  final Color soft;
  final Color line;
  final Color card;
  final Color ink;
  final Color muted;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final checkColor = isDark ? _darkOnPri : Colors.white;
    return KhatwaPressScale(
      pressedScale: 0.99,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(17),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(
              horizontal: 13,
              // HTML row is 88.3px: 12px padding + 1.5px border
              // would give 89.4px with the 2.5px selected border,
              // so the padding is 11px to land on the same height.
              vertical: 11,
            ),
            constraints: const BoxConstraints(minHeight: 66),
            decoration: BoxDecoration(
              color: selected ? soft : card,
              border: Border.all(
                // HTML: 1.5px border + 1px inset shadow, both pri.
                color: selected ? pri : line,
                width: selected ? 2.5 : 1.5,
              ),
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
                    option.icon,
                    size: 20,
                    color: selected
                        ? (isDark ? _darkOnPri : Colors.white)
                        : pri,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        option.title,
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
                        option.description,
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
                  child: AnimatedOpacity(
                    opacity: selected ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: AnimatedScale(
                      scale: selected ? 1 : 0.5,
                      duration: const Duration(milliseconds: 180),
                      curve: const Cubic(0.34, 1.56, 0.64, 1),
                      child: Icon(
                        LucideIcons.check,
                        size: 13,
                        color: checkColor,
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

/// Create success overlay — the HTML `.fx` success popup, as
/// native Flutter motion (same pattern as the Today screen's
/// finish overlay):
///
/// * dimmed backdrop fading in (.25s);
/// * a centred card (300px, radius 28) springing in from scale
///   .85 / 18px down (.4s spring);
/// * a 96px ring whose green arc draws itself (.65s) around a
///   44px users icon that pops in at .25s;
/// * 28 gold/emerald/white confetti pieces falling for 1.5s;
/// * title 19px + detail 13.5px muted.
///
/// Auto-hides after 2s (the parent calls `onCreated` then).
class _CreateFx extends StatefulWidget {
  const _CreateFx({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  State<_CreateFx> createState() => _CreateFxState();
}

class _CreateFxState extends State<_CreateFx>
    with SingleTickerProviderStateMixin {
  static const List<Color> _confettiColors = <Color>[
    Color(0xFFC08A2E),
    Color(0xFFE7C26E),
    Color(0xFF0E5A4F),
    Color(0xFF4CC5A5),
    Colors.white,
  ];

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );

  late final List<({double left, double delay, Color color, double turn})>
  _pieces =
      List<({double left, double delay, Color color, double turn})>.generate(
        28,
        (i) {
          final seed = (i * 37 % 100) / 100;
          return (
            left: seed,
            delay: ((i * 13 % 35) / 100) / 1.9,
            color: _confettiColors[i % _confettiColors.length],
            turn: (i * 53 % 180).toDouble(),
          );
        },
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
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final track = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    return Positioned.fill(
      child: AbsorbPointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: const Duration(milliseconds: 250),
          builder: (context, fade, child) {
            return Opacity(opacity: fade, child: child);
          },
          // HTML `.fx`: ONE scrim layer — `rgba(5,20,15,.45)`, and no
          // blur (a full-screen BackdropFilter forces a saveLayer every
          // frame). The scrim is the inner Container's colour.
          child: Container(
            alignment: Alignment.center,
            child: RepaintBoundary(
              child: Container(
                color: const Color(0x7305140F),
                alignment: Alignment.center,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 400),
                  curve: const Cubic(0.34, 1.4, 0.64, 1),
                  builder: (context, t, child) {
                    return Transform.translate(
                      offset: Offset(0, 18 * (1 - t)),
                      child: Transform.scale(
                        scale: 0.85 + 0.15 * t,
                        child: child,
                      ),
                    );
                  },
                  child: Container(
                    width: 300,
                    padding: const EdgeInsets.fromLTRB(26, 30, 26, 24),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: <Widget>[
                        Positioned.fill(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(28),
                            child: AnimatedBuilder(
                              animation: _controller,
                              builder: (context, child) {
                                return Stack(
                                  children: <Widget>[
                                    for (final piece in _pieces)
                                      _ConfettiPiece(
                                        progress:
                                            ((_controller.value - piece.delay) /
                                                    0.79)
                                                .clamp(0.0, 1.0),
                                        left: piece.left,
                                        color: piece.color,
                                        turn: piece.turn,
                                      ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            SizedBox(
                              width: 96,
                              height: 96,
                              child: Stack(
                                alignment: Alignment.center,
                                children: <Widget>[
                                  TweenAnimationBuilder<double>(
                                    tween: Tween<double>(begin: 0, end: 1),
                                    duration: const Duration(milliseconds: 650),
                                    curve: const Cubic(0.16, 1, 0.3, 1),
                                    builder: (context, progress, child) {
                                      return CustomPaint(
                                        size: const Size(96, 96),
                                        painter: _RingPainter(
                                          progress: progress,
                                          trackColor: track,
                                          progressColor: KhatwaColors.success,
                                        ),
                                      );
                                    },
                                  ),
                                  TweenAnimationBuilder<double>(
                                    tween: Tween<double>(begin: 0, end: 1),
                                    duration: const Duration(milliseconds: 800),
                                    builder: (context, t, child) {
                                      // HTML fxIconPop (.55s, .25s delay):
                                      // 0%: scale .3, rotate -14°, opacity 0;
                                      // 60%: scale 1.18, rotate 4°,
                                      // opacity 1;
                                      // 100%: scale 1, rotate 0°.
                                      final delayed = ((t * 800 - 250) / 550)
                                          .clamp(0.0, 1.0);
                                      final double scale;
                                      final double rotation;
                                      final double opacity;
                                      if (delayed <= 0.6) {
                                        final q = Curves.easeOut.transform(
                                          delayed / 0.6,
                                        );
                                        scale = 0.3 + 0.88 * q;
                                        rotation =
                                            (-14 + 18 * q) * 3.14159 / 180;
                                        opacity = q;
                                      } else {
                                        final q = Curves.easeInOut.transform(
                                          (delayed - 0.6) / 0.4,
                                        );
                                        scale = 1.18 - 0.18 * q;
                                        rotation = (4 - 4 * q) * 3.14159 / 180;
                                        opacity = 1;
                                      }
                                      return Opacity(
                                        opacity: opacity,
                                        child: Transform.rotate(
                                          angle: rotation,
                                          child: Transform.scale(
                                            scale: scale,
                                            child: child,
                                          ),
                                        ),
                                      );
                                    },
                                    child: Icon(
                                      LucideIcons.users,
                                      size: 44,
                                      color: isDark
                                          ? KhatwaColors.successBright
                                          : KhatwaColors.success,
                                    ),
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
                                fontWeight: FontWeight.w700,
                                color: ink,
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              widget.detail,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.8,
                                color: muted,
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ConfettiPiece extends StatelessWidget {
  const _ConfettiPiece({
    required this.progress,
    required this.left,
    required this.color,
    required this.turn,
  });

  final double progress;
  final double left;
  final Color color;
  final double turn;

  static const Cubic _fallCurve = Cubic(0.2, 0.7, 0.4, 1);

  @override
  Widget build(BuildContext context) {
    // HTML confettiFall: 1.5s cubic-bezier(.2,.7,.4,1), 340px fall,
    // rotate 0→560deg, fade 1→0. [progress] is the linear 0..1
    // fall progress; [turn] is the piece's random starting angle.
    final eased = _fallCurve.transform(progress);
    return Positioned(
      left: left * 300,
      top: -12 + eased * 340,
      child: Opacity(
        opacity: 1 - eased,
        child: Transform.rotate(
          angle: (turn + eased * 560) * 3.14159 / 180,
          child: Container(
            width: 8,
            height: 13,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }
}

/// The success ring: a soft track circle with a green arc that
/// draws itself from the top as [progress] goes 0 → 1.
class _RingPainter extends CustomPainter {
  _RingPainter({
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
    const double stroke = 6;
    canvas
      ..drawCircle(
        center,
        42,
        Paint()
          ..color = trackColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      )
      ..drawArc(
        Rect.fromCircle(center: center, radius: 42),
        -1.5708,
        6.28318 * progress,
        false,
        Paint()
          ..color = progressColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
