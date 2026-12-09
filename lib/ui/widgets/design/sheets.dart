// Arabic UI copy and long layout expressions exceed 80 columns by design,
// and closure parameter types are inferred from the provider types.
// ignore_for_file: lines_longer_than_80_chars, avoid_types_on_closure_parameters, cascade_invocations
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The design's bottom sheet: card surface, 26px top radius, grab handle.
Future<T?> showKhatwaSheet<T>(
  BuildContext context, {
  required Widget Function(BuildContext context) builder,
}) {
  final t = KhatwaTokens.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x8C05140F),
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
      ),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.86,
        ),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SingleChildScrollView(
          padding: EdgeInsetsDirectional.only(
            top: 10.h,
            start: 20.w,
            end: 20.w,
            bottom: 22.h + MediaQuery.paddingOf(sheetContext).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 44.w,
                  height: 5.h,
                  margin: EdgeInsets.only(bottom: 16.h),
                  decoration: BoxDecoration(
                    color: t.line,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              builder(sheetContext),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A centred confirmation card (`.sheet.confirm-modal`), never a bottom sheet.
Future<bool> showKhatwaConfirm(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  required String cancelLabel,
  bool primary = false,
  IconData? icon,
}) async {
  final t = KhatwaTokens.of(context);
  final result = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x8C05140F),
    builder: (dialogContext) => Dialog(
      backgroundColor: t.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: EdgeInsets.symmetric(horizontal: 22.w, vertical: 32.h),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28.r),
        side: BorderSide(color: t.line),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(22.w, 26.h, 22.w, 20.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 58.w,
              height: 58.w,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: primary ? t.soft : t.sicRoseBg,
              ),
              child: Icon(
                icon ?? Lu.circleAlert,
                size: 26.w,
                color: primary ? t.pri : t.danger,
              ),
            ),
            SizedBox(height: 14.h),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 19.sp,
                fontWeight: FontWeight.w800,
                color: t.ink,
                height: 1.5,
              ),
            ),
            SizedBox(height: 7.h),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5.sp, color: t.muted, height: 1.9),
            ),
            SizedBox(height: 20.h),
            Row(
              children: <Widget>[
                Expanded(
                  child: KhatwaButton(
                    label: cancelLabel,
                    kind: KhatwaButtonKind.ghost,
                    height: 54,
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                  ),
                ),
                SizedBox(width: 9.w),
                Expanded(
                  flex: 5,
                  child: KhatwaButton(
                    label: confirmLabel,
                    height: 54,
                    background: primary ? null : t.danger,
                    foreground: primary ? null : Colors.white,
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return result ?? false;
}
