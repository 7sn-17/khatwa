import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/models/push_message.dart';
import 'package:khatwa/core/router/app_router.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/notifications_provider.dart';
import 'package:khatwa/logic/providers/open_admin_reports_provider.dart';
import 'package:khatwa/logic/providers/open_points_deductions_provider.dart';
import 'package:khatwa/logic/providers/open_suggestion_provider.dart';
import 'package:khatwa/logic/providers/open_today_provider.dart';
import 'package:khatwa/logic/providers/push_provider.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// App-wide notification handling (PRD §12).
///
/// A message that arrives while the app is open is not shown by the system, so
/// it is shown as a snackbar here; tapping a notification (from the background
/// or a cold start) opens the group's wird. Watched from the app root, so it
/// works on every screen.
class PushNotifications extends ConsumerStatefulWidget {
  /// Wraps [child] with notification handling.
  const PushNotifications({required this.child, super.key});

  /// The rest of the app.
  final Widget child;

  @override
  ConsumerState<PushNotifications> createState() => _PushNotificationsState();
}

class _PushNotificationsState extends ConsumerState<PushNotifications> {
  @override
  void initState() {
    super.initState();
    unawaited(_openLaunchMessage());
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(foregroundMessagesProvider, (previous, next) {
      final message = next.value;
      if (message != null) _show(message);
    });
    ref.listen(openedMessagesProvider, (previous, next) {
      final message = next.value;
      if (message != null) _open(message);
    });
    return widget.child;
  }

  /// A tap on a notification that launched the app from a stopped state.
  Future<void> _openLaunchMessage() async {
    final message = await ref.read(pushServiceProvider).initialMessage();
    if (message == null || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _open(message));
  }

  void _open(PushMessage message) {
    // Opening a push is opening its card: the row is the server's, so its
    // unread state moves with it, and the bell follows in the same breath.
    unawaited(_markRead(message));

    // A new-report notice belongs to the app-admin reports desk, not to a
    // group's wird (even when the report names a group). It travels as a
    // value the shell consumes, so a cold start works too.
    if (message.type == 'report_received') {
      ref.read(openAdminReportsProvider.notifier).request();
      ref.read(appRouterProvider).go('/');
      return;
    }

    // A points-deduction notice opens the points source on its deductions
    // detail, not a group's wird.
    if (message.type == 'points_deduction' ||
        message.type == 'points_deduction_admin') {
      ref.read(openPointsDeductionsProvider.notifier).request();
      ref.read(appRouterProvider).go('/');
      return;
    }

    // A notice about a suggestion belongs to «رأيك مسموع», not to a group's
    // wird. It travels the way a Today tap does — as a value the shell
    // consumes — so a cold start works too.
    final suggestionId = message.suggestionId;
    if (suggestionId != null) {
      ref.read(openSuggestionProvider.notifier).request(suggestionId);
      ref.read(appRouterProvider).go('/');
      return;
    }

    // A tap always takes the member into the app: that group's wird when the
    // notification names a group, and the Today screen when it does not (a
    // personal milestone, the weekly summary). The wird is a tab *inside* the
    // shell and the shown group is state there, so the request is handed to
    // [openTodayProvider] for the shell to consume — a path like
    // `/groups/<id>/wird` would have nothing to render. The router is only
    // asked to put the member at the shell; signed out, its redirect sends them
    // to sign-in instead, and the request is simply not applied.
    ref.read(openTodayProvider.notifier).request(groupId: message.groupId);
    ref.read(appRouterProvider).go('/');
  }

  /// Marks the pushed card read, so a tap from the system leaves the same
  /// unread count behind as a tap inside the inbox.
  ///
  /// Fail-soft: a read that cannot be recorded must never break the tap, and a
  /// notice with no id (an older sender) is simply not marked.
  Future<void> _markRead(PushMessage message) async {
    final id = message.notificationId;
    if (id == null) return;
    try {
      await ref.read(notificationsRepositoryProvider).markRead(ids: [id]);
    } on Object {
      return;
    }
    if (!mounted) return;
    ref
      ..invalidate(unreadNotificationsProvider)
      ..invalidate(myNotificationsProvider);
  }

  void _show(PushMessage message) {
    // A live message also moves the bell. The badge is the server's own unread
    // count, so it is re-read here instead of lying until the next pull — and
    // an inbox that happens to be open re-reads with it. Both are one small
    // read, and a push is rare: one request per message, never per screen.
    ref
      ..invalidate(unreadNotificationsProvider)
      ..invalidate(myNotificationsProvider);

    // While the app is open the system shows nothing, so the news is delivered
    // as the app's own banner: the same icon the bell will show, the server's
    // words, and «عرض» to open that group's wird. A bare `SnackBar` used to be
    // the whole of it, which is why a live bid could pass unnoticed.
    final l10n = AppLocalizations.of(context);
    final title = message.title;
    final body = message.body;
    KhatwaToast.show(
      context,
      title: title == null || title.isEmpty ? l10n.pushMessageReceived : title,
      detail: body == null || body.isEmpty ? null : body,
      icon: notificationIcon(message.type, l10n),
      actionLabel: l10n.notifications,
      onAction: () => _open(message),
    );
  }
}
