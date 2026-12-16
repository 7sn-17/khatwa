import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
import 'package:khatwa/l10n/app_localizations.dart';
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
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
      child: ConstrainedBox(
        // Never the whole screen: the page being listened to stays behind it.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Center(child: KhatwaSheetGrabHandle()),
              const SizedBox(height: 12),
              Text(l10n.reciters, style: KhatwaText.rowTitle(tokens.ink)),
              const SizedBox(height: 2),
              Text(l10n.reciterHint, style: KhatwaText.body(tokens.muted)),
              const SizedBox(height: 10),
              _SearchField(
                controller: _query,
                hint: l10n.reciterSearchHint,
                tokens: tokens,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 6),
              Flexible(
                child: matches.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 26),
                        child: Text(
                          l10n.reciterSearchEmpty,
                          textAlign: TextAlign.center,
                          style: KhatwaText.body(tokens.muted),
                        ),
                      )
                    : ListView(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        children: <Widget>[
                          if (word.isNotEmpty)
                            _GroupHeader(
                              label: l10n.reciterGroupWord,
                              tokens: tokens,
                            ),
                          for (final reciter in word)
                            _ReciterRow(
                              reciter: reciter,
                              selected: reciter.id == widget.currentId,
                              onTap: () {
                                widget.onPick(reciter);
                                Navigator.of(context).pop();
                              },
                            ),
                          if (ayah.isNotEmpty)
                            _GroupHeader(
                              label: l10n.reciterGroupAyah,
                              tokens: tokens,
                            ),
                          for (final reciter in ayah)
                            _ReciterRow(
                              reciter: reciter,
                              selected: reciter.id == widget.currentId,
                              onTap: () {
                                widget.onPick(reciter);
                                Navigator.of(context).pop();
                              },
                            ),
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

/// What the highlight will do for the group under it.
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.label, required this.tokens});

  final String label;
  final KhatwaTokens tokens;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 4, right: 6),
    child: Text(
      label,
      style: KhatwaText.meta(tokens.muted)
          .copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.2),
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
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: tokens.soft,
        borderRadius: BorderRadius.circular(KhatwaRadii.chip),
      ),
      child: Row(
        children: <Widget>[
          Icon(Lu.search, size: 18, color: tokens.muted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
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
              onTap: () {
                controller.clear();
                onChanged('');
              },
              child: Icon(Lu.x, size: 16, color: tokens.muted),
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
    required this.onTap,
  });

  final Reciter reciter;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          child: Row(
            children: <Widget>[
              Icon(
                selected ? Lu.circleCheck : Lu.volume2,
                size: 19,
                color: selected ? tokens.pri : tokens.muted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  reciter.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KhatwaText.rowTitle(tokens.ink),
                ),
              ),
              const SizedBox(width: 8),
              // What the member will see while it plays, said in one word:
              // better than a highlight that quietly changes shape.
              Text(
                reciter.wordTimings
                    ? l10n.reciterWordByWord
                    : l10n.reciterAyahByAyah,
                style: KhatwaText.meta(tokens.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
