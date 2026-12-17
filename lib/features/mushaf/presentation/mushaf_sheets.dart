import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/mushaf_reader_provider.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// The two small sheets the Mushaf shares between the tab and the reader:
/// the saved bookmarks, and "go to page".
///
/// They live in one place because both screens need them, and a sheet built
/// twice is a sheet that drifts. Both are **sheets**, never a screen: the
/// bookmark is a way back into the page you were reading, so it slides in over
/// it and slides away again.

/// Shows every saved page, newest first. Tapping one calls [onOpenPage] and
/// closes the sheet.
///
/// Returns when the sheet is closed. An empty list says so in one quiet line
/// rather than showing an empty box.
Future<void> showMushafBookmarksSheet(
  BuildContext context, {
  required ValueChanged<int> onOpenPage,
  ValueChanged<String>? onOpenAyah,
}) => showKhatwaModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Theme.of(context).cardColor,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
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
    final tokens = KhatwaTokens.of(context);
    // Newest first: the page just saved is the one being looked for.
    final pages = ref.watch(mushafBookmarksProvider).reversed.toList();
    final ayahs = ref.watch(mushafAyahBookmarksProvider).reversed.toList();
    final names = mushafSurahNames(l10n);
    return SafeArea(
      child: ConstrainedBox(
        // Never the whole screen: a bookmark list is a glance, not a browser.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const _GrabHandle(),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  const Icon(Lu.bookMarked, size: 20, color: KhatwaColors.gold),
                  const SizedBox(width: 8),
                  Text(
                    l10n.mushafBookmarksTab,
                    style: KhatwaText.rowTitle(tokens.ink),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (pages.isEmpty && ayahs.isEmpty)
                KhatwaEmptyState(
                  compact: true,
                  illustration: 'assets/illustrations/bookmarks.svg',
                  title: l10n.bookmarksEmptyTitle,
                  detail: l10n.bookmarksEmpty,
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: <Widget>[
                      for (final page in pages) ...<Widget>[
                        _BookmarkRow(
                          page: page,
                          surahName: l10n.mushafSurahName(
                            names[mushafSurahOfPage(page) - 1],
                          ),
                          onTap: () {
                            Navigator.of(context).pop();
                            onOpenPage(page);
                          },
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (ayahs.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          l10n.ayahBookmarksSection,
                          style: KhatwaText.sectionLabel(tokens.muted),
                        ),
                        const SizedBox(height: 8),
                        for (final ayah in ayahs)
                          _AyahBookmarkRow(
                            location: ayah,
                            surahName: names[_surahOfLocation(ayah) - 1],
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

/// One saved ayah: its reference, a way back to it, and a way to forget it.
class _AyahBookmarkRow extends StatelessWidget {
  const _AyahBookmarkRow({
    required this.location,
    required this.surahName,
    required this.onTap,
    required this.onDelete,
  });

  final String location;
  final String surahName;
  final VoidCallback? onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final ayah = int.tryParse(location.split(':').last) ?? 0;
    return Material(
      color: tokens.card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 6, 10),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '$surahName $ayah',
                      style: KhatwaText.rowTitle(tokens.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(location, style: KhatwaText.meta(tokens.muted)),
                  ],
                ),
              ),
              IconButton(
                onPressed: onDelete,
                tooltip: l10n.bookmarkRemove,
                icon: Icon(Lu.x, size: 18, color: tokens.muted),
              ),
            ],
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
    required this.onTap,
  });

  final int page;
  final String surahName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    return Material(
      color: tokens.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.line),
          ),
          child: Row(
            children: <Widget>[
              const Icon(Lu.bookMarked, size: 18, color: KhatwaColors.gold),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      surahName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KhatwaText.rowTitle(tokens.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.readerPageOf(l10n.page, page, kMushafPageCount),
                      style: KhatwaText.rowSub(tokens.muted),
                    ),
                  ],
                ),
              ),
              Icon(Lu.chevronLeft, size: 16, color: tokens.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// «الانتقال إلى صفحة» — one centred number field and one button.
///
/// The same sheet on the tab and in the reader, so a jump from either place
/// looks and behaves the same. An out-of-range number is refused with the
/// design's own toast, never by silently doing nothing.
Future<void> showMushafGoToPageSheet(
  BuildContext context, {
  required int currentPage,
  required ValueChanged<int> onGoTo,
}) => showKhatwaModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Theme.of(context).cardColor,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (context) =>
      _GoToPageSheet(currentPage: currentPage, onGoTo: onGoTo),
);

class _GoToPageSheet extends StatefulWidget {
  const _GoToPageSheet({required this.currentPage, required this.onGoTo});

  final int currentPage;
  final ValueChanged<int> onGoTo;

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
    final tokens = KhatwaTokens.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const _GrabHandle(),
            const SizedBox(height: 16),
            Text(l10n.goToPage, style: KhatwaText.rowTitle(tokens.ink)),
            const SizedBox(height: 4),
            Text(l10n.goToPageHint, style: KhatwaText.body(tokens.muted)),
            const SizedBox(height: 16),
            TextField(
              controller: _page,
              keyboardType: TextInputType.number,
              autofocus: true,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 17,
                letterSpacing: 3,
              ),
              onSubmitted: (_) => _confirm(),
              decoration: InputDecoration(
                hintText: '293',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 15),
              ),
            ),
            const SizedBox(height: 14),
            KhatwaButton(
              label: l10n.openPage,
              icon: Lu.bookOpen,
              expand: true,
              onPressed: _confirm,
            ),
          ],
        ),
      ),
    );
  }
}

/// The sheet's little top bar, shared by both sheets above.
class _GrabHandle extends StatelessWidget {
  const _GrabHandle();

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    return Center(
      child: Container(
        width: 44,
        height: 5,
        decoration: BoxDecoration(
          color: tokens.line,
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
  }
}
