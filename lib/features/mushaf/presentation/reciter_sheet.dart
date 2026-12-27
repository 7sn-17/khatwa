import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_glass_sheet.dart';
import 'package:khatwa/features/mushaf/presentation/reader_chrome.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the reciters over the page as the reader's frosted glass sheet.
///
/// A sheet, never a screen: choosing a voice is a moment, not a place, and the
/// member must not lose the page they were listening to. Picking one answers
/// through [onPick] and closes; the player keeps its place.
///
/// The list is the source's own catalogue, verified per reciter, and it is
/// **grouped by what the highlight will do**: «بكلمة بكلمة» where the source
/// timestamps every word, «آية بآية» where it timestamps the ayah alone. A
/// search field sits above it, because the list is long enough to deserve one.
Future<void> showReciterSheet(
  BuildContext context, {
  required int currentId,
  required ValueChanged<Reciter> onPick,
}) {
  final theme = mushafGlassThemeOf(context);
  return showMushafGlassSheet<void>(
    context: context,
    theme: theme,
    builder: (sheetContext) =>
        _ReciterSheet(currentId: currentId, onPick: onPick, theme: theme),
  );
}

class _ReciterSheet extends StatefulWidget {
  const _ReciterSheet({
    required this.currentId,
    required this.onPick,
    required this.theme,
  });

  final int currentId;
  final ValueChanged<Reciter> onPick;
  final ReaderTheme theme;

  @override
  State<_ReciterSheet> createState() => _ReciterSheetState();
}

class _ReciterSheetState extends State<_ReciterSheet> {
  final TextEditingController _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _pick(Reciter reciter) {
    widget.onPick(reciter);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = widget.theme;
    final fg = readerChromeFg(theme);
    final muted = fg.withValues(alpha: 0.62);
    final active = theme.glassDark ? kReaderEmeraldBright : kReaderEmerald;
    final gold = theme.glassDark ? const Color(0xFFE3B95C) : kReaderGoldText;
    final matches = searchReciters(_query.text);
    final word = <Reciter>[
      for (final reciter in matches)
        if (reciter.wordTimings) reciter,
    ];
    final ayah = <Reciter>[
      for (final reciter in matches)
        if (!reciter.wordTimings && !reciter.audioOnly) reciter,
    ];
    final audio = <Reciter>[
      for (final reciter in matches)
        if (reciter.audioOnly) reciter,
    ];
    final slots = <_ReciterSlot>[
      if (word.isNotEmpty)
        _ReciterSlot.header(
          label: l10n.reciterGroupWord,
          count: word.length,
          active: active,
        ),
      for (final reciter in word) _ReciterSlot.reciter(reciter),
      if (ayah.isNotEmpty)
        _ReciterSlot.header(
          label: l10n.reciterGroupAyah,
          count: ayah.length,
          active: gold,
        ),
      for (final reciter in ayah) _ReciterSlot.reciter(reciter),
      if (audio.isNotEmpty)
        _ReciterSlot.header(
          label: l10n.reciterGroupAudio,
          count: audio.length,
          active: gold,
        ),
      for (final reciter in audio) _ReciterSlot.reciter(reciter),
    ];
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        // Never the whole screen: the page being listened to stays behind it.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.76,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: fg.withValues(alpha: 0.26),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: active.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: active.withValues(alpha: 0.26)),
                    ),
                    child: Icon(Lu.volume2, size: 21, color: active),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.reciters,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'IBM Plex Sans Arabic',
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: fg,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.reciterHint,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'IBM Plex Sans Arabic',
                            fontSize: 12,
                            height: 1.4,
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: active.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${matches.length}',
                      style: TextStyle(
                        fontFamily: 'IBM Plex Sans Arabic',
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: active,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _SearchField(
                controller: _query,
                hint: l10n.reciterSearchHint,
                fg: fg,
                muted: muted,
                active: active,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: matches.isEmpty
                    ? _EmptyReciters(
                        muted: muted,
                        text: l10n.reciterSearchEmpty,
                      )
                    : ListView.builder(
                        key: const ValueKey('reciter_sheet_list'),
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(bottom: 4),
                        itemCount: slots.length,
                        itemBuilder: (context, index) {
                          final slot = slots[index];
                          if (slot.reciter == null) {
                            return _GroupHeader(
                              label: slot.label!,
                              count: slot.count!,
                              muted: muted,
                              active: slot.active!,
                              fg: fg,
                            );
                          }
                          final reciter = slot.reciter!;
                          return _ReciterRow(
                            reciter: reciter,
                            selected: reciter.id == widget.currentId,
                            theme: theme,
                            l10n: l10n,
                            onTap: () => _pick(reciter),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One lazily built slot of the reciter list: a group header or one reader.
class _ReciterSlot {
  const _ReciterSlot.header({
    required this.label,
    required this.count,
    required this.active,
  }) : reciter = null;

  const _ReciterSlot.reciter(this.reciter)
    : label = null,
      count = null,
      active = null;

  final String? label;
  final int? count;
  final Color? active;
  final Reciter? reciter;
}

class _EmptyReciters extends StatelessWidget {
  const _EmptyReciters({required this.muted, required this.text});

  final Color muted;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 30),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Lu.search, size: 28, color: muted),
        const SizedBox(height: 10),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'IBM Plex Sans Arabic',
            fontSize: 13.5,
            color: muted,
          ),
        ),
      ],
    ),
  );
}

/// What the highlight will do for the group under it, with its count.
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.label,
    required this.count,
    required this.muted,
    required this.active,
    required this.fg,
  });

  final String label;
  final int count;
  final Color muted;
  final Color active;
  final Color fg;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 8, right: 2, left: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'IBM Plex Sans Arabic',
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
              color: muted,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: active.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            '$count',
            style: TextStyle(
              fontFamily: 'IBM Plex Sans Arabic',
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: active,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    ),
  );
}

/// The search field above the list.
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.hint,
    required this.fg,
    required this.muted,
    required this.active,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final Color fg;
  final Color muted;
  final Color active;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 46),
      padding: const EdgeInsets.symmetric(horizontal: 13),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: active.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Lu.search, size: 18, color: muted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              key: const ValueKey('reciter_search'),
              controller: controller,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              style: TextStyle(
                fontFamily: 'IBM Plex Sans Arabic',
                fontSize: 13.5,
                color: fg,
              ),
              cursorColor: active,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: TextStyle(
                  fontFamily: 'IBM Plex Sans Arabic',
                  fontSize: 13.5,
                  color: muted.withValues(alpha: 0.85),
                ),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            GestureDetector(
              key: const ValueKey('reciter_search_clear'),
              onTap: () {
                controller.clear();
                onChanged('');
              },
              child: Icon(Lu.x, size: 17, color: muted),
            ),
        ],
      ),
    );
  }
}

class _ReciterRow extends StatelessWidget {
  const _ReciterRow({
    required this.reciter,
    required this.selected,
    required this.theme,
    required this.l10n,
    required this.onTap,
  });

  final Reciter reciter;
  final bool selected;
  final ReaderTheme theme;
  final AppLocalizations l10n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = readerChromeFg(theme);
    final muted = fg.withValues(alpha: 0.6);
    final active = theme.glassDark ? kReaderEmeraldBright : kReaderEmerald;
    final gold = theme.glassDark ? const Color(0xFFE3B95C) : kReaderGoldText;
    final badgeColor = reciter.wordTimings ? active : gold;
    final fill = fg.withValues(alpha: theme.glassDark ? 0.07 : 0.05);
    final border = selected
        ? active.withValues(alpha: 0.80)
        : fg.withValues(alpha: theme.glassDark ? 0.15 : 0.11);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        decoration: BoxDecoration(
          color: selected ? active.withValues(alpha: 0.13) : fill,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border, width: selected ? 1.5 : 1),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('reciter_row_${reciter.id}'),
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
              child: Row(
                children: <Widget>[
                  _ReciterAvatar(
                    reciter: reciter,
                    fg: fg,
                    active: active,
                    muted: muted,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          reciter.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'IBM Plex Sans Arabic',
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            height: 1.3,
                            color: fg,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          reciter.style ?? '',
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
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      reciter.wordTimings
                          ? l10n.reciterWordByWord
                          : l10n.reciterAyahByAyah,
                      style: TextStyle(
                        fontFamily: 'IBM Plex Sans Arabic',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: badgeColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    selected ? Lu.circleCheck : Lu.chevronLeft,
                    size: 19,
                    color: selected ? active : muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReciterAvatar extends StatelessWidget {
  const _ReciterAvatar({
    required this.reciter,
    required this.fg,
    required this.active,
    required this.muted,
  });

  final Reciter reciter;
  final Color fg;
  final Color active;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: active.withValues(alpha: 0.16),
        shape: BoxShape.circle,
        border: Border.all(color: fg.withValues(alpha: 0.12)),
      ),
      child: Icon(Lu.volume2, size: 18, color: active),
    );
    final url = reciter.photoUrl;
    if (url == null || url.isEmpty) return fallback;
    return SizedBox(
      width: 42,
      height: 42,
      child: KhatwaImage(
        url: url,
        fit: BoxFit.cover,
        width: 42,
        height: 42,
        radius: BorderRadius.circular(21),
        memCacheWidth: 128,
        placeholder: fallback,
        errorWidget: fallback,
      ),
    );
  }
}
