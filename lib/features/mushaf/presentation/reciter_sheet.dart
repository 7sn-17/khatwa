import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the reciters over the page.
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
  return showKhatwaModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetContext) =>
        _ReciterSheet(currentId: currentId, onPick: onPick),
  );
}

class _ReciterSheet extends StatefulWidget {
  const _ReciterSheet({required this.currentId, required this.onPick});

  final int currentId;
  final ValueChanged<Reciter> onPick;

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
    final tokens = KhatwaTokens.of(context);
    final matches = searchReciters(_query.text);
    final word = <Reciter>[
      for (final reciter in matches)
        if (reciter.wordTimings) reciter,
    ];
    final ayah = <Reciter>[
      for (final reciter in matches)
        if (!reciter.wordTimings) reciter,
    ];
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        // Never the whole screen: the page being listened to stays behind it.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            10,
            16,
            MediaQuery.viewInsetsOf(context).bottom + 10,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Center(child: KhatwaSheetGrabHandle()),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: tokens.soft,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: tokens.line),
                    ),
                    child: Icon(Lu.volume2, size: 21, color: tokens.pri),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.reciters,
                          style: KhatwaText.rowTitle(
                            tokens.ink,
                          ).copyWith(fontSize: 20, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.reciterHint,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: KhatwaText.body(tokens.muted)
                              .copyWith(fontSize: 12.5, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _SearchField(
                controller: _query,
                hint: l10n.reciterSearchHint,
                tokens: tokens,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: matches.isEmpty
                    ? _EmptyReciters(
                        tokens: tokens,
                        text: l10n.reciterSearchEmpty,
                      )
                    : ListView(
                        key: const ValueKey('reciter_sheet_list'),
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(bottom: 6),
                        children: <Widget>[
                          if (word.isNotEmpty) ...[
                            _GroupHeader(
                              label: l10n.reciterGroupWord,
                              count: word.length,
                              tokens: tokens,
                            ),
                            for (final reciter in word)
                              _ReciterRow(
                                reciter: reciter,
                                selected: reciter.id == widget.currentId,
                                tokens: tokens,
                                l10n: l10n,
                                onTap: () => _pick(reciter),
                              ),
                          ],
                          if (ayah.isNotEmpty) ...[
                            _GroupHeader(
                              label: l10n.reciterGroupAyah,
                              count: ayah.length,
                              tokens: tokens,
                            ),
                            for (final reciter in ayah)
                              _ReciterRow(
                                reciter: reciter,
                                selected: reciter.id == widget.currentId,
                                tokens: tokens,
                                l10n: l10n,
                                onTap: () => _pick(reciter),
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

class _EmptyReciters extends StatelessWidget {
  const _EmptyReciters({required this.tokens, required this.text});

  final KhatwaTokens tokens;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 34),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Lu.search, size: 30, color: tokens.muted),
        const SizedBox(height: 10),
        Text(
          text,
          textAlign: TextAlign.center,
          style: KhatwaText.body(tokens.muted),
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
    required this.tokens,
  });

  final String label;
  final int count;
  final KhatwaTokens tokens;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 8, right: 2, left: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: KhatwaText.meta(tokens.muted)
                .copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.2),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: tokens.soft,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            '$count',
            style: KhatwaText.meta(tokens.pri).copyWith(
              fontWeight: FontWeight.w800,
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
    required this.tokens,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final KhatwaTokens tokens;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: tokens.soft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.line),
      ),
      child: Row(
        children: <Widget>[
          Icon(Lu.search, size: 18, color: tokens.muted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              key: const ValueKey('reciter_search'),
              controller: controller,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              style: KhatwaText.body(tokens.ink),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: KhatwaText.body(tokens.muted.withValues(alpha: 0.8)),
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
              child: Icon(Lu.x, size: 17, color: tokens.muted),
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
    required this.tokens,
    required this.l10n,
    required this.onTap,
  });

  final Reciter reciter;
  final bool selected;
  final KhatwaTokens tokens;
  final AppLocalizations l10n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final badgeColor = reciter.wordTimings ? tokens.pri : KhatwaColors.gold;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('reciter_row_${reciter.id}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: selected ? tokens.soft : tokens.bg.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: selected ? tokens.pri : tokens.line,
                width: selected ? 1.6 : 1,
              ),
            ),
            child: Row(
              children: <Widget>[
                _ReciterAvatar(reciter: reciter, tokens: tokens),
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
                        style: KhatwaText.rowTitle(tokens.ink)
                            .copyWith(fontSize: 14.5, height: 1.3),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        reciter.style ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KhatwaText.meta(tokens.muted),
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
                    color: badgeColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    reciter.wordTimings
                        ? l10n.reciterWordByWord
                        : l10n.reciterAyahByAyah,
                    style: KhatwaText.meta(badgeColor)
                        .copyWith(fontWeight: FontWeight.w700, fontSize: 10.5),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  selected ? Lu.circleCheck : Lu.chevronLeft,
                  size: 19,
                  color: selected ? tokens.pri : tokens.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReciterAvatar extends StatelessWidget {
  const _ReciterAvatar({required this.reciter, required this.tokens});

  final Reciter reciter;
  final KhatwaTokens tokens;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: tokens.soft,
        shape: BoxShape.circle,
        border: Border.all(color: tokens.line),
      ),
      child: Icon(Lu.volume2, size: 18, color: tokens.pri),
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
