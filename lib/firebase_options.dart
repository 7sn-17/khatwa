// Firebase configuration for the Khatwa app, project `khatwa-quran`.
//
// Only the Android platform is used (PRD §1.4). This is CLIENT-SAFE config that
// ships in the app; the RESTRICTED API key is bound to package
// `com.hasan.khatwa` + signing SHA in the Firebase console.
//
// Prefer keeping this file in sync with the console. You can also regenerate it
// with `flutterfire configure --project=khatwa-quran` on a machine with Flutter.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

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

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBiJh4Bynn_90Gl0vmuUbQUIBWaNkKS-u4',
    appId: '1:725162269107:android:59b0fa9a07696078cbd3c6',
    messagingSenderId: '725162269107',
    projectId: 'khatwa-quran',
    storageBucket: 'khatwa-quran.firebasestorage.app',
  );
}
