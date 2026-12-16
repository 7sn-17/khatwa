import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/mushaf/application/recitation_downloads.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Settings → القراءة → «تحميل القراء»: the member's own copies of a reciter's
/// audio, for listening with no connection at all.
///
/// One screen, and **one download at a time**: a free-tier app has no business
/// running three transfers against the same source, and a member can hear what
/// they downloaded while the rest arrives. Every row says what it takes, what
/// is on the phone, and where the download stands — and the size figures come
/// from the source's own catalog, never from a guess.
class RecitationDownloadsScreen extends ConsumerStatefulWidget {
  /// Creates the screen.
  const RecitationDownloadsScreen({super.key});

  @override
  ConsumerState<RecitationDownloadsScreen> createState() =>
      _RecitationDownloadsScreenState();
}

class _RecitationDownloadsScreenState
    extends ConsumerState<RecitationDownloadsScreen> {
  @override
  void initState() {
    super.initState();
    // What is already on the phone is read from the disk, not from the
    // network: the screen is useful the moment it opens, connection or not.
    unawaited(ref.read(recitationDownloadsProvider.notifier).refresh());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final downloads = ref.watch(recitationDownloadsProvider);
    var busy = false;
    var stored = 0;
    for (final download in downloads.values) {
      stored += download.bytes;
      if (download.status == ReciterDownloadStatus.running ||
          download.status == ReciterDownloadStatus.preparing) {
        busy = true;
      }
    }
    return KhatwaBackScope(
      child: Scaffold(
        backgroundColor: tokens.bg,
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 28),
            children: <Widget>[
              _DownloadsHead(
                title: l10n.recitationDownloadsTitle,
                onBack: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(height: 12),
              Text(
                l10n.recitationDownloadsHint,
                style: KhatwaText.body(tokens.muted),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Icon(Lu.cloudDownload, size: 16, color: tokens.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.recitationDownloadOnDevice(
                        recitationSize(
                          stored,
                          megabyte: l10n.unitMegabyte,
                          gigabyte: l10n.unitGigabyte,
                        ),
                      ),
                      style: KhatwaText.meta(tokens.muted),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              for (final reciter in kReciters) ...<Widget>[
                _ReciterDownloadRow(reciter: reciter, anotherRunning: busy),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The screen's own head: a round back control and the title.
///
/// The app's subscreens share this shape (About, Statistics); a Material
/// `AppBar` would be the one screen in the app wearing somebody else's chrome.
class _DownloadsHead extends StatelessWidget {
  const _DownloadsHead({required this.title, required this.onBack});

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 44,
            height: 44,
            child: Material(
              color: tokens.card,
              shape: CircleBorder(side: BorderSide(color: tokens.line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onBack,
                child: Icon(
                  LucideIcons.chevronRight,
                  size: 22,
                  color: tokens.ink,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: KhatwaText.screenTitle(tokens.ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// One reciter: what it takes, what is here, and the one control that fits.
class _ReciterDownloadRow extends ConsumerWidget {
  const _ReciterDownloadRow({
    required this.reciter,
    required this.anotherRunning,
  });

  final Reciter reciter;

  /// Whether another reciter is downloading right now.
  final bool anotherRunning;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final download =
        ref.watch(recitationDownloadsProvider)[reciter.id] ??
        ReciterDownload(reciter: reciter);
    final controller = ref.read(recitationDownloadsProvider.notifier);
    // The size is read from the source's own catalog, once per reciter, the
    // first time its row is on screen.
    if (download.totalBytes == null && !download.complete) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(controller.measure(reciter));
      });
    }
    final running =
        download.status == ReciterDownloadStatus.running ||
        download.status == ReciterDownloadStatus.preparing;
    final paused = download.status == ReciterDownloadStatus.paused;
    final failed = download.status == ReciterDownloadStatus.failed;
    final onDeviceLine = l10n.recitationDownloadOnDevice(
      _sizeOf(l10n, download.bytes),
    );
    final readyLine = l10n.recitationOfflineReady;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 12),
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: BorderRadius.circular(KhatwaRadii.card),
        border: Border.all(color: tokens.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: tokens.pri.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Lu.volume2, size: 18, color: tokens.pri),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      reciter.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: KhatwaText.rowTitle(tokens.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      reciter.wordTimings
                          ? l10n.reciterGroupWord
                          : l10n.reciterGroupAyah,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KhatwaText.meta(tokens.muted),
                    ),
                  ],
                ),
              ),
              _RowAction(
                download: download,
                anotherRunning: anotherRunning,
                onStart: () => unawaited(controller.start(reciter)),
                onPause: controller.pause,
                onCancel: controller.cancel,
                onDelete: () => unawaited(_confirmDelete(context, ref)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _statusLine(l10n, download),
            maxLines: 2,
            style: KhatwaText.meta(failed ? KhatwaColors.heart : tokens.muted),
          ),
          if (running || paused) ...<Widget>[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: download.progress,
                minHeight: 4,
                backgroundColor: tokens.line,
                color: paused ? tokens.muted : tokens.pri,
              ),
            ),
          ],
          if (download.hasAudio && !running) ...<Widget>[
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                Icon(Lu.check, size: 14, color: tokens.pri),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '$onDeviceLine · $readyLine',
                    maxLines: 2,
                    style: KhatwaText.meta(tokens.muted),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// What the row says under the name.
  String _statusLine(AppLocalizations l10n, ReciterDownload download) {
    if (download.complete) return l10n.recitationDownloadDone(reciter.name);
    final total = download.totalBytes;
    final chapters = l10n.recitationDownloadChapters(download.chapters);
    return switch (download.status) {
      ReciterDownloadStatus.preparing => l10n.listenPreparing,
      ReciterDownloadStatus.running =>
        total == null
            ? l10n.recitationDownloading
            : '${l10n.recitationDownloading} · $chapters',
      ReciterDownloadStatus.paused =>
        '${l10n.recitationDownloadPausedLabel} · $chapters',
      ReciterDownloadStatus.failed => l10n.recitationDownloadFailed,
      ReciterDownloadStatus.idle || ReciterDownloadStatus.done =>
        download.hasAudio
            ? chapters
            : total == null
            ? l10n.recitationDownloadSizeUnknown
            : l10n.recitationDownloadTotal(_sizeOf(l10n, total)),
    };
  }

  String _sizeOf(AppLocalizations l10n, int bytes) => recitationSize(
    bytes,
    megabyte: l10n.unitMegabyte,
    gigabyte: l10n.unitGigabyte,
  );

  /// Deleting a downloaded reciter is a real decision, so it is asked.
  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showKhatwaDialog<bool>(
      context,
      builder: (dialogContext) => KhatwaDialogCard(
        icon: Lu.trash2,
        title: l10n.recitationDownloadDeleteTitle(reciter.name),
        subtitle: l10n.recitationDownloadDeleteBody,
        child: KhatwaDialogBody(
          child: Row(
            children: <Widget>[
              Expanded(
                child: KhatwaButton(
                  label: l10n.commonCancel,
                  kind: KhatwaButtonKind.ghost,
                  height: 46,
                  expand: true,
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: KhatwaButton(
                  label: l10n.recitationDownloadDelete,
                  kind: KhatwaButtonKind.primary,
                  height: 46,
                  expand: true,
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await ref.read(recitationDownloadsProvider.notifier).remove(reciter);
    if (!context.mounted) return;
    KhatwaToast.show(
      context,
      title: l10n.recitationDownloadDeleted(reciter.name),
      icon: Lu.trash2,
    );
  }
}

/// The one control a row offers, by state.
class _RowAction extends StatelessWidget {
  const _RowAction({
    required this.download,
    required this.anotherRunning,
    required this.onStart,
    required this.onPause,
    required this.onCancel,
    required this.onDelete,
  });

  final ReciterDownload download;
  final bool anotherRunning;
  final VoidCallback onStart;
  final VoidCallback onPause;
  final VoidCallback onCancel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final running =
        download.status == ReciterDownloadStatus.running ||
        download.status == ReciterDownloadStatus.preparing;
    if (running) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            onPressed: onPause,
            tooltip: l10n.recitationDownloadPause,
            iconSize: 20,
            color: tokens.ink,
            icon: Icon(LucideIcons.pause),
          ),
          IconButton(
            onPressed: onCancel,
            tooltip: l10n.recitationDownloadCancel,
            iconSize: 20,
            color: tokens.muted,
            icon: Icon(Lu.x),
          ),
        ],
      );
    }
    if (download.status == ReciterDownloadStatus.paused) {
      return IconButton(
        onPressed: onStart,
        tooltip: l10n.recitationDownloadResume,
        iconSize: 22,
        color: tokens.pri,
        icon: Icon(LucideIcons.play),
      );
    }
    if (download.hasAudio) {
      return IconButton(
        onPressed: onDelete,
        tooltip: l10n.recitationDownloadDelete,
        iconSize: 20,
        color: tokens.muted,
        icon: Icon(Lu.trash2),
      );
    }
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: KhatwaButton(
        label: l10n.recitationDownloadAction,
        icon: Lu.download,
        kind: KhatwaButtonKind.soft,
        height: 40,
        fontSize: 13,
        // One download at a time, and the screen says so: a second one would
        // be a second transfer against the same source for no gain.
        onPressed: anotherRunning ? null : onStart,
      ),
    );
  }
}
