import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The Today screen's calm offline card: says the truth only after the probe
/// confirmed there is no connection, shows the saved wird range and offers the
/// three sections that work without internet.
class OfflineTodayCard extends StatelessWidget {
  const OfflineTodayCard({
    required this.fromPage,
    required this.toPage,
    required this.groupName,
    required this.pendingCount,
    required this.onMushaf,
    required this.onAdhkar,
    required this.onPrayer,
    super.key,
  });

  final int? fromPage;
  final int? toPage;
  final String? groupName;
  final int pendingCount;
  final VoidCallback onMushaf;
  final VoidCallback onAdhkar;
  final VoidCallback onPrayer;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final hasRange = fromPage != null && toPage != null;
    return Container(
      key: const ValueKey('offline-today-card'),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 13),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: t.pri.withValues(alpha: 0.22)),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: <Color>[
            t.card,
            Color.alphaBlend(t.pri.withValues(alpha: 0.07), t.card),
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: t.pri.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: Icon(LucideIcons.wifiOff, size: 20, color: t.pri),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.offlineTodayTitle,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: t.ink,
                      ),
                    ),
                    if (groupName != null && groupName!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        groupName!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: t.pri,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            l10n.offlineTodayBody,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12.5,
              height: 1.7,
              color: t.muted,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: t.soft.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  LucideIcons.bookOpen,
                  size: 17,
                  color: hasRange ? t.gold : t.muted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    hasRange
                        ? l10n.offlineTodayWird(fromPage!, toPage!)
                        : l10n.offlineTodayNoWird,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 12.5,
                      height: 1.55,
                      fontWeight: hasRange ? FontWeight.w700 : FontWeight.w500,
                      color: hasRange ? t.ink : t.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (pendingCount > 0) ...<Widget>[
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Icon(LucideIcons.circleCheck, size: 15, color: t.pri),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n.offlinePendingSaved,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 11.5,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                      color: t.pri,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 9),
          Text(
            l10n.offlineTodayAvailable,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 11.5,
              height: 1.55,
              color: t.muted,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: _OfflineShortcut(
                  key: const ValueKey('offline-open-mushaf'),
                  icon: LucideIcons.bookOpen,
                  label: l10n.offlineOpenMushaf,
                  onTap: onMushaf,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _OfflineShortcut(
                  key: const ValueKey('offline-open-adhkar'),
                  icon: LucideIcons.sparkles,
                  label: l10n.offlineOpenAdhkar,
                  onTap: onAdhkar,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _OfflineShortcut(
                  key: const ValueKey('offline-open-prayer'),
                  icon: LucideIcons.clock,
                  label: l10n.offlineOpenPrayer,
                  onTap: onPrayer,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OfflineShortcut extends StatelessWidget {
  const _OfflineShortcut({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Material(
      color: t.soft.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 19, color: t.pri),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 11,
                  height: 1.3,
                  fontWeight: FontWeight.w700,
                  color: t.pri,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small inline notice when actions are waiting to sync while online.
class OfflinePendingStrip extends StatelessWidget {
  const OfflinePendingStrip({required this.count, super.key});
  final int count;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Container(
      key: const ValueKey('offline-pending-strip'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: t.soft.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: <Widget>[
          Icon(LucideIcons.circleCheck, size: 15, color: t.pri),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.offlinePendingSaved,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 11.5,
                height: 1.5,
                fontWeight: FontWeight.w600,
                color: t.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
