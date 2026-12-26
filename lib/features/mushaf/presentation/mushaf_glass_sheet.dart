import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/mushaf/application/mushaf_providers.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:khatwa/features/mushaf/presentation/reader_chrome.dart';
import 'package:material_ui/material_ui.dart';

/// The reader's glass theme for [context], resolved from the persisted reader
/// theme and the app's brightness without requiring a widget to be a
/// [ConsumerWidget].
ReaderTheme mushafGlassThemeOf(BuildContext context) {
  final brightness = Theme.of(context).brightness;
  try {
    final container = ProviderScope.containerOf(context, listen: false);
    return resolveReaderTheme(
      container.read(readerThemeControllerProvider),
      brightness,
    );
  } on Object {
    return readerThemeForBrightness(brightness);
  }
}

/// Opens one mushaf overlay as the same frosted glass as the reader chrome.
///
/// Everything opened from inside the mushaf tab or chrome — bookmarks, page
/// jump, reciters, tafsir and reading settings — uses this one shell, so no
/// surface falls back to an ordinary opaque bottom sheet.
Future<T?> showMushafGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  ReaderTheme? theme,
  double maxHeightFactor = 0.86,
  bool isDismissible = true,
}) {
  final resolved = theme ?? mushafGlassThemeOf(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    isDismissible: isDismissible,
    useSafeArea: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: resolved.glassDark
        ? const Color(0x9905140F)
        : const Color(0x5905140F),
    builder: (sheetContext) {
      final media = MediaQuery.of(sheetContext);
      final available = media.size.height - media.viewInsets.bottom;
      final maxHeight = (available - 16).clamp(
        180.0,
        available * maxHeightFactor,
      );
      return AnimatedPadding(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight.toDouble()),
              child: Material(
                type: MaterialType.transparency,
                child: ReaderGlass(
                  theme: resolved,
                  radius: 30,
                  child: builder(sheetContext),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
