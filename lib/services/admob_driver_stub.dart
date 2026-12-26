import 'package:flutter/foundation.dart';

typedef AdPaidCallback = void Function({
  required String adFormat,
  required String placement,
  required double value,
  required String currencyCode,
  String? adNetworkClassName,
});

/// Web / non-mobile stub driver for Google Mobile Ads so Flutter Web previews
/// compile without `dart:io`.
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

  bool get isSupportedPlatform => false;
  bool get hasLoadedAppOpen => false;
  bool get hasLoadedMrec => false;
  int get preloadedMrecCount => 0;
  bool get isLoadingMrec => false;
  bool get hasLoadedInterstitial => false;
  bool get hasLoadedRewarded => false;
  bool get isShowingFullscreenAd => false;
  bool get isPrivacyOptionsRequired => false;

  Future<void> initialize({
    bool preloadAppOpen = true,
    bool preloadMrec = true,
  }) async {}

  Future<void> showPrivacyOptionsForm() async {}

  Future<void> debugTestEeaConsentForm() async {}

  void preloadMrec() {}

  dynamic takePreloadedMrec({required String placement}) => null;

  void releaseClaimedMrec(dynamic ad) {}

  void clearPreloadedMrec() {}

  void preloadAppOpen() {}

  Future<bool> waitForAppOpenReady({required Duration timeout}) async => false;

  void preloadInterstitial() {}

  void ensurePreloaded({bool preloadAppOpen = true}) {}

  Future<bool> showAppOpen({
    String placement = 'app_open_resume',
    bool preloadNextAfterDismiss = true,
  }) async =>
      false;

  Future<bool> showInterstitial({required String placement}) async => false;

  Future<bool> showRewarded({required String placement}) async => false;

  void dispose() {}
}
