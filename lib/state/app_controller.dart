import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/question_repository.dart';
import '../models/src_models.dart';
import '../services/growth_services.dart';
import '../services/remote_monetization_config.dart';
import '../services/roas_services.dart';

class AppController extends ChangeNotifier {
  AppController({
    required this.repository,
    required this.analytics,
    required this.ads,
    required this.subscriptions,
    RemoteMonetizationConfig? remoteConfig,
    ReviewPromptService? reviewService,
    StudyReminderService? reminderService,
    bool? allowDebugOverrides,
  })  : remoteConfig = remoteConfig ?? ads.config,
        reviewService = reviewService ?? ReviewPromptService(),
        reminderService = reminderService ?? StudyReminderService(),
        _allowDebugOverrides = allowDebugOverrides ?? kDebugMode;

  final QuestionRepository repository;
  final RoasAnalyticsService analytics;
  final AdMonetizationService ads;
  final SubscriptionService subscriptions;
  final RemoteMonetizationConfig remoteConfig;
  final ReviewPromptService reviewService;
  final StudyReminderService reminderService;
  final bool _allowDebugOverrides;

  bool get isDebugOverridesEnabled => kDebugMode && _allowDebugOverrides;

  static const int freeDailyExamLimit = 2;

  /// Dedicated package marker for Google Play App Access reviewer sessions.
  /// Never logs fake `in_app_purchase` revenue to Firebase / Google Ads tROAS.
  static const String reviewerAccessPackageId = 'google_play_reviewer_access';
  static const String _reviewerAccessCode = String.fromEnvironment(
    'REVIEWER_ACCESS_CODE',
    defaultValue: 'SRC-REV-2027-8492',
  );

  static const _kOnboardingDone = 'onboarding_done';
  static const _kSelectedSrc = 'selected_src';
  static const _kExamDateIso = 'exam_date_iso';
  static const _kIsPro = 'is_pro';
  static const _kProPackageId = 'pro_package_id';
  static const _kDailyDate = 'daily_date';
  static const _kDailyUsed = 'daily_used';
  static const _kExtraUnlocks = 'extra_unlocks';
  static const _kSolvedIds = 'solved_ids';
  static const _kMistakeIds = 'mistake_ids';
  static const _kFavoriteIds = 'favorite_ids';
  static const _kReportedIds = 'reported_ids';
  static const _kExamHistory = 'exam_history';
  static const _kAbVariant = 'ab_paywall_variant';
  static const _kEventLogs = 'roas_event_logs';
  static const _kDarkMode = 'dark_mode';
  static const _kFontScale = 'font_scale';
  static const _kStreakCount = 'streak_count';
  static const _kLastStudyDate = 'last_study_date';
  static const _kTempProUntilMs = 'temp_pro_until_ms';
  static const _kTempProExpiredNotified = 'temp_pro_expired_notified';
  static const _kLastPaywallExitOfferMs = 'last_paywall_exit_offer_ms';
  static const _kFirstExamPaywallShown = 'first_exam_paywall_shown';
  static const _kTaichiRevUsd = 'taichi_accumulated_rev_usd';
  static const _kTaichiRevNative = 'taichi_accumulated_rev_native';
  static const _kTaichiCurrency = 'taichi_currency_code';
  static const _kTaichiAdCount = 'taichi_ad_count';
  static const _kDailyRemindersEnabled = 'daily_reminders_enabled';
  static const _kInAppReviewRequestedAtMs = 'in_app_review_requested_at_ms';
  static const _kInAppReviewCount = 'in_app_review_count';
  static const _kAppLaunchCount = 'app_launch_count';

  SharedPreferences? _prefs;
  bool _initialized = false;
  int _appLaunchCount = 1;
  bool _hasCompletedOnboarding = false;
  bool _pendingOnboardingPaywall = false;
  bool _pendingReminderPermissionPrompt = false;
  bool _dailyRemindersEnabled = true;
  DateTime? _lastInAppReviewAt;
  int _inAppReviewCount = 0;
  SrcType _selectedSrcType = SrcType.src4;
  DateTime _examDate = DateTime.now().add(const Duration(days: 14));
  bool _isPro = false;
  String? _proPackageId;
  DateTime? _tempProUntil;
  bool _tempProExpiredNotified = true;
  DateTime? _lastPaywallExitOfferAt;
  bool _firstExamPaywallShown = false;
  Timer? _tempProExpiryTimer;

  String _dailyDateKey = '';
  int _dailyExamsUsed = 0;
  int _extraUnlockedExams = 0;
  String _abPaywallVariant = 'A';
  bool _isDarkMode = false;
  double _fontScale = 1.0;
  int _studyStreakDays = 1;
  String _lastStudyDateKey = '';

  final Set<String> _solvedCorrectIds = {};
  final Set<String> _mistakeIds = {};
  final Set<String> _favoriteIds = {};
  final Set<String> _reportedQuestionIds = {};
  final List<ExamResult> _examHistory = [];

  bool get isInitialized => _initialized;
  int get appLaunchCount => _appLaunchCount;
  bool get isFirstAppLaunch => _appLaunchCount <= 1;
  bool get hasCompletedOnboarding => _hasCompletedOnboarding;
  SrcType get selectedSrcType => _selectedSrcType;
  DateTime get examDate => _examDate;

  /// Permanent (purchased, restored, or reviewer) PRO entitlement.
  bool get hasPermanentPro => _isPro;

  /// Temporary ad-free & unlimited PRO unlocked via Rewarded Video (default 10 min).
  bool get isTempProActive =>
      !_isPro &&
      _tempProUntil != null &&
      DateTime.now().isBefore(_tempProUntil!);

  /// Effective PRO state across the entire app (permanent OR active temporary PRO).
  bool get isPro => _isPro || isTempProActive;

  Duration get tempProRemaining {
    if (!isTempProActive || _tempProUntil == null) return Duration.zero;
    final diff = _tempProUntil!.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  /// True once a rewarded Temp PRO pass has elapsed and the user hasn't yet seen
  /// the "Ücretsiz PRO Süren Doldu!" prompt (never interrupts an active exam).
  bool get shouldShowTempProExpiredPrompt =>
      !_isPro &&
      !ads.isInActiveExam &&
      _tempProUntil != null &&
      !DateTime.now().isBefore(_tempProUntil!) &&
      !_tempProExpiredNotified;

  /// Whether closing `PaywallSheet` should trigger the exit-intent Rewarded Temp PRO offer.
  bool get canShowPaywallExitOffer {
    if (isPro) return false;
    if (!ads.isTempProRewardFeatureEnabled) return false;
    if (!remoteConfig.offerOnPaywallClose) return false;
    if (_lastPaywallExitOfferAt == null) return true;
    final cooldown =
        Duration(hours: remoteConfig.offerOnPaywallCloseCooldownHours);
    return DateTime.now().difference(_lastPaywallExitOfferAt!) >= cooldown;
  }

  bool get isReviewerProSession => _proPackageId == reviewerAccessPackageId;
  String? get proPackageId => _proPackageId;
  String get abPaywallVariant => _abPaywallVariant;
  bool get isDarkMode => _isDarkMode;
  double get fontScale => _fontScale;
  int get studyStreakDays => _studyStreakDays;

  Set<String> get solvedCorrectIds => Set.unmodifiable(_solvedCorrectIds);
  Set<String> get mistakeIds => Set.unmodifiable(_mistakeIds);
  Set<String> get favoriteIds => Set.unmodifiable(_favoriteIds);
  Set<String> get reportedQuestionIds => Set.unmodifiable(_reportedQuestionIds);
  List<ExamResult> get examHistory => List.unmodifiable(_examHistory);

  int get daysUntilExam {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(_examDate.year, _examDate.month, _examDate.day);
    final diff = target.difference(today).inDays;
    return diff < 0 ? 0 : diff;
  }

  int get remainingFreeExamsToday {
    _syncDailyCounterIfNeeded();
    if (isPro) return 999;
    final totalAllowed = freeDailyExamLimit + _extraUnlockedExams;
    return max(0, totalAllowed - _dailyExamsUsed);
  }

  bool get canStartOfficialExam => isPro || remainingFreeExamsToday > 0;

  List<Question> get activeQuestions =>
      repository.questionsFor(_selectedSrcType);

  List<Question> get activeMistakeQuestions =>
      activeQuestions.where((q) => _mistakeIds.contains(q.id)).toList();

  List<Question> get activeFavoriteQuestions =>
      activeQuestions.where((q) => _favoriteIds.contains(q.id)).toList();

  /// Readiness score (0-100%) combining question-bank mastery and recent exam accuracy.
  int get readinessPercent {
    final totalPool = activeQuestions.length;
    if (totalPool == 0) return 0;

    final masteredCount = activeQuestions
        .where(
          (q) =>
              _solvedCorrectIds.contains(q.id) && !_mistakeIds.contains(q.id),
        )
        .length;
    final coverageScore =
        (masteredCount / min(totalPool, 100)).clamp(0.0, 1.0);

    final relevantExams = _examHistory
        .where((e) => e.srcTypeKey == _selectedSrcType.key)
        .take(5)
        .toList();
    if (relevantExams.isEmpty) {
      return (coverageScore * 100).round().clamp(0, 100);
    }

    final avgExam = relevantExams.map((e) => e.score).reduce((a, b) => a + b) /
        relevantExams.length;
    final blended = (coverageScore * 45) + ((avgExam / 100.0) * 55);
    return blended.round().clamp(0, 100);
  }

  Future<void> initialize() async {
    final initResults = await Future.wait([
      repository.loadAll(),
      SharedPreferences.getInstance(),
    ]);
    _prefs = initResults[1] as SharedPreferences;

    _hasCompletedOnboarding = _prefs!.getBool(_kOnboardingDone) ?? false;
    _appLaunchCount = (_prefs!.getInt(_kAppLaunchCount) ?? 0) + 1;
    await _prefs!.setInt(_kAppLaunchCount, _appLaunchCount);
    _selectedSrcType =
        SrcType.fromKey(_prefs!.getString(_kSelectedSrc) ?? SrcType.src4.key);

    final savedDate = _prefs!.getString(_kExamDateIso);
    if (savedDate != null) {
      _examDate = DateTime.tryParse(savedDate) ??
          DateTime.now().add(const Duration(days: 14));
    }

    _isPro = _prefs!.getBool(_kIsPro) ?? false;
    _proPackageId = _prefs!.getString(_kProPackageId);

    final tempUntilMs = _prefs!.getInt(_kTempProUntilMs);
    if (tempUntilMs != null && tempUntilMs > 0) {
      _tempProUntil = DateTime.fromMillisecondsSinceEpoch(tempUntilMs);
    }
    _tempProExpiredNotified =
        _prefs!.getBool(_kTempProExpiredNotified) ?? true;

    final lastExitOfferMs = _prefs!.getInt(_kLastPaywallExitOfferMs);
    if (lastExitOfferMs != null && lastExitOfferMs > 0) {
      _lastPaywallExitOfferAt =
          DateTime.fromMillisecondsSinceEpoch(lastExitOfferMs);
    }
    _firstExamPaywallShown =
        _prefs!.getBool(_kFirstExamPaywallShown) ?? false;
    _dailyRemindersEnabled =
        _prefs!.getBool(_kDailyRemindersEnabled) ?? true;
    final lastReviewMs = _prefs!.getInt(_kInAppReviewRequestedAtMs);
    if (lastReviewMs != null && lastReviewMs > 0) {
      _lastInAppReviewAt = DateTime.fromMillisecondsSinceEpoch(lastReviewMs);
    }
    _inAppReviewCount = _prefs!.getInt(_kInAppReviewCount) ?? 0;

    _isDarkMode = _prefs!.getBool(_kDarkMode) ?? false;
    _fontScale = (_prefs!.getDouble(_kFontScale) ?? 1.0).clamp(0.9, 1.3);
    _studyStreakDays = _prefs!.getInt(_kStreakCount) ?? 1;
    _lastStudyDateKey = _prefs!.getString(_kLastStudyDate) ?? _todayKey();

    _dailyDateKey = _prefs!.getString(_kDailyDate) ?? _todayKey();
    _dailyExamsUsed = _prefs!.getInt(_kDailyUsed) ?? 0;
    _extraUnlockedExams = _prefs!.getInt(_kExtraUnlocks) ?? 0;
    _syncDailyCounterIfNeeded();

    final savedVariant = _prefs!.getString(_kAbVariant);
    if (savedVariant == 'A' || savedVariant == 'B') {
      _abPaywallVariant = savedVariant!;
    } else {
      _abPaywallVariant = Random().nextBool() ? 'A' : 'B';
      await _prefs!.setString(_kAbVariant, _abPaywallVariant);
    }

    _solvedCorrectIds.addAll(_prefs!.getStringList(_kSolvedIds) ?? const []);
    _mistakeIds.addAll(_prefs!.getStringList(_kMistakeIds) ?? const []);
    _favoriteIds.addAll(_prefs!.getStringList(_kFavoriteIds) ?? const []);
    _reportedQuestionIds
        .addAll(_prefs!.getStringList(_kReportedIds) ?? const []);

    final historyRaw = _prefs!.getStringList(_kExamHistory) ?? const [];
    _examHistory
      ..clear()
      ..addAll(
        historyRaw.map(
          (item) => ExamResult.fromJson(
            jsonDecode(item) as Map<String, dynamic>,
          ),
        ),
      );

    final logRaw = _prefs!.getStringList(_kEventLogs) ?? const [];
    analytics.hydrateLogs(
      logRaw
          .map(
            (item) => RoasEventLog.fromJson(
              jsonDecode(item) as Map<String, dynamic>,
            ),
          )
          .toList(),
    );

    analytics.hydrateTaichiState(
      accumulatedRevenueUsd: _prefs!.getDouble(_kTaichiRevUsd) ?? 0.0,
      accumulatedRevenueNative: _prefs!.getDouble(_kTaichiRevNative),
      currencyCode: _prefs!.getString(_kTaichiCurrency),
      totalAdCount: _prefs!.getInt(_kTaichiAdCount) ?? 0,
    );
    ads.attachTaichiChangeListener(_persistTaichiAndLogs);
    ads.attachAvailabilityListener(notifyListeners);

    // Run RemoteConfig, Play/StoreKit Billing, and AdMob SDK + UMP + AppOpen/MREC
    // preloading IN PARALLEL so AppOpenAd.load() & MREC preload start immediately
    // on Splash instead of waiting 3-4 seconds behind network/IPC calls!
    await Future.wait([
      remoteConfig.initialize(),
      subscriptions.initialize(
        onEntitlementGranted: _handleEntitlementGranted,
        onEntitlementRevoked: _handleEntitlementRevoked,
        currentlyHasPro: _isPro,
        preserveReviewerSession: isReviewerProSession,
      ),
      ads.initialize(
        isFirstAppLaunch: isFirstAppLaunch,
        isPro: isPro,
        hasCompletedOnboarding: _hasCompletedOnboarding,
      ),
    ]);

    // On Splash/Loading screen: MREC is preloaded right away inside ads.initialize();
    // for launch #2+, wait up to appOpenSplashTimeoutMs (8s ceiling; proceeds
    // immediately as soon as loaded) and show App Open before entering Home.
    if (!isFirstAppLaunch && !isPro) {
      await ads.loadAndShowSplashAppOpen(isPro: isPro);
    }

    _scheduleTempProExpiryTimer();

    await analytics.setUserProperties(
      srcType: _selectedSrcType,
      isPro: isPro,
      abVariant: _abPaywallVariant,
    );

    if (_hasCompletedOnboarding && _dailyRemindersEnabled) {
      unawaited(
        reminderService.syncReminders(
          enabled: true,
          srcType: _selectedSrcType,
          examDate: _examDate,
          requestPermissionIfNeeded: false,
        ),
      );
    }

    _initialized = true;
    notifyListeners();
  }

  void _persistTaichiAndLogs() {
    _prefs?.setDouble(_kTaichiRevUsd, analytics.taichiAccumulatedRevenueUsd);
    _prefs?.setDouble(
      _kTaichiRevNative,
      analytics.taichiAccumulatedRevenueNative,
    );
    _prefs?.setString(_kTaichiCurrency, analytics.taichiCurrencyCode);
    _prefs?.setInt(_kTaichiAdCount, analytics.taichiAdImpressionCount);
    unawaited(_persistLogs());
  }

  void _scheduleTempProExpiryTimer() {
    _tempProExpiryTimer?.cancel();
    _tempProExpiryTimer = null;
    if (!isTempProActive || _tempProUntil == null) return;
    final remaining = _tempProUntil!.difference(DateTime.now());
    if (remaining <= Duration.zero) return;
    _tempProExpiryTimer = Timer(remaining + const Duration(milliseconds: 250), () {
      ads.setProState(isPro);
      notifyListeners();
    });
  }

  Future<void> _handleEntitlementGranted(
    String productId,
    String? transactionId,
  ) async {
    _isPro = true;
    _proPackageId = productId;
    ads.setProState(true);
    _tempProExpiryTimer?.cancel();
    _tempProExpiryTimer = null;
    _tempProExpiredNotified = true;
    await _prefs?.setBool(_kIsPro, true);
    await _prefs?.setString(_kProPackageId, productId);
    await _prefs?.setBool(_kTempProExpiredNotified, true);
    await analytics.setUserProperties(
      srcType: _selectedSrcType,
      isPro: true,
      abVariant: _abPaywallVariant,
    );
    await _persistLogs();
    notifyListeners();
  }

  Future<void> _handleEntitlementRevoked() async {
    if (!_isPro) return;
    _isPro = false;
    _proPackageId = null;
    ads.setProState(isPro);
    await _prefs?.setBool(_kIsPro, false);
    await _prefs?.remove(_kProPackageId);
    await analytics.setUserProperties(
      srcType: _selectedSrcType,
      isPro: isPro,
      abVariant: _abPaywallVariant,
    );
    notifyListeners();
  }

  /// Grants temporary ad-free & unlimited PRO (default 10 minutes) upon watching
  /// a Rewarded Video — mirrors Prank Sounds' high-ROAS rewarded PRO loop.
  Future<bool> activateTempProViaRewardedAd({required String placement}) async {
    final watched = await ads.showRewardedVideo(placement: placement);
    if (!watched) return false;
    await grantTempProDuration(
      Duration(minutes: remoteConfig.rewardedTempProMinutes),
      sourcePlacement: placement,
    );
    return true;
  }

  /// Activates a Temporary PRO window directly (called after rewarded completion
  /// or by debug/unit tests). Never logs fake `in_app_purchase` revenue.
  Future<void> grantTempProDuration(
    Duration duration, {
    required String sourcePlacement,
  }) async {
    _tempProUntil = DateTime.now().add(duration);
    _tempProExpiredNotified = false;
    ads.setProState(true);
    await _prefs?.setInt(_kTempProUntilMs, _tempProUntil!.millisecondsSinceEpoch);
    await _prefs?.setBool(_kTempProExpiredNotified, false);
    _scheduleTempProExpiryTimer();

    analytics.logEvent('temp_pro_unlocked', {
      'duration_minutes': duration.inMinutes,
      'placement': sourcePlacement,
      'src_type': _selectedSrcType.key,
    });
    await _persistLogs();
    notifyListeners();
  }

  Future<void> markTempProExpiredNotified() async {
    _tempProExpiredNotified = true;
    await _prefs?.setBool(_kTempProExpiredNotified, true);
    notifyListeners();
  }

  Future<void> markPaywallExitOfferShown() async {
    _lastPaywallExitOfferAt = DateTime.now();
    await _prefs?.setInt(
      _kLastPaywallExitOfferMs,
      _lastPaywallExitOfferAt!.millisecondsSinceEpoch,
    );
  }

  bool get dailyRemindersEnabled => _dailyRemindersEnabled;

  /// Consumes the single-shot post-onboarding Paywall flag set when onboarding completes.
  bool consumePendingOnboardingPaywall() {
    if (!_pendingOnboardingPaywall) return false;
    _pendingOnboardingPaywall = false;
    return !isPro;
  }

  /// Requests Android 13+ notification permission & schedules the 7-day countdown
  /// reminders cleanly AFTER any post-onboarding Paywall finishes (no dialog overlap).
  Future<void> requestAndSyncRemindersIfPending() async {
    if (!_pendingReminderPermissionPrompt) return;
    _pendingReminderPermissionPrompt = false;
    if (!_dailyRemindersEnabled) return;
    await reminderService.syncReminders(
      enabled: true,
      srcType: _selectedSrcType,
      examDate: _examDate,
      requestPermissionIfNeeded: true,
    );
  }

  /// Eligible to trigger native Google Play / App Store In-App Review right
  /// after a passing exam score (≥60) — capped at 2 total requests and ≥60 days apart.
  bool shouldRequestInAppReview(ExamResult result) {
    if (!result.passed) return false;
    return _isReviewQuotaEligible();
  }

  /// Eligible to trigger native In-App Review on the user's 3rd app launch
  /// (after onboarding is complete), respecting the same 60-day / max-2 guard.
  bool shouldRequestInAppReviewOnLaunch() {
    if (!_hasCompletedOnboarding) return false;
    if (_appLaunchCount < 3) return false;
    return _isReviewQuotaEligible();
  }

  bool _isReviewQuotaEligible() {
    if (_inAppReviewCount >= 2) return false;
    if (_lastInAppReviewAt != null &&
        DateTime.now().difference(_lastInAppReviewAt!).inDays < 60) {
      return false;
    }
    return true;
  }

  Future<bool> maybeRequestInAppReviewOnLaunch() async {
    if (!shouldRequestInAppReviewOnLaunch()) return false;
    final shown = await reviewService.requestInAppReview();
    if (!shown) return false;
    _lastInAppReviewAt = DateTime.now();
    _inAppReviewCount += 1;
    await _prefs?.setInt(
      _kInAppReviewRequestedAtMs,
      _lastInAppReviewAt!.millisecondsSinceEpoch,
    );
    await _prefs?.setInt(_kInAppReviewCount, _inAppReviewCount);
    analytics.logEvent('in_app_review_requested', {
      'src_type': _selectedSrcType.key,
      'trigger': 'third_launch',
      'launch_count': _appLaunchCount,
      'request_count': _inAppReviewCount,
    });
    await _persistLogs();
    return true;
  }

  Future<bool> maybeRequestInAppReview(ExamResult result) async {
    if (!shouldRequestInAppReview(result)) return false;
    final shown = await reviewService.requestInAppReview();
    if (!shown) return false;
    _lastInAppReviewAt = DateTime.now();
    _inAppReviewCount += 1;
    await _prefs?.setInt(
      _kInAppReviewRequestedAtMs,
      _lastInAppReviewAt!.millisecondsSinceEpoch,
    );
    await _prefs?.setInt(_kInAppReviewCount, _inAppReviewCount);
    analytics.logEvent('in_app_review_requested', {
      'src_type': _selectedSrcType.key,
      'exam_score': result.score,
      'request_count': _inAppReviewCount,
    });
    await _persistLogs();
    return true;
  }

  Future<void> setDailyRemindersEnabled(bool enabled) async {
    _dailyRemindersEnabled = enabled;
    await _prefs?.setBool(_kDailyRemindersEnabled, enabled);
    await reminderService.syncReminders(
      enabled: enabled,
      srcType: _selectedSrcType,
      examDate: _examDate,
      requestPermissionIfNeeded: enabled,
    );
    analytics.logEvent('study_reminder_toggled', {
      'enabled': enabled,
      'src_type': _selectedSrcType.key,
      'days_to_exam': daysUntilExam,
    });
    await _persistLogs();
    notifyListeners();
  }

  bool shouldTriggerPostFirstExamPaywall(ExamResult result) {
    if (isPro || _firstExamPaywallShown) return false;
    if (!remoteConfig.paywallAfterFirstExam) return false;
    return _examHistory.length == 1 && result.score < 70;
  }

  Future<void> markFirstExamPaywallShown() async {
    _firstExamPaywallShown = true;
    await _prefs?.setBool(_kFirstExamPaywallShown, true);
  }

  @override
  void dispose() {
    _tempProExpiryTimer?.cancel();
    subscriptions.dispose();
    ads.dispose();
    super.dispose();
  }

  String _dateKey(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  String _todayKey() => _dateKey(DateTime.now());

  void _syncDailyCounterIfNeeded() {
    final today = _todayKey();
    if (_dailyDateKey != today) {
      _dailyDateKey = today;
      _dailyExamsUsed = 0;
      _extraUnlockedExams = 0;
      _prefs?.setString(_kDailyDate, today);
      _prefs?.setInt(_kDailyUsed, 0);
      _prefs?.setInt(_kExtraUnlocks, 0);
    }
  }

  Future<void> _bumpStudyStreak() async {
    final today = _todayKey();
    if (_lastStudyDateKey == today) return;
    final yesterday = _dateKey(DateTime.now().subtract(const Duration(days: 1)));
    if (_lastStudyDateKey == yesterday) {
      _studyStreakDays += 1;
    } else {
      _studyStreakDays = 1;
    }
    _lastStudyDateKey = today;
    await _prefs?.setInt(_kStreakCount, _studyStreakDays);
    await _prefs?.setString(_kLastStudyDate, today);
  }

  Future<void> _persistLogs() async {
    final encoded = analytics.recentLogs.reversed
        .map((e) => jsonEncode(e.toJson()))
        .toList();
    await _prefs?.setStringList(_kEventLogs, encoded);
  }

  Future<void> toggleDarkMode() async {
    _isDarkMode = !_isDarkMode;
    await _prefs?.setBool(_kDarkMode, _isDarkMode);
    notifyListeners();
  }

  Future<void> adjustFontScale(double delta) async {
    _fontScale = (_fontScale + delta).clamp(0.9, 1.3);
    await _prefs?.setDouble(_kFontScale, _fontScale);
    notifyListeners();
  }

  Future<void> selectSrcType(SrcType type) async {
    _selectedSrcType = type;
    await _prefs?.setString(_kSelectedSrc, type.key);
    await analytics.setUserProperties(
      srcType: _selectedSrcType,
      isPro: isPro,
      abVariant: _abPaywallVariant,
    );
    if (_hasCompletedOnboarding && _dailyRemindersEnabled) {
      unawaited(
        reminderService.syncReminders(
          enabled: true,
          srcType: _selectedSrcType,
          examDate: _examDate,
          requestPermissionIfNeeded: false,
        ),
      );
    }
    notifyListeners();
  }

  Future<void> setExamDate(DateTime date) async {
    _examDate = date;
    await _prefs?.setString(_kExamDateIso, date.toIso8601String());
    if (_hasCompletedOnboarding && _dailyRemindersEnabled) {
      unawaited(
        reminderService.syncReminders(
          enabled: true,
          srcType: _selectedSrcType,
          examDate: _examDate,
          requestPermissionIfNeeded: false,
        ),
      );
    }
    notifyListeners();
  }

  Future<void> completeOnboarding({
    required SrcType srcType,
    required DateTime examDate,
    required int diagnosticCorrect,
    bool requestPostOnboardingPaywall = false,
  }) async {
    _selectedSrcType = srcType;
    _examDate = examDate;
    _hasCompletedOnboarding = true;
    _pendingOnboardingPaywall = requestPostOnboardingPaywall && !isPro;
    _pendingReminderPermissionPrompt = _dailyRemindersEnabled;

    await _prefs?.setString(_kSelectedSrc, srcType.key);
    await _prefs?.setString(_kExamDateIso, examDate.toIso8601String());
    await _prefs?.setBool(_kOnboardingDone, true);

    ads.onOnboardingCompleted(isPro: isPro);

    analytics.logEvent('onboarding_complete', {
      'src_type': srcType.key,
      'days_to_exam': daysUntilExam,
      'diagnostic_correct': diagnosticCorrect,
      'ab_variant': _abPaywallVariant,
    });
    await _persistLogs();
    notifyListeners();
  }

  Future<void> recordExamStarted(ExamMode mode) async {
    if (mode == ExamMode.officialSimulation && !isPro) {
      _syncDailyCounterIfNeeded();
      _dailyExamsUsed += 1;
      await _prefs?.setInt(_kDailyUsed, _dailyExamsUsed);
    }
    analytics.logEvent('exam_started', {
      'src_type': _selectedSrcType.key,
      'mode': mode.name,
      'is_pro': isPro,
    });
    await _persistLogs();
    notifyListeners();
  }

  Future<ExamResult> recordExamCompleted({
    required ExamMode mode,
    required List<Question> questions,
    required Map<String, int> answers,
    required int durationSeconds,
  }) async {
    int correct = 0;
    final wrongIds = <String>[];

    for (final q in questions) {
      final chosen = answers[q.id];
      if (chosen == q.correctIndex) {
        correct += 1;
        _solvedCorrectIds.add(q.id);
        _mistakeIds.remove(q.id);
      } else {
        wrongIds.add(q.id);
        _mistakeIds.add(q.id);
      }
    }

    await _bumpStudyStreak();

    final result = ExamResult(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      srcTypeKey: _selectedSrcType.key,
      mode: mode.name,
      timestampIso: DateTime.now().toIso8601String(),
      totalQuestions: questions.length,
      correctCount: correct,
      durationSeconds: durationSeconds,
      wrongQuestionIds: wrongIds,
    );

    _examHistory.insert(0, result);
    if (_examHistory.length > 30) {
      _examHistory.removeLast();
    }

    await _prefs?.setStringList(_kSolvedIds, _solvedCorrectIds.toList());
    await _prefs?.setStringList(_kMistakeIds, _mistakeIds.toList());
    await _prefs?.setStringList(
      _kExamHistory,
      _examHistory.map((e) => jsonEncode(e.toJson())).toList(),
    );

    analytics.logEvent('exam_completed', {
      'src_type': _selectedSrcType.key,
      'mode': mode.name,
      'score': double.parse(result.score.toStringAsFixed(1)),
      'passed': result.passed,
      'correct_count': correct,
      'total_questions': questions.length,
    });
    await _persistLogs();
    notifyListeners();
    return result;
  }

  Future<void> toggleFavorite(String questionId) async {
    if (_favoriteIds.contains(questionId)) {
      _favoriteIds.remove(questionId);
    } else {
      _favoriteIds.add(questionId);
    }
    await _prefs?.setStringList(_kFavoriteIds, _favoriteIds.toList());
    notifyListeners();
  }

  Future<void> reportQuestion(String questionId, String reason) async {
    _reportedQuestionIds.add(questionId);
    await _prefs?.setStringList(_kReportedIds, _reportedQuestionIds.toList());
    analytics.logEvent('question_reported', {
      'question_id': questionId,
      'reason': reason,
      'src_type': _selectedSrcType.key,
    });
    await _persistLogs();
    notifyListeners();
  }

  Future<void> logPaywallViewed(String triggerScreen) async {
    analytics.logEvent('paywall_viewed', {
      'trigger_screen': triggerScreen,
      'src_type': _selectedSrcType.key,
      'ab_variant': _abPaywallVariant,
    });
    await _persistLogs();
    notifyListeners();
  }

  Future<PurchaseOutcome> purchasePro({
    required PaywallPackage package,
    required String triggerScreen,
  }) async {
    final outcome = await subscriptions.purchase(
      package: package,
      triggerScreen: triggerScreen,
      abVariant: _abPaywallVariant,
    );
    await _persistLogs();
    notifyListeners();
    return outcome;
  }

  Future<PurchaseOutcome> restorePurchases() async {
    final outcome = await subscriptions.restorePurchases();
    await _persistLogs();
    notifyListeners();
    return outcome;
  }

  Future<bool> unlockExtraExamViaRewardedAd() async {
    final watched =
        await ads.showRewardedVideo(placement: 'unlock_extra_official_exam');
    if (watched) {
      _syncDailyCounterIfNeeded();
      _extraUnlockedExams += 1;
      await _prefs?.setInt(_kExtraUnlocks, _extraUnlockedExams);
      await _persistLogs();
      notifyListeners();
    }
    return watched;
  }

  Future<bool> unlockFeatureViaRewardedAd(String placement) async {
    final watched = await ads.showRewardedVideo(placement: placement);
    await _persistLogs();
    notifyListeners();
    return watched;
  }

  Future<void> triggerPostExamInterstitial({
    ExamMode mode = ExamMode.officialSimulation,
  }) async {
    await triggerExamExitInterstitial(placement: 'exam_finished');
  }

  /// Triggers an interstitial when entering a menu/tab (respecting 60s global cooldown).
  Future<bool> triggerMenuInterstitial({required String placement}) async {
    final shown = await ads.showInterstitialIfReady(
      isPro: isPro,
      placement: placement,
    );
    if (shown) {
      await _persistLogs();
      notifyListeners();
    }
    return shown;
  }

  /// Triggers an interstitial when exiting or finishing an exam/test (60s cooldown).
  Future<bool> triggerExamExitInterstitial({required String placement}) async {
    final shown = await ads.showInterstitialIfReady(
      isPro: isPro,
      placement: placement,
    );
    if (shown) {
      await _persistLogs();
      notifyListeners();
    }
    return shown;
  }

  /// Unlocks PRO features for Google Play Store reviewers using the private
  /// code provided exclusively in Play Console -> Sign-in credentials.
  Future<bool> activateReviewerPro(String inputCode) async {
    final normalized = inputCode.trim().toUpperCase();
    if (normalized.isEmpty ||
        normalized != _reviewerAccessCode.trim().toUpperCase()) {
      return false;
    }
    _isPro = true;
    _proPackageId = reviewerAccessPackageId;
    ads.setProState(true);
    await _prefs?.setBool(_kIsPro, true);
    await _prefs?.setString(_kProPackageId, reviewerAccessPackageId);
    notifyListeners();
    return true;
  }

  /// Exits a Google Play reviewer PRO session back to standard free mode.
  Future<void> deactivateReviewerPro() async {
    if (!isReviewerProSession) return;
    _isPro = false;
    _proPackageId = null;
    ads.setProState(isPro);
    await _prefs?.setBool(_kIsPro, false);
    await _prefs?.remove(_kProPackageId);
    notifyListeners();
  }

  Future<void> setDebugPro(bool value) async {
    if (!isDebugOverridesEnabled) return;
    _isPro = value;
    ads.setProState(isPro);
    await _prefs?.setBool(_kIsPro, value);
    notifyListeners();
  }

  Future<void> toggleDebugAbVariant() async {
    if (!isDebugOverridesEnabled) return;
    _abPaywallVariant = _abPaywallVariant == 'A' ? 'B' : 'A';
    await _prefs?.setString(_kAbVariant, _abPaywallVariant);
    notifyListeners();
  }
}
