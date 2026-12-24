import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Firebase platform configuration for `ppoyraz-src-sinav`.
///
/// Android is configured live from `android/app/google-services.json`.
/// For iOS or Web Firebase support later, run `flutterfire configure`.
class DefaultFirebaseOptions {
  static const String _webApiKey =
      String.fromEnvironment('FIREBASE_WEB_API_KEY', defaultValue: '');
  static const String _webAppId =
      String.fromEnvironment('FIREBASE_WEB_APP_ID', defaultValue: '');

  static bool get isConfiguredForCurrentPlatform {
    if (kIsWeb) {
      return _webApiKey.isNotEmpty && _webAppId.isNotEmpty;
    }
    return defaultTargetPlatform == TargetPlatform.android;
  }

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        throw UnsupportedError(
          'Firebase options are configured for Android (`com.ppoyrazapps.srcsinav`). '
          'Run `flutterfire configure` to add iOS/desktop options.',
        );
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBLxtq-xSsdHwEboPKF8yz5FC2SiKDSqxQ',
    appId: '1:464299866047:android:a532681b454b1e1ab7530a',
    messagingSenderId: '464299866047',
    projectId: 'ppoyraz-src-sinav',
    storageBucket: 'ppoyraz-src-sinav.firebasestorage.app',
  );

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: _webApiKey,
    appId: _webAppId,
    messagingSenderId: '464299866047',
    projectId: 'ppoyraz-src-sinav',
    storageBucket: 'ppoyraz-src-sinav.firebasestorage.app',
  );
}
