import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:khatwa/firebase_options.dart';
import 'package:khatwa/logic/services/push_service.dart';

/// Initializes Firebase for notifications, analytics and crash reporting only
/// (PRD §4). Never add Firestore or Firebase Auth here.
class FirebaseBootstrap {
  FirebaseBootstrap._();

  /// Boots Firebase and enables analytics + crash reporting.
  ///
  /// Throws a readable error when the `.env` Firebase values are missing, so
  /// the startup error screen can show it. On Android this also needs
  /// `android/app/google-services.json` (see `docs/SETUP.md`); the app treats
  /// it as non-critical until Phase 1.5.
  static Future<void> initialize() async {
    final options = DefaultFirebaseOptions.currentPlatform;
    if (options.apiKey.isEmpty ||
        options.appId.isEmpty ||
        options.projectId.isEmpty) {
      throw StateError(
        'Firebase values are missing from .env '
        '(FIREBASE_API_KEY / FIREBASE_APP_ID / FIREBASE_PROJECT_ID).',
      );
    }

    await Firebase.initializeApp(options: options);
    await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(true);
    await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(true);

    // Ask for the notification permission (Android 13+). The system dialog
    // waits on the user, so it must not block the startup sequence; the profile
    // screen reports the result and can ask again.
    unawaited(PushService().requestPermission());
  }
}
