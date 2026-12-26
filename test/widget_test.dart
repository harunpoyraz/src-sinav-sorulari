import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:src_sinav_roas/data/question_repository.dart';
import 'package:src_sinav_roas/main.dart';
import 'package:src_sinav_roas/models/src_models.dart';
import 'package:src_sinav_roas/screens/exam_result_screen.dart';
import 'package:src_sinav_roas/screens/exam_screen.dart';
import 'package:src_sinav_roas/screens/paywall_sheet.dart';
import 'package:src_sinav_roas/screens/profile_tab.dart';
import 'package:src_sinav_roas/services/growth_services.dart';
import 'package:src_sinav_roas/services/remote_monetization_config.dart';
import 'package:src_sinav_roas/services/roas_services.dart';
import 'package:src_sinav_roas/state/app_controller.dart';

class _FakeReviewPromptService extends ReviewPromptService {
  _FakeReviewPromptService() : super(enablePlatformReview: false);
  int calls = 0;

  @override
  Future<bool> requestInAppReview() async {
    calls += 1;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Verified 700+ SRC 1-5 and Kurye question archive integrity and search',
      () async {
    final repo = QuestionRepository();
    await repo.loadAll();

    expect(repo.allQuestions.length, greaterThanOrEqualTo(700));
    expect(repo.allSummaries.length, equals(12));

    final seenIds = <String>{};
    for (final q in repo.allQuestions) {
      expect(seenIds.add(q.id), isTrue, reason: 'Duplicate id: ${q.id}');
      expect(q.options.length, equals(4), reason: 'Options != 4 on ${q.id}');
      expect(q.correctIndex, inInclusiveRange(0, 3),
          reason: 'Bad correctIndex on ${q.id}');
      expect(q.explanation.trim().length, greaterThanOrEqualTo(35));
    }

    for (final srcType in SrcType.values) {
      final pool = repo.questionsFor(srcType);
      expect(
        pool.length,
        greaterThanOrEqualTo(120),
        reason: '${srcType.code} has only ${pool.length} questions',
      );

      final exam = repo.buildOfficialExam(
        srcType: srcType,
        solvedIds: const {},
        mistakeIds: const {},
        count: 40,
        seed: 42,
      );
      expect(exam.length, equals(40));
      expect(exam.map((e) => e.id).toSet().length, equals(40));

      final quick = repo.buildQuickQuiz(
        srcType: srcType,
        solvedIds: const {},
        count: 10,
      );
      expect(quick.length, equals(10));

      final diag = repo.buildDiagnosticQuiz(srcType, count: 5);
      expect(diag.length, equals(5));
    }

    // Verify full-text search across archive
    final adrSearch = repo.searchQuestions('1203');
    expect(adrSearch, isNotEmpty);
    final takografSearch = repo.searchQuestions('takograf');
    expect(takografSearch.length, greaterThanOrEqualTo(5));
    final guvenceSearch = repo.searchQuestions('güvence hesabı');
    expect(guvenceSearch, isNotEmpty);
    final transitSearch = repo.searchQuestions('144');
    expect(transitSearch, isNotEmpty);
    expect(repo.searchQuestions('yüksek hakem'), isNotEmpty);
    expect(repo.searchQuestions('6475'), isNotEmpty);
    expect(repo.searchQuestions('3000'), isNotEmpty);
    expect(repo.searchQuestions('26 rl'), isNotEmpty);
    expect(repo.searchQuestions('ambulift'), isNotEmpty);
  });

  testWidgets(
      'End-to-end onboarding, visual signs, dark mode, quick quiz and ROAS events',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final analytics = RoasAnalyticsService();
    final controller = AppController(
      repository: QuestionRepository(),
      analytics: analytics,
      ads: AdMonetizationService(analytics, adsEnabled: false),
      subscriptions: SubscriptionService(
        analytics,
        enablePlatformBilling: false,
      ),
    );

    await tester.runAsync(() => controller.initialize());

    await tester.pumpWidget(SrcSinavApp(controller: controller));
    await tester.pumpAndSettle();

    // Onboarding Step 1 shows all 6 SRC types
    expect(find.text('Hangi SRC Belgesine Hazırlanıyorsun?'), findsOneWidget);
    expect(find.text('SRC 1'), findsOneWidget);
    expect(find.text('SRC 4'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('SRC Kurye'), 250);
    expect(find.text('SRC 5'), findsOneWidget);
    expect(find.text('SRC Kurye'), findsOneWidget);

    // Complete onboarding into MainShell for SRC 5 (ADR)
    await tester.runAsync(
      () => controller.completeOnboarding(
        srcType: SrcType.src5,
        examDate: DateTime.now().add(const Duration(days: 14)),
        diagnosticCorrect: 4,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SRC e-Sınav Hazırlık'), findsOneWidget);
    expect(
      find.text('40 Soruluk Gerçek e-Sınavı Başlat (45 Dk)'),
      findsOneWidget,
    );
    expect(find.text('Hızlı Test'), findsOneWidget);

    // Toggle Dark Mode and verify no render crash
    await tester.runAsync(() => controller.toggleDarkMode());
    await tester.pumpAndSettle();
    expect(controller.isDarkMode, isTrue);

    // Verify daily free exam limit and that disabled AdMob emits ZERO fake ad_impression events
    expect(controller.ads.adsEnabled, isFalse);
    expect(controller.ads.isRewardedAdFeatureEnabled, isFalse);
    expect(controller.remainingFreeExamsToday, equals(2));
    await tester.runAsync(
      () => controller.recordExamStarted(ExamMode.officialSimulation),
    );
    expect(controller.remainingFreeExamsToday, equals(1));
    final rewardedUnlocked = await tester.runAsync(
      () => controller.unlockExtraExamViaRewardedAd(),
    );
    expect(rewardedUnlocked, isFalse);
    expect(controller.remainingFreeExamsToday, equals(1));
    await tester.runAsync(() => controller.triggerPostExamInterstitial());
    expect(
      analytics.recentLogs.any((e) => e.name == 'ad_impression'),
      isFalse,
    );

    // Verify IAP purchase flow unlocks Pro and logs TRY revenue for tROAS
    final flagship = controller.subscriptions
        .packagesForVariant(controller.abPaywallVariant)
        .firstWhere((p) => p.isRecommended);
    final outcome = await tester.runAsync(
      () => controller.purchasePro(
        package: flagship,
        triggerScreen: 'test_paywall',
      ),
    );
    expect(outcome!.success, isTrue);
    expect(controller.isPro, isTrue);
    expect(
      analytics.recentLogs.any(
        (e) =>
            e.name == 'in_app_purchase' &&
            e.params['product_id'] == flagship.id &&
            e.params['currency'] == 'TRY',
      ),
      isTrue,
    );
  });

  test(
      'Release-mode hardening blocks simulator IAP fallback and debug PRO overrides',
      () async {
    SharedPreferences.setMockInitialValues({});
    final analytics = RoasAnalyticsService();
    final subscriptions = SubscriptionService(
      analytics,
      allowSimulatorFallback: false,
      enablePlatformBilling: false,
    );
    final controller = AppController(
      repository: QuestionRepository(),
      analytics: analytics,
      ads: AdMonetizationService(analytics, adsEnabled: false),
      subscriptions: subscriptions,
      allowDebugOverrides: false,
    );

    await controller.initialize();

    expect(subscriptions.isSimulatorFallbackEnabled, isFalse);
    expect(controller.isDebugOverridesEnabled, isFalse);

    // 1) setDebugPro and toggleDebugAbVariant must be strict no-ops in release
    final initialVariant = controller.abPaywallVariant;
    await controller.setDebugPro(true);
    await controller.toggleDebugAbVariant();
    expect(controller.isPro, isFalse);
    expect(controller.abPaywallVariant, equals(initialVariant));

    // 2) Purchasing without a live store product must fail without granting PRO
    //    or logging fake in_app_purchase revenue
    final pkg = subscriptions
        .packagesForVariant(controller.abPaywallVariant)
        .firstWhere((p) => p.isRecommended);
    final outcome = await controller.purchasePro(
      package: pkg,
      triggerScreen: 'release_test_paywall',
    );
    expect(outcome.success, isFalse);
    expect(controller.isPro, isFalse);
    expect(
      analytics.recentLogs.where((e) => e.name == 'in_app_purchase'),
      isEmpty,
    );
  });

  testWidgets(
      'Release-mode ProfileTab hides Test Pro panel and Paywall blocks free unlock',
      (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final analytics = RoasAnalyticsService();
    final subscriptions = SubscriptionService(
      analytics,
      allowSimulatorFallback: false,
      enablePlatformBilling: false,
    );
    final controller = AppController(
      repository: QuestionRepository(),
      analytics: analytics,
      ads: AdMonetizationService(analytics, adsEnabled: false),
      subscriptions: subscriptions,
      allowDebugOverrides: false,
    );

    await tester.runAsync(() => controller.initialize());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfileTab(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Scroll to the bottom of ProfileTab
    await tester.scrollUntilVisible(
      find.text('Resmi Kurum Feragatnamesi'),
      300,
    );
    expect(find.text('Resmi Kurum Feragatnamesi'), findsOneWidget);

    // Developer ROAS panel & Test PRO button must NOT exist in release mode
    expect(find.text('ROAS & tROAS Analitik Kontrol Paneli'), findsNothing);
    expect(find.text('Test: Pro Aktif Et'), findsNothing);

    // Open PaywallSheet from ProfileTab's "Paketleri İncele" CTA
    await tester.drag(find.byType(ListView), const Offset(0, 800));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paketleri İncele'));
    await tester.pumpAndSettle();

    expect(find.byType(PaywallSheet), findsOneWidget);
    expect(
      find.textContaining('Ödemeler Google Play Faturalandırma güvencesiyle'),
      findsOneWidget,
    );
    expect(find.textContaining('Debug test modu'), findsNothing);
    expect(find.textContaining('1 Kısa Video İzle'), findsNothing);

    // Attempting purchase without live store must NOT unlock PRO
    final pkg = subscriptions
        .packagesForVariant(controller.abPaywallVariant)
        .firstWhere((p) => p.isRecommended);
    final buyLabel = '${pkg.title} Al · ${pkg.formattedPrice}';
    await tester.scrollUntilVisible(
      find.text(buyLabel),
      200,
      scrollable: find.descendant(
        of: find.byType(PaywallSheet),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.text(buyLabel));
    await tester.pumpAndSettle();

    expect(controller.isPro, isFalse);
    expect(
      analytics.recentLogs.where((e) => e.name == 'in_app_purchase'),
      isEmpty,
    );
  });

  test(
      'Startup entitlement sync revokes expired weekly PRO, restores active PRO, and preserves offline cache',
      () async {
    // 1) Canceled/expired src_weekly_pro -> Play Store returns empty active set -> PRO revoked
    SharedPreferences.setMockInitialValues({
      'is_pro': true,
      'pro_package_id': SubscriptionService.skuWeeklyPro,
    });
    final analytics1 = RoasAnalyticsService();
    final controller1 = AppController(
      repository: QuestionRepository(),
      analytics: analytics1,
      ads: AdMonetizationService(analytics1, adsEnabled: false, enablePlatformSdk: false),
      subscriptions: SubscriptionService(
        analytics1,
        allowSimulatorFallback: false,
        enablePlatformBilling: false,
        activeEntitlementFetcher: () async => <String>{},
      ),
      allowDebugOverrides: false,
    );
    await controller1.initialize();
    expect(controller1.isPro, isFalse);
    expect(controller1.proPackageId, isNull);

    // 2) Reinstalled app with active weekly subscription on Play Store -> PRO auto-restored
    SharedPreferences.setMockInitialValues({'is_pro': false});
    final analytics2 = RoasAnalyticsService();
    final controller2 = AppController(
      repository: QuestionRepository(),
      analytics: analytics2,
      ads: AdMonetizationService(analytics2, adsEnabled: false, enablePlatformSdk: false),
      subscriptions: SubscriptionService(
        analytics2,
        allowSimulatorFallback: false,
        enablePlatformBilling: false,
        activeEntitlementFetcher: () async => {
          SubscriptionService.skuWeeklyPro,
        },
      ),
      allowDebugOverrides: false,
    );
    await controller2.initialize();
    expect(controller2.isPro, isTrue);
    expect(controller2.proPackageId, equals(SubscriptionService.skuWeeklyPro));

    // 3) Offline / Play Store transient query error (null) -> cached PRO remains intact
    SharedPreferences.setMockInitialValues({
      'is_pro': true,
      'pro_package_id': SubscriptionService.skuAllLifetime249,
    });
    final analytics3 = RoasAnalyticsService();
    final controller3 = AppController(
      repository: QuestionRepository(),
      analytics: analytics3,
      ads: AdMonetizationService(analytics3, adsEnabled: false, enablePlatformSdk: false),
      subscriptions: SubscriptionService(
        analytics3,
        allowSimulatorFallback: false,
        enablePlatformBilling: false,
        activeEntitlementFetcher: () async => null,
      ),
      allowDebugOverrides: false,
    );
    await controller3.initialize();
    expect(controller3.isPro, isTrue);
    expect(
      controller3.proPackageId,
      equals(SubscriptionService.skuAllLifetime249),
    );

    // 4) Reviewer PRO session stays intact across app restart even when Play Store returns empty
    SharedPreferences.setMockInitialValues({
      'is_pro': true,
      'pro_package_id': AppController.reviewerAccessPackageId,
    });
    final analytics4 = RoasAnalyticsService();
    final controller4 = AppController(
      repository: QuestionRepository(),
      analytics: analytics4,
      ads: AdMonetizationService(analytics4, adsEnabled: false, enablePlatformSdk: false),
      subscriptions: SubscriptionService(
        analytics4,
        allowSimulatorFallback: false,
        enablePlatformBilling: false,
        activeEntitlementFetcher: () async => <String>{},
      ),
      allowDebugOverrides: false,
    );
    await controller4.initialize();
    expect(controller4.isPro, isTrue);
    expect(controller4.isReviewerProSession, isTrue);
  });

  testWidgets(
      'Google Play reviewer access code unlocks PRO without fake revenue in release mode',
      (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final analytics = RoasAnalyticsService();
    final controller = AppController(
      repository: QuestionRepository(),
      analytics: analytics,
      ads: AdMonetizationService(analytics, adsEnabled: false, enablePlatformSdk: false),
      subscriptions: SubscriptionService(
        analytics,
        allowSimulatorFallback: false,
        enablePlatformBilling: false,
      ),
      allowDebugOverrides: false,
    );

    await tester.runAsync(() => controller.initialize());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfileTab(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap the "Erişim Kodu" row to open reviewer access dialog
    await tester.scrollUntilVisible(
      find.text('Erişim Kodu'),
      200,
    );
    await tester.ensureVisible(find.text('Erişim Kodu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Erişim Kodu'));
    await tester.pumpAndSettle();

    expect(find.text('İnceleme Erişimi / Reviewer Access'), findsOneWidget);

    // Wrong code must NOT unlock PRO
    await tester.enterText(find.byType(TextField), 'WRONG-CODE');
    await tester.tap(find.text('Doğrula'));
    await tester.pumpAndSettle();
    expect(controller.isPro, isFalse);
    expect(find.text('Geçersiz kod / Invalid code'), findsOneWidget);

    // Valid reviewer code unlocks PRO and logs ZERO in_app_purchase events
    await tester.enterText(find.byType(TextField), 'SRC-REV-2027-8492');
    await tester.tap(find.text('Doğrula'));
    await tester.pumpAndSettle();

    expect(controller.isPro, isTrue);
    expect(controller.isReviewerProSession, isTrue);
    expect(
      analytics.recentLogs.where((e) => e.name == 'in_app_purchase'),
      isEmpty,
    );

    // Tapping "Erişim Kodu" again allows cleanly closing reviewer session
    await tester.tap(find.text('Erişim Kodu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oturumu Kapat'));
    await tester.pumpAndSettle();
    expect(controller.isPro, isFalse);
    expect(controller.isReviewerProSession, isFalse);
  });

  test('RemoteMonetizationConfig defaults and Taichi cumulative tROAS milestones',
      () {
    final config = RemoteMonetizationConfig();
    expect(config.rewardedTempProMinutes, equals(10));
    expect(config.homeBannerMode, equals(1));
    expect(config.taichiRevenueThresholdUsd, equals(0.05));
    expect(config.taichiAdCountThreshold, equals(10));

    final analytics = RoasAnalyticsService();
    var taichiCallbacks = 0;
    final ads = AdMonetizationService(
      analytics,
      config: config,
      adsEnabled: true,
      enablePlatformSdk: false,
      onTaichiStateChanged: () => taichiCallbacks += 1,
    );

    // Fire 10 impressions of $0.006 USD each:
    // #9 crosses $0.05 USD threshold ($0.054) -> troas_ad_rev_milestone + bucket reset
    // #10 crosses 10-ad count threshold -> troas_ad_count_milestone
    for (var i = 0; i < 10; i++) {
      ads.recordInlinePaidImpression(
        adFormat: 'native_compact',
        placement: 'home_inline',
        value: 0.006,
        currencyCode: 'USD',
      );
    }

    expect(taichiCallbacks, equals(10));
    expect(analytics.taichiAdImpressionCount, equals(10));
    expect(analytics.taichiAccumulatedRevenueUsd, closeTo(0.006, 0.0001));
    expect(
      analytics.recentLogs.where((e) => e.name == 'ad_impression').length,
      equals(10),
    );
    expect(
      analytics.recentLogs.where((e) => e.name == 'ad_impr_home_inline').length,
      equals(10),
    );
    final revMilestones = analytics.recentLogs
        .where((e) => e.name == 'troas_ad_rev_milestone')
        .toList();
    expect(revMilestones.length, equals(1));
    expect(revMilestones.first.params['currency'], equals('USD'));
    expect(
      (revMilestones.first.params['value'] as num).toDouble(),
      closeTo(0.054, 0.0001),
    );
    expect(
      analytics.recentLogs
          .where((e) => e.name == 'troas_ad_count_milestone')
          .length,
      equals(1),
    );

    // Double-counting guard: canonical `ad_impression` must NEVER be manually
    // dispatched to Firebase (AdMob <-> Firebase SDK auto-collects it).
    expect(
      RoasAnalyticsService.shouldDispatchEventToFirebase('ad_impression'),
      isFalse,
    );
    expect(
      RoasAnalyticsService.shouldDispatchEventToFirebase(
        'troas_ad_rev_milestone',
      ),
      isTrue,
    );
    expect(
      RoasAnalyticsService.shouldDispatchEventToFirebase('ad_impr_home_inline'),
      isTrue,
    );
    expect(
      RoasAnalyticsService.shouldDispatchEventToFirebase('in_app_purchase'),
      isTrue,
    );
  });

  test('Taichi revenue milestone works natively for TRY & EUR AdMob accounts',
      () {
    final config = RemoteMonetizationConfig();
    final analytics = RoasAnalyticsService();
    final ads = AdMonetizationService(
      analytics,
      config: config,
      adsEnabled: true,
      enablePlatformSdk: false,
    );

    // Simulate a Turkish AdMob account returning ILRD revenue in TRY:
    // 9 x ₺0.22 = ₺1.98 TRY (~$0.05148 USD >= $0.05 threshold) -> fires TRY milestone
    for (var i = 0; i < 9; i++) {
      ads.recordInlinePaidImpression(
        adFormat: 'rewarded',
        placement: 'home_temp_pro_strip',
        value: 0.22,
        currencyCode: 'TRY',
      );
    }

    final tryMilestones = analytics.recentLogs
        .where((e) => e.name == 'troas_ad_rev_milestone')
        .toList();
    expect(tryMilestones.length, equals(1));
    expect(tryMilestones.first.params['currency'], equals('TRY'));
    expect(
      (tryMilestones.first.params['value'] as num).toDouble(),
      closeTo(1.98, 0.001),
    );
    expect(analytics.taichiAccumulatedRevenueNative, equals(0.0));
    expect(analytics.taichiAccumulatedRevenueUsd, equals(0.0));

    // Also verify EUR accounts trigger cleanly in EUR
    for (var i = 0; i < 5; i++) {
      ads.recordInlinePaidImpression(
        adFormat: 'banner',
        placement: 'main_shell_bottom',
        value: 0.01,
        currencyCode: 'EUR',
      );
    }
    final allMilestones = analytics.recentLogs
        .where((e) => e.name == 'troas_ad_rev_milestone')
        .toList();
    expect(allMilestones.length, equals(2));
    expect(allMilestones.first.params['currency'], equals('EUR'));
    expect(
      (allMilestones.first.params['value'] as num).toDouble(),
      closeTo(0.05, 0.001),
    );
  });

  test(
      '10-minute Temporary Rewarded PRO unlocks unlimited access, pushes interstitial cooldown, and handles expiry',
      () async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final config = RemoteMonetizationConfig();
    final analytics = RoasAnalyticsService();
    final ads = AdMonetizationService(
      analytics,
      config: config,
      adsEnabled: true,
      enablePlatformSdk: false,
      debugRewardedOverride: (_) async => true,
    );
    final controller = AppController(
      repository: QuestionRepository(),
      analytics: analytics,
      ads: ads,
      subscriptions: SubscriptionService(
        analytics,
        allowSimulatorFallback: false,
        enablePlatformBilling: false,
      ),
      remoteConfig: config,
    );
    await controller.initialize();

    expect(controller.isPro, isFalse);
    expect(controller.hasPermanentPro, isFalse);
    expect(controller.isTempProActive, isFalse);
    expect(controller.remainingFreeExamsToday, equals(2));
    expect(controller.ads.isTempProRewardFeatureEnabled, isTrue);

    final unlocked = await controller.activateTempProViaRewardedAd(
      placement: 'home_temp_pro_strip',
    );
    expect(unlocked, isTrue);
    expect(controller.isPro, isTrue);
    expect(controller.isTempProActive, isTrue);
    expect(controller.hasPermanentPro, isFalse);
    expect(controller.remainingFreeExamsToday, equals(999));
    expect(
      controller.tempProRemaining.inSeconds,
      inInclusiveRange(9 * 60 + 50, 10 * 60),
    );
    expect(
      analytics.recentLogs.any(
        (e) =>
            e.name == 'temp_pro_unlocked' &&
            e.params['duration_minutes'] == 10,
      ),
      isTrue,
    );

    // Anti-collision: interstitial must stay blocked for 90s even if isPro=false
    expect(
      ads.canShowPostExamInterstitial(isPro: false),
      isFalse,
    );

    // Verify expiration schedules the "Time's Up" prompt cleanly
    await controller.grantTempProDuration(
      const Duration(milliseconds: 50),
      sourcePlacement: 'test_expiry',
    );
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(controller.isTempProActive, isFalse);
    expect(controller.isPro, isFalse);
    expect(controller.shouldShowTempProExpiredPrompt, isTrue);
    await controller.markTempProExpiredNotified();
    expect(controller.shouldShowTempProExpiredPrompt, isFalse);
    controller.dispose();
  });

  test('Active exam blocks App Open ad and collapsible cadence respects config',
      () async {
    final config = RemoteMonetizationConfig();
    final analytics = RoasAnalyticsService();
    final ads = AdMonetizationService(
      analytics,
      config: config,
      adsEnabled: true,
      enablePlatformSdk: false,
    );

    // Banner mode 1 = standard adaptive (never collapsible)
    expect(ads.shouldUseCollapsibleBanner(), isFalse);
    expect(ads.shouldUseCollapsibleBanner(), isFalse);

    // Banner mode 2 = collapsible every N requests
    config.homeBannerMode = 2;
    config.collapsibleBannerEveryN = 2;
    expect(ads.shouldUseCollapsibleBanner(), isTrue);
    expect(ads.shouldUseCollapsibleBanner(), isFalse);
    expect(ads.shouldUseCollapsibleBanner(), isTrue);
    expect(ads.shouldUseCollapsibleBanner(), isFalse);

    // Active exam strictly blocks App Open Ad AND hides main shell banner
    // (prevents AdMob obscured-ad background refresh policy violations)
    expect(ads.canShowMainBanner, isTrue);
    ads.setInActiveExam(true);
    expect(ads.canShowMainBanner, isFalse);
    ads.onAppBackgrounded();
    final shownDuringExam = await ads.onAppResumed(isPro: false);
    expect(shownDuringExam, isFalse);
    ads.setInActiveExam(false);
    expect(ads.canShowMainBanner, isTrue);

    // No-fill review safety: without a loaded RewardedAd, rewarded CTAs stay hidden
    expect(ads.isRewardedAdReady, isFalse);
    expect(ads.isRewardedAdFeatureEnabled, isFalse);
    expect(ads.isTempProRewardFeatureEnabled, isFalse);
  });

  testWidgets(
      'Paywall comparison matrix and 10-min Exit-Intent Rewarded PRO downsell work end-to-end',
      (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final config = RemoteMonetizationConfig();
    final analytics = RoasAnalyticsService();
    final ads = AdMonetizationService(
      analytics,
      config: config,
      adsEnabled: true,
      enablePlatformSdk: false,
      debugRewardedOverride: (_) async => true,
    );
    final controller = AppController(
      repository: QuestionRepository(),
      analytics: analytics,
      ads: ads,
      subscriptions: SubscriptionService(
        analytics,
        allowSimulatorFallback: false,
        enablePlatformBilling: false,
      ),
      remoteConfig: config,
    );
    await tester.runAsync(() => controller.initialize());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () => PaywallSheet.show(
                  ctx,
                  controller: controller,
                  triggerScreen: 'test_exit_offer',
                ),
                child: const Text('Open Paywall'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open Paywall'));
    await tester.pumpAndSettle();

    // Comparison matrix renders PRO vs ÜCRETSİZ columns
    expect(find.byType(PaywallSheet), findsOneWidget);
    expect(find.text('ÖZELLİKLER'), findsOneWidget);
    expect(find.text('PRO'), findsOneWidget);
    expect(find.text('ÜCRETSİZ'), findsOneWidget);
    expect(find.text('Tamamen Reklamsız Deneyim'), findsOneWidget);

    // Closing paywall triggers the 10-min Exit-Intent Rewarded PRO dialog
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    expect(find.text('10 Dakika Reklamsız PRO Dene!'), findsOneWidget);
    expect(find.text('1 Video İzle → 10 Dk PRO Aç'), findsOneWidget);

    // Accepting the offer grants 10-min Temp PRO & shows celebration dialog
    await tester.tap(find.text('1 Video İzle → 10 Dk PRO Aç'));
    await tester.pumpAndSettle();

    expect(find.text('Tebrikler! 10 Dk PRO Aktif'), findsOneWidget);
    expect(controller.isPro, isTrue);
    expect(controller.isTempProActive, isTrue);
    expect(controller.hasPermanentPro, isFalse);
    // 24h cooldown prevents spamming exit-intent offer again
    expect(controller.canShowPaywallExitOffer, isFalse);

    await tester.tap(find.text('Çalışmaya Başla'));
    await tester.pumpAndSettle();
    controller.dispose();
  });

  testWidgets(
      'Post-onboarding auto-Paywall opens once on MainShell via Remote Config',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final config = RemoteMonetizationConfig();
    expect(config.paywallAfterOnboarding, isTrue);

    final analytics = RoasAnalyticsService();
    final controller = AppController(
      repository: QuestionRepository(),
      analytics: analytics,
      ads: AdMonetizationService(
        analytics,
        config: config,
        adsEnabled: false,
        enablePlatformSdk: false,
      ),
      subscriptions: SubscriptionService(
        analytics,
        allowSimulatorFallback: false,
        enablePlatformBilling: false,
      ),
      remoteConfig: config,
      reviewService: ReviewPromptService(enablePlatformReview: false),
      reminderService: StudyReminderService(enablePlatformNotifications: false),
    );
    await tester.runAsync(() => controller.initialize());

    await tester.pumpWidget(SrcSinavApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.runAsync(
      () => controller.completeOnboarding(
        srcType: SrcType.src4,
        examDate: DateTime.now().add(const Duration(days: 10)),
        diagnosticCorrect: 3,
        requestPostOnboardingPaywall: true,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(find.byType(PaywallSheet), findsOneWidget);
    expect(
      analytics.recentLogs.any(
        (e) =>
            e.name == 'paywall_viewed' &&
            e.params['trigger_screen'] == 'onboarding_auto_paywall',
      ),
      isTrue,
    );
    expect(controller.consumePendingOnboardingPaywall(), isFalse);
    controller.dispose();
  });

  test(
      'In-App Review triggers only on passing exam (>=60) and enforces 60-day cooldown',
      () async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final analytics = RoasAnalyticsService();
    final fakeReview = _FakeReviewPromptService();
    final controller = AppController(
      repository: QuestionRepository(),
      analytics: analytics,
      ads: AdMonetizationService(
        analytics,
        adsEnabled: false,
        enablePlatformSdk: false,
      ),
      subscriptions: SubscriptionService(
        analytics,
        allowSimulatorFallback: false,
        enablePlatformBilling: false,
      ),
      reviewService: fakeReview,
      reminderService: StudyReminderService(enablePlatformNotifications: false),
    );
    await controller.initialize();

    final failedExam = ExamResult(
      id: 'fail-1',
      timestampIso: DateTime.now().toIso8601String(),
      srcTypeKey: SrcType.src4.key,
      mode: ExamMode.officialSimulation.name,
      totalQuestions: 40,
      correctCount: 22,
      wrongQuestionIds: const ['q1', 'q2'],
      durationSeconds: 600,
    );
    expect(failedExam.passed, isFalse);
    expect(controller.shouldRequestInAppReview(failedExam), isFalse);
    expect(await controller.maybeRequestInAppReview(failedExam), isFalse);
    expect(fakeReview.calls, equals(0));

    final passedExam = ExamResult(
      id: 'pass-1',
      timestampIso: DateTime.now().toIso8601String(),
      srcTypeKey: SrcType.src4.key,
      mode: ExamMode.officialSimulation.name,
      totalQuestions: 40,
      correctCount: 30,
      wrongQuestionIds: const ['q1'],
      durationSeconds: 600,
    );
    expect(passedExam.passed, isTrue);
    expect(controller.shouldRequestInAppReview(passedExam), isTrue);
    expect(await controller.maybeRequestInAppReview(passedExam), isTrue);
    expect(fakeReview.calls, equals(1));
    expect(
      analytics.recentLogs.any((e) => e.name == 'in_app_review_requested'),
      isTrue,
    );

    // 60-day cooldown blocks immediate repeat
    expect(controller.shouldRequestInAppReview(passedExam), isFalse);
    expect(await controller.maybeRequestInAppReview(passedExam), isFalse);
    expect(fakeReview.calls, equals(1));
    controller.dispose();
  });

  test(
      'Daily exam-countdown study reminder planner generates accurate 7-day Turkish copy and toggles cleanly',
      () async {
    final plan = StudyReminderService.buildSchedulePlan(
      srcType: SrcType.src4,
      examDate: DateTime(2027, 1, 5),
      now: DateTime(2027, 1, 1, 14, 30),
      days: 7,
    );
    expect(plan.length, equals(7));
    expect(plan.first.scheduledLocalTime, equals(DateTime(2027, 1, 1, 20, 0)));
    expect(plan.first.daysLeft, equals(4));
    expect(plan.first.title, equals('SRC 4 Sınavına 4 Gün Kaldı!'));
    expect(plan[3].daysLeft, equals(1));
    expect(plan[3].title, equals('Yarın SRC 4 Sınavın Var — Son Tekrar!'));
    expect(plan[4].daysLeft, equals(0));
    expect(plan[4].title, equals('SRC 4 e-Sınav Hazırlık Zamanı!'));

    // After 20:00 cutoff, first scheduled reminder rolls to tomorrow at 20:00
    final latePlan = StudyReminderService.buildSchedulePlan(
      srcType: SrcType.src5,
      examDate: DateTime(2027, 1, 5),
      now: DateTime(2027, 1, 1, 21, 15),
      days: 3,
    );
    expect(
      latePlan.first.scheduledLocalTime,
      equals(DateTime(2027, 1, 2, 20, 0)),
    );
    expect(latePlan.first.title, equals('SRC 5 Sınavına 3 Gün Kaldı!'));

    // Verify controller toggle persists & logs analytics event
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final analytics = RoasAnalyticsService();
    final controller = AppController(
      repository: QuestionRepository(),
      analytics: analytics,
      ads: AdMonetizationService(
        analytics,
        adsEnabled: false,
        enablePlatformSdk: false,
      ),
      subscriptions: SubscriptionService(
        analytics,
        allowSimulatorFallback: false,
        enablePlatformBilling: false,
      ),
      reviewService: ReviewPromptService(enablePlatformReview: false),
      reminderService: StudyReminderService(enablePlatformNotifications: false),
    );
    await controller.initialize();
    expect(controller.dailyRemindersEnabled, isTrue);
    await controller.setDailyRemindersEnabled(false);
    expect(controller.dailyRemindersEnabled, isFalse);
    expect(
      analytics.recentLogs.any(
        (e) =>
            e.name == 'study_reminder_toggled' && e.params['enabled'] == false,
      ),
      isTrue,
    );
    controller.dispose();
  });

  test('Question option shuffling preserves exact answer and balances A/B/C/D',
      () async {
    final repo = QuestionRepository();
    await repo.loadAll();

    final rng = Random(2026);
    final counts = [0, 0, 0, 0];
    for (final q in repo.allQuestions) {
      final originalCorrectText = q.options[q.correctIndex];
      final shuffled = q.withShuffledOptions(rng);

      expect(shuffled.id, equals(q.id));
      expect(shuffled.options.length, equals(4));
      expect(shuffled.options.toSet(), equals(q.options.toSet()));
      expect(shuffled.options[shuffled.correctIndex], equals(originalCorrectText));
      counts[shuffled.correctIndex] += 1;
    }

    // Across 700 questions, each of A/B/C/D should fall roughly around 25% (175)
    for (final c in counts) {
      expect(c, inInclusiveRange(130, 225));
    }
  });

  testWidgets(
      'ExamScreen shuffles options and grades exact answer text into ExamResultScreen',
      (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final analytics = RoasAnalyticsService();
    final repo = QuestionRepository();
    final controller = AppController(
      repository: repo,
      analytics: analytics,
      ads: AdMonetizationService(
        analytics,
        adsEnabled: false,
        enablePlatformSdk: false,
      ),
      subscriptions: SubscriptionService(
        analytics,
        allowSimulatorFallback: false,
        enablePlatformBilling: false,
      ),
      reviewService: ReviewPromptService(enablePlatformReview: false),
      reminderService: StudyReminderService(enablePlatformNotifications: false),
    );
    await tester.runAsync(() => controller.initialize());

    final sampleQuestion = repo.allQuestions.first;
    final expectedCorrectText = sampleQuestion.options[sampleQuestion.correctIndex];

    await tester.pumpWidget(
      MaterialApp(
        home: ExamScreen(
          controller: controller,
          title: 'Karışık Şık Testi',
          mode: ExamMode.topicPractice,
          questions: [sampleQuestion],
          instantFeedback: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap the exact correct answer text regardless of which A/B/C/D slot it moved to
    await tester.scrollUntilVisible(find.text(expectedCorrectText), 200);
    await tester.tap(find.text(expectedCorrectText));
    await tester.pumpAndSettle();

    expect(find.text('Doğru! Çözüm Açıklaması'), findsOneWidget);

    // Finish exam and verify 100/100 score carries into ExamResultScreen
    await tester.tap(find.text('Sınavı Bitir ve Puanı Gör'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Sınavı Bitir'));
    await tester.pumpAndSettle();

    expect(find.byType(ExamResultScreen), findsOneWidget);
    expect(find.text('100,0'), findsOneWidget);

    // Let ExamResultScreen's post-frame 1s in-app review timer settle cleanly
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    controller.dispose();
  });
}
