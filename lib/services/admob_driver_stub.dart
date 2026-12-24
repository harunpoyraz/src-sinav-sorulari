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
    required this.interstitialUnitId,
    required this.rewardedUnitId,
    required this.onPaidImpression,
  });

  final String interstitialUnitId;
  final String rewardedUnitId;
  final AdPaidCallback onPaidImpression;

  bool get isSupportedPlatform => false;
  bool get hasLoadedInterstitial => false;
  bool get hasLoadedRewarded => false;

  Future<void> initialize() async {}

  Future<bool> showInterstitial({required String placement}) async => false;

  Future<bool> showRewarded({required String placement}) async => false;

  void dispose() {}
}
