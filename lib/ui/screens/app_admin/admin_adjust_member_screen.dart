import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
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
  final List<_DayEntry> _days = <_DayEntry>[];

  static const int minReasonChars = 5;

  @override
  void initState() {
    super.initState();
    _pages.addListener(_changed);
    _points.addListener(_changed);
    _totalPages.addListener(_changed);
    _totalPoints.addListener(_changed);
    _reason.addListener(_changed);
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

  bool get _reasonOk => _reason.text.trim().length >= minReasonChars;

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
    if (!_reasonOk) {
      setState(() => _error = l10n.resetReasonTooShort);
      return;
    }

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
      if (pagesTarget == null && pointsTarget == null) {
        setState(() => _error = l10n.adjustNothingChanged);
        return;
      }
    } else {
      increase = true;
      if (_days.isEmpty) {
        setState(() => _error = l10n.adminAdjustNoDaysTotal);
        return;
      }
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
      if (dayMaps.isEmpty) {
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
        if (increase) {
          await repo.adjustMemberDays(
            userId: widget.userId,
            reason: reason,
            days: dayMaps,
          );
        } else {
          await repo.adjustMemberTotals(
            userId: widget.userId,
            pagesTarget: pagesTarget,
            pointsTarget: pointsTarget,
            autoPoints: autoPoints,
            reason: reason,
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
    widget.onDone?.call();
    KhatwaToast.show(context, title: l10n.adjustSaved, type: ToastType.success);
    Navigator.of(context).pop(true);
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Scaffold(
      key: const ValueKey('admin-adjust-member-screen'),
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
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _summaryCard(l10n, t),
                    const SizedBox(height: 14),
                    SegTabs(
                      labels: <String>[
                        l10n.adminAdjustDecrease,
                        l10n.adminAdjustIncrease,
                      ],
                      index: _mode == _AdjustMode.decrease ? 0 : 1,
                      onChanged: (i) => _selectMode(
                        i == 0 ? _AdjustMode.decrease : _AdjustMode.increase,
                      ),
                      minHeight: 44,
                    ),
                    const SizedBox(height: 12),
                    if (_mode == _AdjustMode.decrease)
                      _decreaseForm(l10n, t)
                    else
                      _increaseForm(l10n, t),
                    const SizedBox(height: 12),
                    _reasonField(l10n, t),
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        _error!,
                        key: const ValueKey('adjust-error'),
                        style: TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 13,
                          color: t.danger,
                        ),
                      ),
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
          Text(
            l10n.adminAdjustSummaryTitle,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: t.pri,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              _statPill(
                t,
                l10n.adminAdjustCurrentPoints,
                '${widget.currentPoints}',
              ),
              _statPill(
                t,
                l10n.adminAdjustCurrentPages,
                '${widget.currentPages}',
              ),
              _statPill(
                t,
                l10n.adminAdjustCurrentStreak,
                '${widget.currentStreak}',
              ),
              _statPill(
                t,
                l10n.adminAdjustCurrentPointer,
                widget.currentPointer == null
                    ? '—'
                    : '${widget.currentPointer}',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statPill(KhatwaTokens t, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: t.soft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            value,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: t.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 11,
              color: t.muted,
            ),
          ),
        ],
      ),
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
        Text(
          l10n.adminAdjustDecreaseHint,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 12.5,
            height: 1.7,
            color: t.muted,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('adjust-pages-field'),
          controller: _pages,
          maxLength: 9,
          enabled: !_busy,
          keyboardType: TextInputType.number,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
          ],
          decoration: InputDecoration(
            labelText: l10n.adjustPagesLabel,
            counterText: '',
            border: const OutlineInputBorder(),
          ),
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
          decoration: InputDecoration(
            labelText: l10n.adjustPointsLabel,
            helperText: _autoActive ? l10n.adjustPointsAutoHint : null,
            helperMaxLines: 3,
            counterText: '',
            border: const OutlineInputBorder(),
          ),
        ),
        SwitchListTile.adaptive(
          key: const ValueKey('adjust-auto-points'),
          contentPadding: EdgeInsets.zero,
          value: _autoActive,
          onChanged: _pagesReduction && !_busy
              ? (v) => setState(() => _autoPoints = v)
              : null,
          title: Text(
            l10n.adjustAutoPoints,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: t.ink,
            ),
          ),
          subtitle: Text(
            l10n.adjustAutoPointsHint,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12,
              height: 1.6,
              color: t.muted,
            ),
          ),
        ),
        if (pagesDrop > 0 || pointsDrop > 0) ...<Widget>[
          const SizedBox(height: 6),
          Container(
            key: const ValueKey('adjust-preview-card'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: t.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: t.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.adminAdjustPreviewTitle,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: t.ink,
                  ),
                ),
                const SizedBox(height: 6),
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
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Lu.circleAlert, size: 14, color: t.pri),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12.5,
                height: 1.6,
                color: t.muted,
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
        Text(
          l10n.adminAdjustIncreaseHint,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 12.5,
            height: 1.7,
            color: t.muted,
          ),
        ),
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
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: KhatwaButton(
            key: const ValueKey('adjust-add-day'),
            label: l10n.adminAdjustPickDay,
            icon: Lu.calendar,
            kind: KhatwaButtonKind.soft,
            height: 44,
            onPressed: _busy ? null : () => unawaited(_pickDay()),
          ),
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
                decoration: InputDecoration(
                  labelText: l10n.adminAdjustTotalPages,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey('adjust-total-points'),
                controller: _totalPoints,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: InputDecoration(
                  labelText: l10n.adminAdjustTotalPoints,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: KhatwaButton(
            key: const ValueKey('adjust-distribute-equal'),
            label: l10n.adminAdjustDistributeEqual,
            icon: Lu.slidersHorizontal,
            kind: KhatwaButtonKind.soft,
            height: 44,
            onPressed: _busy ? null : _distributeEqually,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          l10n.adminAdjustSelectedDays,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: t.ink,
          ),
        ),
        const SizedBox(height: 6),
        if (_days.isEmpty)
          Text(
            l10n.adminAdjustNoDays,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12.5,
              color: t.muted,
            ),
          )
        else
          for (final d in _days) _dayCard(d, l10n, t),
        const SizedBox(height: 6),
        Text(
          l10n.adminAdjustPerDaySum(_sumPages, _sumPoints),
          key: const ValueKey('adjust-day-sum'),
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: t.pri,
          ),
        ),
      ],
    );
  }

  Widget _dayCard(_DayEntry d, AppLocalizations l10n, KhatwaTokens t) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: t.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Lu.calendar, size: 16, color: t.pri),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    d.key,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: t.ink,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(context)
                      .deleteButtonTooltip,
                  onPressed: _busy ? null : () => _removeDay(d),
                  icon: Icon(Lu.x, size: 18, color: t.muted),
                ),
              ],
            ),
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
                    decoration: InputDecoration(
                      labelText: l10n.adminAdjustDayPages,
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: ValueKey('adjust-day-points-${d.key}'),
                    controller: d.points,
                    enabled: !_busy,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    decoration: InputDecoration(
                      labelText: l10n.adminAdjustDayPoints,
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _reasonField(AppLocalizations l10n, KhatwaTokens t) {
    return TextField(
      key: const ValueKey('adjust-reason-field'),
      controller: _reason,
      maxLines: 3,
      maxLength: 300,
      enabled: !_busy,
      textInputAction: TextInputAction.newline,
      decoration: InputDecoration(
        labelText: l10n.adjustReasonHint,
        counterText: '',
        border: const OutlineInputBorder(),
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
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            summary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: t.ink,
            ),
          ),
          const SizedBox(height: 8),
          KhatwaButton(
            key: const ValueKey('adjust-submit'),
            label: l10n.confirm,
            icon: Lu.check,
            expand: true,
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
