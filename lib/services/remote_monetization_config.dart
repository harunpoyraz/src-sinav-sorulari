import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';

import 'firebase_bootstrap.dart';

/// Centralized Firebase Remote Config control plane for Ads, Paywall A/B tests,
/// Rewarded Temporary PRO (default 10 min), and Taichi cumulative tROAS thresholds.
///
/// Active ad architecture (Native ads removed):
/// - Splash / Loading App Open (launch #2+, stops preloading after 2nd impression)
/// - Onboarding fixed bottom Adaptive Banner
/// - Home top Collapsible Banner (with startup load gate)
/// - Preloaded MREC (300x250) banners across Home, Guide, Mistakes & Exam Result
/// - Menu-entry & Exam-exit Interstitials with 60s global cooldown & in-exam preload
/// - Rewarded Video (10-min Temp PRO, +1 exam, solution unlocks)
class RemoteMonetizationConfig {
  RemoteMonetizationConfig({
    this.adsMasterEnabled = true,
    this.onboardingBannerEnabled = true,
    this.examTopBannerEnabled = true,
    this.homeTopCollapsibleEnabled = true,
    this.homeLoadingGateMaxMs = 2800,
    this.mrecHomeEnabled = true,
    this.mrecGuideEnabled = true,
    this.mrecMistakesEnabled = true,
    this.mrecResultEnabled = true,
    this.appOpenEnabled = true,
    this.appOpenMaxPerSession = 2,
    this.appOpenSplashTimeoutMs = 8000,
    this.appOpenResumeMinBgSeconds = 8,
    this.appOpenResumeCooldownSeconds = 45,
    this.interstitialEnabled = true,
    this.interGlobalCooldownSeconds = 60,
    this.rewardedTempProEnabled = true,
    this.rewardedTempProMinutes = 10,
    this.offerOnPaywallClose = false,
    this.offerOnPaywallCloseCooldownHours = 24,
    this.paywallShowComparisonMatrix = true,
    this.paywallAfterOnboarding = false,
    this.paywallAfterFirstExam = true,
    this.taichiRevenueThresholdUsd = 0.05,
    this.taichiAdCountThreshold = 10,
    this.mediationEnabled = false,
  });

  // Remote Config keys
  static const kAdsMasterEnabled = 'ads_master_enabled';
  static const kOnboardingBannerEnabled = 'onboarding_banner_enabled';
  static const kExamTopBannerEnabled = 'exam_top_banner_enabled';
  static const kHomeTopCollapsibleEnabled = 'home_top_collapsible_enabled';
  static const kHomeLoadingGateMaxMs = 'home_loading_gate_max_ms';
  static const kMrecHomeEnabled = 'mrec_home_enabled';
  static const kMrecGuideEnabled = 'mrec_guide_enabled';
  static const kMrecMistakesEnabled = 'mrec_mistakes_enabled';
  static const kMrecResultEnabled = 'mrec_result_enabled';
  static const kAppOpenEnabled = 'app_open_enabled';
  static const kAppOpenMaxPerSession = 'app_open_max_per_session';
  static const kAppOpenSplashTimeoutMs = 'app_open_splash_timeout_ms';
  static const kAppOpenResumeMinBgSeconds = 'app_open_resume_min_bg_sec';
  static const kAppOpenResumeCooldownSeconds = 'app_open_resume_cooldown_sec';
  static const kInterstitialEnabled = 'inter_post_exam_enabled';
  static const kInterGlobalCooldownSeconds = 'inter_global_cooldown_sec';
  static const kRewardedTempProEnabled = 'rewarded_temp_pro_enabled';
  static const kRewardedTempProMinutes = 'rewarded_temp_pro_minutes';
  static const kOfferOnPaywallClose = 'offer_on_paywall_close';
  static const kOfferOnPaywallCloseCooldownHours =
      'offer_paywall_close_cooldown_h';
  static const kPaywallShowComparisonMatrix = 'paywall_show_comparison_matrix';
  static const kPaywallAfterOnboarding = 'paywall_after_onboarding';
  static const kPaywallAfterFirstExam = 'paywall_after_first_exam';
  static const kTaichiRevenueThresholdUsd = 'taichi_revenue_threshold_usd';
  static const kTaichiAdCountThreshold = 'taichi_ad_count_threshold';
  static const kMediationEnabled = 'mediation_enabled';

  bool adsMasterEnabled;
  bool onboardingBannerEnabled;
  bool examTopBannerEnabled;
  bool homeTopCollapsibleEnabled;
  int homeLoadingGateMaxMs;
  bool mrecHomeEnabled;
  bool mrecGuideEnabled;
  bool mrecMistakesEnabled;
  bool mrecResultEnabled;
  bool appOpenEnabled;
  int appOpenMaxPerSession;
  int appOpenSplashTimeoutMs;
  int appOpenResumeMinBgSeconds;
  int appOpenResumeCooldownSeconds;
  bool interstitialEnabled;
  int interGlobalCooldownSeconds;
  bool rewardedTempProEnabled;
  int rewardedTempProMinutes;
  bool offerOnPaywallClose;
  int offerOnPaywallCloseCooldownHours;
  bool paywallShowComparisonMatrix;
  bool paywallAfterOnboarding;
  bool paywallAfterFirstExam;
  double taichiRevenueThresholdUsd;
  int taichiAdCountThreshold;

  /// Future mediation master switch — intentionally stays `false` until
  /// third-party mediation adapters are bundled in Gradle & AdMob Console.
  bool mediationEnabled;

  // Backward-compatible getters for older call sites / tests
  int get appOpenMinBgSeconds => appOpenResumeMinBgSeconds;
  int get appOpenCooldownSeconds => appOpenResumeCooldownSeconds;

  bool _fetchedFromRemote = false;
  bool get isRemoteSynced => _fetchedFromRemote;

  Map<String, Object> get defaultsMap => {
        kAdsMasterEnabled: adsMasterEnabled,
        kOnboardingBannerEnabled: onboardingBannerEnabled,
        kExamTopBannerEnabled: examTopBannerEnabled,
        kHomeTopCollapsibleEnabled: homeTopCollapsibleEnabled,
        kHomeLoadingGateMaxMs: homeLoadingGateMaxMs,
        kMrecHomeEnabled: mrecHomeEnabled,
        kMrecGuideEnabled: mrecGuideEnabled,
        kMrecMistakesEnabled: mrecMistakesEnabled,
        kMrecResultEnabled: mrecResultEnabled,
        kAppOpenEnabled: appOpenEnabled,
        kAppOpenMaxPerSession: appOpenMaxPerSession,
        kAppOpenSplashTimeoutMs: appOpenSplashTimeoutMs,
        kAppOpenResumeMinBgSeconds: appOpenResumeMinBgSeconds,
        kAppOpenResumeCooldownSeconds: appOpenResumeCooldownSeconds,
        kInterstitialEnabled: interstitialEnabled,
        kInterGlobalCooldownSeconds: interGlobalCooldownSeconds,
        kRewardedTempProEnabled: rewardedTempProEnabled,
        kRewardedTempProMinutes: rewardedTempProMinutes,
        kOfferOnPaywallClose: offerOnPaywallClose,
        kOfferOnPaywallCloseCooldownHours: offerOnPaywallCloseCooldownHours,
        kPaywallShowComparisonMatrix: paywallShowComparisonMatrix,
        kPaywallAfterOnboarding: paywallAfterOnboarding,
        kPaywallAfterFirstExam: paywallAfterFirstExam,
        kTaichiRevenueThresholdUsd: taichiRevenueThresholdUsd,
        kTaichiAdCountThreshold: taichiAdCountThreshold,
        kMediationEnabled: mediationEnabled,
      };

  String get bannerModeLabel {
    if (!adsMasterEnabled) return 'Kapalı';
    return homeTopCollapsibleEnabled
        ? 'Ana Sayfa Üst Collapsible + Öğretici Adaptive + MREC'
        : 'Öğretici Adaptive + MREC';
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
          minimumFetchInterval: kDebugMode
              ? const Duration(minutes: 1)
              : const Duration(hours: 6),
        ),
      );
      await rc.setDefaults(defaultsMap);
      await rc.fetchAndActivate();

      adsMasterEnabled = rc.getBool(kAdsMasterEnabled);
      onboardingBannerEnabled = rc.getBool(kOnboardingBannerEnabled);
      examTopBannerEnabled = rc.getBool(kExamTopBannerEnabled);
      homeTopCollapsibleEnabled = rc.getBool(kHomeTopCollapsibleEnabled);
      homeLoadingGateMaxMs =
          rc.getInt(kHomeLoadingGateMaxMs).clamp(1000, 6000);
      mrecHomeEnabled = rc.getBool(kMrecHomeEnabled);
      mrecGuideEnabled = rc.getBool(kMrecGuideEnabled);
      mrecMistakesEnabled = rc.getBool(kMrecMistakesEnabled);
      mrecResultEnabled = rc.getBool(kMrecResultEnabled);
      appOpenEnabled = rc.getBool(kAppOpenEnabled);
      appOpenMaxPerSession = rc.getInt(kAppOpenMaxPerSession).clamp(0, 5);
      appOpenSplashTimeoutMs =
          rc.getInt(kAppOpenSplashTimeoutMs).clamp(2000, 10000);
      appOpenResumeMinBgSeconds =
          rc.getInt(kAppOpenResumeMinBgSeconds).clamp(3, 300);
      appOpenResumeCooldownSeconds =
          rc.getInt(kAppOpenResumeCooldownSeconds).clamp(15, 3600);
      interstitialEnabled = rc.getBool(kInterstitialEnabled);
      interGlobalCooldownSeconds =
          rc.getInt(kInterGlobalCooldownSeconds).clamp(30, 600);
      rewardedTempProEnabled = rc.getBool(kRewardedTempProEnabled);
      rewardedTempProMinutes =
          rc.getInt(kRewardedTempProMinutes).clamp(5, 180);
      // Keep intrusive paywall exit-intent rewarded popup disabled even if
      // legacy Remote Config v1 had it enabled.
      offerOnPaywallClose = false;
      offerOnPaywallCloseCooldownHours =
          rc.getInt(kOfferOnPaywallCloseCooldownHours).clamp(1, 168);
      paywallShowComparisonMatrix = rc.getBool(kPaywallShowComparisonMatrix);
      // Respect user's explicit "Ücretsiz Başla" choice on Onboarding Step 4
      // (avoid legacy Remote Config v1 forcing a double paywall prompt).
      paywallAfterOnboarding = false;
      paywallAfterFirstExam = rc.getBool(kPaywallAfterFirstExam);

      final revThreshold = rc.getDouble(kTaichiRevenueThresholdUsd);
      if (revThreshold > 0) {
        taichiRevenueThresholdUsd = revThreshold;
      }
      final countThreshold = rc.getInt(kTaichiAdCountThreshold);
      if (countThreshold > 0) {
        taichiAdCountThreshold = countThreshold;
      }
      // Keep mediation strictly inactive in this build even if remote flag changes
      // until partner mediation adapters are explicitly bundled.
      mediationEnabled = false;

      _fetchedFromRemote = true;
      if (kDebugMode) {
        debugPrint('[REMOTE_CONFIG] Synced: topCollapsible=$homeTopCollapsibleEnabled, '
            'mrec=(home:$mrecHomeEnabled,guide:$mrecGuideEnabled,res:$mrecResultEnabled), '
            'appOpenMax=$appOpenMaxPerSession, interCooldown=${interGlobalCooldownSeconds}s, '
            'tempPro=${rewardedTempProMinutes}m, taichiRev=\$$taichiRevenueThresholdUsd');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[REMOTE_CONFIG] Using defaults: $e');
      }
    }
  }
}
