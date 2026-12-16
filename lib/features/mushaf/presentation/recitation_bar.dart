import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/mushaf/application/recitation_controller.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/reciter_sheet.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The recitation's own bar, above the reader's chrome.
///
/// Deliberately small and always in the same place: what is being recited, who
/// is reciting it, one transport row, and a hairline that shows how far through
/// the ayah the voice is. It sits **outside** the auto-hiding chrome — a
/// recitation is a state, not a menu — and it is laid out in a strip of its own
/// so the page above is never covered.
class RecitationBar extends ConsumerWidget {
  /// Creates the bar.
  const RecitationBar({super.key});

  /// The bar's content height; the reader insets the page by it.
  static const double height = 64;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final state = ref.watch(recitationControllerProvider);
    final controller = ref.read(recitationControllerProvider.notifier);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.card,
        border: Border(top: BorderSide(color: tokens.line)),
      ),
      child: SafeArea(
        top: false,
        // Exactly the height the reader insets the page by, so the two can
        // never leave a strip of background between the page and the bar.
        child: SizedBox(
          height: height,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                height: height - 2,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: _RecitationInfo(
                          state: state,
                          l10n: l10n,
                          onChooseReciter: state.failed
                              ? null
                              : () => unawaited(
                                  showReciterSheet(
                                    context,
                                    currentId:
                                        state.reciter?.id ?? kDefaultReciterId,
                                    onPick: (reciter) => unawaited(
                                      controller.setReciter(reciter),
                                    ),
                                  ),
                                ),
                          onRetry: state.failed && state.location != null
                              ? () => unawaited(
                                  controller.start(location: state.location!),
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (!state.failed) ...<Widget>[
                        _BarIcon(
                          icon: LucideIcons.skipBack,
                          label: l10n.listenPrevious,
                          onTap: () => unawaited(controller.skipVerse(-1)),
                        ),
                        _PlayButton(state: state),
                        _BarIcon(
                          icon: LucideIcons.skipForward,
                          label: l10n.listenNext,
                          onTap: () => unawaited(controller.skipVerse(1)),
                        ),
                      ],
                      _BarIcon(
                        icon: Lu.x,
                        label: l10n.listenClose,
                        onTap: () => unawaited(controller.stop()),
                      ),
                    ],
                  ),
                ),
              ),
              // How far through the ayah the recitation is: a hairline, never
              // a second slider.
              IgnorePointer(
                child: LinearProgressIndicator(
                  value: state.ayahProgress,
                  minHeight: 2,
                  backgroundColor: Colors.transparent,
                  color: KhatwaColors.gold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Who is reciting, what they are reciting, and where the ayah stands.
class _RecitationInfo extends StatelessWidget {
  const _RecitationInfo({
    required this.state,
    required this.l10n,
    required this.onChooseReciter,
    required this.onRetry,
  });

  final RecitationState state;
  final AppLocalizations l10n;
  final VoidCallback? onChooseReciter;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    if (state.failed) {
      return Row(
        children: <Widget>[
          Expanded(
            child: Text(
              l10n.listenFailed,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: KhatwaText.body(tokens.muted),
            ),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: Text(l10n.retry)),
        ],
      );
    }
    final names = mushafSurahNames(l10n);
    final chapter = state.chapter;
    final surahName = chapter != null && chapter >= 1 && chapter <= names.length
        ? names[chapter - 1]
        : '';
    final reference = state.location == null
        ? surahName
        : '$surahName ${state.location!.split(':').last}';
    return InkWell(
      onTap: onChooseReciter,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              state.preparing
                  ? l10n.listenPreparing
                  : (state.reciter?.label ?? ''),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: KhatwaText.rowTitle(tokens.ink).copyWith(fontSize: 13),
            ),
            const SizedBox(height: 1),
            Text(
              reference,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: KhatwaText.meta(tokens.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayButton extends ConsumerWidget {
  const _PlayButton({required this.state});

  final RecitationState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final controller = ref.read(recitationControllerProvider.notifier);
    if (state.preparing) {
      return SizedBox(
        width: 48,
        height: 48,
        child: Center(
          child: KhatwaSpinner(color: KhatwaTokens.of(context).muted, size: 20),
        ),
      );
    }
    return IconButton(
      onPressed: () => unawaited(controller.toggle()),
      tooltip: state.playing ? l10n.listenPause : l10n.listenPlay,
      iconSize: 26,
      color: Theme.of(context).colorScheme.onPrimary,
      style: IconButton.styleFrom(
        backgroundColor: KhatwaTokens.of(context).pri,
        minimumSize: const Size(44, 44),
      ),
      icon: Icon(state.playing ? LucideIcons.pause : LucideIcons.play),
    );
  }
}

class _BarIcon extends StatelessWidget {
  const _BarIcon({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: label,
    iconSize: 21,
    color: KhatwaTokens.of(context).ink,
    icon: Icon(icon),
  );
}
