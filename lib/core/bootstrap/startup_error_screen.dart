import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:khatwa/core/bootstrap/startup_failure.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// A self-contained error screen for a failed startup.
///
/// It shows the exact failures (copyable) and offers a retry. When only
/// non-critical steps failed, it also offers to continue into the app.
class StartupErrorScreen extends StatelessWidget {
  /// Creates a [StartupErrorScreen].
  const StartupErrorScreen({
    required this.failures,
    required this.onRetry,
    this.onContinue,
    super.key,
  });

  /// The startup steps that failed, in execution order.
  final List<StartupFailure> failures;

  /// Re-runs the whole startup sequence.
  final VoidCallback onRetry;

  /// Continues into the app anyway; null when a critical step failed.
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: _StartupErrorView(
        failures: failures,
        onRetry: onRetry,
        onContinue: onContinue,
      ),
    );
  }
}

class _StartupErrorView extends StatelessWidget {
  const _StartupErrorView({
    required this.failures,
    required this.onRetry,
    this.onContinue,
  });

  final List<StartupFailure> failures;
  final VoidCallback onRetry;
  final VoidCallback? onContinue;

  Future<void> _copy(
    BuildContext context,
    String details,
    String confirmation,
  ) async {
    await Clipboard.setData(ClipboardData(text: details));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(confirmation)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final details = failures.map((failure) => failure.describe()).join('\n\n');

    // When the app can continue, only optional services failed: say so instead
    // of implying the app is unusable.
    final isWarning = onContinue != null;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                isWarning ? Icons.info_outline : Icons.error_outline,
                size: 40,
                color: isWarning
                    ? theme.colorScheme.primary
                    : theme.colorScheme.error,
              ),
              const SizedBox(height: 16),
              Text(
                isWarning ? l10n.startupWarnTitle : l10n.startupErrorTitle,
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                isWarning ? l10n.startupWarnBody : l10n.startupErrorBody,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(
                    details,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.startupRetry),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () =>
                    unawaited(_copy(context, details, l10n.startupCopied)),
                icon: const Icon(Icons.copy_all_outlined),
                label: Text(l10n.startupCopy),
              ),
              if (onContinue != null) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: onContinue,
                  child: Text(l10n.startupContinue),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
