import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:khatwa/core/media/png_check.dart';
import 'package:khatwa/core/share/share_qr_badge.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// The facts the certificate artwork draws, mapped from an archived round's
/// server payload.
///
/// A plain presentation model on purpose: the screen that opens the sheet maps
/// the payload into it, so this file never touches a data-layer type.
class CertificateData {
  /// Creates a certificate's data.
  const CertificateData({
    required this.group,
    required this.number,
    required this.pages,
    required this.pagesPerDay,
    required this.memberCount,
    required this.members,
    this.startedDay,
    this.finishedDay,
  });

  /// The group's name when the round closed.
  final String group;

  /// The round number (`الختمة N`).
  final int number;

  /// The pages the round covered (604 in a full khatmah).
  final int pages;

  /// The group's daily wird during the round.
  final int pagesPerDay;

  /// How many members read in the round.
  final int memberCount;

  /// Everyone who read in the round, with the pages each one read.
  final List<CertificateMember> members;

  /// The Damascus day the round started, when the payload carried it.
  final DateTime? startedDay;

  /// The Damascus day the round finished, when the payload carried it.
  final DateTime? finishedDay;
}

/// One participant row on a certificate.
class CertificateMember {
  /// Creates one participant row.
  const CertificateMember({
    required this.name,
    required this.pagesRead,
    required this.completed,
  });

  /// The member's name at the time the round closed.
  final String name;

  /// The pages they read in the round.
  final int pagesRead;

  /// Whether they reached the end of the mushaf in the round.
  final bool completed;
}

/// The certificate of one finished khatmah, drawn natively and shared as a
/// real image.
///
/// There is no server image and no gallery plugin: the artwork is the app's own
/// design, captured from a `RepaintBoundary` at 3× and either shared through
/// the system share sheet or written into the app's documents directory with
/// `path_provider`. A saved certificate is therefore a real file in the app's
/// storage, and the share sheet is how a user puts it in their gallery.
class CertificateSheet extends StatefulWidget {
  /// Creates the certificate sheet for [data].
  const CertificateSheet({required this.data, super.key});

  /// The facts to draw.
  final CertificateData data;

  /// The image-only share payload: the PNG alone, no caption or subject.
  static ShareParams shareParamsFor(File file) =>
      ShareParams(files: <XFile>[XFile(file.path, mimeType: 'image/png')]);

  /// Opens the certificate for one archived round as a sheet.
  static Future<void> show(BuildContext context, CertificateData data) async {
    try {
      await precacheImage(
        const AssetImage('assets/icon/app_icon.png'),
        context,
      );
    } on Object {
      // The badge still paints its QR, name and icon ring if the asset fails.
    }
    if (!context.mounted) return;
    await showKhatwaSheet<void>(
      context,
      builder: (_) => CertificateSheet(data: data),
    );
  }

  @override
  State<CertificateSheet> createState() => _CertificateSheetState();
}

/// Which export a press started, so the right control shows its spinner.
enum _Export { share, save }

class _CertificateSheetState extends State<CertificateSheet> {
  /// The captured image's crispness: three times the drawn size — but never
  /// past the GPU's texture limit. A khatmah round can carry up to 50 members,
  /// so the artwork can be several thousand logical pixels tall; at a flat 3x
  /// that exceeds the limit and `toImage` fails, and a failed capture is worse
  /// than a smaller, real image. The base ratio is therefore derived from the
  /// drawn size, and [_retryScale] steps it further down only when the result
  /// proves incomplete.
  static const double _maxPixelRatio = 3;
  static const double _maxTextureSide = 4096;

  /// The ratios tried, best first, each a fraction of the safe one.
  ///
  /// The GPU's real texture limit is not exposed to Dart, so the safest thing
  /// a capture can do is prove its own result and step down: the first attempt
  /// keeps full quality on a capable device, and the last is small enough for
  /// any Android GPU.
  static const List<double> _retryScale = <double>[1, 0.75, 0.55, 0.4];

  /// The crispness to capture [boundary] at, inside the texture limit.
  double _ratioFor(RenderRepaintBoundary boundary) {
    final size = boundary.size;
    final longest = size.width > size.height ? size.width : size.height;
    if (longest <= 0) return _maxPixelRatio;
    final safe = _maxTextureSide / longest;
    return safe >= _maxPixelRatio
        ? _maxPixelRatio
        : safe.clamp(1, _maxPixelRatio);
  }

  /// The design's control height, matching `KhatwaGoldButton` and the theme.
  static const double _buttonHeight = 52;

  /// The boundary captured for the exported image.
  final GlobalKey _artworkKey = GlobalKey();

  /// The export running right now, or null when the controls are idle.
  _Export? _busy;

  /// The file name every certificate is written under; it carries the round,
  /// so a group's rounds never overwrite one another.
  String get _fileName => 'khatwa_certificate_${widget.data.number}.png';

  @override
  Widget build(BuildContext context) {
    if (widget.data.members.isEmpty) {
      return const _UnavailableNotice();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        RepaintBoundary(
          key: _artworkKey,
          child: _CertificateArtwork(data: widget.data),
        ),
        const SizedBox(height: KhatwaSpace.rowX),
        Row(
          children: <Widget>[
            Expanded(
              child: _ExportButton(
                label: _l10n(context).certificateShare,
                icon: LucideIcons.share2,
                busy: _busy == _Export.share,
                onPressed: _busy == null
                    ? () => unawaited(_run(_Export.share))
                    : null,
              ),
            ),
            const SizedBox(width: KhatwaSpace.row),
            Expanded(
              child: _ExportButton(
                label: _l10n(context).certificateSave,
                icon: LucideIcons.download,
                outline: true,
                busy: _busy == _Export.save,
                onPressed: _busy == null
                    ? () => unawaited(_run(_Export.save))
                    : null,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Runs one export: capture, then share or save, then report the outcome.
  ///
  /// The control is dead until this finishes, and nothing is claimed before the
  /// image really exists — a capture that cannot be taken says so instead of
  /// sharing or saving a file that was never made.
  Future<void> _run(_Export action) async {
    if (_busy != null) return;
    final strings = _l10n(context);
    setState(() => _busy = action);
    try {
      final bytes = await _capturePng();
      if (bytes == null) {
        _failed(strings);
        return;
      }
      if (action == _Export.share) {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$_fileName');
        await file.writeAsBytes(bytes, flush: true);
        if (!mounted) return;
        await SharePlus.instance.share(CertificateSheet.shareParamsFor(file));
      } else {
        final dir = await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/$_fileName');
        await file.writeAsBytes(bytes, flush: true);
        if (!mounted) return;
        KhatwaToast.show(
          context,
          title: strings.certificateSavedTitle,
          detail: strings.certificateSavedDetail,
          type: ToastType.success,
          icon: LucideIcons.check,
        );
      }
    } on Object {
      _failed(strings);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// Captures the artwork as a PNG, or null when it cannot be taken right now.
  ///
  /// `toImage` reads the layer that already exists, so it must never run on a
  /// frame that is still being painted, and its result must be **checked**
  /// before it is shared: a GPU whose texture limit is smaller than the one
  /// asked for hands back a clamped or partly empty image instead of failing,
  /// which is exactly how a certificate could arrive with missing text or
  /// elements. So: wait for the frame the tap started to finish, then take the
  /// image, verify it (the requested size, and a complete PNG), and step the
  /// ratio down until it is genuinely whole. The last attempt is small enough
  /// for any Android GPU, so a weak device gets a real image rather than a
  /// corrupt one.
  Future<Uint8List?> _capturePng() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return null;

    // A sheet that has just opened may not have painted its artwork yet.
    // Waiting a few frames costs nothing and keeps the first attempt at full
    // quality, instead of treating "not painted yet" as a clipping GPU.
    for (var frame = 0; frame < 3; frame++) {
      final object = _artworkKey.currentContext?.findRenderObject();
      if (object is RenderRepaintBoundary && !object.debugNeedsPaint) break;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return null;
    }

    for (final scale in _retryScale) {
      final object = _artworkKey.currentContext?.findRenderObject();
      if (object is! RenderRepaintBoundary) return null;
      if (object.debugNeedsPaint) continue;
      final ratio = (_ratioFor(object) * scale).clamp(0.3, _maxPixelRatio);
      final expectedWidth = (object.size.width * ratio).round();
      final expectedHeight = (object.size.height * ratio).round();
      try {
        final image = await object.toImage(pixelRatio: ratio);
        try {
          // A texture the GPU could not hold comes back smaller than asked.
          if (image.width + 1 < expectedWidth ||
              image.height + 1 < expectedHeight) {
            continue;
          }
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) continue;
          final bytes = data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
          if (!isCompletePng(bytes)) continue;
          return bytes;
        } finally {
          image.dispose();
        }
      } on Object {
        // Try the next, smaller size.
      }
    }
    return null;
  }

  /// One clean sentence for a failed export; never a fake success.
  void _failed(AppLocalizations strings) {
    if (!mounted) return;
    KhatwaToast.show(
      context,
      title: strings.certificateFailed,
      type: ToastType.error,
    );
  }
}

/// The localizations for the current frame, as this file's helpers want them.
AppLocalizations _l10n(BuildContext context) => AppLocalizations.of(context);

/// A framed row of gold-bordered export controls; both go dead while one runs.
class _ExportButton extends StatelessWidget {
  const _ExportButton({
    required this.label,
    required this.icon,
    required this.busy,
    required this.onPressed,
    this.outline = false,
  });

  final String label;
  final IconData icon;
  final bool busy;
  final VoidCallback? onPressed;
  final bool outline;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final onAccent = isDark ? const Color(0xFF07332B) : Colors.white;
    final ink = outline ? accent : onAccent;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(KhatwaRadii.button),
    );
    final content = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (busy)
          KhatwaSpinner(color: ink, size: 18)
        else
          Icon(icon, size: 18, color: ink),
        const SizedBox(width: KhatwaSpace.row),
        Flexible(
          child: Text(
            busy ? _l10n(context).certificatePreparing : label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: KhatwaText.rowTitle(ink),
          ),
        ),
      ],
    );
    return SizedBox(
      height: _CertificateSheetState._buttonHeight,
      child: outline
          ? OutlinedButton(
              onPressed: onPressed,
              style: OutlinedButton.styleFrom(
                foregroundColor: accent,
                side: BorderSide(color: accent),
                shape: shape,
              ),
              child: content,
            )
          : ElevatedButton(
              onPressed: onPressed,
              style: ElevatedButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: onAccent,
                disabledBackgroundColor: accent.withValues(alpha: 0.6),
                disabledForegroundColor: onAccent,
                elevation: 0,
                shape: shape,
              ),
              child: content,
            ),
    );
  }
}

/// The certificate artwork — the app's own design, never a placeholder image.
///
/// It reads as a certificate: the emerald ground and gold frame, the title, the
/// group's name, «الختمة N», the round's dates in both calendars, the daily
/// wird, the number of participants, and every participant with the pages they
/// read. It draws the whole member list in one flowing column, so a round with
/// fifty members is captured in full rather than cut off.
class _CertificateArtwork extends StatelessWidget {
  const _CertificateArtwork({required this.data});

  final CertificateData data;

  @override
  Widget build(BuildContext context) {
    final strings = _l10n(context);
    final tokens = KhatwaTokens.of(context);
    const cream = KhatwaColors.darkInk;
    const muted = KhatwaColors.darkMuted;
    final gold = tokens.gold2;
    final gregorian = _gregorian(context);
    final hijri = _hijri(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(KhatwaSpace.page),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[tokens.hero, KhatwaColors.heroDeep],
        ),
        borderRadius: BorderRadius.circular(KhatwaRadii.card),
        border: Border.all(color: tokens.gold),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            strings.certificateTitle,
            textAlign: TextAlign.center,
            style: KhatwaText.screenTitle(gold),
          ),
          const SizedBox(height: KhatwaSpace.labelBottom),
          Text(
            strings.certificateSubtitle,
            textAlign: TextAlign.center,
            style: KhatwaText.meta(muted),
          ),
          const SizedBox(height: KhatwaSpace.card),
          Divider(color: tokens.gold),
          const SizedBox(height: KhatwaSpace.card),
          Text(
            data.group,
            textAlign: TextAlign.center,
            style: KhatwaText.profileName(cream),
          ),
          const SizedBox(height: KhatwaSpace.row),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: KhatwaSpace.rowX,
                vertical: KhatwaSpace.labelBottom,
              ),
              decoration: BoxDecoration(
                border: Border.all(color: gold),
                borderRadius: BorderRadius.circular(KhatwaRadii.pill),
              ),
              child: Text(
                strings.khatmahRound(data.number),
                style: KhatwaText.rowValue(gold),
              ),
            ),
          ),
          if (gregorian != null) ...<Widget>[
            const SizedBox(height: KhatwaSpace.card),
            Text(
              strings.certificatePeriodLabel,
              textAlign: TextAlign.center,
              style: KhatwaText.sectionLabel(muted),
            ),
            const SizedBox(height: KhatwaSpace.labelBottom),
            Text(
              gregorian,
              textAlign: TextAlign.center,
              style: KhatwaText.rowTitle(cream),
            ),
            if (hijri != null) ...<Widget>[
              const SizedBox(height: KhatwaSpace.labelBottom),
              Text(
                hijri,
                textAlign: TextAlign.center,
                style: KhatwaText.meta(muted),
              ),
            ],
          ],
          const SizedBox(height: KhatwaSpace.card),
          Row(
            children: <Widget>[
              Expanded(
                child: _Fact(
                  value: '${data.pages}',
                  label: strings.pages,
                  color: gold,
                  muted: muted,
                ),
              ),
              Expanded(
                child: _Fact(
                  value: '${data.pagesPerDay}',
                  label: strings.pagesPerDaySuffix,
                  color: gold,
                  muted: muted,
                ),
              ),
              Expanded(
                child: _Fact(
                  value: '${data.memberCount}',
                  label: strings.members,
                  color: gold,
                  muted: muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: KhatwaSpace.card),
          Divider(color: tokens.gold),
          const SizedBox(height: KhatwaSpace.card),
          Text(
            strings.certificateMembersHeading,
            textAlign: TextAlign.center,
            style: KhatwaText.sectionLabel(gold),
          ),
          const SizedBox(height: KhatwaSpace.row),
          for (final member in data.members)
            _MemberRow(member: member, cream: cream, muted: muted, gold: gold),
          const SizedBox(height: KhatwaSpace.card),
          Text(
            strings.certificateClosing,
            textAlign: TextAlign.center,
            style: KhatwaText.meta(muted),
          ),
          const SizedBox(height: KhatwaSpace.card),
          Center(
            child: ShareQrBadge(
              key: const ValueKey<String>('certificate_qr'),
              size: 112,
              appName: strings.appName,
              palette: ShareQrPalette.dark,
            ),
          ),
        ],
      ),
    );
  }

  /// The Gregorian range, or null when the payload carries no day at all.
  String? _gregorian(BuildContext context) {
    final from = data.startedDay;
    final to = data.finishedDay;
    if (from == null && to == null) return null;
    final local = MaterialLocalizations.of(context);
    final fromText = from == null ? null : local.formatMediumDate(from);
    final toText = to == null ? null : local.formatMediumDate(to);
    if (fromText != null && toText != null) {
      return _l10n(context).certificateRange(fromText, toText);
    }
    return fromText ?? toText;
  }

  /// The Hijri range, or null when its locale data is unavailable or a day is
  /// missing — the Gregorian range is then shown alone, never a wrong date.
  String? _hijri(BuildContext context) {
    final from = data.startedDay;
    final to = data.finishedDay;
    if (from == null || to == null) return null;
    try {
      final format = DateFormat('d MMMM y', 'ar@calendar=islamic');
      final fromText = format.format(from);
      final toText = format.format(to);
      // A Hijri year is never the Gregorian one. If the two agree, the Islamic
      // calendar data never loaded and the formatter quietly used Gregorian —
      // labelling that as Hijri would be a wrong date, so fall back instead.
      final hijriYear = DateFormat('y', 'ar@calendar=islamic').format(from);
      final gregorianYear = DateFormat('y', 'ar').format(from);
      if (hijriYear == gregorianYear) return null;
      return _l10n(context).certificateHijriRange(fromText, toText);
    } on Object {
      return null;
    }
  }
}

/// One labelled number in the certificate's facts row.
class _Fact extends StatelessWidget {
  const _Fact({
    required this.value,
    required this.label,
    required this.color,
    required this.muted,
  });

  final String value;
  final String label;
  final Color color;
  final Color muted;

  @override
  Widget build(BuildContext context) => Column(
    children: <Widget>[
      Text(value, style: KhatwaText.statNumber(color)),
      const SizedBox(height: KhatwaSpace.labelBottom),
      Text(
        label,
        textAlign: TextAlign.center,
        style: KhatwaText.statLabel(muted),
      ),
    ],
  );
}

/// One participant: their name, an «أتمّ الختمة» mark when the round was
/// finished, and the pages they read.
class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.member,
    required this.cream,
    required this.muted,
    required this.gold,
  });

  final CertificateMember member;
  final Color cream;
  final Color muted;
  final Color gold;

  @override
  Widget build(BuildContext context) {
    final strings = _l10n(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KhatwaSpace.labelBottom),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(member.name, style: KhatwaText.rowTitle(cream)),
                if (member.completed) ...<Widget>[
                  const SizedBox(height: KhatwaSpace.labelBottom),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: KhatwaSpace.row,
                      vertical: KhatwaSpace.labelBottom,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: gold),
                      borderRadius: BorderRadius.circular(KhatwaRadii.pill),
                    ),
                    child: Text(
                      strings.certificateMemberCompleted,
                      style: KhatwaText.rowValue(gold),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: KhatwaSpace.row),
          Text(
            strings.wirdPageCount(member.pagesRead),
            style: KhatwaText.rowValue(muted),
          ),
        ],
      ),
    );
  }
}

/// One clean sentence for a round whose payload has no certificate to draw.
class _UnavailableNotice extends StatelessWidget {
  const _UnavailableNotice();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KhatwaSpace.page),
      child: Row(
        children: <Widget>[
          Icon(
            LucideIcons.info,
            size: 20,
            color: isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald,
          ),
          const SizedBox(width: KhatwaSpace.row),
          Expanded(
            child: Text(
              _l10n(context).certificateUnavailable,
              style: KhatwaText.body(
                isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
