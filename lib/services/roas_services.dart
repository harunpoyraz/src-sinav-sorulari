import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import '../models/src_models.dart';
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
  }) {
    final normalizedCurrency = currencyCode.trim().isEmpty
        ? 'USD'
        : currencyCode.trim().toUpperCase();
    final cleanValue = double.parse(value.toStringAsFixed(6));

    // Kept in local debug log only — AdMob <-> Firebase native SDK auto-logs
    // canonical `ad_impression` so we never double-count ad revenue in GA4/tROAS.
    logEvent(
      'ad_impression',
      {
        'ad_platform': 'AdMob',
        'ad_format': adFormat,
        'placement': placement,
        'value': cleanValue,
        'currency': normalizedCurrency,
      },
      dispatchToFirebase: false,
    );

    final sanitizedPlacement = placement.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
    logEvent('ad_impr_$sanitizedPlacement', {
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
/// [RemoteMonetizationConfig] with 6 dedicated placement units:
/// 1. `appOpenUnitId` — Warm-resume App Open Ad (preloaded, anti-collision)
/// 2. `bannerUnitId` — Main shell Anchored Adaptive or Collapsible Banner
/// 3. `homeNativeUnitId` — Home tab inline/sticky Material 3 Native Ad
/// 4. `guideNativeUnitId` — Guide & Exam Result inline Native Ad
/// 5. `interstitialUnitId` — Preloaded post-exam Interstitial Ad
/// 6. `rewardedUnitId` — Rewarded Video (10-min Temp PRO, +1 Exam, Explanations)
///
/// Safety guarantees:
/// - In Debug builds (`kDebugMode`), resolves Google's official Android Test Ad Unit IDs
///   automatically so every placement can be verified live on an emulator/device.
/// - In Release builds (`!kDebugMode`), NEVER uses test IDs; each placement activates
///   only when its live AdMob Ad Unit ID is supplied via `--dart-define` (or constants).
/// - Zero ads are requested, shown, or logged while `isPro` (permanent OR Temp PRO)
///   or while `isInActiveExam == true`.
class AdMonetizationService {
  AdMonetizationService(
    this._analytics, {
    RemoteMonetizationConfig? config,
    bool? adsEnabled,
    this.enablePlatformSdk = true,
    String? appOpenUnitId,
    String? bannerUnitId,
    String? homeNativeUnitId,
    String? guideNativeUnitId,
    String? interstitialUnitId,
    String? rewardedUnitId,
    this._debugRewardedOverride,
    this._onTaichiStateChanged,
  })  : _config = config ?? RemoteMonetizationConfig(),
        _explicitAdsEnabled = adsEnabled,
        _appOpenUnitId =
            appOpenUnitId ?? _resolveUnitId(_liveAppOpenId, _testAppOpenId),
        _bannerUnitId =
            bannerUnitId ?? _resolveUnitId(_liveBannerId, _testBannerId),
        _homeNativeUnitId =
            homeNativeUnitId ?? _resolveUnitId(_liveHomeNativeId, _testNativeId),
        _guideNativeUnitId =
            guideNativeUnitId ?? _resolveUnitId(_liveGuideNativeId, _testNativeId),
        _interstitialUnitId = interstitialUnitId ??
            _resolveUnitId(_liveInterstitialId, _testInterstitialId),
        _rewardedUnitId =
            rewardedUnitId ?? _resolveUnitId(_liveRewardedId, _testRewardedId) {
    _driver = PlatformAdMobDriver(
      appOpenUnitId: _appOpenUnitId,
      interstitialUnitId: _interstitialUnitId,
      rewardedUnitId: _rewardedUnitId,
      onPaidImpression: _handlePaidImpression,
    );
  }

  // Live Android AdMob Ad Unit IDs (can be overridden via --dart-define).
  // Verified formats in AdMob Console for ca-app-pub-8579841777334675~8398775163:
  // - App Open:     /1150840532 (Uygulama açıkken)
  // - Banner:       /9272873130 (Banner)
  // - Home Native:  /4567341363 (Yerel gelişmiş — ANASAYFA)
  // - Guide Native: /8207203479 (Yerel gelişmiş — Rehber & Sınav Sonucu)
  // - Interstitial: /6590869475 (Geçiş)
  // - Rewarded:     /3828974765 (Ödüllü)
  static const String _liveAppOpenId = String.fromEnvironment(
    'ADMOB_ANDROID_APP_OPEN_ID',
    defaultValue: 'ca-app-pub-8579841777334675/1150840532',
  );
  static const String _liveBannerId = String.fromEnvironment(
    'ADMOB_ANDROID_BANNER_ID',
    defaultValue: 'ca-app-pub-8579841777334675/9272873130',
  );
  static const String _liveHomeNativeId = String.fromEnvironment(
    'ADMOB_ANDROID_HOME_NATIVE_ID',
    defaultValue: 'ca-app-pub-8579841777334675/4567341363',
  );
  static const String _liveGuideNativeId = String.fromEnvironment(
    'ADMOB_ANDROID_GUIDE_NATIVE_ID',
    defaultValue: 'ca-app-pub-8579841777334675/8207203479',
  );
  static const String _liveInterstitialId = String.fromEnvironment(
    'ADMOB_ANDROID_INTERSTITIAL_ID',
    defaultValue: 'ca-app-pub-8579841777334675/6590869475',
  );
  static const String _liveRewardedId = String.fromEnvironment(
    'ADMOB_ANDROID_REWARDED_ID',
    defaultValue: 'ca-app-pub-8579841777334675/3828974765',
  );

  // Official Google AdMob Android Test Ad Unit IDs (used ALWAYS in kDebugMode
  // so local development never generates live impressions or ban risk):
  static const String _testAppOpenId =
      'ca-app-pub-3940256099942544/9257395921';
  static const String _testBannerId =
      'ca-app-pub-3940256099942544/9214589741';
  static const String _testNativeId =
      'ca-app-pub-3940256099942544/2247696110';
  static const String _testInterstitialId =
      'ca-app-pub-3940256099942544/1033173712';
  static const String _testRewardedId =
      'ca-app-pub-3940256099942544/5224354917';

  static String _resolveUnitId(String liveId, String debugTestId) {
    if (kDebugMode) return debugTestId;
    return liveId;
  }

  final RoasAnalyticsService _analytics;
  final RemoteMonetizationConfig _config;
  final bool? _explicitAdsEnabled;
  final bool enablePlatformSdk;
  final String _appOpenUnitId;
  final String _bannerUnitId;
  final String _homeNativeUnitId;
  final String _guideNativeUnitId;
  final String _interstitialUnitId;
  final String _rewardedUnitId;
  final Future<bool> Function(String placement)? _debugRewardedOverride;
  VoidCallback? _onTaichiStateChanged;
  VoidCallback? _onAvailabilityChanged;

  late final PlatformAdMobDriver _driver;

  DateTime? _lastInterstitialAt;
  DateTime? _lastAppOpenAt;
  DateTime? _backgroundedAt;
  bool _isInActiveExam = false;
  int _completedQuickTestsCount = 0;
  int _bannerRequestCounter = 0;

  RemoteMonetizationConfig get config => _config;
  String get bannerUnitId => _bannerUnitId;
  bool get isInActiveExam => _isInActiveExam;
  bool get isPrivacyOptionsRequired => _driver.isPrivacyOptionsRequired;

  bool get _hasAnyConfiguredUnit =>
      _appOpenUnitId.isNotEmpty ||
      _bannerUnitId.isNotEmpty ||
      _homeNativeUnitId.isNotEmpty ||
      _guideNativeUnitId.isNotEmpty ||
      _interstitialUnitId.isNotEmpty ||
      _rewardedUnitId.isNotEmpty;

  /// Effective master switch combining explicit override, Remote Config, and unit availability.
  bool get adsEnabled {
    if (_explicitAdsEnabled != null) {
      return _explicitAdsEnabled && _config.adsMasterEnabled;
    }
    return _config.adsMasterEnabled && _hasAnyConfiguredUnit;
  }

  bool get canShowMainBanner =>
      adsEnabled &&
      !_isInActiveExam &&
      _config.homeBannerMode > 0 &&
      _bannerUnitId.isNotEmpty;

  bool canShowNativePlacement(String placement) {
    if (!adsEnabled) return false;
    final unitId = nativeUnitIdFor(placement);
    if (unitId.isEmpty) return false;
    return switch (placement) {
      'home_inline' || 'home_top_sticky' => _config.homeNativeEnabled,
      'guide_summaries' || 'guide_search' => _config.guideNativeEnabled,
      'exam_result' => _config.resultNativeEnabled,
      _ => _config.homeNativeEnabled,
    };
  }

  String nativeUnitIdFor(String placement) {
    return switch (placement) {
      'home_inline' || 'home_top_sticky' => _homeNativeUnitId,
      _ => _guideNativeUnitId.isNotEmpty ? _guideNativeUnitId : _homeNativeUnitId,
    };
  }

  /// True only when a preloaded RewardedAd is actually ready to play (or debug
  /// test override is wired). Prevents broken/no-fill rewarded buttons during
  /// Google Play review or low-fill periods.
  bool get isRewardedAdReady =>
      (kDebugMode && _debugRewardedOverride != null) ||
      _driver.hasLoadedRewarded;

  /// Whether rewarded-video UI CTAs should be shown to non-PRO users.
  bool get isRewardedAdFeatureEnabled =>
      adsEnabled && _rewardedUnitId.isNotEmpty && isRewardedAdReady;

  /// Whether the Temporary Rewarded PRO feature is active for non-PRO users.
  bool get isTempProRewardFeatureEnabled =>
      isRewardedAdFeatureEnabled && _config.rewardedTempProEnabled;

  String get adStatusLabel {
    if (!adsEnabled) {
      return 'AdMob SDK kurulu — Reklamlar devre dışı';
    }
    final mode = kDebugMode ? 'Test ID (Debug)' : 'Canlı';
    return 'AdMob $mode · AppOpen:${_driver.hasLoadedAppOpen ? "✓" : "…"} '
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

  void setInActiveExam(bool inExam) {
    if (_isInActiveExam == inExam) return;
    _isInActiveExam = inExam;
    // Defer notification to a microtask so calling from initState/dispose never
    // triggers "setState/markNeedsBuild called during build".
    final cb = _onAvailabilityChanged;
    if (cb != null) {
      Future<void>.microtask(cb);
    }
  }

  Future<void> initialize() async {
    if (!adsEnabled || !enablePlatformSdk) return;
    await _driver.initialize(preloadAppOpen: _config.appOpenEnabled);
  }

  Future<void> showPrivacyOptionsForm() => _driver.showPrivacyOptionsForm();

  /// Debug-only helper to test the live Google UMP GDPR consent form as an EEA user.
  Future<void> debugTestEeaConsentForm() async {
    if (!kDebugMode || !enablePlatformSdk) return;
    await _driver.debugTestEeaConsentForm();
  }

  void dispose() {
    _driver.dispose();
  }

  /// Determines whether the next banner load should request a Collapsible Banner
  /// (mode 2) respecting Remote Config `collapsible_banner_every_n`.
  bool shouldUseCollapsibleBanner() {
    if (_config.homeBannerMode != 2) return false;
    _bannerRequestCounter += 1;
    final everyN = _config.collapsibleBannerEveryN;
    return _bannerRequestCounter == 1 ||
        (_bannerRequestCounter - 1) % everyN == 0;
  }

  void recordInlinePaidImpression({
    required String adFormat,
    required String placement,
    required double value,
    required String currencyCode,
  }) {
    _handlePaidImpression(
      adFormat: adFormat,
      placement: placement,
      value: value,
      currencyCode: currencyCode,
    );
  }

  void _handlePaidImpression({
    required String adFormat,
    required String placement,
    required double value,
    required String currencyCode,
  }) {
    _analytics.recordTaichiAdRevenue(
      adFormat: adFormat,
      placement: placement,
      value: value,
      currencyCode: currencyCode,
      config: _config,
    );
    _onTaichiStateChanged?.call();
  }

  // ---- App Open Ad (Warm Resume Only + Anti-Collision) ----

  void onAppBackgrounded() {
    _backgroundedAt = DateTime.now();
  }

  Future<bool> onAppResumed({required bool isPro}) async {
    final bgAt = _backgroundedAt;
    _backgroundedAt = null;
    if (adsEnabled && enablePlatformSdk && !isPro) {
      _driver.ensurePreloaded(preloadAppOpen: _config.appOpenEnabled);
    }
    if (!adsEnabled ||
        isPro ||
        _isInActiveExam ||
        !_config.appOpenEnabled ||
        _appOpenUnitId.isEmpty ||
        bgAt == null) {
      return false;
    }

    final bgSeconds = DateTime.now().difference(bgAt).inSeconds;
    if (bgSeconds < _config.appOpenMinBgSeconds) return false;

    if (_lastAppOpenAt != null &&
        DateTime.now().difference(_lastAppOpenAt!).inSeconds <
            _config.appOpenCooldownSeconds) {
      return false;
    }

    if (!enablePlatformSdk) return false;
    final shown = await _driver.showAppOpen();
    if (shown) {
      final now = DateTime.now();
      _lastAppOpenAt = now;
      // Anti-collision: prevent interstitial from firing right after an App Open ad
      _pushInterstitialCooldown(const Duration(seconds: 60));
    }
    return shown;
  }

  // ---- Interstitial Ad (Preloaded-Only + Cadence + Cooldown) ----

  void _pushInterstitialCooldown(Duration minimumRemaining) {
    final desiredFloor = DateTime.now()
        .subtract(Duration(seconds: _config.interPostExamCooldownSeconds))
        .add(minimumRemaining);
    if (_lastInterstitialAt == null ||
        _lastInterstitialAt!.isBefore(desiredFloor)) {
      _lastInterstitialAt = desiredFloor;
    }
  }

  bool canShowPostExamInterstitial({
    required bool isPro,
    ExamMode mode = ExamMode.officialSimulation,
  }) {
    if (!adsEnabled ||
        isPro ||
        !_config.interPostExamEnabled ||
        _interstitialUnitId.isEmpty) {
      return false;
    }

    if (mode != ExamMode.officialSimulation) {
      final everyN = _config.interQuickTestEveryN;
      if (everyN > 1 && _completedQuickTestsCount % everyN != 0) {
        return false;
      }
    }

    if (_lastInterstitialAt == null) return true;
    return DateTime.now().difference(_lastInterstitialAt!).inSeconds >=
        _config.interPostExamCooldownSeconds;
  }

  Future<bool> showPostExamInterstitial({
    required bool isPro,
    required String placement,
    ExamMode mode = ExamMode.officialSimulation,
  }) async {
    if (mode != ExamMode.officialSimulation) {
      _completedQuickTestsCount += 1;
    }
    if (!canShowPostExamInterstitial(isPro: isPro, mode: mode)) return false;
    if (!enablePlatformSdk) return false;
    final shown = await _driver.showInterstitial(placement: placement);
    if (shown) {
      _lastInterstitialAt = DateTime.now();
    }
    return shown;
  }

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

  String get storeStatusLabel {
    if (isLiveStoreAvailable) {
      return 'Google Play Faturalandırma Aktif (${_storeProducts.length} ürün)';
    }
    if (_storeAvailable) {
      return isSimulatorFallbackEnabled
          ? 'Play Store bağlı — Play Console ürünleri (SKU) bekleniyor'
          : 'Google Play mağaza paketleri yükleniyor — bağlantınızı kontrol edin';
    }
    if (isSimulatorFallbackEnabled) {
      return 'Debug Simülatör Modu (Release sürümde otomatik kapalıdır)';
    }
    return 'Google Play Faturalandırma bu cihazda kullanılamıyor';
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
          return const PurchaseOutcome(
            success: false,
            message: 'Google Play ödeme ekranı başlatılamadı.',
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
            ? 'Seçilen paket şu anda Google Play üzerinden yüklenemedi. İnternet bağlantınızı kontrol edip tekrar deneyin.'
            : 'Google Play Faturalandırma bu cihazda kullanılamıyor. Lütfen Google Play Store hesabınızı kontrol edin.',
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
      return const PurchaseOutcome(
        success: true,
        isLiveStore: true,
        message:
            'Google Play geçmiş satın almalarınız kontrol ediliyor; aktif paketiniz varsa otomatik açılır.',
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
