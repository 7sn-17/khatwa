import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:khatwa/logic/providers/invalidation.dart';
import 'package:khatwa/logic/providers/member_profile_provider.dart';
import 'package:khatwa/logic/providers/reports_provider.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// Callback used by tests and callers that own the write.
typedef AdminAdjustWrite = Future<String?> Function({
  required bool increase,
  required int? pagesTarget,
  required int? pointsTarget,
  required bool autoPoints,
  required List<Map<String, Object?>> days,
  required String reason,
});

/// Full-screen admin adjustment flow: decrease with historical distribution
/// preview, or multi-day increase with equal distribution and per-day fields.
class AdminAdjustMemberScreen extends ConsumerStatefulWidget {
  const AdminAdjustMemberScreen({
    required this.userId,
    required this.memberName,
    required this.currentPoints,
    required this.currentPages,
    this.currentStreak = 0,
    this.currentPointer,
    this.groupId,
    this.onSubmit,
    this.onDone,
    super.key,
  });

  final String userId;
  final String memberName;
  final int currentPoints;
  final int currentPages;
  final int currentStreak;
  final int? currentPointer;
  final String? groupId;

  /// Optional injected write; null uses the reports repository.
  final AdminAdjustWrite? onSubmit;

  /// Extra caller invalidation after an accepted write.
  final VoidCallback? onDone;

  @override
  ConsumerState<AdminAdjustMemberScreen> createState() =>
      _AdminAdjustMemberScreenState();
}

class _DayEntry {
  _DayEntry(this.day)
    : pages = TextEditingController(),
      points = TextEditingController();

  final DateTime day;
  final TextEditingController pages;
  final TextEditingController points;

  String get key => _dayKey(day);

  void dispose() {
    pages.dispose();
    points.dispose();
  }
}

String _dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

class _AdminAdjustMemberScreenState
    extends ConsumerState<AdminAdjustMemberScreen> {
  _AdjustMode _mode = _AdjustMode.decrease;
  bool _autoPoints = true;
  bool _busy = false;
  String? _error;

  late final TextEditingController _pages = TextEditingController(
    text: widget.currentPages.toString(),
  );
  late final TextEditingController _points = TextEditingController(
    text: widget.currentPoints.toString(),
  );
  final TextEditingController _totalPages = TextEditingController();
  final TextEditingController _totalPoints = TextEditingController();
  final TextEditingController _reason = TextEditingController();
  late final TextEditingController _readingPage = TextEditingController(
    text: (widget.currentPointer ?? 0).toString(),
  );
  final List<_DayEntry> _days = <_DayEntry>[];

  @override
  void initState() {
    super.initState();
    _pages.addListener(_changed);
    _points.addListener(_changed);
    _totalPages.addListener(_changed);
    _totalPoints.addListener(_changed);
    _reason.addListener(_changed);
    _readingPage.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _pages
      ..removeListener(_changed)
      ..dispose();
    _points
      ..removeListener(_changed)
      ..dispose();
    _totalPages
      ..removeListener(_changed)
      ..dispose();
    _totalPoints
      ..removeListener(_changed)
      ..dispose();
    _reason
      ..removeListener(_changed)
      ..dispose();
    _readingPage
      ..removeListener(_changed)
      ..dispose();
    for (final d in _days) {
      d.dispose();
    }
    super.dispose();
  }

  int? _parse(TextEditingController c) => int.tryParse(c.text.trim());

  int get _sumPages =>
      _days.fold<int>(0, (sum, d) => sum + (_parse(d.pages) ?? 0));

  int get _sumPoints =>
      _days.fold<int>(0, (sum, d) => sum + (_parse(d.points) ?? 0));

  bool get _pagesReduction {
    final target = _parse(_pages);
    return target != null && target < widget.currentPages;
  }

  bool get _autoActive => _autoPoints && _pagesReduction;

  void _selectMode(_AdjustMode mode) {
    if (_busy) return;
    setState(() {
      _mode = mode;
      _error = null;
    });
  }

  void _addDay(DateTime day) {
    final d = _dateOnly(day);
    final today = _dateOnly(DateTime.now());
    if (d.isAfter(today)) return;
    if (_days.any((e) => _dayKey(e.day) == _dayKey(d))) return;
    final entry = _DayEntry(d);
    entry.pages.addListener(_changed);
    entry.points.addListener(_changed);
    setState(() {
      _days.add(entry);
      _days.sort((a, b) => b.day.compareTo(a.day));
    });
  }

  void _removeDay(_DayEntry entry) {
    if (_busy) return;
    setState(() {
      _days.remove(entry);
    });
    entry.dispose();
  }

  Future<void> _pickDay() async {
    if (_busy) return;
    final today = _dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: today,
      firstDate: DateTime(2020),
      lastDate: today,
      helpText: AppLocalizations.of(context).adminAdjustPickDayTitle,
    );
    if (picked != null && mounted) _addDay(picked);
  }

  void _distributeEqually() {
    final l10n = AppLocalizations.of(context);
    if (_days.isEmpty) {
      setState(() => _error = l10n.adminAdjustEqualNeedsDays);
      return;
    }
    final totalPages = _parse(_totalPages) ?? 0;
    final totalPoints = _parse(_totalPoints) ?? 0;
    if (totalPages <= 0 && totalPoints <= 0) {
      setState(() => _error = l10n.adminAdjustEqualNeedsTotal);
      return;
    }
    final n = _days.length;
    final basePages = totalPages ~/ n;
    final extraPages = totalPages % n;
    final basePoints = totalPoints ~/ n;
    final extraPoints = totalPoints % n;
    for (var i = 0; i < n; i++) {
      _days[i].pages.text = (basePages + (i < extraPages ? 1 : 0)).toString();
      _days[i].points.text = (basePoints + (i < extraPoints ? 1 : 0))
          .toString();
    }
    setState(() => _error = null);
  }

  Future<void> _send() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final reason = _reason.text.trim();
    final readingRaw = _readingPage.text.trim();
    final readingValue = readingRaw.isEmpty ? null : int.tryParse(readingRaw);
    if (readingRaw.isNotEmpty &&
        (readingValue == null || readingValue < 0 || readingValue > 604)) {
      setState(() => _error = l10n.adjustInvalidTarget);
      return;
    }
    final pointerChanged =
        (readingValue ?? widget.currentPointer) != widget.currentPointer;
    var increase = false;
    int? pagesTarget;
    int? pointsTarget;
    var autoPoints = false;
    final dayMaps = <Map<String, Object?>>[];

    if (_mode == _AdjustMode.decrease) {
      final pagesRaw = _pages.text.trim();
      final pointsRaw = _points.text.trim();
      final pagesValue = pagesRaw.isEmpty ? null : int.tryParse(pagesRaw);
      final pointsValue = pointsRaw.isEmpty ? null : int.tryParse(pointsRaw);
      if ((pagesRaw.isNotEmpty && pagesValue == null) ||
          (!_autoActive && pointsRaw.isNotEmpty && pointsValue == null)) {
        setState(() => _error = l10n.adjustInvalidTarget);
        return;
      }
      pagesTarget = pagesValue == widget.currentPages ? null : pagesValue;
      autoPoints = _autoActive;
      pointsTarget = autoPoints
          ? null
          : (pointsValue == widget.currentPoints ? null : pointsValue);
      if (pagesTarget == null && pointsTarget == null && !pointerChanged) {
        setState(() => _error = l10n.adjustNothingChanged);
        return;
      }
    } else {
      increase = true;
      final today = _dateOnly(DateTime.now());
      for (final d in _days) {
        if (d.day.isAfter(today)) {
          setState(() => _error = l10n.adminAdjustFutureNotAllowed);
          return;
        }
        final pRaw = d.pages.text.trim();
        final ptRaw = d.points.text.trim();
        final pVal = pRaw.isEmpty ? 0 : int.tryParse(pRaw);
        final ptVal = ptRaw.isEmpty ? 0 : int.tryParse(ptRaw);
        if (pVal == null || ptVal == null || pVal < 0 || ptVal < 0) {
          setState(() => _error = l10n.adjustInvalidTarget);
          return;
        }
        if (pVal == 0 && ptVal == 0) continue;
        dayMaps.add(<String, Object?>{
          'day': d.key,
          'pages': pVal,
          'points': ptVal,
        });
      }
      if (dayMaps.isEmpty && !pointerChanged) {
        setState(() => _error = l10n.adminAdjustNoDaysTotal);
        return;
      }
      final totalPagesRaw = _totalPages.text.trim();
      final totalPointsRaw = _totalPoints.text.trim();
      final totalPages = totalPagesRaw.isEmpty
          ? null
          : int.tryParse(totalPagesRaw);
      final totalPoints = totalPointsRaw.isEmpty
          ? null
          : int.tryParse(totalPointsRaw);
      if ((totalPagesRaw.isNotEmpty && totalPages == null) ||
          (totalPointsRaw.isNotEmpty && totalPoints == null)) {
        setState(() => _error = l10n.adjustInvalidTarget);
        return;
      }
      if ((totalPages != null && totalPages != _sumPages) ||
          (totalPoints != null && totalPoints != _sumPoints)) {
        setState(() => _error = l10n.adminAdjustTotalsMismatch);
        return;
      }
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    String? refusal;
    Map<String, Object?>? result;
    try {
      if (widget.onSubmit != null) {
        refusal = await widget.onSubmit!(
          increase: increase,
          pagesTarget: pagesTarget,
          pointsTarget: pointsTarget,
          autoPoints: autoPoints,
          days: dayMaps,
          reason: reason,
        );
      } else {
        final repo = ref.read(reportsRepositoryProvider);
        if (increase && dayMaps.isNotEmpty) {
          result = await repo.adjustMemberDays(
            userId: widget.userId,
            reason: reason,
            days: dayMaps,
            readingPage: readingValue,
          );
        } else {
          result = await repo.adjustMemberTotals(
            userId: widget.userId,
            pagesTarget: pagesTarget,
            pointsTarget: pointsTarget,
            autoPoints: autoPoints,
            reason: reason,
            readingPage: readingValue,
          );
        }
      }
    } on PostgrestException catch (error) {
      refusal = _errorText(l10n, error.message);
    } on Object {
      refusal = l10n.actionFailed;
    }
    if (!mounted) return;
    if (refusal != null) {
      setState(() {
        _busy = false;
        _error = refusal;
      });
      return;
    }

    ref
      ..invalidate(appAdminUsersProvider)
      ..invalidate(appAdminStatsProvider)
      ..invalidate(
        memberProfileProvider((userId: widget.userId, groupId: widget.groupId)),
      )
      ..invalidate(
        memberProfileProvider((userId: widget.userId, groupId: null)),
      );
    if (widget.groupId != null) {
      ref.invalidate(appAdminGroupMembersProvider(widget.groupId!));
    }
    KhatwaInvalidation.afterPoints(ref.invalidate, groupId: widget.groupId);
    widget.onDone?.call();
    if (result == null) {
      KhatwaToast.show(
        context,
        title: l10n.adjustSaved,
        type: ToastType.success,
      );
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _busy = false);
    await _showResult(l10n, result);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  Future<void> _showResult(
    AppLocalizations l10n,
    Map<String, Object?> result,
  ) async {
    int? number(String key) => (result[key] as num?)?.toInt();
    final lines = <String>[];
    if (number('points_before') != null && number('points_after') != null) {
      lines.add(
        l10n.adminAdjustResultPoints(
          number('points_before')!,
          number('points_after')!,
        ),
      );
    }
    if (number('pages_before') != null && number('pages_after') != null) {
      lines.add(
        l10n.adminAdjustResultPages(
          number('pages_before')!,
          number('pages_after')!,
        ),
      );
    }
    if (number('reading_page_before') != null &&
        number('reading_page_after') != null) {
      lines.add(
        l10n.adminAdjustResultPointer(
          number('reading_page_before')!,
          number('reading_page_after')!,
        ),
      );
    }
    final nextPage = number('next_page_after');
    if (nextPage != null) {
      lines.add(l10n.adminAdjustResultNextPage(nextPage));
    }
    final t = KhatwaTokens.of(context);
    await showKhatwaDialog<void>(
      context,
      barrierDismissible: false,
      barrierLabel: l10n.close,
      builder: (dialogContext) => KhatwaDialogCard(
        icon: Lu.circleCheck,
        title: l10n.adminAdjustResultTitle,
        closeLabel: l10n.done,
        onClose: () => Navigator.of(dialogContext).maybePop(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  line,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 13.5,
                    height: 1.6,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                  ),
                ),
              ),
            const SizedBox(height: 6),
            KhatwaButton(
              label: l10n.done,
              expand: true,
              onPressed: () => Navigator.of(dialogContext).maybePop(),
            ),
          ],
        ),
      ),
    );
  }

  String _errorText(AppLocalizations l10n, String message) {
    if (message.contains('forbidden')) return l10n.adjustNotAllowed;
    if (message.contains('reason_required')) return l10n.resetReasonTooShort;
    if (message.contains('insufficient_pages')) {
      return l10n.adjustInsufficientPages;
    }
    if (message.contains('nothing_changed')) return l10n.adjustNothingChanged;
    if (message.contains('auto_points_requires_page_reduction')) {
      return l10n.adjustAutoRequiresReduction;
    }
    if (message.contains('future_day_not_allowed')) {
      return l10n.adminAdjustFutureNotAllowed;
    }
    if (message.contains('invalid_') ||
        message.contains('negative_total') ||
        message.contains('days_required') ||
        message.contains('duplicate_day') ||
        message.contains('too_many_days')) {
      return l10n.adjustInvalidTarget;
    }
    return l10n.actionFailed;
  }

  InputDecoration _fieldDecoration(
    KhatwaTokens t, {
    String? label,
    String? helper,
    bool dense = false,
  }) => InputDecoration(
    labelText: label,
    helperText: helper,
    helperMaxLines: 2,
    counterText: '',
    isDense: dense,
    filled: true,
    fillColor: t.soft.withValues(alpha: 0.55),
    contentPadding: EdgeInsets.symmetric(
      horizontal: 14,
      vertical: dense ? 12 : 15,
    ),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: t.line),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: t.line),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: t.pri, width: 1.5),
    ),
    disabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: t.line.withValues(alpha: 0.6)),
    ),
  );

  Widget _sectionHeader(
    KhatwaTokens t,
    String title, {
    required IconData icon,
  }) => Row(
    children: <Widget>[
      Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: t.soft,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 17, color: t.pri),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          title,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: t.ink,
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Scaffold(
      key: const ValueKey('admin-adjust-member-screen'),
      backgroundColor: t.bg,
      appBar: AppBar(
        title: Text(l10n.adminAdjustScreenTitle(widget.memberName)),
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: Theme.of(context).colorScheme.onSurface,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: <Widget>[
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _summaryCard(l10n, t),
                    const SizedBox(height: 14),
                    _modeSelector(l10n, t),
                    const SizedBox(height: 14),
                    if (_mode == _AdjustMode.decrease)
                      _decreaseForm(l10n, t)
                    else
                      _increaseForm(l10n, t),
                    const SizedBox(height: 14),
                    _readingPageCard(l10n, t),
                    const SizedBox(height: 14),
                    _afterPreviewCard(l10n, t),
                    const SizedBox(height: 14),
                    _reasonCard(l10n, t),
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 12),
                      _errorBanner(t, _error!),
                    ],
                  ],
                ),
              ),
            ),
            _bottomBar(l10n, t),
          ],
        ),
      ),
    );
  }

  Widget _summaryCard(AppLocalizations l10n, KhatwaTokens t) {
    return KhatwaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: t.soft,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Icon(Lu.users, size: 20, color: t.pri),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.adminAdjustSummaryTitle,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: t.pri,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.memberName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: t.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: _statTile(
                  t,
                  l10n.adminAdjustCurrentPoints,
                  '${widget.currentPoints}',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _statTile(
                  t,
                  l10n.adminAdjustCurrentPages,
                  '${widget.currentPages}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: _statTile(
                  t,
                  l10n.adminAdjustCurrentStreak,
                  '${widget.currentStreak}',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _statTile(
                  t,
                  l10n.adminAdjustCurrentPointer,
                  widget.currentPointer == null
                      ? '—'
                      : '${widget.currentPointer}',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statTile(KhatwaTokens t, String label, String value) {
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: t.soft.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 11.5,
              color: t.muted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: t.ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeSelector(AppLocalizations l10n, KhatwaTokens t) {
    final hint = _mode == _AdjustMode.decrease
        ? l10n.adminAdjustDecreaseHint
        : l10n.adminAdjustIncreaseHint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SegTabs(
          labels: <String>[l10n.adminAdjustDecrease, l10n.adminAdjustIncrease],
          index: _mode == _AdjustMode.decrease ? 0 : 1,
          onChanged: (i) =>
              _selectMode(i == 0 ? _AdjustMode.decrease : _AdjustMode.increase),
          minHeight: 46,
        ),
        const SizedBox(height: 9),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(Lu.circleAlert, size: 15, color: t.muted),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                hint,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 12.5,
                  height: 1.7,
                  color: t.muted,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _decreaseForm(AppLocalizations l10n, KhatwaTokens t) {
    final pagesTarget = _parse(_pages);
    final pointsTarget = _parse(_points);
    final pagesDrop = pagesTarget != null && pagesTarget < widget.currentPages
        ? widget.currentPages - pagesTarget
        : 0;
    final pointsDrop =
        pointsTarget != null && pointsTarget < widget.currentPoints
        ? widget.currentPoints - pointsTarget
        : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        KhatwaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _sectionHeader(
                t,
                l10n.adminAdjustTargetsTitle,
                icon: Lu.slidersHorizontal,
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('adjust-pages-field'),
                controller: _pages,
                maxLength: 9,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 14,
                  color: t.ink,
                ),
                decoration: _fieldDecoration(t, label: l10n.adjustPagesLabel),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('adjust-points-field'),
                controller: _points,
                maxLength: 9,
                enabled: !_busy && !_autoActive,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 14,
                  color: t.ink,
                ),
                decoration: _fieldDecoration(
                  t,
                  label: l10n.adjustPointsLabel,
                  helper: _autoActive ? l10n.adjustPointsAutoHint : null,
                ),
              ),
              const SizedBox(height: 4),
              Material(
                color: t.soft.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: SwitchListTile.adaptive(
                  key: const ValueKey('adjust-auto-points'),
                  contentPadding: const EdgeInsetsDirectional.only(
                    start: 8,
                    end: 4,
                  ),
                  value: _autoActive,
                  onChanged: _pagesReduction && !_busy
                      ? (v) => setState(() => _autoPoints = v)
                      : null,
                  title: Text(
                    l10n.adjustAutoPoints,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: t.ink,
                    ),
                  ),
                  subtitle: Text(
                    l10n.adjustAutoPointsHint,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 11.5,
                      height: 1.6,
                      color: t.muted,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (pagesDrop > 0 || pointsDrop > 0) ...<Widget>[
          const SizedBox(height: 12),
          Container(
            key: const ValueKey('adjust-preview-card'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: t.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: t.soft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Icon(Lu.circleAlert, size: 16, color: t.pri),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        l10n.adminAdjustPreviewTitle,
                        style: TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: t.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (pagesDrop > 0)
                  _previewLine(t, l10n.adminAdjustPreviewPages(pagesDrop)),
                if (pointsDrop > 0 && !_autoActive)
                  _previewLine(t, l10n.adminAdjustPreviewPoints(pointsDrop)),
                if (_autoActive && pagesDrop > 0)
                  _previewLine(t, l10n.adminAdjustPreviewAuto),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _previewLine(KhatwaTokens t, String text) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: t.soft.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Lu.circleCheck, size: 15, color: t.pri),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12.5,
                height: 1.6,
                color: t.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _increaseForm(AppLocalizations l10n, KhatwaTokens t) {
    final today = _dateOnly(DateTime.now());
    final recent = List<DateTime>.generate(
      7,
      (i) => today.subtract(Duration(days: i)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        KhatwaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _sectionHeader(t, l10n.adminAdjustDaysTitle, icon: Lu.calendar),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final d in recent)
                    KhatwaChip(
                      label: _dayKey(d).substring(5),
                      selected: _days.any((e) => _dayKey(e.day) == _dayKey(d)),
                      onTap: _busy ? null : () => _addDay(d),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              KhatwaButton(
                key: const ValueKey('adjust-add-day'),
                label: l10n.adminAdjustPickDay,
                icon: Lu.plus,
                kind: KhatwaButtonKind.soft,
                expand: true,
                height: 44,
                onPressed: _busy ? null : () => unawaited(_pickDay()),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        KhatwaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _sectionHeader(
                t,
                l10n.adminAdjustTotalsTitle,
                icon: Lu.slidersHorizontal,
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      key: const ValueKey('adjust-total-pages'),
                      controller: _totalPages,
                      enabled: !_busy,
                      keyboardType: TextInputType.number,
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 14,
                        color: t.ink,
                      ),
                      decoration: _fieldDecoration(
                        t,
                        label: l10n.adminAdjustTotalPages,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('adjust-total-points'),
                      controller: _totalPoints,
                      enabled: !_busy,
                      keyboardType: TextInputType.number,
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 14,
                        color: t.ink,
                      ),
                      decoration: _fieldDecoration(
                        t,
                        label: l10n.adminAdjustTotalPoints,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              KhatwaButton(
                key: const ValueKey('adjust-distribute-equal'),
                label: l10n.adminAdjustDistributeEqual,
                icon: Lu.slidersHorizontal,
                kind: KhatwaButtonKind.soft,
                expand: true,
                height: 44,
                onPressed: _busy ? null : _distributeEqually,
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: t.pri.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(Lu.circleCheck, size: 16, color: t.pri),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        l10n.adminAdjustPerDaySum(_sumPages, _sumPoints),
                        key: const ValueKey('adjust-day-sum'),
                        style: TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: t.pri,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                l10n.adminAdjustSelectedDays,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: t.ink,
                ),
              ),
            ),
            if (_days.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: t.soft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${_days.length}',
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: t.pri,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (_days.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
            decoration: BoxDecoration(
              color: t.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: t.line),
            ),
            child: Column(
              children: <Widget>[
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: t.soft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Icon(Lu.calendar, size: 20, color: t.pri),
                ),
                const SizedBox(height: 10),
                Text(
                  l10n.adminAdjustNoDays,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.adminAdjustNoDaysHint,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 12,
                    height: 1.6,
                    color: t.muted,
                  ),
                ),
              ],
            ),
          )
        else
          for (final d in _days) _dayCard(d, l10n, t),
      ],
    );
  }

  Widget _dayCard(_DayEntry d, AppLocalizations l10n, KhatwaTokens t) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: t.soft,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Icon(Lu.calendar, size: 18, color: t.pri),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  d.key,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: t.ink,
                  ),
                ),
              ),
              SizedBox(
                width: 38,
                height: 38,
                child: IconButton(
                  tooltip: l10n.adminAdjustRemoveDay,
                  padding: EdgeInsets.zero,
                  onPressed: _busy ? null : () => _removeDay(d),
                  icon: Icon(Lu.x, size: 18, color: t.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: ValueKey('adjust-day-pages-${d.key}'),
                  controller: d.pages,
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 14,
                    color: t.ink,
                  ),
                  decoration: _fieldDecoration(
                    t,
                    label: l10n.adminAdjustDayPages,
                    dense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: ValueKey('adjust-day-points-${d.key}'),
                  controller: d.points,
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 14,
                    color: t.ink,
                  ),
                  decoration: _fieldDecoration(
                    t,
                    label: l10n.adminAdjustDayPoints,
                    dense: true,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _readingPageCard(AppLocalizations l10n, KhatwaTokens t) {
    final parsed = _parse(_readingPage);
    final next = parsed != null && parsed >= 0 && parsed < 604
        ? parsed + 1
        : null;
    return KhatwaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _sectionHeader(t, l10n.adminAdjustCurrentPointer, icon: Lu.users),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('adjust-reading-page-field'),
            controller: _readingPage,
            maxLength: 3,
            enabled: !_busy,
            keyboardType: TextInputType.number,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
            ],
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 14,
              color: t.ink,
            ),
            decoration: _fieldDecoration(
              t,
              label: l10n.adminAdjustCurrentPointer,
              helper: l10n.adminAdjustReadingPageHelper,
            ),
          ),
          if (next != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                l10n.adminAdjustNextPageShort(next),
                key: const ValueKey('adjust-next-page'),
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: t.pri,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _afterPreviewCard(AppLocalizations l10n, KhatwaTokens t) {
    final pointer = _parse(_readingPage);
    final safePointer = pointer != null && pointer >= 0 && pointer <= 604
        ? pointer
        : (widget.currentPointer ?? 0);
    int afterPages;
    int? afterPoints;
    if (_mode == _AdjustMode.decrease) {
      final p = _parse(_pages);
      afterPages = p == null ? widget.currentPages : p.clamp(0, 999999999);
      final pt = _parse(_points);
      afterPoints = _autoActive
          ? null
          : (pt == null ? widget.currentPoints : pt.clamp(0, 999999999));
    } else {
      afterPages = widget.currentPages + _sumPages;
      afterPoints = widget.currentPoints + _sumPoints;
    }
    Widget row(String label, String value, {bool accent = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12.5,
                color: t.muted,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              softWrap: true,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: accent ? t.pri : t.ink,
              ),
            ),
          ),
        ],
      ),
    );
    return Container(
      key: const ValueKey('adjust-after-preview'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _sectionHeader(t, l10n.adminAdjustAfterTitle, icon: Lu.circleCheck),
          const SizedBox(height: 10),
          row(
            l10n.adminAdjustCurrentPages,
            '${widget.currentPages} ← $afterPages',
          ),
          row(
            l10n.adminAdjustCurrentPoints,
            afterPoints == null
                ? l10n.adminAdjustAutoPointsAfter
                : '${widget.currentPoints} ← $afterPoints',
          ),
          row(
            l10n.adminAdjustCurrentPointer,
            '${widget.currentPointer ?? 0} ← $safePointer',
            accent: true,
          ),
          if (safePointer < 604)
            Text(
              l10n.adminAdjustNextPageShort(safePointer + 1),
              textAlign: TextAlign.right,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: t.pri,
              ),
            ),
        ],
      ),
    );
  }

  Widget _reasonCard(AppLocalizations l10n, KhatwaTokens t) {
    return KhatwaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _sectionHeader(t, l10n.adminAdjustReasonTitle, icon: Lu.circleAlert),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('adjust-reason-field'),
            controller: _reason,
            maxLines: 3,
            maxLength: 300,
            enabled: !_busy,
            textInputAction: TextInputAction.newline,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 14,
              color: t.ink,
            ),
            decoration: _fieldDecoration(t, label: l10n.adjustReasonHint),
          ),
        ],
      ),
    );
  }

  Widget _errorBanner(KhatwaTokens t, String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: t.danger.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.danger.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Lu.circleAlert, size: 16, color: t.danger),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              key: const ValueKey('adjust-error'),
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12.5,
                height: 1.6,
                fontWeight: FontWeight.w600,
                color: t.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar(AppLocalizations l10n, KhatwaTokens t) {
    String summary;
    if (_mode == _AdjustMode.decrease) {
      final p = _parse(_pages);
      final pt = _parse(_points);
      final bits = <String>[];
      if (p != null && p != widget.currentPages) {
        bits.add('${l10n.adminAdjustCurrentPages}: $p');
      }
      if (!_autoActive && pt != null && pt != widget.currentPoints) {
        bits.add('${l10n.adminAdjustCurrentPoints}: $pt');
      }
      summary = bits.isEmpty
          ? l10n.adjustCurrentTotals(widget.currentPoints, widget.currentPages)
          : bits.join(' · ');
    } else {
      summary = l10n.adminAdjustPerDaySum(_sumPages, _sumPoints);
    }
    return Container(
      decoration: BoxDecoration(
        color: t.card,
        border: Border(top: BorderSide(color: t.line)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: t.soft,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(Lu.circleCheck, size: 17, color: t.pri),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.adminAdjustSummaryLine,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 11.5,
                        color: t.muted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          KhatwaButton(
            key: const ValueKey('adjust-submit'),
            label: l10n.confirm,
            icon: Lu.check,
            expand: true,
            height: 50,
            busy: _busy,
            busyLabel: l10n.saving,
            onPressed: _busy ? null : () => unawaited(_send()),
          ),
        ],
      ),
    );
  }
}

enum _AdjustMode { decrease, increase }
