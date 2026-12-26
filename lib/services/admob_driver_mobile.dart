import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

typedef AdPaidCallback = void Function({
  required String adFormat,
  required String placement,
  required double value,
  required String currencyCode,
});

/// Real Google Mobile Ads (AdMob) SDK driver for Android / iOS supporting:
/// - Google UMP / GDPR consent flow (`ConsentInformation` + `ConsentForm`)
/// - Preloaded `AppOpenAd` (with 4-hour freshness check)
/// - Preloaded `InterstitialAd` (zero-blocking transition display)
/// - Preloaded `RewardedAd` (value-exchange unlocks + 10-min Temp PRO)
/// - Exact ILRD (`onPaidEvent`) revenue logging for Firebase / Google Ads tROAS
class PlatformAdMobDriver {
  PlatformAdMobDriver({
    required this.appOpenUnitId,
    required this.interstitialUnitId,
    required this.rewardedUnitId,
    required this.onPaidImpression,
    this.onAvailabilityChanged,
  });

  final String appOpenUnitId;
  final String interstitialUnitId;
  final String rewardedUnitId;
  final AdPaidCallback onPaidImpression;
  VoidCallback? onAvailabilityChanged;

  AppOpenAd? _appOpenAd;
  DateTime? _appOpenLoadedAt;
  InterstitialAd? _interstitialAd;
  RewardedAd? _rewardedAd;

  bool _initialized = false;
  bool _loadingAppOpen = false;
  bool _loadingInterstitial = false;
  bool _loadingRewarded = false;
  bool _isShowingFullscreenAd = false;
  bool _privacyOptionsRequired = false;

  String _activeInterstitialPlacement = 'post_exam_result';
  String _activeRewardedPlacement = 'rewarded_unlock';

  static const Duration _appOpenMaxCacheAge = Duration(hours: 4);

  // Debug-only UMP EEA geography testing switches (NEVER active in Release):
  // Run with: --dart-define=UMP_DEBUG_EEA=true --dart-define=UMP_DEBUG_RESET=true
  static const bool _umpDebugEea =
      bool.fromEnvironment('UMP_DEBUG_EEA', defaultValue: false);
  static const bool _umpDebugReset =
      bool.fromEnvironment('UMP_DEBUG_RESET', defaultValue: false);
  static const String _umpTestDeviceIdsRaw =
      String.fromEnvironment('UMP_TEST_DEVICE_IDS', defaultValue: '');

  bool get isSupportedPlatform =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  bool get hasLoadedAppOpen =>
      _appOpenAd != null &&
      _appOpenLoadedAt != null &&
      DateTime.now().difference(_appOpenLoadedAt!) < _appOpenMaxCacheAge;

  bool get hasLoadedInterstitial => _interstitialAd != null;
  bool get hasLoadedRewarded => _rewardedAd != null;
  bool get isShowingFullscreenAd => _isShowingFullscreenAd;
  bool get isPrivacyOptionsRequired => _privacyOptionsRequired;

  Future<void> initialize({bool preloadAppOpen = true}) async {
    if (_initialized || !isSupportedPlatform) return;
    _initialized = true;
    try {
      await _requestUmpConsentIfRequired();
      await MobileAds.instance.initialize();
      if (preloadAppOpen) {
        _preloadAppOpen();
      }
      _preloadInterstitial();
      _preloadRewarded();
      onAvailabilityChanged?.call();
    } catch (e) {
      _initialized = false;
      if (kDebugMode) {
        debugPrint('[ADMOB] Initialization skipped/failed: $e');
      }
    }
  }

  /// Runs Google User Messaging Platform (UMP) consent check before ad requests
  /// (required for EEA/UK/Switzerland compliance and matches top IAA apps).
  Future<void> _requestUmpConsentIfRequired({
    bool forceDebugEea = false,
    bool forceReset = false,
  }) async {
    final useEeaDebug = kDebugMode && (_umpDebugEea || forceDebugEea);
    final shouldReset = kDebugMode && (_umpDebugReset || forceReset);

    try {
      if (shouldReset) {
        await ConsentInformation.instance.reset();
        if (kDebugMode) {
          debugPrint('[UMP] Consent state reset for debug testing.');
        }
      }

      ConsentRequestParameters params = ConsentRequestParameters();
      if (useEeaDebug) {
        final testIds = _umpTestDeviceIdsRaw
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        params = ConsentRequestParameters(
          consentDebugSettings: ConsentDebugSettings(
            debugGeography: DebugGeography.debugGeographyEea,
            testIdentifiers: testIds.isEmpty ? null : testIds,
          ),
        );
        if (kDebugMode) {
          debugPrint(
            '[UMP] Requesting consent with DebugGeography.debugGeographyEea '
            '(testIds=${testIds.isEmpty ? "emulator-auto" : testIds})',
          );
        }
      }

      final infoReady = Completer<bool>();
      ConsentInformation.instance.requestConsentInfoUpdate(
        params,
        () {
          if (!infoReady.isCompleted) infoReady.complete(true);
        },
        (error) {
          if (kDebugMode) {
            debugPrint('[UMP] Consent info update failed: ${error.message}');
          }
          if (!infoReady.isCompleted) infoReady.complete(false);
        },
      );

      // Timeout ONLY the network fetch, never while user is reading the form!
      final updated = await infoReady.future.timeout(
        const Duration(seconds: 8),
        onTimeout: () => false,
      );
      if (!updated) return;

      final formDone = Completer<void>();
      await ConsentForm.loadAndShowConsentFormIfRequired((formError) {
        if (kDebugMode && formError != null) {
          debugPrint('[UMP] Form notice: ${formError.message}');
        }
        if (!formDone.isCompleted) formDone.complete();
      });
      await formDone.future;

      final status = await ConsentInformation.instance.getConsentStatus();
      final canRequest = await ConsentInformation.instance.canRequestAds();
      final privacyStatus = await ConsentInformation.instance
          .getPrivacyOptionsRequirementStatus();
      _privacyOptionsRequired =
          privacyStatus == PrivacyOptionsRequirementStatus.required;
      if (kDebugMode) {
        debugPrint(
          '[UMP] Completed: status=$status, canRequestAds=$canRequest, '
          'privacyOptionsRequired=$_privacyOptionsRequired',
        );
      }
      _notifyAvailability();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[UMP] Consent flow skipped: $e');
      }
    }
  }

  /// Debug-only helper to reset UMP consent and re-show the EEA GDPR message live.
  Future<void> debugTestEeaConsentForm() async {
    if (!kDebugMode || !isSupportedPlatform) return;
    await _requestUmpConsentIfRequired(forceDebugEea: true, forceReset: true);
  }

  Future<void> showPrivacyOptionsForm() async {
    if (!isSupportedPlatform) return;
    try {
      await ConsentForm.showPrivacyOptionsForm((error) {
        if (kDebugMode && error != null) {
          debugPrint('[UMP] Privacy options error: ${error.message}');
        }
      });
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[UMP] Privacy options unavailable: $e');
      }
    }
  }

  void preloadAppOpen() => _preloadAppOpen();

  void _preloadAppOpen() {
    if (!isSupportedPlatform ||
        _loadingAppOpen ||
        hasLoadedAppOpen ||
        appOpenUnitId.isEmpty) {
      return;
    }
    _appOpenAd?.dispose();
    _appOpenAd = null;
    _loadingAppOpen = true;
    AppOpenAd.load(
      adUnitId: appOpenUnitId,
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (ad) {
          _loadingAppOpen = false;
          _appOpenAd = ad;
          _appOpenLoadedAt = DateTime.now();
          ad.onPaidEvent = (paidAd, valueMicros, precision, currencyCode) {
            onPaidImpression(
              adFormat: 'app_open',
              placement: 'app_open_resume',
              value: valueMicros / 1000000.0,
              currencyCode: currencyCode,
            );
          };
        },
        onAdFailedToLoad: (error) {
          _loadingAppOpen = false;
          _appOpenAd = null;
          _appOpenLoadedAt = null;
          if (kDebugMode) {
            debugPrint('[ADMOB] AppOpen load failed: $error');
          }
        },
      ),
    );
  }

  Future<bool> showAppOpen() async {
    if (!isSupportedPlatform || _isShowingFullscreenAd) return false;
    if (!hasLoadedAppOpen) {
      _preloadAppOpen();
      return false;
    }
    final ad = _appOpenAd!;
    _appOpenAd = null;
    _appOpenLoadedAt = null;
    _isShowingFullscreenAd = true;

    final completer = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (dismissedAd) {
        _isShowingFullscreenAd = false;
        dismissedAd.dispose();
        _preloadAppOpen();
        if (!completer.isCompleted) completer.complete(true);
      },
      onAdFailedToShowFullScreenContent: (failedAd, error) {
        _isShowingFullscreenAd = false;
        failedAd.dispose();
        _preloadAppOpen();
        if (!completer.isCompleted) completer.complete(false);
      },
    );

    try {
      await ad.show();
    } catch (_) {
      _isShowingFullscreenAd = false;
      ad.dispose();
      _preloadAppOpen();
      return false;
    }
    return completer.future.timeout(
      const Duration(seconds: 60),
      onTimeout: () {
        _isShowingFullscreenAd = false;
        return true;
      },
    );
  }

  void _preloadInterstitial() {
    if (!isSupportedPlatform ||
        _loadingInterstitial ||
        _interstitialAd != null ||
        interstitialUnitId.isEmpty) {
      return;
    }
    _loadingInterstitial = true;
    InterstitialAd.load(
      adUnitId: interstitialUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _loadingInterstitial = false;
          _interstitialAd = ad;
          ad.onPaidEvent = (paidAd, valueMicros, precision, currencyCode) {
            onPaidImpression(
              adFormat: 'interstitial',
              placement: _activeInterstitialPlacement,
              value: valueMicros / 1000000.0,
              currencyCode: currencyCode,
            );
          };
        },
        onAdFailedToLoad: (error) {
          _loadingInterstitial = false;
          _interstitialAd = null;
          if (kDebugMode) {
            debugPrint('[ADMOB] Interstitial load failed: $error');
          }
        },
      ),
    );
  }

  void _notifyAvailability() {
    onAvailabilityChanged?.call();
  }

  void ensurePreloaded({bool preloadAppOpen = true}) {
    if (!_initialized || !isSupportedPlatform) return;
    if (preloadAppOpen && !hasLoadedAppOpen) {
      _preloadAppOpen();
    }
    if (!hasLoadedInterstitial) {
      _preloadInterstitial();
    }
    if (!hasLoadedRewarded) {
      _preloadRewarded();
    }
  }

  void _preloadRewarded() {
    if (!isSupportedPlatform ||
        _loadingRewarded ||
        _rewardedAd != null ||
        rewardedUnitId.isEmpty) {
      return;
    }
    _loadingRewarded = true;
    RewardedAd.load(
      adUnitId: rewardedUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _loadingRewarded = false;
          _rewardedAd = ad;
          ad.onPaidEvent = (paidAd, valueMicros, precision, currencyCode) {
            onPaidImpression(
              adFormat: 'rewarded',
              placement: _activeRewardedPlacement,
              value: valueMicros / 1000000.0,
              currencyCode: currencyCode,
            );
          };
          _notifyAvailability();
        },
        onAdFailedToLoad: (error) {
          _loadingRewarded = false;
          _rewardedAd = null;
          _notifyAvailability();
          if (kDebugMode) {
            debugPrint('[ADMOB] Rewarded load failed: $error');
          }
        },
      ),
    );
  }

  Future<bool> showInterstitial({required String placement}) async {
    final ad = _interstitialAd;
    if (!isSupportedPlatform || _isShowingFullscreenAd || ad == null) {
      _preloadInterstitial();
      return false;
    }
    _activeInterstitialPlacement = placement;
    _interstitialAd = null;
    _isShowingFullscreenAd = true;

    final completer = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (dismissedAd) {
        _isShowingFullscreenAd = false;
        dismissedAd.dispose();
        _preloadInterstitial();
        if (!completer.isCompleted) completer.complete(true);
      },
      onAdFailedToShowFullScreenContent: (failedAd, error) {
        _isShowingFullscreenAd = false;
        failedAd.dispose();
        _preloadInterstitial();
        if (!completer.isCompleted) completer.complete(false);
      },
    );

    try {
      await ad.show();
    } catch (_) {
      _isShowingFullscreenAd = false;
      ad.dispose();
      _preloadInterstitial();
      return false;
    }
    return completer.future.timeout(
      const Duration(minutes: 2),
      onTimeout: () {
        _isShowingFullscreenAd = false;
        return true;
      },
    );
  }

  Future<bool> showRewarded({required String placement}) async {
    final ad = _rewardedAd;
    if (!isSupportedPlatform || _isShowingFullscreenAd || ad == null) {
      _preloadRewarded();
      return false;
    }
    _activeRewardedPlacement = placement;
    _rewardedAd = null;
    _isShowingFullscreenAd = true;
    _notifyAvailability();

    var earned = false;
    final completer = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (dismissedAd) {
        _isShowingFullscreenAd = false;
        dismissedAd.dispose();
        _preloadRewarded();
        if (!completer.isCompleted) completer.complete(earned);
      },
      onAdFailedToShowFullScreenContent: (failedAd, error) {
        _isShowingFullscreenAd = false;
        failedAd.dispose();
        _preloadRewarded();
        if (!completer.isCompleted) completer.complete(false);
      },
    );

    try {
      await ad.show(
        onUserEarnedReward: (shownAd, reward) {
          earned = true;
        },
      );
    } catch (_) {
      _isShowingFullscreenAd = false;
      ad.dispose();
      _preloadRewarded();
      return false;
    }
    return completer.future.timeout(
      const Duration(minutes: 2),
      onTimeout: () {
        _isShowingFullscreenAd = false;
        return earned;
      },
    );
  }

  void dispose() {
    _appOpenAd?.dispose();
    _appOpenAd = null;
    _interstitialAd?.dispose();
    _interstitialAd = null;
    _rewardedAd?.dispose();
    _rewardedAd = null;
  }
}
