import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';

/// Safely initializes Firebase Core, Analytics (GA4 -> Google Ads tROAS),
/// and Crashlytics for `ppoyraz-src-sinav` (`com.ppoyrazapps.srcsinav`).
class FirebaseBootstrap {
  FirebaseBootstrap._();

  static bool _isReady = false;
  static String _statusDetail = 'Android için hazır (`ppoyraz-src-sinav`)';

  static bool get isReady => _isReady;
  static String get statusDetail => _statusDetail;

  static Future<bool> initialize() async {
    if (_isReady) return true;

    if (!DefaultFirebaseOptions.isConfiguredForCurrentPlatform) {
      _isReady = false;
      _statusDetail = kIsWeb
          ? 'Web önizleme modu (Android canlı Firebase: ppoyraz-src-sinav)'
          : 'Bu platform için Firebase yapılandırılmadı';
      return false;
    }

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }

      await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(true);

      if (!kIsWeb) {
        FlutterError.onError =
            FirebaseCrashlytics.instance.recordFlutterFatalError;
        PlatformDispatcher.instance.onError = (error, stack) {
          FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
          return true;
        };
      }

      _isReady = true;
      _statusDetail = 'Firebase Canlı Bağlı (ppoyraz-src-sinav)';
      return true;
    } catch (e) {
      _isReady = false;
      _statusDetail = 'Yerel test modu (Android cihazda otomatik bağlanır)';
      if (kDebugMode) {
        debugPrint('[FIREBASE_BOOTSTRAP] Fallback mode: $e');
      }
      return false;
    }
  }
}
