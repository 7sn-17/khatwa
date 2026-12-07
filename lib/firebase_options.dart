import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:khatwa/core/config/app_config.dart';

/// Firebase configuration, read from the gitignored `.env` (no keys in repo).
///
/// Only the Android platform is used (PRD §1.4). These are client-safe values;
/// the API key is restricted to `com.hasan.khatwa` + signing SHA in the
/// Firebase console.
class DefaultFirebaseOptions {
  DefaultFirebaseOptions._();

  /// Options for the current platform (Android only).
  static FirebaseOptions get currentPlatform {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw UnsupportedError('Khatwa targets Android only.');
    }
    return android;
  }

  /// Android Firebase options.
  static FirebaseOptions get android => FirebaseOptions(
    apiKey: AppConfig.firebaseApiKey,
    appId: AppConfig.firebaseAppId,
    messagingSenderId: AppConfig.firebaseMessagingSenderId,
    projectId: AppConfig.firebaseProjectId,
    storageBucket: AppConfig.firebaseStorageBucket,
  );
}
