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

class _ReciterSheet extends StatelessWidget {
  const _ReciterSheet({required this.currentId, required this.onPick});

  final int currentId;
  final ValueChanged<Reciter> onPick;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    return SafeArea(
      child: ConstrainedBox(
        // Never the whole screen: the page being listened to stays behind it.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Center(child: KhatwaSheetGrabHandle()),
              const SizedBox(height: 12),
              Text(l10n.reciters, style: KhatwaText.rowTitle(tokens.ink)),
              const SizedBox(height: 2),
              Text(l10n.reciterHint, style: KhatwaText.body(tokens.muted)),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: kReciters.length,
                  itemBuilder: (context, index) {
                    final reciter = kReciters[index];
                    return _ReciterRow(
                      reciter: reciter,
                      selected: reciter.id == currentId,
                      onTap: () {
                        onPick(reciter);
                        Navigator.of(context).pop();
                      },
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
              // What the member will see while it plays: the source carries
              // word timings for every reciter but one, and saying so is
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
