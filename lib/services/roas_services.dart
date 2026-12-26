import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import '../models/src_models.dart';
import 'ad_mediation_layer.dart';
import 'admob_driver_stub.dart'
    if (dart.library.io) 'admob_driver_mobile.dart';
import 'firebase_bootstrap.dart';
import 'remote_monetization_config.dart';

/// Production ROAS & tROAS Analytics Gateway powered by Firebase Analytics (GA4).
///
/// Automatically dispatches:
/// - Custom funnel events (`onboarding_complete`, `exam_started`, `exam_completed`, `paywall_viewed`)
/// - Canonical GA4 `purchase` event (`logPurchase`) for Google Ads tROAS bidding
/// - Placement-specific `ad_impr_<placement>` events (ILRD revenue) — note that
///   canonical GA4 `ad_impression` is auto-collected by the linked AdMob SDK, so
///   manual Dart logging keeps `ad_impression` local-only to prevent 2x counting
/// - **Taichi Cumulative Ad-Revenue Milestones** (`troas_ad_rev_milestone` &
///   `troas_ad_count_milestone`) with multi-currency support (`TRY`, `USD`, `EUR`,
///   `GBP`, etc.) for Google Ads tROAS for Ad Revenue optimization
/// - User properties (`src_type`, `is_pro`, `ab_paywall_variant`) for GA4 cohort breakdown
class RoasAnalyticsService {
  /// Approximate FX rates to USD used ONLY to evaluate when a multi-currency
  /// Taichi bucket crosses `taichiRevenueThresholdUsd` (default $0.05 USD).
  /// `troas_ad_rev_milestone` always reports the exact native `value` and
  /// `currency` emitted by AdMob `onPaidEvent`.
  static const Map<String, double> _approxToUsdRates = {
    'USD': 1.0,
    'EUR': 1.08,
    'GBP': 1.27,
    'CAD': 0.73,
    'AUD': 0.65,
    'CHF': 1.13,
    'TRY': 0.026,
    'AZN': 0.59,
  };

  /// AdMob <-> Firebase automatically collects GA4's `ad_impression` event with
  /// exact ILRD revenue. Never manually dispatch `ad_impression` from Dart to
  /// Firebase Analytics or ad revenue will be double-counted (2x) in tROAS.
  static bool shouldDispatchEventToFirebase(String eventName) =>
      eventName != 'ad_impression';

  static double estimateUsdValue(double value, String currencyCode) {
    if (value <= 0) return 0.0;
    final rate = _approxToUsdRates[currencyCode.toUpperCase()] ?? 1.0;
    return value * rate;
  }

  final List<RoasEventLog> _logs = [];

  double _taichiAccumulatedRevenueUsd = 0.0;
  double _taichiAccumulatedRevenueNative = 0.0;
  String _taichiCurrencyCode = 'USD';
  int _taichiAdImpressionCount = 0;

  List<RoasEventLog> get recentLogs => List.unmodifiable(_logs.reversed);
  double get taichiAccumulatedRevenueUsd => _taichiAccumulatedRevenueUsd;
  double get taichiAccumulatedRevenueNative => _taichiAccumulatedRevenueNative;
  String get taichiCurrencyCode => _taichiCurrencyCode;
  int get taichiAdImpressionCount => _taichiAdImpressionCount;

  void hydrateLogs(List<RoasEventLog> persisted) {
    _logs
      ..clear()
      ..addAll(persisted);
  }

  void hydrateTaichiState({
    required double accumulatedRevenueUsd,
    required int totalAdCount,
    double? accumulatedRevenueNative,
    String? currencyCode,
  }) {
    _taichiAccumulatedRevenueUsd =
        accumulatedRevenueUsd < 0 ? 0.0 : accumulatedRevenueUsd;
    final nativeVal = accumulatedRevenueNative ?? _taichiAccumulatedRevenueUsd;
    _taichiAccumulatedRevenueNative = nativeVal < 0 ? 0.0 : nativeVal;
    final code = (currencyCode ?? 'USD').trim().toUpperCase();
    _taichiCurrencyCode = code.isEmpty ? 'USD' : code;
    _taichiAdImpressionCount = totalAdCount < 0 ? 0 : totalAdCount;
  }

  RoasEventLog logEvent(
    String name,
    Map<String, Object> params, {
    bool dispatchToFirebase = true,
  }) {
    final entry = RoasEventLog(
      name: name,
      timestampIso: DateTime.now().toIso8601String(),
      params: params,
    );
    _logs.add(entry);
    if (_logs.length > 100) {
      _logs.removeAt(0);
    }
    if (dispatchToFirebase && shouldDispatchEventToFirebase(name)) {
      unawaited(_dispatchToFirebase(entry));
    } else if (kDebugMode) {
      debugPrint('[ROAS_LOCAL_ONLY] ${entry.name} => ${entry.params}');
    }
    return entry;
  }

  /// Records a genuine ILRD ad impression and updates Taichi cumulative tROAS buckets
  /// in the account's native currency (`TRY`, `USD`, `EUR`, `GBP`, etc.).
  /// Returns true if a milestone threshold was crossed.
  bool recordTaichiAdRevenue({
    required String adFormat,
    required String placement,
    required double value,
    required String currencyCode,
    required RemoteMonetizationConfig config,
    String? adNetwork,
  }) {
    final normalizedCurrency = currencyCode.trim().isEmpty
        ? 'USD'
        : currencyCode.trim().toUpperCase();
    final cleanValue = double.parse(value.toStringAsFixed(6));
    final network = AdMediationRegistry.normalizeNetworkName(adNetwork);

    // Kept in local debug log only — AdMob <-> Firebase native SDK auto-logs
    // canonical `ad_impression` so we never double-count ad revenue in GA4/tROAS.
    logEvent(
      'ad_impression',
      {
        'ad_platform': network,
        'ad_format': adFormat,
        'placement': placement,
        'value': cleanValue,
        'currency': normalizedCurrency,
      },
      dispatchToFirebase: false,
    );

    final sanitizedPlacement = placement.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
    logEvent('ad_impr_$sanitizedPlacement', {
      'ad_platform': network,
      'ad_format': adFormat,
      'value': cleanValue,
      'currency': normalizedCurrency,
    });

    _taichiAdImpressionCount += 1;
    var milestoneTriggered = false;

    if (value > 0) {
      if (_taichiAccumulatedRevenueNative > 0 &&
          _taichiCurrencyCode != normalizedCurrency) {
        // Avoid mixing two different currencies inside the same native bucket.
        _taichiAccumulatedRevenueNative = 0.0;
        _taichiAccumulatedRevenueUsd = 0.0;
      }
      _taichiCurrencyCode = normalizedCurrency;
      _taichiAccumulatedRevenueNative += value;
      _taichiAccumulatedRevenueUsd +=
          estimateUsdValue(value, normalizedCurrency);
    }

    if (config.taichiAdCountThreshold > 0 &&
        _taichiAdImpressionCount == config.taichiAdCountThreshold) {
      milestoneTriggered = true;
      logEvent('troas_ad_count_milestone', {
        'ad_count': _taichiAdImpressionCount,
        'currency': normalizedCurrency,
        'value': double.parse(
          _taichiAccumulatedRevenueNative.toStringAsFixed(6),
        ),
      });
    }

    final threshold = config.taichiRevenueThresholdUsd;
    if (value > 0 &&
        threshold > 0 &&
        _taichiAccumulatedRevenueUsd >= threshold) {
      final reportedNative = _taichiAccumulatedRevenueNative;
      final reportedUsdEst = _taichiAccumulatedRevenueUsd;
      _taichiAccumulatedRevenueNative = 0.0;
      _taichiAccumulatedRevenueUsd = 0.0;
      milestoneTriggered = true;
      logEvent('troas_ad_rev_milestone', {
        'value': double.parse(reportedNative.toStringAsFixed(6)),
        'currency': normalizedCurrency,
        'value_usd_est': double.parse(reportedUsdEst.toStringAsFixed(6)),
        'ad_count': _taichiAdImpressionCount,
        'threshold': threshold,
      });
    }

    return milestoneTriggered;
  }

  Future<void> setUserProperties({
    required SrcType srcType,
    required bool isPro,
    required String abVariant,
  }) async {
    if (!FirebaseBootstrap.isReady) return;
    try {
      final fa = FirebaseAnalytics.instance;
      await fa.setUserProperty(name: 'src_type', value: srcType.key);
      await fa.setUserProperty(name: 'is_pro', value: isPro ? 'true' : 'false');
      await fa.setUserProperty(name: 'ab_paywall_variant', value: abVariant);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[ROAS_EVENT] setUserProperty skipped: $e');
      }
    }
  }

  /// Firebase Analytics only accepts `String` or `num` parameter values (not `bool`).
  Map<String, Object> _sanitizeForFirebase(Map<String, Object> raw) {
    final out = <String, Object>{};
    raw.forEach((key, value) {
      if (value is bool) {
        out[key] = value ? 1 : 0;
      } else if (value is num || value is String) {
        out[key] = value;
      } else {
        out[key] = value.toString();
      }
    });
    return out;
  }

  Future<void> _dispatchToFirebase(RoasEventLog entry) async {
    if (!shouldDispatchEventToFirebase(entry.name)) return;
    if (kDebugMode) {
      debugPrint('[ROAS_EVENT] ${entry.name} => ${entry.params}');
    }
    if (!FirebaseBootstrap.isReady) return;

    try {
      final fa = FirebaseAnalytics.instance;
      final cleanParams = _sanitizeForFirebase(entry.params);

      if (entry.name == 'in_app_purchase') {
        final rawValue = entry.params['value'];
        final doubleVal = rawValue is num ? rawValue.toDouble() : 0.0;
        final productId = (entry.params['product_id'] ?? 'unknown').toString();
        final txId = entry.params['transaction_id']?.toString();

        // Canonical GA4 purchase event for Google Ads tROAS conversion import
        await fa.logPurchase(
          currency: (entry.params['currency'] ?? 'TRY').toString(),
          value: doubleVal,
          transactionId: txId,
          items: [
            AnalyticsEventItem(
              itemId: productId,
              itemName: productId,
              price: doubleVal,
              quantity: 1,
            ),
          ],
          parameters: cleanParams,
        );
      } else {
        await fa.logEvent(name: entry.name, parameters: cleanParams);
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[ROAS_EVENT] Firebase log failed: $e');
      }
    }
  }
}

/// Multi-Format Google Mobile Ads (AdMob) Monetization Engine controlled via
/// [RemoteMonetizationConfig] with Mediation-ready architecture (currently
/// dormant — direct AdMob only, Native ads removed):
/// 1. `App Open` — Runs on Splash/Loading (launch #2+) & warm resume; never on
///    launch #1, stops preloading after 2nd impression, never fires when returning
///    from any ad interaction.
/// 2. `Onboarding Adaptive Banner` — Fixed standard adaptive banner at bottom
///    of Onboarding tutorial.
/// 3. `Home Top Collapsible Banner` — Top-docked collapsible banner (`top`)
///    with brief Home startup loading gate.
/// 4. `MREC (300x250) Banner` — Preloaded at Splash, displayed in Home, Guide,
///    Mistakes & Exam Result, and preloads the next MREC right after impression.
/// 5. `Interstitial` — Triggered on menu entries & exam exits/finishes with
///    strict 60s global cooldown and in-exam preloading.
/// 6. `Rewarded Video` — 10-min Temp PRO, +1 Exam, and solution unlocks.
class AdMonetizationService {
  AdMonetizationService(
    this._analytics, {
    RemoteMonetizationConfig? config,
    AdMediationRegistry? mediation,
    bool? adsEnabled,
    this.enablePlatformSdk = true,
    String? appOpenUnitId,
    String? bannerUnitId,
    String? onboardingBannerUnitId,
    String? homeCollapsibleBannerUnitId,
    String? mrecUnitId,
    String? interstitialUnitId,
    String? rewardedUnitId,
    this._debugRewardedOverride,
    this._debugInterstitialOverride,
    this._debugAppOpenOverride,
    this._onTaichiStateChanged,
    DateTime Function()? clock,
  })  : _config = config ?? RemoteMonetizationConfig(),
        mediation = mediation ?? AdMediationRegistry(),
        _explicitAdsEnabled = adsEnabled,
        _clock = clock ?? DateTime.now,
        units = AdPlacementUnits(
          appOpenSplashAndResume: appOpenUnitId ??
              _resolvePlatformUnitId(
                androidLiveId: _liveAndroidAppOpenId,
                androidTestId: _testAndroidAppOpenId,
                iosLiveId: _liveIosAppOpenId,
                iosTestId: _testIosAppOpenId,
              ),
          onboardingAdaptiveBanner: onboardingBannerUnitId ??
              bannerUnitId ??
              _resolvePlatformUnitId(
                androidLiveId: _liveAndroidOnboardingBannerId.isNotEmpty
                    ? _liveAndroidOnboardingBannerId
                    : _liveAndroidBannerId,
                androidTestId: _testAndroidAdaptiveBannerId,
                iosLiveId: _liveIosOnboardingBannerId.isNotEmpty
                    ? _liveIosOnboardingBannerId
                    : _liveIosBannerId,
                iosTestId: _testIosAdaptiveBannerId,
              ),
          homeTopCollapsibleBanner: homeCollapsibleBannerUnitId ??
              bannerUnitId ??
              _resolvePlatformUnitId(
                androidLiveId: _liveAndroidHomeCollapsibleBannerId.isNotEmpty
                    ? _liveAndroidHomeCollapsibleBannerId
                    : _liveAndroidBannerId,
                androidTestId: _testAndroidAdaptiveBannerId,
                iosLiveId: _liveIosHomeCollapsibleBannerId.isNotEmpty
                    ? _liveIosHomeCollapsibleBannerId
                    : _liveIosBannerId,
                iosTestId: _testIosAdaptiveBannerId,
              ),
          mrecBanner: mrecUnitId ??
              bannerUnitId ??
              _resolvePlatformUnitId(
                androidLiveId: _liveAndroidMrecBannerId.isNotEmpty
                    ? _liveAndroidMrecBannerId
                    : _liveAndroidBannerId,
                androidTestId: _testAndroidMrecBannerId,
                iosLiveId: _liveIosMrecBannerId.isNotEmpty
                    ? _liveIosMrecBannerId
                    : _liveIosBannerId,
                iosTestId: _testIosMrecBannerId,
              ),
          interstitial: interstitialUnitId ??
              _resolvePlatformUnitId(
                androidLiveId: _liveAndroidInterstitialId,
                androidTestId: _testAndroidInterstitialId,
                iosLiveId: _liveIosInterstitialId,
                iosTestId: _testIosInterstitialId,
              ),
          rewarded: rewardedUnitId ??
              _resolvePlatformUnitId(
                androidLiveId: _liveAndroidRewardedId,
                androidTestId: _testAndroidRewardedId,
                iosLiveId: _liveIosRewardedId,
                iosTestId: _testIosRewardedId,
              ),
        ) {
    _driver = PlatformAdMobDriver(
      appOpenUnitId: units.appOpenSplashAndResume,
      mrecUnitId: units.mrecBanner,
      interstitialUnitId: units.interstitial,
      rewardedUnitId: units.rewarded,
      onPaidImpression: _handlePaidImpression,
      shouldPreloadAppOpen: () => canPreloadMoreAppOpen,
      shouldPreloadMrec: () => _canPreloadMrecNow,
      onExternalAdClicked: markExternalAdClicked,
      onExternalAdOpened: markExternalAdOpened,
      onFullscreenAdStarted: markFullscreenAdStarted,
      onFullscreenAdEnded: markFullscreenAdEnded,
      onSdkAdapterStatuses: this.mediation.recordSdkAdapterStatuses,
    );
  }

  // Live Android AdMob Ad Unit IDs (can be overridden per-placement via --dart-define
  // when creating dedicated AdMob Mediation groups in the future):
  // - App Open:     /1150840532 (Uygulama açıkken)
  // - Banner:       /9272873130 (Banner — Adaptive, Collapsible & MREC)
  // - Interstitial: /6590869475 (Geçiş)
  // - Rewarded:     /3828974765 (Ödüllü)
  static const String _liveAndroidAppOpenId = String.fromEnvironment(
    'ADMOB_ANDROID_APP_OPEN_ID',
    defaultValue: 'ca-app-pub-8579841777334675/1150840532',
  );
  static const String _liveAndroidBannerId = String.fromEnvironment(
    'ADMOB_ANDROID_BANNER_ID',
    defaultValue: 'ca-app-pub-8579841777334675/9272873130',
  );
  static const String _liveAndroidOnboardingBannerId = String.fromEnvironment(
    'ADMOB_ANDROID_ONBOARDING_BANNER_ID',
    defaultValue: '',
  );
  static const String _liveAndroidHomeCollapsibleBannerId =
      String.fromEnvironment(
    'ADMOB_ANDROID_HOME_COLLAPSIBLE_BANNER_ID',
    defaultValue: '',
  );
  static const String _liveAndroidMrecBannerId = String.fromEnvironment(
    'ADMOB_ANDROID_MREC_ID',
    defaultValue: '',
  );
  static const String _liveAndroidInterstitialId = String.fromEnvironment(
    'ADMOB_ANDROID_INTERSTITIAL_ID',
    defaultValue: 'ca-app-pub-8579841777334675/6590869475',
  );
  static const String _liveAndroidRewardedId = String.fromEnvironment(
    'ADMOB_ANDROID_REWARDED_ID',
    defaultValue: 'ca-app-pub-8579841777334675/3828974765',
  );

  // Live iOS AdMob Ad Unit IDs (supply via --dart-define when iOS AdMob app is created;
  // empty defaults ensure an unconfigured iOS release never sends Android IDs):
  static const String _liveIosAppOpenId =
      String.fromEnvironment('ADMOB_IOS_APP_OPEN_ID', defaultValue: '');
  static const String _liveIosBannerId =
      String.fromEnvironment('ADMOB_IOS_BANNER_ID', defaultValue: '');
  static const String _liveIosOnboardingBannerId = String.fromEnvironment(
    'ADMOB_IOS_ONBOARDING_BANNER_ID',
    defaultValue: '',
  );
  static const String _liveIosHomeCollapsibleBannerId = String.fromEnvironment(
    'ADMOB_IOS_HOME_COLLAPSIBLE_BANNER_ID',
    defaultValue: '',
  );
  static const String _liveIosMrecBannerId =
      String.fromEnvironment('ADMOB_IOS_MREC_ID', defaultValue: '');
  static const String _liveIosInterstitialId =
      String.fromEnvironment('ADMOB_IOS_INTERSTITIAL_ID', defaultValue: '');
  static const String _liveIosRewardedId =
      String.fromEnvironment('ADMOB_IOS_REWARDED_ID', defaultValue: '');

  // Official Google AdMob Android Test Ad Unit IDs (used ALWAYS in kDebugMode):
  static const String _testAndroidAppOpenId =
      'ca-app-pub-3940256099942544/9257395921';
  static const String _testAndroidAdaptiveBannerId =
      'ca-app-pub-3940256099942544/9214589741';
  static const String _testAndroidMrecBannerId =
      'ca-app-pub-3940256099942544/6300978111';
  static const String _testAndroidInterstitialId =
      'ca-app-pub-3940256099942544/1033173712';
  static const String _testAndroidRewardedId =
      'ca-app-pub-3940256099942544/5224354917';

  // Official Google AdMob iOS Test Ad Unit IDs (used ALWAYS in kDebugMode on iOS):
  static const String _testIosAppOpenId =
      'ca-app-pub-3940256099942544/5575463023';
  static const String _testIosAdaptiveBannerId =
      'ca-app-pub-3940256099942544/2435281174';
  static const String _testIosMrecBannerId =
      'ca-app-pub-3940256099942544/2934735716';
  static const String _testIosInterstitialId =
      'ca-app-pub-3940256099942544/4411468910';
  static const String _testIosRewardedId =
      'ca-app-pub-3940256099942544/1712485313';

  static String _resolvePlatformUnitId({
    required String androidLiveId,
    required String androidTestId,
    required String iosLiveId,
    required String iosTestId,
  }) {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return kDebugMode ? iosTestId : iosLiveId;
    }
    return kDebugMode ? androidTestId : androidLiveId;
  }

  final RoasAnalyticsService _analytics;
  final RemoteMonetizationConfig _config;
  final AdMediationRegistry mediation;
  final AdPlacementUnits units;
  final bool? _explicitAdsEnabled;
  final bool enablePlatformSdk;
  final DateTime Function() _clock;
  final Future<bool> Function(String placement)? _debugRewardedOverride;
  final Future<bool> Function(String placement)? _debugInterstitialOverride;
  final Future<bool> Function(String placement)? _debugAppOpenOverride;
  VoidCallback? _onTaichiStateChanged;
  VoidCallback? _onAvailabilityChanged;

  late final PlatformAdMobDriver _driver;

  DateTime? _lastInterstitialAt;
  DateTime? _lastAppOpenAt;
  DateTime? _backgroundedAt;
  DateTime? _lastAdInteractionAt;
  DateTime? _lastFullscreenAdEndedAt;

  bool _isInActiveExam = false;
  bool _isFirstAppLaunch = false;
  bool _hasCompletedOnboarding = false;
  bool _isProUser = false;
  bool _isFullscreenAdActive = false;
  bool _returningFromAdClick = false;
  bool _backgroundedDueToAd = false;
  int _appOpenShownCount = 0;

  RemoteMonetizationConfig get config => _config;
  String get bannerUnitId => units.onboardingAdaptiveBanner;
  String get homeCollapsibleBannerUnitId => units.homeTopCollapsibleBanner;
  String get mrecUnitId => units.mrecBanner;
  bool get isInActiveExam => _isInActiveExam;
  bool get isFirstAppLaunch => _isFirstAppLaunch;
  int get appOpenShownCount => _appOpenShownCount;
  bool get hasPreloadedMrec => _driver.hasLoadedMrec;
  int get preloadedMrecCount => _driver.preloadedMrecCount;
  bool get isLoadingMrec => _driver.isLoadingMrec;
  bool get isPrivacyOptionsRequired => _driver.isPrivacyOptionsRequired;

  /// Effective master switch combining explicit override, Remote Config, and unit availability.
  bool get adsEnabled {
    if (_explicitAdsEnabled != null) {
      return _explicitAdsEnabled && _config.adsMasterEnabled;
    }
    return _config.adsMasterEnabled && units.hasAnyUnit;
  }

  bool get _canPreloadMrecNow =>
      adsEnabled && !_isProUser && units.mrecBanner.isNotEmpty;

  /// True while App Open ads may still be preloaded this session.
  /// - Suppressed on cold Launch #1 BEFORE onboarding completes.
  /// - Once onboarding finishes (or on Launch #2+), preloads cleanly up to the
  ///   2-App-Open session cap, then stops preloading completely!
  bool get canPreloadMoreAppOpen =>
      adsEnabled &&
      !_isProUser &&
      (!_isFirstAppLaunch || _hasCompletedOnboarding) &&
      _config.appOpenEnabled &&
      _appOpenShownCount < _config.appOpenMaxPerSession &&
      units.appOpenSplashAndResume.isNotEmpty;

  bool get canShowOnboardingBanner =>
      adsEnabled &&
      !_isProUser &&
      _config.onboardingBannerEnabled &&
      units.onboardingAdaptiveBanner.isNotEmpty;

  bool get canShowExamTopBanner =>
      adsEnabled &&
      !_isProUser &&
      _config.examTopBannerEnabled &&
      units.onboardingAdaptiveBanner.isNotEmpty;

  bool canShowAdaptiveBanner(String placement) {
    if (placement == 'exam_top_adaptive') return canShowExamTopBanner;
    return canShowOnboardingBanner;
  }

  /// Note: Intentionally does NOT flip to false during `_isInActiveExam` so
  /// MainShell's already-loaded Home Top Collapsible Banner stays alive (hidden
  /// cleanly via `Offstage` + `RouteAware`) without reloading on return or
  /// re-expanding behind `ExamResultScreen`.
  bool get canShowHomeTopCollapsibleBanner =>
      adsEnabled &&
      !_isProUser &&
      _config.homeTopCollapsibleEnabled &&
      units.homeTopCollapsibleBanner.isNotEmpty;

  bool canShowMrecPlacement(String placement) {
    if (!adsEnabled || _isProUser || units.mrecBanner.isEmpty) {
      return false;
    }
    return switch (placement) {
      'home_mrec' => _config.mrecHomeEnabled,
      'guide_summaries_mrec' || 'guide_search_mrec' => _config.mrecGuideEnabled,
      'mistakes_mrec' => _config.mrecMistakesEnabled,
      'exam_result_mrec' => _config.mrecResultEnabled,
      _ => _config.mrecHomeEnabled,
    };
  }

  /// True only when a preloaded RewardedAd is actually ready to play (or debug
  /// test override is wired).
  bool get isRewardedAdReady =>
      (kDebugMode && _debugRewardedOverride != null) ||
      _driver.hasLoadedRewarded;

  bool get isRewardedAdFeatureEnabled =>
      adsEnabled && units.rewarded.isNotEmpty && isRewardedAdReady;

  bool get isTempProRewardFeatureEnabled =>
      isRewardedAdFeatureEnabled && _config.rewardedTempProEnabled;

  String get adStatusLabel {
    if (!adsEnabled) {
      return 'AdMob SDK kurulu — Reklamlar devre dışı';
    }
    final mode = kDebugMode ? 'Test ID (Debug)' : 'Canlı';
    return 'AdMob $mode · AppOpen:$_appOpenShownCount/${_config.appOpenMaxPerSession}'
        '(${_driver.hasLoadedAppOpen ? "✓" : "–"}) '
        'MREC:${_driver.preloadedMrecCount} '
        'Inter:${_driver.hasLoadedInterstitial ? "✓" : "…"} '
        'Rew:${_driver.hasLoadedRewarded ? "✓" : "…"}';
  }

  void attachTaichiChangeListener(VoidCallback listener) {
    _onTaichiStateChanged = listener;
  }

  void attachAvailabilityListener(VoidCallback listener) {
    _onAvailabilityChanged = listener;
    _driver.onAvailabilityChanged = listener;
  }

  void setFirstAppLaunch(bool isFirstLaunch) {
    _isFirstAppLaunch = isFirstLaunch;
  }

  /// Called once Onboarding finishes so warm-resume App Open can preload
  /// (cold Launch #1 Splash still never showed App Open).
  void onOnboardingCompleted({required bool isPro}) {
    _hasCompletedOnboarding = true;
    _isProUser = isPro;
    if (canPreloadMoreAppOpen && enablePlatformSdk) {
      _driver.preloadAppOpen();
    }
  }

  void setProState(bool isPro) {
    _isProUser = isPro;
    if (isPro) {
      _driver.clearPreloadedMrec();
    } else if (adsEnabled && enablePlatformSdk) {
      _driver.preloadMrec();
      _driver.ensurePreloaded(preloadAppOpen: canPreloadMoreAppOpen);
    }
  }

  void setInActiveExam(bool inExam) {
    if (_isInActiveExam == inExam) return;
    _isInActiveExam = inExam;
    final cb = _onAvailabilityChanged;
    if (cb != null) {
      Future<void>.microtask(cb);
    }
  }

  /// Initializes AdMob SDK (and UMP GDPR flow), preloads MREC on Splash,
  /// and preloads App Open ONLY if launch #2+ (or onboarding already completed)
  /// and under the 2-ad session cap.
  Future<void> initialize({
    required bool isFirstAppLaunch,
    required bool isPro,
    bool hasCompletedOnboarding = false,
  }) async {
    _isFirstAppLaunch = isFirstAppLaunch;
    _hasCompletedOnboarding = hasCompletedOnboarding;
    _isProUser = isPro;
    // Mediation stays strictly dormant until enabled in a future release.
    mediation.enabled = _config.mediationEnabled;
    if (!adsEnabled || !enablePlatformSdk || isPro) return;
    await _driver.initialize(
      preloadAppOpen: canPreloadMoreAppOpen,
      preloadMrec: true,
    );
    await mediation.initializeIfEnabled(hasUserConsent: true);
  }

  Future<void> showPrivacyOptionsForm() => _driver.showPrivacyOptionsForm();

  Future<void> debugTestEeaConsentForm() async {
    if (!kDebugMode || !enablePlatformSdk) return;
    await _driver.debugTestEeaConsentForm();
  }

  void dispose() {
    _driver.dispose();
  }

  // ---- MREC (300x250) Pool Controls ----

  void preloadMrec({required bool isPro}) {
    _isProUser = isPro;
    if (!adsEnabled || isPro || !enablePlatformSdk) return;
    _driver.preloadMrec();
  }

  /// Ensures at least 1 MREC is ready in the preload pool (e.g. called inside
  /// `ExamScreen` so `ExamResultScreen` renders its 300x250 MREC in 0ms).
  void ensureMrecPreloaded({required bool isPro}) => preloadMrec(isPro: isPro);

  dynamic takePreloadedMrec({required String placement}) {
    if (!canShowMrecPlacement(placement)) return null;
    return _driver.takePreloadedMrec(placement: placement);
  }

  void releaseClaimedMrec(dynamic ad) {
    _driver.releaseClaimedMrec(ad);
  }

  /// Called by any fallback MREC slot on `onAdImpression` so the next MREC is
  /// preloaded right after the current one is shown.
  void preloadNextMrecAfterImpression({required bool isPro}) {
    preloadMrec(isPro: isPro);
  }

  void recordInlinePaidImpression({
    required String adFormat,
    required String placement,
    required double value,
    required String currencyCode,
    String? adNetworkClassName,
  }) {
    _handlePaidImpression(
      adFormat: adFormat,
      placement: placement,
      value: value,
      currencyCode: currencyCode,
      adNetworkClassName: adNetworkClassName,
    );
  }

  void _handlePaidImpression({
    required String adFormat,
    required String placement,
    required double value,
    required String currencyCode,
    String? adNetworkClassName,
  }) {
    _analytics.recordTaichiAdRevenue(
      adFormat: adFormat,
      placement: placement,
      value: value,
      currencyCode: currencyCode,
      config: _config,
      adNetwork: adNetworkClassName,
    );
    _onTaichiStateChanged?.call();
  }

  // ---- Return-From-Ad Guards (Prevents App Open after returning from ANY ad) ----

  void markExternalAdClicked() {
    _returningFromAdClick = true;
    _lastAdInteractionAt = _clock();
  }

  void markExternalAdOpened() {
    _lastAdInteractionAt = _clock();
  }

  void markFullscreenAdStarted() {
    _isFullscreenAdActive = true;
    _lastAdInteractionAt = _clock();
  }

  void markFullscreenAdEnded() {
    _isFullscreenAdActive = false;
    _lastFullscreenAdEndedAt = _clock();
  }

  // ---- App Open Ad (Splash Launch #2+ & Warm Resume, Max 2 Preloads/Session) ----

  bool canShowSplashAppOpen({required bool isPro}) {
    if (!adsEnabled ||
        isPro ||
        _isFirstAppLaunch ||
        !_config.appOpenEnabled ||
        _appOpenShownCount >= _config.appOpenMaxPerSession ||
        units.appOpenSplashAndResume.isEmpty) {
      return false;
    }
    return true;
  }

  /// Waits briefly during the Splash/Loading screen for App Open to load, then
  /// displays it (launch #2+ only). Never shows on first launch; stops preloading
  /// after the 2nd App Open impression.
  Future<bool> loadAndShowSplashAppOpen({required bool isPro}) async {
    if (!canShowSplashAppOpen(isPro: isPro)) return false;

    if (kDebugMode && _debugAppOpenOverride != null) {
      final shown = await _debugAppOpenOverride('app_open_splash');
      if (shown) {
        _recordAppOpenShown();
      }
      return shown;
    }

    if (!enablePlatformSdk) return false;
    final ready = await _driver.waitForAppOpenReady(
      timeout: Duration(milliseconds: _config.appOpenSplashTimeoutMs),
    );
    if (!ready) return false;

    final preloadNext =
        (_appOpenShownCount + 1) < _config.appOpenMaxPerSession;
    final shown = await _driver.showAppOpen(
      placement: 'app_open_splash',
      preloadNextAfterDismiss: preloadNext,
    );
    if (shown) {
      _recordAppOpenShown();
    }
    return shown;
  }

  void _recordAppOpenShown() {
    _appOpenShownCount += 1;
    _lastAppOpenAt = _clock();
    // Anti-collision: full interstitial cooldown after an App Open impression
    _pushInterstitialCooldown(
      Duration(seconds: _config.interGlobalCooldownSeconds),
    );
  }

  void onAppBackgrounded() {
    final now = _clock();
    _backgroundedAt = now;
    final recentAdTouch = _lastAdInteractionAt != null &&
        now.difference(_lastAdInteractionAt!).inSeconds < 5;
    _backgroundedDueToAd = _isFullscreenAdActive ||
        _driver.isShowingFullscreenAd ||
        _returningFromAdClick ||
        recentAdTouch;
  }

  Future<bool> onAppResumed({required bool isPro}) async {
    final now = _clock();
    final bgAt = _backgroundedAt;
    final returnedFromAd = _backgroundedDueToAd ||
        _returningFromAdClick ||
        _isFullscreenAdActive ||
        _driver.isShowingFullscreenAd ||
        (_lastFullscreenAdEndedAt != null &&
            now.difference(_lastFullscreenAdEndedAt!).inSeconds < 10);

    _backgroundedAt = null;
    _backgroundedDueToAd = false;
    _returningFromAdClick = false;
    _isProUser = isPro;

    if (adsEnabled && enablePlatformSdk && !isPro) {
      // Respects the 2-App-Open preload cap automatically via canPreloadMoreAppOpen
      _driver.ensurePreloaded(preloadAppOpen: canPreloadMoreAppOpen);
    }

    // Never show App Open when returning from ANY ad interaction or fullscreen ad
    if (returnedFromAd) return false;

    if (!adsEnabled ||
        isPro ||
        _isInActiveExam ||
        (_isFirstAppLaunch && !_hasCompletedOnboarding) ||
        !_config.appOpenEnabled ||
        _appOpenShownCount >= _config.appOpenMaxPerSession ||
        units.appOpenSplashAndResume.isEmpty ||
        bgAt == null) {
      return false;
    }

    final bgSeconds = now.difference(bgAt).inSeconds;
    if (bgSeconds < _config.appOpenResumeMinBgSeconds) return false;

    if (_lastAppOpenAt != null &&
        now.difference(_lastAppOpenAt!).inSeconds <
            _config.appOpenResumeCooldownSeconds) {
      return false;
    }

    if (kDebugMode && _debugAppOpenOverride != null) {
      final shown = await _debugAppOpenOverride('app_open_resume');
      if (shown) {
        _recordAppOpenShown();
      }
      return shown;
    }

    if (!enablePlatformSdk) return false;
    final preloadNext =
        (_appOpenShownCount + 1) < _config.appOpenMaxPerSession;
    final shown = await _driver.showAppOpen(
      placement: 'app_open_resume',
      preloadNextAfterDismiss: preloadNext,
    );
    if (shown) {
      _recordAppOpenShown();
    }
    return shown;
  }

  // ---- Interstitial Ad (Menu Entries + Exam Exit/Finish, Strict 60s Cooldown) ----

  void preloadInterstitial({required bool isPro}) {
    _isProUser = isPro;
    if (!adsEnabled ||
        isPro ||
        !enablePlatformSdk ||
        !_config.interstitialEnabled ||
        units.interstitial.isEmpty) {
      return;
    }
    _driver.preloadInterstitial();
  }

  void _pushInterstitialCooldown(Duration minimumRemaining) {
    final desiredFloor = _clock()
        .subtract(Duration(seconds: _config.interGlobalCooldownSeconds))
        .add(minimumRemaining);
    if (_lastInterstitialAt == null ||
        _lastInterstitialAt!.isBefore(desiredFloor)) {
      _lastInterstitialAt = desiredFloor;
    }
  }

  bool canShowInterstitial({required bool isPro}) {
    if (!adsEnabled ||
        isPro ||
        !_config.interstitialEnabled ||
        units.interstitial.isEmpty) {
      return false;
    }
    if (_lastInterstitialAt == null) return true;
    return _clock().difference(_lastInterstitialAt!).inSeconds >=
        _config.interGlobalCooldownSeconds;
  }

  bool canShowPostExamInterstitial({
    required bool isPro,
    ExamMode mode = ExamMode.officialSimulation,
  }) =>
      canShowInterstitial(isPro: isPro);

  Future<bool> showInterstitialIfReady({
    required bool isPro,
    required String placement,
  }) async {
    if (!canShowInterstitial(isPro: isPro)) return false;

    if (kDebugMode && _debugInterstitialOverride != null) {
      final shown = await _debugInterstitialOverride(placement);
      if (shown) {
        _lastInterstitialAt = _clock();
      }
      return shown;
    }

    if (!enablePlatformSdk) return false;
    final shown = await _driver.showInterstitial(placement: placement);
    if (shown) {
      _lastInterstitialAt = _clock();
    }
    return shown;
  }

  Future<bool> showPostExamInterstitial({
    required bool isPro,
    required String placement,
    ExamMode mode = ExamMode.officialSimulation,
  }) =>
      showInterstitialIfReady(isPro: isPro, placement: placement);

  // ---- Rewarded Video ----

  Future<bool> showRewardedVideo({required String placement}) async {
    if (!isRewardedAdFeatureEnabled) return false;
    if (kDebugMode && _debugRewardedOverride != null) {
      final earned = await _debugRewardedOverride(placement);
      if (earned) {
        _pushInterstitialCooldown(const Duration(seconds: 90));
      }
      return earned;
    }
    if (!enablePlatformSdk) return false;
    final earned = await _driver.showRewarded(placement: placement);
    if (earned) {
      // Anti-collision: never hit user with an interstitial right after watching a Rewarded ad
      _pushInterstitialCooldown(const Duration(seconds: 90));
    }
    return earned;
  }
}

class PurchaseOutcome {
  const PurchaseOutcome({
    required this.success,
    required this.message,
    this.isPending = false,
    this.isLiveStore = false,
    this.productId,
    this.transactionId,
  });

  final bool success;
  final String message;
  final bool isPending;
  final bool isLiveStore;
  final String? productId;
  final String? transactionId;
}

/// Returns currently active/owned product IDs from the store, or `null` if
/// the store could not be queried (e.g. offline, non-Android, or transient error).
typedef ActiveEntitlementFetcher = Future<Set<String>?> Function();

/// Real Google Play Billing & Apple StoreKit 2 In-App Purchase service
/// powered by the official `in_app_purchase` package.
class SubscriptionService {
  SubscriptionService(
    this._analytics, {
    bool? allowSimulatorFallback,
    this.enablePlatformBilling = true,
    this.activeEntitlementFetcher,
  }) : _allowSimulatorFallback = allowSimulatorFallback ?? kDebugMode;

  final RoasAnalyticsService _analytics;
  final bool _allowSimulatorFallback;
  final bool enablePlatformBilling;
  final ActiveEntitlementFetcher? activeEntitlementFetcher;

  static const String skuWeeklyPro = 'src_weekly_pro';
  static const String skuPassPack179 = 'src_pass_pack_179';
  static const String skuPassPack149 = 'src_pass_pack_149';
  static const String skuAllLifetime249 = 'src_all_lifetime_249';

  static const Set<String> allProductIds = {
    skuWeeklyPro,
    skuPassPack179,
    skuPassPack149,
    skuAllLifetime249,
  };

  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;
  final Map<String, ProductDetails> _storeProducts = {};
  bool _storeAvailable = false;
  bool _initialized = false;

  Completer<PurchaseOutcome>? _activePurchaseCompleter;
  String _activeTriggerScreen = 'unknown';
  String _activeAbVariant = 'A';
  Future<void> Function(String productId, String? transactionId)?
      _onEntitlementGranted;
  Future<void> Function()? _onEntitlementRevoked;

  bool get isLiveStoreAvailable => _storeAvailable && _storeProducts.isNotEmpty;
  bool get isSimulatorFallbackEnabled => kDebugMode && _allowSimulatorFallback;
  int get loadedStoreProductsCount => _storeProducts.length;

  String get _storeName =>
      defaultTargetPlatform == TargetPlatform.iOS ? 'App Store' : 'Google Play';

  String get storeStatusLabel {
    if (isLiveStoreAvailable) {
      return '$_storeName Faturalandırma Aktif (${_storeProducts.length} ürün)';
    }
    if (_storeAvailable) {
      return isSimulatorFallbackEnabled
          ? '$_storeName bağlı — mağaza ürünleri (SKU) bekleniyor'
          : '$_storeName mağaza paketleri yükleniyor — bağlantınızı kontrol edin';
    }
    if (isSimulatorFallbackEnabled) {
      return 'Debug Simülatör Modu (Release sürümde otomatik kapalıdır)';
    }
    return '$_storeName Faturalandırma bu cihazda kullanılamıyor';
  }

  Future<void> initialize({
    required Future<void> Function(String productId, String? transactionId)
        onEntitlementGranted,
    Future<void> Function()? onEntitlementRevoked,
    bool currentlyHasPro = false,
    bool preserveReviewerSession = false,
  }) async {
    _onEntitlementGranted = onEntitlementGranted;
    _onEntitlementRevoked = onEntitlementRevoked;
    if (_initialized) return;
    _initialized = true;

    if (kIsWeb || !enablePlatformBilling) {
      _storeAvailable = false;
      if (activeEntitlementFetcher != null) {
        await syncEntitlementsWithStore(
          currentlyHasPro: currentlyHasPro,
          preserveReviewerSession: preserveReviewerSession,
        );
      }
      return;
    }

    try {
      final iap = InAppPurchase.instance;
      _storeAvailable = await iap.isAvailable();
      if (!_storeAvailable) return;

      _purchaseSub = iap.purchaseStream.listen(
        _handlePurchaseUpdates,
        onError: (Object error) {
          if (kDebugMode) {
            debugPrint('[IAP] purchaseStream error: $error');
          }
          _completeActivePurchase(
            PurchaseOutcome(
              success: false,
              message: 'Satın alma akışı hatası: $error',
              isLiveStore: true,
            ),
          );
        },
      );

      final response = await iap.queryProductDetails(allProductIds);
      for (final prod in response.productDetails) {
        _storeProducts[prod.id] = prod;
      }
      if (kDebugMode && response.notFoundIDs.isNotEmpty) {
        debugPrint('[IAP] Play Console missing SKUs: ${response.notFoundIDs}');
      }

      await syncEntitlementsWithStore(
        currentlyHasPro: currentlyHasPro,
        preserveReviewerSession: preserveReviewerSession,
      );
    } catch (e) {
      _storeAvailable = false;
      if (kDebugMode) {
        debugPrint('[IAP] Store unavailable (using test mode): $e');
      }
    }
  }

  Future<void> syncEntitlementsWithStore({
    required bool currentlyHasPro,
    bool preserveReviewerSession = false,
  }) async {
    final activeIds = await _fetchActiveProductIds();
    if (activeIds == null) return;

    final owned = activeIds.where(allProductIds.contains).toSet();
    if (owned.isNotEmpty) {
      final bestId = owned.contains(skuAllLifetime249)
          ? skuAllLifetime249
          : owned.contains(skuPassPack179)
              ? skuPassPack179
              : owned.contains(skuPassPack149)
                  ? skuPassPack149
                  : owned.first;
      if (_onEntitlementGranted != null) {
        await _onEntitlementGranted!(bestId, null);
      }
      return;
    }

    if (currentlyHasPro &&
        !preserveReviewerSession &&
        _onEntitlementRevoked != null) {
      await _onEntitlementRevoked!();
    }
  }

  Future<Set<String>?> _fetchActiveProductIds() async {
    final fetcher = activeEntitlementFetcher;
    if (fetcher != null) {
      return fetcher();
    }
    if (kIsWeb ||
        !enablePlatformBilling ||
        !_storeAvailable ||
        defaultTargetPlatform != TargetPlatform.android) {
      return null;
    }
    try {
      final addition = InAppPurchase.instance
          .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
      final past = await addition.queryPastPurchases();
      if (past.error != null) {
        if (kDebugMode) {
          debugPrint('[IAP] queryPastPurchases error: ${past.error}');
        }
        return null;
      }

      final active = <String>{};
      for (final purchase in past.pastPurchases) {
        if (purchase.status == PurchaseStatus.purchased ||
            purchase.status == PurchaseStatus.restored) {
          active.add(purchase.productID);
          if (purchase.pendingCompletePurchase) {
            await InAppPurchase.instance.completePurchase(purchase);
          }
        }
      }
      return active;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[IAP] Active entitlement sync skipped: $e');
      }
      return null;
    }
  }

  void dispose() {
    _purchaseSub?.cancel();
    _purchaseSub = null;
  }

  List<PaywallPackage> packagesForVariant(String variant) {
    final flagshipId = variant == 'B' ? skuPassPack149 : skuPassPack179;
    final flagshipFallbackPrice = variant == 'B' ? 149.99 : 179.99;

    return [
      PaywallPackage(
        id: skuWeeklyPro,
        title: 'Haftalık Acil Paket',
        subtitle: 'Sınava 3-7 gün kalanlar için hızlı erişim',
        priceTry: _resolveNumericPrice(skuWeeklyPro, 59.99),
        storePriceLabel: _storeProducts[skuWeeklyPro]?.price,
        periodLabel: '/ hafta',
        badge: null,
        isRecommended: false,
      ),
      PaywallPackage(
        id: flagshipId,
        title: 'Sınavı Geçme Paketi',
        subtitle: 'Tek seferlik ödeme · Abonelik derdi yok',
        priceTry: _resolveNumericPrice(flagshipId, flagshipFallbackPrice),
        storePriceLabel: _storeProducts[flagshipId]?.price,
        periodLabel: 'tek ödeme',
        badge: 'EN POPÜLER · SINAV HARCINDAN UCUZ',
        isRecommended: true,
      ),
      PaywallPackage(
        id: skuAllLifetime249,
        title: 'Tüm Belgeler Ömür Boyu',
        subtitle: 'SRC 1, 2, 3, 4, 5 (ADR) + SRC Kurye sınırsız',
        priceTry: _resolveNumericPrice(skuAllLifetime249, 249.99),
        storePriceLabel: _storeProducts[skuAllLifetime249]?.price,
        periodLabel: 'ömür boyu',
        badge: 'TÜM SRC 1-5 + KURYE',
        isRecommended: false,
      ),
    ];
  }

  double _resolveNumericPrice(String productId, double fallback) {
    final store = _storeProducts[productId];
    if (store == null) return fallback;
    return store.rawPrice > 0 ? store.rawPrice : fallback;
  }

  Future<PurchaseOutcome> purchase({
    required PaywallPackage package,
    required String triggerScreen,
    required String abVariant,
  }) async {
    _activeTriggerScreen = triggerScreen;
    _activeAbVariant = abVariant;

    var liveProduct = _storeProducts[package.id];
    if (!kIsWeb && _storeAvailable && liveProduct == null) {
      try {
        final retry = await InAppPurchase.instance
            .queryProductDetails({package.id});
        for (final prod in retry.productDetails) {
          _storeProducts[prod.id] = prod;
        }
        liveProduct = _storeProducts[package.id];
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[IAP] On-demand SKU refresh failed: $e');
        }
      }
    }

    if (_storeAvailable && liveProduct != null) {
      final completer = Completer<PurchaseOutcome>();
      _activePurchaseCompleter = completer;

      try {
        final param = PurchaseParam(productDetails: liveProduct);
        final launched =
            await InAppPurchase.instance.buyNonConsumable(purchaseParam: param);
        if (!launched) {
          _activePurchaseCompleter = null;
          return PurchaseOutcome(
            success: false,
            message: '$_storeName ödeme ekranı başlatılamadı.',
            isLiveStore: true,
          );
        }
        return await completer.future.timeout(
          const Duration(minutes: 2),
          onTimeout: () {
            _activePurchaseCompleter = null;
            return const PurchaseOutcome(
              success: false,
              isPending: true,
              isLiveStore: true,
              message:
                  'Ödeme onayı bekleniyor. Onaylandığında PRO otomatik açılacak.',
            );
          },
        );
      } catch (e) {
        _activePurchaseCompleter = null;
        return PurchaseOutcome(
          success: false,
          isLiveStore: true,
          message: 'Ödeme hatası: $e',
        );
      }
    }

    if (!isSimulatorFallbackEnabled) {
      return PurchaseOutcome(
        success: false,
        isLiveStore: _storeAvailable,
        productId: package.id,
        message: _storeAvailable
            ? 'Seçilen paket şu anda $_storeName üzerinden yüklenemedi. İnternet bağlantınızı kontrol edip tekrar deneyin.'
            : '$_storeName Faturalandırma bu cihazda kullanılamıyor. Lütfen mağaza hesabınızı kontrol edin.',
      );
    }

    await Future<void>.delayed(const Duration(milliseconds: 500));
    final simulatedTx = 'sim_${DateTime.now().millisecondsSinceEpoch}';
    _analytics.logEvent('in_app_purchase', {
      'product_id': package.id,
      'value': package.priceTry,
      'currency': 'TRY',
      'trigger_screen': triggerScreen,
      'ab_variant': abVariant,
      'transaction_id': simulatedTx,
      'billing_mode': 'simulator_demo',
    });
    if (_onEntitlementGranted != null) {
      await _onEntitlementGranted!(package.id, simulatedTx);
    }
    return PurchaseOutcome(
      success: true,
      isLiveStore: false,
      productId: package.id,
      transactionId: simulatedTx,
      message:
          '${package.title} (Simülatör Test Modu) aktif edildi! Tüm içerikler açıldı.',
    );
  }

  Future<PurchaseOutcome> restorePurchases() async {
    if (kIsWeb || !_storeAvailable) {
      return const PurchaseOutcome(
        success: false,
        isLiveStore: false,
        message:
            'Geri yükleme yalnızca Google Play / App Store yüklü mobil cihazlarda çalışır.',
      );
    }
    try {
      await InAppPurchase.instance.restorePurchases();
      return PurchaseOutcome(
        success: true,
        isLiveStore: true,
        message:
            '$_storeName geçmiş satın almalarınız kontrol ediliyor; aktif paketiniz varsa otomatik açılır.',
      );
    } catch (e) {
      return PurchaseOutcome(
        success: false,
        isLiveStore: true,
        message: 'Geri yükleme sırasında hata oluştu: $e',
      );
    }
  }

  Future<void> _handlePurchaseUpdates(
    List<PurchaseDetails> purchaseDetailsList,
  ) async {
    for (final details in purchaseDetailsList) {
      if (details.status == PurchaseStatus.pending) {
        _completeActivePurchase(
          const PurchaseOutcome(
            success: false,
            isPending: true,
            isLiveStore: true,
            message: 'Ödemeniz beklemede — onaylanınca PRO otomatik açılacak.',
          ),
        );
      } else if (details.status == PurchaseStatus.error) {
        _completeActivePurchase(
          PurchaseOutcome(
            success: false,
            isLiveStore: true,
            message: details.error?.message ?? 'Ödeme tamamlanamadı.',
          ),
        );
      } else if (details.status == PurchaseStatus.canceled) {
        _completeActivePurchase(
          const PurchaseOutcome(
            success: false,
            isLiveStore: true,
            message: 'Satın alma işlemi iptal edildi.',
          ),
        );
      } else if (details.status == PurchaseStatus.purchased ||
          details.status == PurchaseStatus.restored) {
        final price = _resolveNumericPrice(details.productID, 179.99);
        final currency =
            _storeProducts[details.productID]?.currencyCode ?? 'TRY';

        if (details.status == PurchaseStatus.purchased) {
          _analytics.logEvent('in_app_purchase', {
            'product_id': details.productID,
            'value': price,
            'currency': currency,
            'trigger_screen': _activeTriggerScreen,
            'ab_variant': _activeAbVariant,
            'transaction_id': details.purchaseID ?? '',
            'billing_mode': 'google_play_live',
          });
        }

        if (_onEntitlementGranted != null) {
          await _onEntitlementGranted!(details.productID, details.purchaseID);
        }

        if (details.pendingCompletePurchase) {
          await InAppPurchase.instance.completePurchase(details);
        }

        _completeActivePurchase(
          PurchaseOutcome(
            success: true,
            isLiveStore: true,
            productId: details.productID,
            transactionId: details.purchaseID,
            message: details.status == PurchaseStatus.restored
                ? 'Önceki PRO satın almanız başarıyla geri yüklendi!'
                : 'SRC PRO aktif edildi! Tüm içerikler sınırsız açıldı.',
          ),
        );
      }
    }
  }

  void _completeActivePurchase(PurchaseOutcome outcome) {
    final completer = _activePurchaseCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete(outcome);
      _activePurchaseCompleter = null;
    }
  }
}
