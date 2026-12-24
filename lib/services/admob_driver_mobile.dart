import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

typedef AdPaidCallback = void Function({
  required String adFormat,
  required String placement,
  required double value,
  required String currencyCode,
});

/// Real Google Mobile Ads (AdMob) SDK driver for Android / iOS.
///
/// Only initialized and called when `AdMonetizationService.adsEnabled == true`.
/// Logs genuine ILRD (`onPaidEvent`) revenue in exact currency to Firebase Analytics
/// for Google Ads tROAS bidding — never emits fabricated ad revenue.
class PlatformAdMobDriver {
  PlatformAdMobDriver({
    required this.interstitialUnitId,
    required this.rewardedUnitId,
    required this.onPaidImpression,
  });

  final String interstitialUnitId;
  final String rewardedUnitId;
  final AdPaidCallback onPaidImpression;

  InterstitialAd? _interstitialAd;
  RewardedAd? _rewardedAd;
  bool _initialized = false;
  bool _loadingInterstitial = false;
  bool _loadingRewarded = false;
  String _activeInterstitialPlacement = 'post_exam_result';
  String _activeRewardedPlacement = 'rewarded_unlock';

  bool get isSupportedPlatform =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  bool get hasLoadedInterstitial => _interstitialAd != null;
  bool get hasLoadedRewarded => _rewardedAd != null;

  Future<void> initialize() async {
    if (_initialized || !isSupportedPlatform) return;
    _initialized = true;
    try {
      await MobileAds.instance.initialize();
      _preloadInterstitial();
      _preloadRewarded();
    } catch (e) {
      _initialized = false;
      if (kDebugMode) {
        debugPrint('[ADMOB] Initialization skipped/failed: $e');
      }
    }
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
        },
        onAdFailedToLoad: (error) {
          _loadingRewarded = false;
          _rewardedAd = null;
          if (kDebugMode) {
            debugPrint('[ADMOB] Rewarded load failed: $error');
          }
        },
      ),
    );
  }

  Future<bool> showInterstitial({required String placement}) async {
    final ad = _interstitialAd;
    if (!isSupportedPlatform || ad == null) {
      _preloadInterstitial();
      return false;
    }
    _activeInterstitialPlacement = placement;
    _interstitialAd = null;

    final completer = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (dismissedAd) {
        dismissedAd.dispose();
        _preloadInterstitial();
        if (!completer.isCompleted) completer.complete(true);
      },
      onAdFailedToShowFullScreenContent: (failedAd, error) {
        failedAd.dispose();
        _preloadInterstitial();
        if (!completer.isCompleted) completer.complete(false);
      },
    );

    await ad.show();
    return completer.future.timeout(
      const Duration(minutes: 2),
      onTimeout: () => true,
    );
  }

  Future<bool> showRewarded({required String placement}) async {
    final ad = _rewardedAd;
    if (!isSupportedPlatform || ad == null) {
      _preloadRewarded();
      return false;
    }
    _activeRewardedPlacement = placement;
    _rewardedAd = null;

    var earned = false;
    final completer = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (dismissedAd) {
        dismissedAd.dispose();
        _preloadRewarded();
        if (!completer.isCompleted) completer.complete(earned);
      },
      onAdFailedToShowFullScreenContent: (failedAd, error) {
        failedAd.dispose();
        _preloadRewarded();
        if (!completer.isCompleted) completer.complete(false);
      },
    );

    await ad.show(
      onUserEarnedReward: (shownAd, reward) {
        earned = true;
      },
    );
    return completer.future.timeout(
      const Duration(minutes: 2),
      onTimeout: () => earned,
    );
  }

  void dispose() {
    _interstitialAd?.dispose();
    _interstitialAd = null;
    _rewardedAd?.dispose();
    _rewardedAd = null;
  }
}
