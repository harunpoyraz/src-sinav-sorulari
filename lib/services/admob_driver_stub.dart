import 'package:flutter/foundation.dart';

typedef AdPaidCallback = void Function({
  required String adFormat,
  required String placement,
  required double value,
  required String currencyCode,
});

/// Web / non-mobile stub driver for Google Mobile Ads so Flutter Web previews
/// compile without `dart:io`.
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

  bool get isSupportedPlatform => false;
  bool get hasLoadedAppOpen => false;
  bool get hasLoadedInterstitial => false;
  bool get hasLoadedRewarded => false;
  bool get isShowingFullscreenAd => false;
  bool get isPrivacyOptionsRequired => false;

  Future<void> initialize({bool preloadAppOpen = true}) async {}

  Future<void> showPrivacyOptionsForm() async {}

  Future<void> debugTestEeaConsentForm() async {}

  void preloadAppOpen() {}

  void ensurePreloaded({bool preloadAppOpen = true}) {}

  Future<bool> showAppOpen() async => false;

  Future<bool> showInterstitial({required String placement}) async => false;

  Future<bool> showRewarded({required String placement}) async => false;

  void dispose() {}
}
