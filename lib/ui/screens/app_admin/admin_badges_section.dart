import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/verification_badge.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:khatwa/logic/providers/verification_badge_provider.dart';
import 'package:khatwa/ui/screens/app_admin/admin_sections.dart';
import 'package:khatwa/ui/screens/app_admin/admin_widgets.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/verification_badge.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// «شارات التوثيق» — edit each verification badge's name and description,
/// and switch the automatic blue badge for the all-time points leader on/off.
class AdminBadgesSection extends ConsumerStatefulWidget {
  /// Creates the section.
  const AdminBadgesSection({super.key});

  @override
  ConsumerState<AdminBadgesSection> createState() => _AdminBadgesSectionState();
}

class _AdminBadgesSectionState extends ConsumerState<AdminBadgesSection> {
  /// The last settled config row. It keeps the switch and copy current while
  /// the shared provider refreshes after a write.
  VerificationBadgeConfig? _override;
  bool _autoBusy = false;

  Future<void> _setAutoBlue(bool next) async {
    if (_autoBusy) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _autoBusy = true);
    VerificationBadgeConfig? updated;
    try {
      updated = await ref
          .read(appAdminRepositoryProvider)
          .updateVerificationBadgeConfig(autoBlueEnabled: next);
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _autoBusy = false);
      KhatwaToast.show(
        context,
        title: adminErrorText(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _autoBusy = false);
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      _autoBusy = false;
      if (updated != null) _override = updated;
    });
    ref
      ..invalidate(verificationBadgeConfigProvider)
      ..invalidate(verificationBadgesProvider);
    KhatwaToast.show(
      context,
      title: next
          ? l10n.adminBadgesAutoBlueEnabledToast
          : l10n.adminBadgesAutoBlueDisabledToast,
      type: ToastType.success,
    );
  }

  Future<void> _editBadge(
    VerificationBadgeTier tier,
    VerificationBadgeConfig config,
  ) async {
    final l10n = AppLocalizations.of(context);
    final updated = await showAdminSheet<VerificationBadgeConfig>(
      context,
      title: l10n.adminBadgesEditTitle(
        verificationBadgeTitle(l10n, tier, config),
      ),
      child: _EditBadgeSheet(
        tier: tier,
        initialName: verificationBadgeTitle(l10n, tier, config),
        initialDescription: verificationBadgeDetail(l10n, tier, config),
      ),
    );
    if (updated == null || !mounted) return;
    setState(() => _override = updated);
    ref.invalidate(verificationBadgeConfigProvider);
    KhatwaToast.show(
      context,
      title: l10n.adminBadgesSaved,
      type: ToastType.success,
    );
  }

  void _refresh() {
    setState(() => _override = null);
    ref.invalidate(verificationBadgeConfigProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final state = ref.watch(verificationBadgeConfigProvider);
    final config = _override ?? state.value;

    Widget body;
    if (config != null) {
      body = _BadgesBody(
        config: config,
        autoBusy: _autoBusy,
        onAutoBlue: (value) => unawaited(_setAutoBlue(value)),
        onEdit: (tier) => unawaited(_editBadge(tier, config)),
      );
    } else {
      body = state.when(
        loading: () => const AdminLoading(),
        error: (_, _) => AdminNotice(
          message: l10n.adminDashLoadFailed,
          icon: LucideIcons.circleAlert,
          onRetry: _refresh,
        ),
        data: (value) => value == null
            ? AdminNotice(message: l10n.adminDashLoadFailed, onRetry: _refresh)
            : _BadgesBody(
                config: value,
                autoBusy: _autoBusy,
                onAutoBlue: (next) => unawaited(_setAutoBlue(next)),
                onEdit: (tier) => unawaited(_editBadge(tier, value)),
              ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        KhatwaSpace.page,
        6,
        KhatwaSpace.page,
        KhatwaSpace.subBottom,
      ),
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Text(
                l10n.adminBadgesSummary,
                softWrap: true,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 12.5,
                  height: 1.55,
                  color: t.muted,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Tooltip(
              message: l10n.adminDashRefresh,
              child: Material(
                color: t.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: t.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _refresh,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(LucideIcons.refreshCw, size: 18, color: t.ink),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        body,
      ],
    );
  }
}

class _BadgesBody extends StatelessWidget {
  const _BadgesBody({
    required this.config,
    required this.autoBusy,
    required this.onAutoBlue,
    required this.onEdit,
  });

  final VerificationBadgeConfig config;
  final bool autoBusy;
  final ValueChanged<bool> onAutoBlue;
  final ValueChanged<VerificationBadgeTier> onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: t.card,
            borderRadius: BorderRadius.circular(KhatwaRadii.card),
            border: Border.all(color: t.line),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.adminBadgesAutoBlueTitle,
                      softWrap: true,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.adminBadgesAutoBlueBody,
                      softWrap: true,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 12,
                        height: 1.65,
                        color: t.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Switch(
                key: const ValueKey<String>('badge_auto_blue_switch'),
                value: config.autoBlueEnabled,
                onChanged: autoBusy ? null : onAutoBlue,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final tier in VerificationBadgeTier.values) ...<Widget>[
          _BadgeCopyCard(
            tier: tier,
            config: config,
            onEdit: () => onEdit(tier),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _BadgeCopyCard extends StatelessWidget {
  const _BadgeCopyCard({
    required this.tier,
    required this.config,
    required this.onEdit,
  });

  final VerificationBadgeTier tier;
  final VerificationBadgeConfig config;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(KhatwaRadii.card),
        border: Border.all(color: t.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          VerificationBadgeGlyph(tier: tier, size: 34),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  verificationBadgeTitle(l10n, tier, config),
                  softWrap: true,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  verificationBadgeDetail(l10n, tier, config).isEmpty
                      ? l10n.adminBadgesNoDescription
                      : verificationBadgeDetail(l10n, tier, config),
                  softWrap: true,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 12,
                    height: 1.65,
                    color: verificationBadgeDetail(l10n, tier, config).isEmpty
                        ? t.muted.withValues(alpha: 0.7)
                        : t.muted,
                    fontStyle:
                        verificationBadgeDetail(l10n, tier, config).isEmpty
                        ? FontStyle.italic
                        : FontStyle.normal,
                  ),
                ),
                const SizedBox(height: 9),
                AdminCardAction(
                  key: ValueKey<String>('badge_edit_${tier.wire}'),
                  label: l10n.adminBadgesEdit,
                  icon: LucideIcons.pencil,
                  onPressed: onEdit,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EditBadgeSheet extends ConsumerStatefulWidget {
  const _EditBadgeSheet({
    required this.tier,
    required this.initialName,
    required this.initialDescription,
  });

  final VerificationBadgeTier tier;
  final String initialName;
  final String initialDescription;

  @override
  ConsumerState<_EditBadgeSheet> createState() => _EditBadgeSheetState();
}

class _EditBadgeSheetState extends ConsumerState<_EditBadgeSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initialName,
  );
  late final TextEditingController _description = TextEditingController(
    text: widget.initialDescription,
  );
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final name = _name.text.trim();
    final description = _description.text.trim();
    if (name.isEmpty) {
      setState(() => _error = l10n.adminBadgesNameRequired);
      return;
    }
    if (name.length > 60) {
      setState(() => _error = l10n.adminBadgesNameTooLong);
      return;
    }
    if (description.length > 240) {
      setState(() => _error = l10n.adminBadgesDescriptionTooLong);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    VerificationBadgeConfig? updated;
    try {
      updated = await ref
          .read(appAdminRepositoryProvider)
          .updateVerificationBadgeConfig(
            badge: widget.tier.wire,
            name: name,
            description: description,
          );
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = adminErrorText(l10n, error.error);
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
    if (updated == null) {
      setState(() {
        _busy = false;
        _error = l10n.errorGeneric;
      });
      return;
    }
    Navigator.of(context).pop(updated);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey<String>('badge_name_field'),
          controller: _name,
          enabled: !_busy,
          maxLength: 60,
          textInputAction: TextInputAction.next,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 14,
            color: t.ink,
          ),
          decoration: InputDecoration(
            labelText: l10n.adminBadgesNameLabel,
            hintText: l10n.adminBadgesNameHint,
            counterText: '',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey<String>('badge_description_field'),
          controller: _description,
          enabled: !_busy,
          maxLength: 240,
          minLines: 3,
          maxLines: 5,
          textInputAction: TextInputAction.newline,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 14,
            height: 1.5,
            color: t.ink,
          ),
          decoration: InputDecoration(
            labelText: l10n.adminBadgesDescriptionLabel,
            hintText: l10n.adminBadgesDescriptionHint,
            counterText: '',
            alignLabelWithHint: true,
            border: const OutlineInputBorder(),
          ),
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12.5,
              height: 1.7,
              fontWeight: FontWeight.w700,
              color: t.danger,
            ),
          ),
        ],
        const SizedBox(height: 14),
        KhatwaButton(
          key: const ValueKey<String>('badge_save_button'),
          label: l10n.adminBadgesSave,
          busyLabel: l10n.adminBadgesSaving,
          icon: LucideIcons.check,
          expand: true,
          busy: _busy,
          onPressed: () => unawaited(_save()),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}
