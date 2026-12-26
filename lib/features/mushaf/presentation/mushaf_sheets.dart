import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/mushaf/application/mushaf_providers.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_glass_sheet.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/reader_chrome.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/mushaf_reader_provider.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// The two small sheets the Mushaf shares between the tab and the reader:
/// the saved bookmarks, and "go to page".
///
/// They live in one place because both screens need them, and a sheet built
/// twice is a sheet that drifts. Both use the reader's frosted glass and are
/// **sheets**, never a screen: the bookmark is a way back into the page you
/// were reading, so it slides in over it and slides away again.

/// Shows every saved page and saved ayah, newest first. Tapping one calls the
/// matching callback and closes the sheet.
///
/// Returns when the sheet is closed. An empty list says so in one quiet line
/// rather than showing an empty box.
Future<void> showMushafBookmarksSheet(
  BuildContext context, {
  required ValueChanged<int> onOpenPage,
  ValueChanged<String>? onOpenAyah,
  ReaderTheme? theme,
}) => showMushafGlassSheet<void>(
  context: context,
  theme: theme,
  maxHeightFactor: 0.78,
  builder: (context) =>
      _BookmarksSheet(onOpenPage: onOpenPage, onOpenAyah: onOpenAyah),
);

class _BookmarksSheet extends ConsumerWidget {
  const _BookmarksSheet({required this.onOpenPage, this.onOpenAyah});

  final ValueChanged<int> onOpenPage;

  /// Jumps to a saved ayah. Null where the caller cannot select one.
  final ValueChanged<String>? onOpenAyah;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = resolveReaderTheme(
      ref.watch(readerThemeControllerProvider),
      Theme.of(context).brightness,
    );
    final fg = readerChromeFg(theme);
    final muted = fg.withValues(alpha: 0.62);
    final active = theme.glassDark ? kReaderEmeraldBright : kReaderEmerald;
    final gold = theme.glassDark ? const Color(0xFFE3B95C) : kReaderGoldText;
    // Newest first: the page just saved is the one being looked for.
    final pages = ref.watch(mushafBookmarksProvider).reversed.toList();
    final ayahs = ref.watch(mushafAyahBookmarksProvider).reversed.toList();
    final names = mushafSurahNames(l10n);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        // Never the whole screen: a bookmark list is a glance, not a browser.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _GrabHandle(color: fg.withValues(alpha: 0.26)),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: gold.withValues(alpha: 0.16),
                    ),
                    child: Icon(Lu.bookMarked, size: 18, color: gold),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.mushafBookmarksTab,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'IBM Plex Sans Arabic',
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: fg,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: active.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${pages.length + ayahs.length}',
                      style: TextStyle(
                        fontFamily: 'IBM Plex Sans Arabic',
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: active,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (pages.isEmpty && ayahs.isEmpty)
                _EmptyBookmarks(
                  fg: fg,
                  muted: muted,
                  active: active,
                  title: l10n.bookmarksEmptyTitle,
                  detail: l10n.bookmarksEmpty,
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    children: <Widget>[
                      if (pages.isNotEmpty) ...<Widget>[
                        _SectionLabel(
                          text: l10n.mushafBookmarksTab,
                          color: muted,
                        ),
                        const SizedBox(height: 8),
                        for (final page in pages) ...<Widget>[
                          _BookmarkRow(
                            page: page,
                            surahName: l10n.mushafSurahName(
                              names[mushafSurahOfPage(page) - 1],
                            ),
                            theme: theme,
                            onTap: () {
                              Navigator.of(context).pop();
                              onOpenPage(page);
                            },
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],
                      if (ayahs.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 4),
                        _SectionLabel(
                          text: l10n.ayahBookmarksSection,
                          color: muted,
                        ),
                        const SizedBox(height: 8),
                        for (final ayah in ayahs)
                          _AyahBookmarkRow(
                            location: ayah,
                            surahName: names[_surahOfLocation(ayah) - 1],
                            theme: theme,
                            onTap: onOpenAyah == null
                                ? null
                                : () {
                                    Navigator.of(context).pop();
                                    onOpenAyah!(ayah);
                                  },
                            onDelete: () => unawaited(
                              ref
                                  .read(mushafAyahBookmarksProvider.notifier)
                                  .remove(ayah),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The surah number of a `surah:ayah` location, clamped to the mushaf.
int _surahOfLocation(String location) =>
    clampSurahNumber(int.tryParse(location.split(':').first) ?? 1);

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(start: 4),
    child: Text(
      text,
      style: TextStyle(
        fontFamily: 'IBM Plex Sans Arabic',
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
        color: color,
      ),
    ),
  );
}

class _EmptyBookmarks extends StatelessWidget {
  const _EmptyBookmarks({
    required this.fg,
    required this.muted,
    required this.active,
    required this.title,
    required this.detail,
  });

  final Color fg;
  final Color muted;
  final Color active;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active.withValues(alpha: 0.14),
          ),
          child: Icon(Lu.bookMarked, size: 24, color: active),
        ),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'IBM Plex Sans Arabic',
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: fg,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'IBM Plex Sans Arabic',
            fontSize: 12.5,
            height: 1.6,
            color: muted,
          ),
        ),
      ],
    ),
  );
}

/// One saved ayah: its reference, a way back to it, and a way to forget it.
class _AyahBookmarkRow extends StatelessWidget {
  const _AyahBookmarkRow({
    required this.location,
    required this.surahName,
    required this.theme,
    required this.onTap,
    required this.onDelete,
  });

  final String location;
  final String surahName;
  final ReaderTheme theme;
  final VoidCallback? onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final fg = readerChromeFg(theme);
    final muted = fg.withValues(alpha: 0.6);
    final gold = theme.glassDark ? const Color(0xFFE3B95C) : kReaderGoldText;
    final ayah = int.tryParse(location.split(':').last) ?? 0;
    final fill = fg.withValues(alpha: theme.glassDark ? 0.075 : 0.055);
    final border = fg.withValues(alpha: theme.glassDark ? 0.16 : 0.12);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(10, 9, 6, 9),
            child: Row(
              children: <Widget>[
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: gold.withValues(alpha: 0.16),
                  ),
                  child: Icon(Lu.bookmark, size: 17, color: gold),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '$surahName $ayah',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'IBM Plex Sans Arabic',
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: fg,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.ayahBookmarksSection,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'IBM Plex Sans Arabic',
                          fontSize: 11.5,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: onDelete,
                  tooltip: l10n.bookmarkRemove,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Lu.x, size: 17, color: muted),
                ),
                Icon(
                  Lu.chevronLeft,
                  size: 16,
                  color: onTap == null ? muted.withValues(alpha: 0.3) : muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One saved page: its surah, its number, and a way back to it.
class _BookmarkRow extends StatelessWidget {
  const _BookmarkRow({
    required this.page,
    required this.surahName,
    required this.theme,
    required this.onTap,
  });

  final int page;
  final String surahName;
  final ReaderTheme theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final fg = readerChromeFg(theme);
    final muted = fg.withValues(alpha: 0.6);
    final active = theme.glassDark ? kReaderEmeraldBright : kReaderEmerald;
    final fill = fg.withValues(alpha: theme.glassDark ? 0.075 : 0.055);
    final border = fg.withValues(alpha: theme.glassDark ? 0.16 : 0.12);
    return Container(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: <Widget>[
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active.withValues(alpha: 0.16),
                  ),
                  child: Icon(Lu.bookOpen, size: 17, color: active),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        surahName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'IBM Plex Sans Arabic',
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: fg,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.readerPageOf(l10n.page, page, kMushafPageCount),
                        style: TextStyle(
                          fontFamily: 'IBM Plex Sans Arabic',
                          fontSize: 11.5,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Lu.chevronLeft, size: 16, color: muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// «الانتقال إلى صفحة» — one centred number field and one button.
///
/// The same glass sheet on the tab and in the reader, so a jump from either
/// place looks and behaves the same. An out-of-range number is refused with
/// the design's own toast, never by silently doing nothing.
Future<void> showMushafGoToPageSheet(
  BuildContext context, {
  required int currentPage,
  required ValueChanged<int> onGoTo,
}) {
  final theme = mushafGlassThemeOf(context);
  return showMushafGlassSheet<void>(
    context: context,
    theme: theme,
    maxHeightFactor: 0.6,
    builder: (context) =>
        _GoToPageSheet(currentPage: currentPage, onGoTo: onGoTo, theme: theme),
  );
}

class _GoToPageSheet extends StatefulWidget {
  const _GoToPageSheet({
    required this.currentPage,
    required this.onGoTo,
    required this.theme,
  });

  final int currentPage;
  final ValueChanged<int> onGoTo;
  final ReaderTheme theme;

  @override
  State<_GoToPageSheet> createState() => _GoToPageSheetState();
}

class _GoToPageSheetState extends State<_GoToPageSheet> {
  final TextEditingController _page = TextEditingController();

  @override
  void initState() {
    super.initState();
    // The page being read is the honest starting point; the member overwrites
    // it or just confirms to stay.
    _page.text = '${widget.currentPage}';
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _confirm() {
    final l10n = AppLocalizations.of(context);
    final page = int.tryParse(_page.text.trim());
    if (page == null || page < 1 || page > kMushafPageCount) {
      KhatwaToast.show(
        context,
        title: l10n.invalidPageTitle,
        detail: l10n.invalidPageDetail,
        type: ToastType.error,
        icon: Lu.bookOpen,
      );
      return;
    }
    Navigator.of(context).pop();
    widget.onGoTo(page);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = widget.theme;
    final fg = readerChromeFg(theme);
    final muted = fg.withValues(alpha: 0.62);
    final active = theme.glassDark ? kReaderEmeraldBright : kReaderEmerald;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _GrabHandle(color: fg.withValues(alpha: 0.26)),
            const SizedBox(height: 14),
            Text(
              l10n.goToPage,
              style: TextStyle(
                fontFamily: 'IBM Plex Sans Arabic',
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: fg,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.goToPageHint,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'IBM Plex Sans Arabic',
                fontSize: 12.5,
                height: 1.5,
                color: muted,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _page,
              keyboardType: TextInputType.number,
              autofocus: true,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'IBM Plex Sans Arabic',
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: 3,
                color: fg,
              ),
              cursorColor: active,
              onSubmitted: (_) => _confirm(),
              decoration: InputDecoration(
                hintText: '293',
                hintStyle: TextStyle(color: muted),
                filled: true,
                fillColor: fg.withValues(alpha: 0.08),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: active.withValues(alpha: 0.45)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: active, width: 1.6),
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
            const SizedBox(height: 12),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _confirm,
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: const LinearGradient(
                      colors: <Color>[kReaderEmerald, Color(0xFF12836F)],
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const Icon(Lu.bookOpen, size: 18, color: Colors.white),
                      const SizedBox(width: 8),
                      Text(
                        l10n.openPage,
                        style: const TextStyle(
                          fontFamily: 'IBM Plex Sans Arabic',
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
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

/// The sheet's little top bar, shared by both sheets above.
class _GrabHandle extends StatelessWidget {
  const _GrabHandle({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 44,
      height: 5,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
      ),
    ),
  );
}
