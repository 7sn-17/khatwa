// Firebase configuration for the Khatwa app.
//
// Values are read from `.env` (gitignored) so no keys are committed — see the
// confidentiality policy in AGENTS.md and `.env.example` for the keys.
//
// Only the Android platform is used (PRD §1.4). These are CLIENT-SAFE values
// that ship in the app; the API key is restricted to package
// `com.hasan.khatwa` + signing SHA in the Firebase console. You can also
// regenerate on a Flutter machine with `flutterfire configure`.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

import 'core/config/app_config.dart';

class DefaultFirebaseOptions {
  DefaultFirebaseOptions._();

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError('Khatwa targets Android only.');
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        throw UnsupportedError(
          'Khatwa targets Android only (got $defaultTargetPlatform).',
        );
    }
  }

  static FirebaseOptions get android => FirebaseOptions(
    apiKey: AppConfig.firebaseApiKey,
    appId: AppConfig.firebaseAppId,
    messagingSenderId: AppConfig.firebaseMessagingSenderId,
    projectId: AppConfig.firebaseProjectId,
    storageBucket: AppConfig.firebaseStorageBucket,
  );
}
