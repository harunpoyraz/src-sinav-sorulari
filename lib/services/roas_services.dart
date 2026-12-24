import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import '../models/src_models.dart';
import 'admob_driver_stub.dart'
    if (dart.library.io) 'admob_driver_mobile.dart';
import 'firebase_bootstrap.dart';

/// Production ROAS & tROAS Analytics Gateway powered by Firebase Analytics (GA4).
///
/// Automatically dispatches:
/// - Custom funnel events (`onboarding_complete`, `exam_started`, `exam_completed`, `paywall_viewed`)
/// - Canonical GA4 `purchase` event (`logPurchase`) for Google Ads tROAS bidding
/// - `ad_impression` (ILRD value in TRY) for Google Ads tROAS for Ad Revenue
/// - User properties (`src_type`, `is_pro`, `ab_variant`) for GA4 cohort breakdown
class RoasAnalyticsService {
  final List<RoasEventLog> _logs = [];

  List<RoasEventLog> get recentLogs => List.unmodifiable(_logs.reversed);

  void hydrateLogs(List<RoasEventLog> persisted) {
    _logs
      ..clear()
      ..addAll(persisted);
  }

  RoasEventLog logEvent(String name, Map<String, Object> params) {
    final entry = RoasEventLog(
      name: name,
      timestampIso: DateTime.now().toIso8601String(),
      params: params,
    );
    _logs.add(entry);
    if (_logs.length > 80) {
      _logs.removeAt(0);
    }
    unawaited(_dispatchToFirebase(entry));
    return entry;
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

/// Google Mobile Ads (AdMob) Monetization controller with master kill-switch.
///
/// Current release state (`defaultAdsEnabled = false`):
/// - `google_mobile_ads` SDK is installed and fully wired for Android/iOS.
/// - No ads are requested, loaded, or shown while `adsEnabled == false`.
/// - Zero fabricated `ad_impression` events are sent to Firebase / Google Ads.
/// - Rewarded-video UI buttons automatically stay hidden until ads are enabled.
///
/// To activate ads later:
/// 1. Set your real AdMob Android App ID in `android/admob.properties` (or `AndroidManifest.xml`).
/// 2. Add your real Interstitial & Rewarded Ad Unit IDs below (or via `--dart-define`).
/// 3. Flip `defaultAdsEnabled = true`.
class AdMonetizationService {
  AdMonetizationService(
    this._analytics, {
    this.adsEnabled = defaultAdsEnabled,
    String? interstitialUnitId,
    String? rewardedUnitId,
  })  : _interstitialUnitId =
            interstitialUnitId ?? _resolveInterstitialUnitId(),
        _rewardedUnitId = rewardedUnitId ?? _resolveRewardedUnitId() {
    _driver = PlatformAdMobDriver(
      interstitialUnitId: _interstitialUnitId,
      rewardedUnitId: _rewardedUnitId,
      onPaidImpression: _handlePaidImpression,
    );
  }

  /// Master switch: Keep `false` until live AdMob IDs are configured.
  static const bool defaultAdsEnabled = false;

  // Replace with live AdMob Android Ad Unit IDs when ready to enable ads:
  static const String _liveAndroidInterstitialId =
      String.fromEnvironment('ADMOB_ANDROID_INTERSTITIAL_ID', defaultValue: '');
  static const String _liveAndroidRewardedId =
      String.fromEnvironment('ADMOB_ANDROID_REWARDED_ID', defaultValue: '');

  // Official Google AdMob Android Test Ad Unit IDs (used ONLY in debug builds):
  static const String _debugAndroidInterstitialId =
      'ca-app-pub-3940256099942544/1033173712';
  static const String _debugAndroidRewardedId =
      'ca-app-pub-3940256099942544/5224354917';

  static String _resolveInterstitialUnitId() {
    if (_liveAndroidInterstitialId.isNotEmpty) {
      return _liveAndroidInterstitialId;
    }
    return kDebugMode ? _debugAndroidInterstitialId : '';
  }

  static String _resolveRewardedUnitId() {
    if (_liveAndroidRewardedId.isNotEmpty) {
      return _liveAndroidRewardedId;
    }
    return kDebugMode ? _debugAndroidRewardedId : '';
  }

  final RoasAnalyticsService _analytics;
  final bool adsEnabled;
  final String _interstitialUnitId;
  final String _rewardedUnitId;
  late final PlatformAdMobDriver _driver;
  DateTime? _lastInterstitialAt;

  static const Duration interstitialCooldown = Duration(minutes: 15);

  /// Whether rewarded-video UI CTAs should be shown to non-PRO users.
  bool get isRewardedAdFeatureEnabled =>
      adsEnabled && _rewardedUnitId.isNotEmpty;

  String get adStatusLabel {
    if (!adsEnabled) {
      return 'AdMob SDK kurulu — Reklam gösterimi şimdilik kapalı';
    }
    return 'AdMob Aktif (Interstitial: ${_driver.hasLoadedInterstitial ? "Hazır" : "Yükleniyor"})';
  }

  Future<void> initialize() async {
    if (!adsEnabled) return;
    await _driver.initialize();
  }

  void dispose() {
    _driver.dispose();
  }

  void _handlePaidImpression({
    required String adFormat,
    required String placement,
    required double value,
    required String currencyCode,
  }) {
    _analytics.logEvent('ad_impression', {
      'ad_platform': 'AdMob',
      'ad_format': adFormat,
      'placement': placement,
      'value': double.parse(value.toStringAsFixed(6)),
      'currency': currencyCode,
    });
  }

  bool canShowPostExamInterstitial({required bool isPro}) {
    if (!adsEnabled || isPro || _interstitialUnitId.isEmpty) return false;
    if (_lastInterstitialAt == null) return true;
    return DateTime.now().difference(_lastInterstitialAt!) >=
        interstitialCooldown;
  }

  Future<bool> showPostExamInterstitial({
    required bool isPro,
    required String placement,
  }) async {
    if (!canShowPostExamInterstitial(isPro: isPro)) return false;
    final shown = await _driver.showInterstitial(placement: placement);
    if (shown) {
      _lastInterstitialAt = DateTime.now();
    }
    return shown;
  }

  Future<bool> showRewardedVideo({required String placement}) async {
    if (!isRewardedAdFeatureEnabled) return false;
    return _driver.showRewarded(placement: placement);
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

/// Real Google Play Billing & Apple StoreKit 2 In-App Purchase service
/// powered by the official `in_app_purchase` package.
///
/// - Automatically queries live localized prices from Google Play Console.
/// - Listens to `purchaseStream` for completed, pending, restored, and failed purchases.
/// - Calls mandatory `completePurchase()` acknowledgement (prevents 3-day auto-refund).
/// - Supports `restorePurchases()` required for store review compliance.
/// - Cleanly falls back to local Simulator Test Mode on Web or when Play Console
///   SKUs are not yet created so QA testing works seamlessly everywhere.
/// Returns currently active/owned product IDs from the store, or `null` if
/// the store could not be queried (e.g. offline, non-Android, or transient error).
typedef ActiveEntitlementFetcher = Future<Set<String>?> Function();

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

      // Verify active subscriptions (e.g. src_weekly_pro expiry/cancellation)
      // and auto-restore owned one-time packs on startup.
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

  /// Queries Google Play for currently active subscriptions and owned non-consumables.
  /// - Grants/restores PRO if any known SKU is active.
  /// - Revokes stale cached PRO if Google Play authoritatively returns zero active SKUs
  ///   (handles canceled/expired `src_weekly_pro` subscriptions and refunded packs).
  /// - Leaves cached PRO untouched when offline or when Google Play returns a query error.
  Future<void> syncEntitlementsWithStore({
    required bool currentlyHasPro,
    bool preserveReviewerSession = false,
  }) async {
    final activeIds = await _fetchActiveProductIds();
    if (activeIds == null) return; // Offline or transient error -> keep cache safe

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

    final rawList = [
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
    return rawList;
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

    // Release / Profile builds NEVER unlock PRO without a live store purchase.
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

    // Debug-only Simulator Fallback (tree-shaken in Release builds via kDebugMode)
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
