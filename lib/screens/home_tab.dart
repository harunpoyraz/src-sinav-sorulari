import 'package:material_ui/material_ui.dart';

import '../models/src_models.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/ad_widgets.dart';
import '../widgets/rewarded_pro_dialogs.dart';
import 'exam_screen.dart';
import 'paywall_sheet.dart';

class HomeTab extends StatelessWidget {
  const HomeTab({
    super.key,
    required this.controller,
    this.onOpenVisualSigns,
  });

  final AppController controller;
  final VoidCallback? onOpenVisualSigns;

  Future<void> _startOfficialExam(BuildContext context) async {
    if (!controller.canStartOfficialExam) {
      final showRewarded = controller.ads.isRewardedAdFeatureEnabled;
      final unlocked = await PaywallSheet.show(
        context,
        controller: controller,
        triggerScreen: 'daily_exam_limit',
        headline:
            'Günlük 2 Ücretsiz e-Sınav Hakkın Doldu — Sınırsız Çözmeye Devam Et!',
        rewardedFallbackLabel:
            showRewarded ? '1 Kısa Video İzle → +1 e-Sınav Hakkı Aç' : null,
        onRewardedFallback: showRewarded
            ? () => controller.unlockExtraExamViaRewardedAd()
            : null,
      );
      if (!unlocked || !context.mounted) return;
      if (!controller.canStartOfficialExam) return;
    }

    final questions = controller.repository.buildOfficialExam(
      srcType: controller.selectedSrcType,
      solvedIds: controller.solvedCorrectIds,
      mistakeIds: controller.mistakeIds,
      count: 40,
    );

    if (!context.mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ExamScreen(
          controller: controller,
          title: '${controller.selectedSrcType.code} Gerçek e-Sınav',
          mode: ExamMode.officialSimulation,
          questions: questions,
          timeLimitMinutes: 45,
          instantFeedback: false,
        ),
      ),
    );
  }

  void _startQuickQuiz(BuildContext context) {
    final questions = controller.repository.buildQuickQuiz(
      srcType: controller.selectedSrcType,
      solvedIds: controller.solvedCorrectIds,
      count: 10,
    );
    if (questions.isEmpty) return;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ExamScreen(
          controller: controller,
          title: '${controller.selectedSrcType.code} Hızlı Mini Test',
          mode: ExamMode.topicPractice,
          questions: questions,
          timeLimitMinutes: 5,
          instantFeedback: true,
        ),
      ),
    );
  }

  void _startTrapExam(BuildContext context) {
    final traps = controller.repository
        .trapQuestionsFor(controller.selectedSrcType)
      ..shuffle();
    final take = traps.take(15).toList();
    if (take.isEmpty) return;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ExamScreen(
          controller: controller,
          title: '${controller.selectedSrcType.code} Tuzak Sorular',
          mode: ExamMode.trapQuestions,
          questions: take,
          instantFeedback: true,
        ),
      ),
    );
  }

  void _startTopicPractice(
    BuildContext context,
    String topic,
    List<Question> questions,
  ) {
    final shuffled = List<Question>.from(questions)..shuffle();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ExamScreen(
          controller: controller,
          title: topic,
          mode: ExamMode.topicPractice,
          questions: shuffled.take(20).toList(),
          instantFeedback: true,
        ),
      ),
    );
  }

  void _openSrcSelector(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.cardBg(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'SRC Belge Türünü Seç',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary(ctx),
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: SrcType.values.map((type) {
                    final selected = type == controller.selectedSrcType;
                    final count =
                        controller.repository.questionsFor(type).length;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      leading: CircleAvatar(
                        backgroundColor: type.color.withValues(alpha: 0.14),
                        child: Icon(type.icon, color: type.color, size: 22),
                      ),
                      title: Text(
                        '${type.code} · ${type.shortName}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '$count doğrulanmış soru · ${type.description}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: selected
                          ? const Icon(
                              Icons.check_circle_rounded,
                              color: AppTheme.emerald,
                            )
                          : null,
                      onTap: () {
                        controller.selectSrcType(type);
                        Navigator.of(ctx).pop();
                      },
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final src = controller.selectedSrcType;
    final readiness = controller.readinessPercent;
    final daysLeft = controller.daysUntilExam;
    final topics = controller.repository.topicsFor(src);
    final trapCount = controller.repository.trapQuestionsFor(src).length;
    final totalPool = controller.activeQuestions.length;
    final dark = AppTheme.isDark(context);
    final useTopStickyNative = controller.remoteConfig.homeTopStickyNative &&
        !controller.isPro &&
        controller.ads.canShowNativePlacement('home_top_sticky');
    final tempProMinutes = controller.remoteConfig.rewardedTempProMinutes;
    final tempRemMinutes =
        (controller.tempProRemaining.inSeconds / 60).ceil().clamp(1, 999);

    final listContent = ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // Top SRC Switcher + Streak + Dark toggle + Pro
        Row(
          children: [
            Flexible(
              child: InkWell(
                onTap: () => _openSrcSelector(context),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.cardBg(context),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.borderColor(context)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(src.icon, size: 18, color: src.color),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          '${src.code} · ${src.shortName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: AppTheme.textPrimary(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: 3),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 19,
                        color: AppTheme.textSecondary(context),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                color: dark
                    ? AppTheme.amber.withValues(alpha: 0.18)
                    : AppTheme.amberSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.local_fire_department_rounded,
                    size: 15,
                    color: AppTheme.amber,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    '${controller.studyStreakDays}g',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.amber,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              onPressed: controller.toggleDarkMode,
              icon: Icon(
                dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                size: 20,
              ),
              tooltip: dark ? 'Açık Tema' : 'Gece Modu',
              style: IconButton.styleFrom(
                backgroundColor: AppTheme.cardBg(context),
                side: BorderSide(color: AppTheme.borderColor(context)),
              ),
            ),
            if (controller.isTempProActive) ...[
              const SizedBox(width: 6),
              InkWell(
                onTap: () => PaywallSheet.show(
                  context,
                  controller: controller,
                  triggerScreen: 'home_temp_pro_badge',
                ),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppTheme.emerald,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.timer_rounded,
                        size: 13,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '${tempRemMinutes}dk',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else if (!controller.isPro) ...[
              const SizedBox(width: 6),
              InkWell(
                onTap: () => PaywallSheet.show(
                  context,
                  controller: controller,
                  triggerScreen: 'home_top_badge',
                ),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.amber,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'PRO',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        // Hero Readiness & Primary e-Sınav Card
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppTheme.navy, AppTheme.navyLight],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          daysLeft == 0
                              ? 'SINAV GÜNÜ!'
                              : 'SINAVA $daysLeft GÜN KALDI',
                          style: const TextStyle(
                            color: Color(0xFF93C5FD),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Hazırlık Skorun: %$readiness',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$totalPool doğrulanmış ${src.code} sorusu hazır',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 62,
                    height: 62,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CircularProgressIndicator(
                          value: readiness / 100.0,
                          strokeWidth: 7,
                          backgroundColor: Colors.white.withValues(alpha: 0.16),
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            AppTheme.emerald,
                          ),
                        ),
                        Center(
                          child: Text(
                            '%$readiness',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _startOfficialExam(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.emerald,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 22),
                  label: const Text(
                    '40 Soruluk Gerçek e-Sınavı Başlat (45 Dk)',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    controller.hasPermanentPro
                        ? 'PRO Aktif · Sınırsız & Reklamsız'
                        : controller.isTempProActive
                            ? 'Geçici PRO Aktif · $tempRemMinutes dk kaldı'
                            : 'Bugün kalan ücretsiz e-Sınav: ${controller.remainingFreeExamsToday}/${AppController.freeDailyExamLimit}',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Text(
                    '60 Puan (24 Doğru)',
                    style: TextStyle(
                      color: Color(0xFF6EE7B7),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (!controller.isPro && controller.ads.isTempProRewardFeatureEnabled) ...[
          const SizedBox(height: 10),
          InkWell(
            onTap: () => RewardedProDialogs.runDirectTempProUnlock(
              context,
              controller: controller,
              placement: 'home_reward_banner',
            ),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: dark
                    ? AppTheme.amber.withValues(alpha: 0.16)
                    : AppTheme.amberSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppTheme.amber.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppTheme.amber,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '1 Video İzle → $tempProMinutes Dk Reklamsız PRO',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPrimary(context),
                          ),
                        ),
                        Text(
                          'Tüm reklamları kapat + sınırsız e-Sınav ve çözüm açıklamaları',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.textSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppTheme.amber,
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        // Updated MEB Notice Strip
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: dark
                ? AppTheme.emerald.withValues(alpha: 0.15)
                : AppTheme.emeraldSoft,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: AppTheme.emerald.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            children: [
              const Icon(Icons.verified_rounded,
                  size: 19, color: AppTheme.emerald),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Güncel Mevzuat: Görsel/uygulama sınavı kalktı. 40 soruda 24 doğru yapan (60 puan) doğrudan geçer.',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: dark
                        ? const Color(0xFFA7F3D0)
                        : const Color(0xFF065F46),
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // 3-tile Quick Practice Bar: Mini 10Q + Tuzak + Yanlışlarım
        Row(
          children: [
            Expanded(
              child: _QuickModeCard(
                icon: Icons.flash_on_rounded,
                iconColor: const Color(0xFF0284C7),
                iconBg: const Color(0xFF0284C7).withValues(alpha: 0.14),
                title: 'Hızlı Test',
                subtitle: '10 soru · 5 dk',
                onTap: () => _startQuickQuiz(context),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _QuickModeCard(
                icon: Icons.bolt_rounded,
                iconColor: AppTheme.amber,
                iconBg: AppTheme.amber.withValues(alpha: 0.14),
                title: 'Tuzaklar',
                subtitle: '$trapCount kritik soru',
                onTap: () => _startTrapExam(context),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _QuickModeCard(
                icon: Icons.replay_circle_filled_rounded,
                iconColor: AppTheme.danger,
                iconBg: AppTheme.danger.withValues(alpha: 0.14),
                title: 'Yanlışlarım',
                subtitle: '${controller.activeMistakeQuestions.length} tekrar',
                onTap: () {
                  final mistakes = controller.activeMistakeQuestions;
                  if (mistakes.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Harika! Henüz yanlış yaptığın soru yok. Önce bir deneme çöz.',
                        ),
                      ),
                    );
                    return;
                  }
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ExamScreen(
                        controller: controller,
                        title: 'Yanlışlarımı Tekrarla',
                        mode: ExamMode.mistakesReview,
                        questions: mistakes,
                        instantFeedback: true,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        if (onOpenVisualSigns != null) ...[
          const SizedBox(height: 12),
          InkWell(
            onTap: onOpenVisualSigns,
            borderRadius: BorderRadius.circular(16),
            child: Card(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF6B00).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const Icon(
                        Icons.traffic_rounded,
                        color: Color(0xFFFF6B00),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Görsel Trafik & ADR Turuncu Levhalar',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                              color: AppTheme.textPrimary(context),
                            ),
                          ),
                          Text(
                            'Kemler/UN kodları, 9 ADR sınıfı ve kritik trafik levhaları',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.textSecondary(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: AppTheme.textSecondary(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        if (!useTopStickyNative)
          InlineNativeAdCard(
            controller: controller,
            placement: 'home_inline',
            size: NativeCardSize.compact,
            margin: const EdgeInsets.only(top: 14, bottom: 2),
          ),
        const SizedBox(height: 18),
        // Topic Practice Section
        Text(
          '${src.code} Konu Testleri (${topics.length} Konu)',
          style: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w800,
            color: AppTheme.textPrimary(context),
          ),
        ),
        const SizedBox(height: 10),
        ...topics.entries.map((entry) {
          final solvedInTopic = entry.value
              .where((q) => controller.solvedCorrectIds.contains(q.id))
              .length;
          final ratio =
              entry.value.isEmpty ? 0.0 : solvedInTopic / entry.value.length;

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: InkWell(
              onTap: () => _startTopicPractice(context, entry.key, entry.value),
              borderRadius: BorderRadius.circular(16),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              entry.key,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary(context),
                              ),
                            ),
                          ),
                          Text(
                            '$solvedInTopic/${entry.value.length}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: dark ? const Color(0xFF6EE7B7) : AppTheme.navy,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: AppTheme.textSecondary(context),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: ratio,
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(6),
                        backgroundColor: AppTheme.softSurface(context),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          AppTheme.emerald,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ],
    );

    if (!useTopStickyNative) {
      return listContent;
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: InlineNativeAdCard(
            controller: controller,
            placement: 'home_top_sticky',
            size: NativeCardSize.compact,
            margin: EdgeInsets.zero,
          ),
        ),
        Expanded(child: listContent),
      ],
    );
  }
}

class _QuickModeCard extends StatelessWidget {
  const _QuickModeCard({
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: iconColor, size: 19),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                  color: AppTheme.textPrimary(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: AppTheme.textSecondary(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
