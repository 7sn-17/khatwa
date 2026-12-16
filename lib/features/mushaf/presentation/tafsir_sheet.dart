import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/application/tafsir_providers.dart';
import 'package:khatwa/features/mushaf/data/qcf_data.dart';
import 'package:khatwa/features/mushaf/data/qcf_font_loader.dart';
import 'package:khatwa/features/mushaf/data/tafsir_source.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the tafsir of a selection.
///
/// [locations] are the selected `surah:ayah` locations, in reading order, and
/// [page] is a printed page that shows them (the one the member selected them
/// on) — the sheet needs no other context, because an ayah's explanation is
/// keyed by its **location**, never by a page.
///
/// The books are **bundled**: the sheet reads them from the app, so it opens
/// with no connection at all. Two are registered today (الميسر, then المختصر)
/// and the picker is built from the registry, so a third is a data change.
Future<void> showTafsirSheet(
  BuildContext context, {
  required List<String> locations,
  required int page,
}) {
  if (locations.isEmpty) return Future<void>.value();
  return showKhatwaModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => TafsirSheet(locations: locations, page: page),
  );
}

/// The tafsir of one selected ayah.
class TafsirAyah {
  /// Creates one entry.
  const TafsirAyah({
    required this.location,
    required this.surah,
    required this.ayah,
    required this.words,
    required this.tafsir,
    this.note,
  });

  /// `surah:ayah`.
  final String location;

  /// The surah number.
  final int surah;

  /// The ayah number inside its surah.
  final int ayah;

  /// The ayah's own words, gathered across the pages it is printed on.
  final List<QcfAyahWord> words;

  /// The explanation, or null when this book has none for the ayah.
  final String? tafsir;

  /// The publisher's footnote, when it published one.
  final String? note;

  /// The ayah's plain text, whole — including when the mushaf splits it
  /// across two printed pages.
  String get text => words.map((word) => word.text).join(' ');
}

/// The tafsir of a member's selection, in the app's own Arabic type.
///
/// One ayah or a range reads the same way: every selected ayah gets its text,
/// its reference and its explanation, in order. Switching the book re-reads the
/// explanations **without touching the selection behind the sheet**, which is
/// the member's, not the sheet's.
class TafsirSheet extends ConsumerStatefulWidget {
  /// Creates the sheet.
  const TafsirSheet({required this.locations, required this.page, super.key});

  /// The selected `surah:ayah` locations, in reading order.
  final List<String> locations;

  /// A printed page that shows the selection, for gathering the ayah words.
  final int page;

  @override
  ConsumerState<TafsirSheet> createState() => _TafsirSheetState();
}

class _TafsirSheetState extends ConsumerState<TafsirSheet> {
  TafsirManifest? _manifest;
  String? _sourceId;
  List<TafsirAyah>? _entries;
  bool _failed = false;

  /// Guards against a slow read of one book landing after another was picked.
  int _token = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    final token = ++_token;
    try {
      final manifest = await ref.read(tafsirStoreProvider).manifest();
      if (!mounted || token != _token) return;
      setState(() {
        _manifest = manifest;
        _sourceId = manifest.defaultSource?.id;
      });
      await _read(token);
    } on Object {
      _fail(token);
    }
  }

  Future<void> _read(int token) async {
    final sourceId = _sourceId;
    if (!mounted || token != _token) return;
    if (sourceId == null) {
      setState(() => _entries = const <TafsirAyah>[]);
      return;
    }
    setState(() {
      _entries = null;
      _failed = false;
    });
    final store = ref.read(tafsirStoreProvider);
    final data = ref.read(qcfRuntimeProvider).valueOrNull?.data;
    final entries = <TafsirAyah>[];
    try {
      for (final location in widget.locations) {
        final parts = location.split(':');
        final surah = int.parse(parts.first);
        final ayah = int.parse(parts.last);
        final words = data == null
            ? const <QcfAyahWord>[]
            : await data.ayahWords(location, nearPage: widget.page);
        entries.add(
          TafsirAyah(
            location: location,
            surah: surah,
            ayah: ayah,
            words: words,
            tafsir: await store.ayah(sourceId, surah, ayah),
            note: await store.note(sourceId, surah, ayah),
          ),
        );
      }
    } on Object {
      _fail(token);
      return;
    }
    if (!mounted || token != _token) return;
    setState(() => _entries = entries);
  }

  void _fail(int token) {
    if (!mounted || token != _token) return;
    setState(() {
      _failed = true;
      _entries = null;
    });
  }

  void _pick(TafsirSource source) {
    if (_sourceId == source.id) return;
    setState(() => _sourceId = source.id);
    unawaited(_read(++_token));
  }

  /// The whole sheet as one message: the ayah, its reference, its explanation
  /// and where the explanation came from.
  String _asText(AppLocalizations l10n, bool arabic) {
    final entries = _entries ?? const <TafsirAyah>[];
    final names = mushafSurahNames(l10n);
    final buffer = StringBuffer();
    for (final entry in entries) {
      final name = names[entry.surah - 1];
      buffer
        ..writeln('$name ${entry.ayah}')
        ..writeln(entry.text)
        ..writeln()
        ..writeln(entry.tafsir ?? l10n.tafsirMissing)
        ..writeln();
    }
    final source = _manifest?.byId(_sourceId ?? '');
    if (source != null) {
      buffer.writeln(_edition(l10n, source, arabic));
      buffer.writeln(l10n.tafsirAttribution);
    }
    return buffer.toString().trim();
  }

  String _edition(AppLocalizations l10n, TafsirSource source, bool arabic) =>
      l10n.tafsirEdition(
        publisher: source.publisherFor(arabic: arabic),
        edition: source.editionFor(arabic: arabic),
      );

  Future<void> _copy(bool arabic) async {
    final l10n = AppLocalizations.of(context);
    await Clipboard.setData(ClipboardData(text: _asText(l10n, arabic)));
    if (!mounted) return;
    KhatwaToast.show(context, title: l10n.tafsirCopied);
  }

  Future<void> _share(bool arabic) async {
    final l10n = AppLocalizations.of(context);
    try {
      await SharePlus.instance.share(ShareParams(text: _asText(l10n, arabic)));
    } on Object {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.readerShareFailed,
        type: ToastType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final manifest = _manifest;
    final source = manifest?.byId(_sourceId ?? '');
    // Watching the runtime is what brings the ayah words in when the sheet is
    // opened before the reader's own runtime settled.
    final runtime = ref.watch(qcfRuntimeProvider).valueOrNull;
    return SafeArea(
      child: ConstrainedBox(
        // Never the whole screen: the sheet slides over the page it explains,
        // and the member must still see the page behind it.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const KhatwaSheetGrabHandle(),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  const Icon(Lu.bookOpen, size: 20, color: KhatwaColors.gold),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.tafsirTitle,
                      style: KhatwaText.rowTitle(tokens.ink),
                    ),
                  ),
                  _SheetAction(
                    icon: Lu.copy,
                    label: l10n.copy,
                    onTap: () => unawaited(_copy(arabic)),
                    ink: tokens.ink,
                  ),
                  _SheetAction(
                    icon: Lu.share2,
                    label: l10n.share,
                    onTap: () => unawaited(_share(arabic)),
                    ink: tokens.ink,
                  ),
                ],
              ),
              if (manifest != null && manifest.sources.length > 1) ...<Widget>[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final candidate in manifest.sources)
                      _SourceChip(
                        label: candidate.nameFor(arabic: arabic),
                        selected: candidate.id == _sourceId,
                        onTap: () => _pick(candidate),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Flexible(child: _body(l10n, tokens, arabic, source, runtime)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(
    AppLocalizations l10n,
    KhatwaTokens tokens,
    bool arabic,
    TafsirSource? source,
    QcfRuntime? runtime,
  ) {
    if (_failed) {
      return _Note(
        text: l10n.tafsirLoadFailed,
        tokens: tokens,
        retryLabel: l10n.retry,
        onRetry: () => unawaited(_open()),
      );
    }
    final entries = _entries;
    if (entries == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 28),
          child: KhatwaSpinner(color: tokens.muted),
        ),
      );
    }
    final names = mushafSurahNames(l10n);
    final data = runtime?.data;
    final fonts = runtime?.fonts;
    return ListView(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      children: <Widget>[
        for (final entry in entries) ...<Widget>[
          _AyahBlock(
            entry: entry,
            reference: '${names[entry.surah - 1]} ${entry.ayah}',
            missing: l10n.tafsirMissing,
            data: data,
            fonts: fonts,
            page: widget.page,
          ),
          const SizedBox(height: 22),
        ],
        if (source != null)
          Text(
            _edition(l10n, source, arabic),
            style: KhatwaText.meta(tokens.muted),
          ),
        if (source != null) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            l10n.tafsirAttribution,
            style: KhatwaText.meta(tokens.muted.withValues(alpha: 0.85)),
          ),
        ],
        const SizedBox(height: 6),
      ],
    );
  }
}

/// One ayah of the selection: its reference, the ayah itself, and its tafsir.
class _AyahBlock extends StatefulWidget {
  const _AyahBlock({
    required this.entry,
    required this.reference,
    required this.missing,
    required this.page,
    this.data,
    this.fonts,
  });

  final TafsirAyah entry;
  final String reference;
  final String missing;
  final int page;
  final QcfData? data;
  final QcfFontLoader? fonts;

  @override
  State<_AyahBlock> createState() => _AyahBlockState();
}

class _AyahBlockState extends State<_AyahBlock> {
  List<QcfAyahWord>? _words;
  int _token = 0;

  @override
  void didUpdateWidget(covariant _AyahBlock old) {
    super.didUpdateWidget(old);
    // The entry arrives with its words (the sheet read them); this re-read is
    // for the one case they were not available yet — a runtime that settled
    // after the sheet opened.
    if (old.data != widget.data ||
        old.entry.location != widget.entry.location) {
      unawaited(_resolve());
    }
  }

  Future<void> _resolve() async {
    final data = widget.data;
    if (data == null) return;
    final token = ++_token;
    final words = await data.ayahWords(
      widget.entry.location,
      nearPage: widget.page,
    );
    if (!mounted || token != _token) return;
    setState(() => _words = words);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    // The entry's own words when the reader handed them over, else what the
    // pack said — the same words either way, so the ayah never reads short.
    final words = _words ?? widget.entry.words;
    final fonts = widget.fonts;
    final drawGlyphs =
        fonts != null &&
        words.isNotEmpty &&
        words.every((word) => fonts.isLoaded(word.page));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          widget.reference,
          textDirection: TextDirection.rtl,
          style: TextStyle(
            fontFamily: 'IBM Plex Sans Arabic',
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: tokens.pri,
          ),
        ),
        const SizedBox(height: 8),
        if (drawGlyphs)
          Directionality(
            textDirection: TextDirection.rtl,
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: <Widget>[
                for (final word in words)
                  if (word.glyphs.isNotEmpty)
                    Text(
                      word.glyphs,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontFamily: QcfFontLoader.familyOf(word.page),
                        fontSize: 21,
                        height: 1.85,
                        color: tokens.ink,
                      ),
                    ),
              ],
            ),
          )
        else if (words.isNotEmpty)
          Text(
            words.map((word) => word.text).join(' '),
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.justify,
            style: TextStyle(
              fontFamily: 'IBM Plex Sans Arabic',
              fontSize: 16,
              height: 2,
              color: tokens.ink,
            ),
          ),
        const SizedBox(height: 12),
        Divider(height: 1, color: tokens.line),
        const SizedBox(height: 12),
        Text(
          widget.entry.tafsir ?? widget.missing,
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.justify,
          style: TextStyle(
            fontFamily: 'IBM Plex Sans Arabic',
            fontSize: 15,
            height: 2,
            color: widget.entry.tafsir == null
                ? tokens.muted
                : tokens.ink.withValues(alpha: 0.92),
          ),
        ),
        if (widget.entry.note != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            widget.entry.note!,
            textDirection: TextDirection.rtl,
            style: TextStyle(
              fontFamily: 'IBM Plex Sans Arabic',
              fontSize: 12.5,
              height: 1.8,
              color: tokens.muted,
            ),
          ),
        ],
      ],
    );
  }
}

/// The book picker's chip.
///
/// It is deliberately not a one-line pill: a book's name is long, and at a
/// large system font one line would ellipsise it. This one wraps, so the name
/// always reads whole and the chip simply grows.
class _SourceChip extends StatelessWidget {
  const _SourceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final foreground = selected ? scheme.onPrimary : tokens.pri;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? tokens.pri : tokens.soft,
          borderRadius: BorderRadius.circular(KhatwaRadii.chip),
        ),
        child: Text(
          label,
          textDirection: TextDirection.rtl,
          style: TextStyle(
            fontFamily: 'IBM Plex Sans Arabic',
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            height: 1.4,
            color: foreground,
          ),
        ),
      ),
    );
  }
}

/// A small icon control in the sheet's header.
class _SheetAction extends StatelessWidget {
  const _SheetAction({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.ink,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: label,
      visualDensity: VisualDensity.compact,
      icon: Icon(icon, size: 19, color: ink),
    );
  }
}

/// A quiet statement the sheet makes in place of content.
class _Note extends StatelessWidget {
  const _Note({
    required this.text,
    required this.tokens,
    this.retryLabel,
    this.onRetry,
  });

  final String text;
  final KhatwaTokens tokens;
  final String? retryLabel;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: <Widget>[
          Text(
            text,
            textAlign: TextAlign.center,
            style: KhatwaText.body(tokens.muted),
          ),
          if (retryLabel != null && onRetry != null) ...<Widget>[
            const SizedBox(height: 12),
            TextButton(onPressed: onRetry, child: Text(retryLabel!)),
          ],
        ],
      ),
    );
  }
}
