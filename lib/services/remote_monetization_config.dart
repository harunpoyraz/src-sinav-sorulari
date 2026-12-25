import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';

import 'firebase_bootstrap.dart';

/// Centralized Firebase Remote Config control plane for Ads, Paywall A/B tests,
/// Rewarded Temporary PRO (default 10 min), and Taichi cumulative tROAS thresholds.
///
/// Mirrors high-scale hybrid IAA+IAP apps so every placement, format switch
/// (Anchored Banner vs Collapsible Banner, Inline Native vs Top Sticky Native),
/// interstitial cadence, and paywall trigger can be tuned live without an app update.
class RemoteMonetizationConfig {
  RemoteMonetizationConfig({
    this.adsMasterEnabled = true,
    this.homeBannerMode = 1,
    this.collapsibleBannerEveryN = 2,
    this.homeNativeEnabled = true,
    this.homeTopStickyNative = false,
    this.guideNativeEnabled = true,
    this.resultNativeEnabled = true,
    this.appOpenEnabled = true,
    this.appOpenMinBgSeconds = 45,
    this.appOpenCooldownSeconds = 180,
    this.interPostExamEnabled = true,
    this.interPostExamCooldownSeconds = 240,
    this.interQuickTestEveryN = 2,
    this.rewardedTempProEnabled = true,
    this.rewardedTempProMinutes = 10,
    this.offerOnPaywallClose = true,
    this.offerOnPaywallCloseCooldownHours = 24,
    this.paywallShowComparisonMatrix = true,
    this.paywallAfterOnboarding = true,
    this.paywallAfterFirstExam = true,
    this.taichiRevenueThresholdUsd = 0.05,
    this.taichiAdCountThreshold = 10,
  });

  // Remote Config keys
  static const kAdsMasterEnabled = 'ads_master_enabled';
  static const kHomeBannerMode = 'home_banner_mode'; // 0=off, 1=adaptive, 2=collapsible
  static const kCollapsibleBannerEveryN = 'collapsible_banner_every_n';
  static const kHomeNativeEnabled = 'home_native_enabled';
  static const kHomeTopStickyNative = 'home_top_sticky_native';
  static const kGuideNativeEnabled = 'guide_native_enabled';
  static const kResultNativeEnabled = 'result_native_enabled';
  static const kAppOpenEnabled = 'app_open_enabled';
  static const kAppOpenMinBgSeconds = 'app_open_min_bg_seconds';
  static const kAppOpenCooldownSeconds = 'app_open_cooldown_seconds';
  static const kInterPostExamEnabled = 'inter_post_exam_enabled';
  static const kInterPostExamCooldownSeconds = 'inter_post_exam_cooldown_sec';
  static const kInterQuickTestEveryN = 'inter_quick_test_every_n';
  static const kRewardedTempProEnabled = 'rewarded_temp_pro_enabled';
  static const kRewardedTempProMinutes = 'rewarded_temp_pro_minutes';
  static const kOfferOnPaywallClose = 'offer_on_paywall_close';
  static const kOfferOnPaywallCloseCooldownHours = 'offer_paywall_close_cooldown_h';
  static const kPaywallShowComparisonMatrix = 'paywall_show_comparison_matrix';
  static const kPaywallAfterOnboarding = 'paywall_after_onboarding';
  static const kPaywallAfterFirstExam = 'paywall_after_first_exam';
  static const kTaichiRevenueThresholdUsd = 'taichi_revenue_threshold_usd';
  static const kTaichiAdCountThreshold = 'taichi_ad_count_threshold';

  bool adsMasterEnabled;
  int homeBannerMode;
  int collapsibleBannerEveryN;
  bool homeNativeEnabled;
  bool homeTopStickyNative;
  bool guideNativeEnabled;
  bool resultNativeEnabled;
  bool appOpenEnabled;
  int appOpenMinBgSeconds;
  int appOpenCooldownSeconds;
  bool interPostExamEnabled;
  int interPostExamCooldownSeconds;
  int interQuickTestEveryN;
  bool rewardedTempProEnabled;
  int rewardedTempProMinutes;
  bool offerOnPaywallClose;
  int offerOnPaywallCloseCooldownHours;
  bool paywallShowComparisonMatrix;
  bool paywallAfterOnboarding;
  bool paywallAfterFirstExam;
  double taichiRevenueThresholdUsd;
  int taichiAdCountThreshold;

  bool _fetchedFromRemote = false;
  bool get isRemoteSynced => _fetchedFromRemote;

  Map<String, Object> get defaultsMap => {
        kAdsMasterEnabled: adsMasterEnabled,
        kHomeBannerMode: homeBannerMode,
        kCollapsibleBannerEveryN: collapsibleBannerEveryN,
        kHomeNativeEnabled: homeNativeEnabled,
        kHomeTopStickyNative: homeTopStickyNative,
        kGuideNativeEnabled: guideNativeEnabled,
        kResultNativeEnabled: resultNativeEnabled,
        kAppOpenEnabled: appOpenEnabled,
        kAppOpenMinBgSeconds: appOpenMinBgSeconds,
        kAppOpenCooldownSeconds: appOpenCooldownSeconds,
        kInterPostExamEnabled: interPostExamEnabled,
        kInterPostExamCooldownSeconds: interPostExamCooldownSeconds,
        kInterQuickTestEveryN: interQuickTestEveryN,
        kRewardedTempProEnabled: rewardedTempProEnabled,
        kRewardedTempProMinutes: rewardedTempProMinutes,
        kOfferOnPaywallClose: offerOnPaywallClose,
        kOfferOnPaywallCloseCooldownHours: offerOnPaywallCloseCooldownHours,
        kPaywallShowComparisonMatrix: paywallShowComparisonMatrix,
        kPaywallAfterOnboarding: paywallAfterOnboarding,
        kPaywallAfterFirstExam: paywallAfterFirstExam,
        kTaichiRevenueThresholdUsd: taichiRevenueThresholdUsd,
        kTaichiAdCountThreshold: taichiAdCountThreshold,
      };

  String get bannerModeLabel {
    return switch (homeBannerMode) {
      0 => 'Kapalı',
      2 => 'Collapsible Banner (Her $collapsibleBannerEveryN. açılış)',
      _ => 'Anchored Adaptive Banner',
    };
  }

  /// Safely initializes Firebase Remote Config with defaults and fetches latest values.
  /// Never throws; cleanly keeps local defaults offline, on Web, or in tests.
  Future<void> initialize() async {
    if (!FirebaseBootstrap.isReady) return;
    try {
      final rc = FirebaseRemoteConfig.instance;
      await rc.setConfigSettings(
        RemoteConfigSettings(
          fetchTimeout: const Duration(seconds: 6),
          minimumFetchInterval:
              kDebugMode ? const Duration(minutes: 1) : const Duration(hours: 6),
        ),
      );
      await rc.setDefaults(defaultsMap);
      await rc.fetchAndActivate();

      adsMasterEnabled = rc.getBool(kAdsMasterEnabled);
      homeBannerMode = rc.getInt(kHomeBannerMode).clamp(0, 2);
      collapsibleBannerEveryN = rc.getInt(kCollapsibleBannerEveryN).clamp(1, 10);
      homeNativeEnabled = rc.getBool(kHomeNativeEnabled);
      homeTopStickyNative = rc.getBool(kHomeTopStickyNative);
      guideNativeEnabled = rc.getBool(kGuideNativeEnabled);
      resultNativeEnabled = rc.getBool(kResultNativeEnabled);
      appOpenEnabled = rc.getBool(kAppOpenEnabled);
      appOpenMinBgSeconds = rc.getInt(kAppOpenMinBgSeconds).clamp(10, 600);
      appOpenCooldownSeconds = rc.getInt(kAppOpenCooldownSeconds).clamp(30, 3600);
      interPostExamEnabled = rc.getBool(kInterPostExamEnabled);
      interPostExamCooldownSeconds =
          rc.getInt(kInterPostExamCooldownSeconds).clamp(60, 3600);
      interQuickTestEveryN = rc.getInt(kInterQuickTestEveryN).clamp(1, 10);
      rewardedTempProEnabled = rc.getBool(kRewardedTempProEnabled);
      rewardedTempProMinutes = rc.getInt(kRewardedTempProMinutes).clamp(5, 180);
      offerOnPaywallClose = rc.getBool(kOfferOnPaywallClose);
      offerOnPaywallCloseCooldownHours =
          rc.getInt(kOfferOnPaywallCloseCooldownHours).clamp(1, 168);
      paywallShowComparisonMatrix = rc.getBool(kPaywallShowComparisonMatrix);
      paywallAfterOnboarding = rc.getBool(kPaywallAfterOnboarding);
      paywallAfterFirstExam = rc.getBool(kPaywallAfterFirstExam);

      final revThreshold = rc.getDouble(kTaichiRevenueThresholdUsd);
      if (revThreshold > 0) {
        taichiRevenueThresholdUsd = revThreshold;
      }
      final countThreshold = rc.getInt(kTaichiAdCountThreshold);
      if (countThreshold > 0) {
        taichiAdCountThreshold = countThreshold;
      }

      _fetchedFromRemote = true;
      if (kDebugMode) {
        debugPrint('[REMOTE_CONFIG] Synced: bannerMode=$homeBannerMode, '
            'homeNative=$homeNativeEnabled (sticky=$homeTopStickyNative), '
            'interCooldown=${interPostExamCooldownSeconds}s, '
            'tempPro=${rewardedTempProMinutes}m, taichiRev=\$$taichiRevenueThresholdUsd');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[REMOTE_CONFIG] Using defaults: $e');
      }
    }
  }
}
