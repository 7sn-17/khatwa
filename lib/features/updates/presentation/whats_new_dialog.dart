import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/updates/application/whats_new.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the "what's new" (ما الجديد) celebration after a patch starts running.
///
/// Presented with a soft scale-and-fade so it feels like a small reward rather
/// than a system alert. Restyled to the approved design: the deep-emerald hero
/// of the wird card with gold accents, IBM Plex Sans Arabic, and the notes
/// scrollable because they come from the GitHub release.
Future<void> showWhatsNewDialog(
  BuildContext context, {
  required WhatsNew announcement,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 320),
    // A transparency Material: without one, every Text on this page inherits
    // Flutter's yellow, double-underlined error style (see showKhatwaBusy).
    pageBuilder: (context, animation, secondaryAnimation) => Material(
      type: MaterialType.transparency,
      child: _WhatsNewDialog(announcement: announcement),
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeIn,
      );
      return FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.9, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _WhatsNewDialog extends StatelessWidget {
  const _WhatsNewDialog({required this.announcement});

  final WhatsNew announcement;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final lines = whatsNewLines(announcement.notes);

    return Dialog(
      backgroundColor: t.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 24.h),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KhatwaRadii.panel.r),
        side: BorderSide(color: t.line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 380.r),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _Header(label: announcement.versionName ?? '${announcement.seq}'),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsetsDirectional.fromSTEB(18.w, 14.h, 18.w, 2.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    for (final line in lines) _NoteLine(text: line),
                    if (lines.isEmpty) _NoteLine(text: l10n.updateNoNotes),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(18.w, 12.h, 18.w, 14.h),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: 46.h),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 46),
                      backgroundColor: t.pri,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                      l10n.whatsNewOk,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The deep-emerald banner: sparkle, title, one line, and the patch label.
class _Header extends StatelessWidget {
  const _Header({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: AlignmentDirectional.topCenter,
          end: AlignmentDirectional.bottomCenter,
          colors: <Color>[Color(0xFF12594E), Color(0xFF0E4F45)],
        ),
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(KhatwaRadii.panel.r),
        ),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(18.w, 18.h, 18.w, 16.h),
        child: Column(
          children: <Widget>[
            Container(
              width: 50.w,
              height: 50.w,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: t.gold2.withValues(alpha: 0.16),
                border: Border.all(color: t.gold2.withValues(alpha: 0.6)),
              ),
              child: Icon(Lu.sparkles, size: 23.w, color: t.gold2),
            ),
            SizedBox(height: 9.h),
            Text(
              l10n.whatsNewTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 19.sp,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                height: 1.2,
              ),
            ),
            SizedBox(height: 4.h),
            Text(
              l10n.whatsNewIntro,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5.sp,
                color: const Color(0xCCE9F3EF),
                height: 1.4,
              ),
            ),
            SizedBox(height: 9.h),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 11.w, vertical: 4.h),
              decoration: BoxDecoration(
                color: t.gold2.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
                border: Border.all(color: t.gold2.withValues(alpha: 0.45)),
              ),
              child: Text(
                l10n.whatsNewPatchLabel(label),
                style: TextStyle(
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w700,
                  color: t.gold2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One note line, marked with the design's small gold dot.
class _NoteLine extends StatelessWidget {
  const _NoteLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 5.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: EdgeInsetsDirectional.only(top: 6.h, end: 10.w),
            child: Container(
              width: 6.w,
              height: 6.w,
              decoration: BoxDecoration(color: t.gold, shape: BoxShape.circle),
            ),
          ),
          Expanded(child: Text(text, style: KhatwaText.body(t.ink))),
        ],
      ),
    );
  }
}
