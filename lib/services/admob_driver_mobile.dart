import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

typedef AdPaidCallback = void Function({
  required String adFormat,
  required String placement,
  required double value,
  required String currencyCode,
  String? adNetworkClassName,
});

/// Real Google Mobile Ads (AdMob) SDK driver for Android / iOS supporting:
/// - Google UMP / GDPR consent flow (`ConsentInformation` + `ConsentForm`)
/// - Preloaded `AppOpenAd` (Splash + warm resume, stops preloading once session cap reached)
/// - Preloaded `MREC` (`AdSize.mediumRectangle` 300x250) pool: preloads on Splash,
///   hands off cleanly to slots, and preloads the next MREC right after `onAdImpression`
/// - Preloaded `InterstitialAd` (preloaded on startup & inside exams)
/// - Preloaded `RewardedAd` (value-exchange unlocks + 10-min Temp PRO)
/// - Return-from-ad lifecycle hooks (`onAdClicked` / `onAdOpened` / fullscreen state)
///   so returning from ANY ad never triggers App Open
/// - Exact ILRD (`onPaidEvent`) revenue logging for Firebase / Google Ads tROAS
class PlatformAdMobDriver {
  PlatformAdMobDriver({
    required this.appOpenUnitId,
    required this.mrecUnitId,
    required this.interstitialUnitId,
    required this.rewardedUnitId,
    required this.onPaidImpression,
    this.onAvailabilityChanged,
    this.shouldPreloadAppOpen,
    this.shouldPreloadMrec,
    this.onExternalAdClicked,
    this.onExternalAdOpened,
    this.onFullscreenAdStarted,
    this.onFullscreenAdEnded,
    this.onMrecImpressionShown,
    this.onSdkAdapterStatuses,
  });

  final String appOpenUnitId;
  final String mrecUnitId;
  final String interstitialUnitId;
  final String rewardedUnitId;
  final AdPaidCallback onPaidImpression;
  VoidCallback? onAvailabilityChanged;
  bool Function()? shouldPreloadAppOpen;
  bool Function()? shouldPreloadMrec;
  VoidCallback? onExternalAdClicked;
  VoidCallback? onExternalAdOpened;
  VoidCallback? onFullscreenAdStarted;
  VoidCallback? onFullscreenAdEnded;
  VoidCallback? onMrecImpressionShown;
  void Function(Map<String, String> statuses)? onSdkAdapterStatuses;

  AppOpenAd? _appOpenAd;
  DateTime? _appOpenLoadedAt;
  Completer<bool>? _appOpenLoadCompleter;

  // Keep a small ready queue (max 2) of 300x250 MREC BannerAds:
  // - Splash preloads #1 immediately.
  // - Claiming an MREC or showing an MREC impression immediately replenishes
  //   the next MREC so every screen (Home, Guide, Mistakes, ExamResult) renders
  //   in 0ms with zero lost impressions before the user closes the page.
  static const int _maxPreloadedMrecQueue = 2;
  final Queue<BannerAd> _preloadedMrecQueue = Queue<BannerAd>();
  bool _loadingMrec = false;
  final Map<BannerAd, String> _mrecPlacementMap = {};

  InterstitialAd? _interstitialAd;
  RewardedAd? _rewardedAd;

  bool _initialized = false;
  bool _loadingAppOpen = false;
  bool _loadingInterstitial = false;
  bool _loadingRewarded = false;
  bool _isShowingFullscreenAd = false;
  bool _privacyOptionsRequired = false;

  String _activeAppOpenPlacement = 'app_open_resume';
  String _activeInterstitialPlacement = 'menu_interstitial';
  String _activeRewardedPlacement = 'rewarded_unlock';

  static const Duration _appOpenMaxCacheAge = Duration(hours: 4);

  // Debug-only UMP EEA geography testing switches (NEVER active in Release):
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

  bool get hasLoadedMrec => _preloadedMrecQueue.isNotEmpty;
  int get preloadedMrecCount => _preloadedMrecQueue.length;
  bool get isLoadingMrec => _loadingMrec;
  bool get hasLoadedInterstitial => _interstitialAd != null;
  bool get hasLoadedRewarded => _rewardedAd != null;
  bool get isShowingFullscreenAd => _isShowingFullscreenAd;
  bool get isPrivacyOptionsRequired => _privacyOptionsRequired;

  Future<void> initialize({
    bool preloadAppOpen = true,
    bool preloadMrec = true,
  }) async {
    if (_initialized || !isSupportedPlatform) return;
    _initialized = true;
    try {
      await _requestUmpConsentIfRequired();
      final initStatus = await MobileAds.instance.initialize();
      onSdkAdapterStatuses?.call({
        for (final entry in initStatus.adapterStatuses.entries)
          entry.key: entry.value.state.name,
      });
      if (preloadMrec && (shouldPreloadMrec?.call() ?? true)) {
        _preloadMrec();
      }
      if (preloadAppOpen && (shouldPreloadAppOpen?.call() ?? true)) {
        _preloadAppOpen();
      }
      _preloadInterstitial();
      _preloadRewarded();
      _notifyAvailability();
    } catch (e) {
      _initialized = false;
      if (kDebugMode) {
        debugPrint('[ADMOB] Initialization skipped/failed: $e');
      }
    }
  }

  /// Runs Google User Messaging Platform (UMP) consent check before ad requests.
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

      final privacyStatus = await ConsentInformation.instance
          .getPrivacyOptionsRequirementStatus();
      _privacyOptionsRequired =
          privacyStatus == PrivacyOptionsRequirementStatus.required;
      _notifyAvailability();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[UMP] Consent flow skipped: $e');
      }
    }
  }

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

  // ---- MREC (300x250) Preload Pool ----

  void preloadMrec() => _preloadMrec();

  void _preloadMrec() {
    if (!isSupportedPlatform ||
        !_initialized ||
        _loadingMrec ||
        _preloadedMrecQueue.length >= _maxPreloadedMrecQueue ||
        mrecUnitId.isEmpty) {
      return;
    }
    if (shouldPreloadMrec != null && !shouldPreloadMrec!()) {
      return;
    }
    _loadingMrec = true;
    final ad = BannerAd(
      adUnitId: mrecUnitId,
      size: AdSize.mediumRectangle,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (loadedAd) {
          _loadingMrec = false;
          if (shouldPreloadMrec != null && !shouldPreloadMrec!()) {
            loadedAd.dispose();
            return;
          }
          _preloadedMrecQueue.add(loadedAd as BannerAd);
          if (kDebugMode) {
            debugPrint(
              '[ADMOB] MREC preloaded and ready (300x250, pool=${_preloadedMrecQueue.length}).',
            );
          }
          _notifyAvailability();
          // Keep pool topped up to 2 so both Home and ExamResult/Guide are 0ms instant!
          if (_preloadedMrecQueue.length < _maxPreloadedMrecQueue) {
            _preloadMrec();
          }
        },
        onAdFailedToLoad: (failedAd, error) {
          _loadingMrec = false;
          failedAd.dispose();
          if (kDebugMode) {
            debugPrint('[ADMOB] MREC preload failed: $error');
          }
          _notifyAvailability();
        },
        onAdImpression: (impressedAd) {
          if (kDebugMode) {
            debugPrint(
              '[ADMOB] MREC impression shown (${_mrecPlacementMap[impressedAd] ?? "mrec"}) — ensuring next MREC preloaded.',
            );
          }
          onMrecImpressionShown?.call();
          _preloadMrec();
        },
        onAdClicked: (_) {
          onExternalAdClicked?.call();
        },
        onAdOpened: (_) {
          onExternalAdOpened?.call();
        },
        onPaidEvent: (paidAd, valueMicros, precision, currencyCode) {
          final placement =
              _mrecPlacementMap[paidAd as BannerAd] ?? 'mrec_inline';
          onPaidImpression(
            adFormat: 'mrec_banner',
            placement: placement,
            value: valueMicros / 1000000.0,
            currencyCode: currencyCode,
            adNetworkClassName:
                paidAd.responseInfo?.loadedAdapterResponseInfo?.adapterClassName,
          );
        },
      ),
    );

    ad.load().catchError((Object e) {
      _loadingMrec = false;
      ad.dispose();
      if (kDebugMode) {
        debugPrint('[ADMOB] MREC load exception: $e');
      }
    });
  }

  /// Claims ownership of the next preloaded MREC `BannerAd` (if ready)
  /// so an `MrecBannerAdSlot` displays it in 0ms, and immediately starts
  /// preloading the replacement MREC in background.
  BannerAd? takePreloadedMrec({required String placement}) {
    if (_preloadedMrecQueue.isEmpty) {
      _preloadMrec();
      return null;
    }
    final ad = _preloadedMrecQueue.removeFirst();
    _mrecPlacementMap[ad] = placement;
    // Immediately replenish so the next screen (Guide / ExamResult) never waits!
    _preloadMrec();
    return ad;
  }

  /// Releases metadata for a claimed MREC banner right before disposing it.
  void releaseClaimedMrec(BannerAd ad) {
    _mrecPlacementMap.remove(ad);
  }

  /// Disposes any cached unused MRECs (e.g. when user upgrades to PRO).
  void clearPreloadedMrec() {
    while (_preloadedMrecQueue.isNotEmpty) {
      _preloadedMrecQueue.removeFirst().dispose();
    }
  }

  // ---- App Open Ad (Splash + Warm Resume, Session Cap Enforced) ----

  void preloadAppOpen() => _preloadAppOpen();

  void _preloadAppOpen() {
    if (!isSupportedPlatform ||
        !_initialized ||
        _loadingAppOpen ||
        hasLoadedAppOpen ||
        appOpenUnitId.isEmpty) {
      return;
    }
    if (shouldPreloadAppOpen != null && !shouldPreloadAppOpen!()) {
      return;
    }
    _appOpenAd?.dispose();
    _appOpenAd = null;
    _loadingAppOpen = true;
    final completer = Completer<bool>();
    _appOpenLoadCompleter = completer;

    AppOpenAd.load(
      adUnitId: appOpenUnitId,
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (ad) {
          _loadingAppOpen = false;
          if (shouldPreloadAppOpen != null && !shouldPreloadAppOpen!()) {
            ad.dispose();
            if (!completer.isCompleted) completer.complete(false);
            return;
          }
          _appOpenAd = ad;
          _appOpenLoadedAt = DateTime.now();
          ad.onPaidEvent = (paidAd, valueMicros, precision, currencyCode) {
            onPaidImpression(
              adFormat: 'app_open',
              placement: _activeAppOpenPlacement,
              value: valueMicros / 1000000.0,
              currencyCode: currencyCode,
              adNetworkClassName: paidAd
                  .responseInfo?.loadedAdapterResponseInfo?.adapterClassName,
            );
          };
          if (!completer.isCompleted) completer.complete(true);
          _notifyAvailability();
        },
        onAdFailedToLoad: (error) {
          _loadingAppOpen = false;
          _appOpenAd = null;
          _appOpenLoadedAt = null;
          if (!completer.isCompleted) completer.complete(false);
          if (kDebugMode) {
            debugPrint('[ADMOB] AppOpen load failed: $error');
          }
        },
      ),
    );
  }

  /// Waits up to [timeout] for an App Open ad to finish loading on Splash,
  /// then shows it immediately if loaded.
  Future<bool> waitForAppOpenReady({required Duration timeout}) async {
    if (!isSupportedPlatform || !_initialized) return false;
    if (hasLoadedAppOpen) return true;
    if (shouldPreloadAppOpen != null && !shouldPreloadAppOpen!()) return false;
    if (!_loadingAppOpen) {
      _preloadAppOpen();
    }
    final completer = _appOpenLoadCompleter;
    if (completer == null) return hasLoadedAppOpen;
    try {
      return await completer.future.timeout(timeout, onTimeout: () => false);
    } catch (_) {
      return false;
    }
  }

  Future<bool> showAppOpen({
    String placement = 'app_open_resume',
    bool preloadNextAfterDismiss = true,
  }) async {
    if (!isSupportedPlatform || _isShowingFullscreenAd) return false;
    if (!hasLoadedAppOpen) {
      if (preloadNextAfterDismiss && (shouldPreloadAppOpen?.call() ?? true)) {
        _preloadAppOpen();
      }
      return false;
    }
    final ad = _appOpenAd!;
    _appOpenAd = null;
    _appOpenLoadedAt = null;
    _activeAppOpenPlacement = placement;
    _isShowingFullscreenAd = true;
    onFullscreenAdStarted?.call();

    final completer = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdClicked: (_) => onExternalAdClicked?.call(),
      onAdDismissedFullScreenContent: (dismissedAd) {
        _isShowingFullscreenAd = false;
        onFullscreenAdEnded?.call();
        dismissedAd.dispose();
        if (preloadNextAfterDismiss && (shouldPreloadAppOpen?.call() ?? true)) {
          _preloadAppOpen();
        }
        _notifyAvailability();
        if (!completer.isCompleted) completer.complete(true);
      },
      onAdFailedToShowFullScreenContent: (failedAd, error) {
        _isShowingFullscreenAd = false;
        onFullscreenAdEnded?.call();
        failedAd.dispose();
        if (preloadNextAfterDismiss && (shouldPreloadAppOpen?.call() ?? true)) {
          _preloadAppOpen();
        }
        _notifyAvailability();
        if (!completer.isCompleted) completer.complete(false);
      },
    );

    try {
      // Ensure Android/iOS Activity window has rendered at least one frame
      // before presenting a fullscreen App Open ad from Splash.
      await SchedulerBinding.instance.endOfFrame;
      await ad.show();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[ADMOB] AppOpen show exception: $e');
      }
      _isShowingFullscreenAd = false;
      onFullscreenAdEnded?.call();
      ad.dispose();
      if (preloadNextAfterDismiss && (shouldPreloadAppOpen?.call() ?? true)) {
        _preloadAppOpen();
      }
      return false;
    }
    return completer.future.timeout(
      const Duration(seconds: 60),
      onTimeout: () {
        _isShowingFullscreenAd = false;
        onFullscreenAdEnded?.call();
        return true;
      },
    );
  }

  // ---- Interstitial Ad (Preloaded on startup, after dismiss & inside exams) ----

  void preloadInterstitial() => _preloadInterstitial();

  void _preloadInterstitial() {
    if (!isSupportedPlatform ||
        !_initialized ||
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
              adNetworkClassName: paidAd
                  .responseInfo?.loadedAdapterResponseInfo?.adapterClassName,
            );
          };
          _notifyAvailability();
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
    if (preloadAppOpen &&
        !hasLoadedAppOpen &&
        (shouldPreloadAppOpen?.call() ?? true)) {
      _preloadAppOpen();
    }
    if (!hasLoadedInterstitial) {
      _preloadInterstitial();
    }
    if (!hasLoadedRewarded) {
      _preloadRewarded();
    }
  }

  // ---- Rewarded Video ----

  void _preloadRewarded() {
    if (!isSupportedPlatform ||
        !_initialized ||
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
              adNetworkClassName: paidAd
                  .responseInfo?.loadedAdapterResponseInfo?.adapterClassName,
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
    onFullscreenAdStarted?.call();

    final completer = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdClicked: (_) => onExternalAdClicked?.call(),
      onAdDismissedFullScreenContent: (dismissedAd) {
        _isShowingFullscreenAd = false;
        onFullscreenAdEnded?.call();
        dismissedAd.dispose();
        _preloadInterstitial();
        _notifyAvailability();
        if (!completer.isCompleted) completer.complete(true);
      },
      onAdFailedToShowFullScreenContent: (failedAd, error) {
        _isShowingFullscreenAd = false;
        onFullscreenAdEnded?.call();
        failedAd.dispose();
        _preloadInterstitial();
        _notifyAvailability();
        if (!completer.isCompleted) completer.complete(false);
      },
    );

    try {
      await ad.show();
    } catch (_) {
      _isShowingFullscreenAd = false;
      onFullscreenAdEnded?.call();
      ad.dispose();
      _preloadInterstitial();
      return false;
    }
    return completer.future.timeout(
      const Duration(minutes: 2),
      onTimeout: () {
        _isShowingFullscreenAd = false;
        onFullscreenAdEnded?.call();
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
    onFullscreenAdStarted?.call();
    _notifyAvailability();

    var earned = false;
    final completer = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdClicked: (_) => onExternalAdClicked?.call(),
      onAdDismissedFullScreenContent: (dismissedAd) {
        _isShowingFullscreenAd = false;
        onFullscreenAdEnded?.call();
        dismissedAd.dispose();
        _preloadRewarded();
        if (!completer.isCompleted) completer.complete(earned);
      },
      onAdFailedToShowFullScreenContent: (failedAd, error) {
        _isShowingFullscreenAd = false;
        onFullscreenAdEnded?.call();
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
      onFullscreenAdEnded?.call();
      ad.dispose();
      _preloadRewarded();
      return false;
    }
    return completer.future.timeout(
      const Duration(minutes: 2),
      onTimeout: () {
        _isShowingFullscreenAd = false;
        onFullscreenAdEnded?.call();
        return earned;
      },
    );
  }

  void dispose() {
    _appOpenAd?.dispose();
    _appOpenAd = null;
    clearPreloadedMrec();
    _mrecPlacementMap.clear();
    _interstitialAd?.dispose();
    _interstitialAd = null;
    _rewardedAd?.dispose();
    _rewardedAd = null;
  }
}
