import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/application/tafsir_providers.dart';
import 'package:khatwa/features/mushaf/data/qcf_data.dart';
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
/// One ayah or a range reads the same way: every selected ayah gets its own
/// block — the reference, the ayah itself on a quiet ground, and the
/// explanation under it — in order. Switching the book re-reads the
/// explanations **without touching the selection behind the sheet**, which is
/// the member's, not the sheet's.
///
/// The book's edition and the corpus's terms live in About → «المصادر
/// والتراخيص» and nowhere else (owner, 2026-12-16c): a member reading an ayah's
/// explanation does not need a rights line between them and the text.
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
    final data = ref.read(qcfRuntimeProvider).value?.data;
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

  /// The whole sheet as one message: each ayah, its reference and its
  /// explanation, and — unlike the sheet itself — where the explanation came
  /// from, because a copied or shared passage must carry its source.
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
      buffer
        ..writeln(_edition(l10n, source, arabic))
        ..writeln(l10n.tafsirAttribution);
    }
    return buffer.toString().trim();
  }

  String _edition(AppLocalizations l10n, TafsirSource source, bool arabic) =>
      l10n.tafsirEdition(
        source.publisherFor(arabic: arabic),
        source.editionFor(arabic: arabic),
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

  /// What the header says under its title: the selection's own reference.
  String _headerReference(AppLocalizations l10n) {
    final names = mushafSurahNames(l10n);
    final locations = widget.locations;
    final first = locations.first.split(':');
    final last = locations.last.split(':');
    final firstSurah = int.tryParse(first.first) ?? 0;
    final firstName = firstSurah >= 1 && firstSurah <= names.length
        ? names[firstSurah - 1]
        : '';
    if (locations.length == 1) return '$firstName ${first.last}';
    final lastSurah = int.tryParse(last.first) ?? 0;
    final lastName = lastSurah >= 1 && lastSurah <= names.length
        ? names[lastSurah - 1]
        : '';
    return firstSurah == lastSurah
        ? '$firstName ${first.last}–${last.last}'
        : '$firstName ${first.last} - $lastName ${last.last}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final manifest = _manifest;
    return SafeArea(
      child: ConstrainedBox(
        // Never the whole screen: the sheet slides over the page it explains,
        // and the member must still see the page behind it.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const KhatwaSheetGrabHandle(),
              const SizedBox(height: 12),
              _Header(
                reference: _headerReference(l10n),
                tokens: tokens,
                onCopy: () => unawaited(_copy(arabic)),
                onShare: () => unawaited(_share(arabic)),
              ),
              if (manifest != null && manifest.sources.length > 1) ...<Widget>[
                const SizedBox(height: 12),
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
              const SizedBox(height: 16),
              Flexible(child: _body(l10n, tokens)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(AppLocalizations l10n, KhatwaTokens tokens) {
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
    return ListView(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      children: <Widget>[
        for (final entry in entries) ...<Widget>[
          _AyahBlock(
            entry: entry,
            reference: '${names[entry.surah - 1]} ${entry.ayah}',
            missing: l10n.tafsirMissing,
            tokens: tokens,
          ),
          const SizedBox(height: 20),
        ],
      ],
    );
  }
}

/// The sheet's head: what is being explained, and the two things a member does
/// with it.
class _Header extends StatelessWidget {
  const _Header({
    required this.reference,
    required this.tokens,
    required this.onCopy,
    required this.onShare,
  });

  final String reference;
  final KhatwaTokens tokens;
  final VoidCallback onCopy;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Row(
      children: <Widget>[
        // The medallion is the sheet's one piece of emphasis, so the title is
        // not one more line of identical type.
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: KhatwaColors.gold.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          child: const Icon(Lu.bookOpen, size: 21, color: KhatwaColors.gold),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(l10n.tafsirTitle, style: KhatwaText.rowTitle(tokens.ink)),
              const SizedBox(height: 2),
              Text(
                reference,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.rtl,
                style: KhatwaText.meta(tokens.pri),
              ),
            ],
          ),
        ),
        _SheetAction(
          icon: Lu.copy,
          label: l10n.copy,
          onTap: onCopy,
          ink: tokens.ink,
        ),
        _SheetAction(
          icon: Lu.share2,
          label: l10n.share,
          onTap: onShare,
          ink: tokens.ink,
        ),
      ],
    );
  }
}

/// One ayah of the selection: its reference, the ayah itself, and its tafsir.
///
/// The ayah is quoted in the Quranic face the app bundles (Amiri) in the
/// pack's own vocalised text, on a ground of its own so the eye can tell the
/// word of Allah from the explanation of it — and the explanation follows in
/// the app's reading face, justified and unhurried.
class _AyahBlock extends StatelessWidget {
  const _AyahBlock({
    required this.entry,
    required this.reference,
    required this.missing,
    required this.tokens,
  });

  final TafsirAyah entry;
  final String reference;
  final String missing;
  final KhatwaTokens tokens;

  @override
  Widget build(BuildContext context) {
    final text = entry.text.trim();
    final tafsir = entry.tafsir;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: tokens.pri.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                reference,
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  fontFamily: 'IBM Plex Sans Arabic',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  height: 1.4,
                  color: tokens.pri,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (text.isNotEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            decoration: BoxDecoration(
              color: tokens.soft,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              text,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: kQuranicFace,
                fontSize: 25,
                height: 2,
                color: tokens.ink,
              ),
            ),
          ),
        const SizedBox(height: 14),
        Text(
          tafsir ?? missing,
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.justify,
          style: TextStyle(
            fontFamily: 'IBM Plex Sans Arabic',
            fontSize: 15.5,
            height: 2.15,
            color: tafsir == null
                ? tokens.muted
                : tokens.ink.withValues(alpha: 0.92),
          ),
        ),
        if (entry.note != null) ...<Widget>[
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // A quiet margin rule: a footnote is part of the book, not a
              // second voice in the same paragraph.
              Container(
                width: 2,
                height: 34,
                margin: const EdgeInsetsDirectional.only(top: 2, end: 10),
                decoration: BoxDecoration(
                  color: tokens.line,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
              Expanded(
                child: Text(
                  entry.note!,
                  textDirection: TextDirection.rtl,
                  style: TextStyle(
                    fontFamily: 'IBM Plex Sans Arabic',
                    fontSize: 12.5,
                    height: 1.9,
                    color: tokens.muted,
                  ),
                ),
              ),
            ],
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
