import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:khatwa/firebase_options.dart';

/// Initializes Firebase for notifications, analytics and crash reporting only
/// (PRD §4). Never add Firestore or Firebase Auth here.
class FirebaseBootstrap {
  FirebaseBootstrap._();

  /// Boots Firebase and enables analytics + crash reporting.
  static Future<void> initialize() async {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(true);
    await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(true);
  }
}
