import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models/src_models.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/ad_widgets.dart';
import 'exam_screen.dart';
import 'paywall_sheet.dart';

class ExamResultScreen extends StatefulWidget {
  const ExamResultScreen({
    super.key,
    required this.controller,
    required this.title,
    required this.mode,
    required this.questions,
    required this.answers,
    required this.result,
  });

  final AppController controller;
  final String title;
  final ExamMode mode;
  final List<Question> questions;
  final Map<String, int> answers;
  final ExamResult result;

  @override
  State<ExamResultScreen> createState() => _ExamResultScreenState();
}

class _ExamResultScreenState extends State<ExamResultScreen> {
  bool _onlyWrong = true;
  bool _allExplanationsUnlocked = false;

  @override
  void initState() {
    super.initState();
    _allExplanationsUnlocked = widget.controller.isPro;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await widget.controller.triggerExamExitInterstitial(
        placement: 'exam_finished',
      );
      if (!mounted) return;
      if (widget.controller.shouldRequestInAppReview(widget.result)) {
        await Future<void>.delayed(const Duration(milliseconds: 900));
        if (!mounted) return;
        await _showPreReviewPromptDialog();
        return;
      }
      if (widget.controller.shouldTriggerPostFirstExamPaywall(widget.result)) {
        await widget.controller.markFirstExamPaywallShown();
        await Future<void>.delayed(const Duration(milliseconds: 900));
        if (!mounted) return;
        await PaywallSheet.show(
          context,
          controller: widget.controller,
          triggerScreen: 'post_first_exam',
          headline:
              'İlk Denemeni Tamamladın — Tüm Çözümleri Açıp 60 Puanı Garantileyelim!',
        );
      }
    });
  }

  Future<void> _showPreReviewPromptDialog() async {
    final storeName = defaultTargetPlatform == TargetPlatform.iOS
        ? 'App Store'
        : 'Google Play';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.star_rounded, color: AppTheme.amber, size: 28),
                Icon(Icons.star_rounded, color: AppTheme.amber, size: 28),
                Icon(Icons.star_rounded, color: AppTheme.amber, size: 28),
                Icon(Icons.star_rounded, color: AppTheme.amber, size: 28),
                Icon(Icons.star_rounded, color: AppTheme.amber, size: 28),
              ],
            ),
            SizedBox(height: 10),
            Text(
              'Bizi Değerlendirmek İster misin?',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        content: Text(
          'SRC 1-5 & Kurye Sınav Soruları sınav hazırlığında işine yaradıysa $storeName üzerinden puan vererek bize destek olabilirsin.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13.5, height: 1.45),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Şimdi Değil'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.emerald,
              foregroundColor: Colors.white,
            ),
            child: const Text('Evet, Değerlendir'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (accepted == true) {
      await widget.controller.maybeRequestInAppReview(widget.result);
    } else {
      await widget.controller.markInAppReviewDeclined();
    }
  }

  Map<String, List<bool>> _topicBreakdown() {
    final map = <String, List<bool>>{};
    for (final q in widget.questions) {
      final isCorrect = widget.answers[q.id] == q.correctIndex;
      map.putIfAbsent(q.topic, () => []).add(isCorrect);
    }
    return map;
  }

  Future<void> _unlockExplanations() async {
    final showRewarded = widget.controller.ads.isRewardedAdFeatureEnabled;
    final unlocked = await PaywallSheet.show(
      context,
      controller: widget.controller,
      triggerScreen: 'exam_result_explanations',
      headline: 'Tüm Yanlışlarının Detaylı Çözümünü Gör!',
      rewardedFallbackLabel:
          showRewarded ? '1 Kısa Video İzle — Tüm Çözümleri Aç' : null,
      onRewardedFallback: showRewarded
          ? () => widget.controller
              .unlockFeatureViaRewardedAd('unlock_exam_explanations')
          : null,
    );
    if (unlocked && mounted) {
      setState(() => _allExplanationsUnlocked = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final passed = widget.result.passed;
    final scoreText = widget.result.score.toStringAsFixed(1).replaceAll('.', ',');
    final wrongQuestions = widget.questions
        .where((q) => widget.answers[q.id] != q.correctIndex)
        .toList();
    final displayed = _onlyWrong ? wrongQuestions : widget.questions;
    final breakdown = _topicBreakdown();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sınav Sonucu'),
        automaticallyImplyLeading: false,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text(
              'Ana Sayfa',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Pass / Fail Hero Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: passed
                      ? [const Color(0xFF065F46), AppTheme.emerald]
                      : [AppTheme.navy, AppTheme.navyLight],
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
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          passed
                              ? 'GEÇTİNİZ · 60 PUAN BARAJI AŞILDI'
                              : 'BARAJ ALTI · 60 PUAN GEREKLİ',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        scoreText,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 44,
                          fontWeight: FontWeight.w900,
                          height: 1,
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.only(bottom: 6, left: 6),
                        child: Text(
                          '/ 100 Puan',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _StatPill(
                        label: 'Doğru',
                        value: '${widget.result.correctCount}',
                      ),
                      const SizedBox(width: 10),
                      _StatPill(
                        label: 'Yanlış / Boş',
                        value: '${wrongQuestions.length}',
                      ),
                      const SizedBox(width: 10),
                      _StatPill(
                        label: 'Süre',
                        value:
                            '${(widget.result.durationSeconds / 60).ceil()} dk',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            MrecBannerAdSlot(
              controller: widget.controller,
              placement: 'exam_result_mrec',
              margin: const EdgeInsets.only(bottom: 14),
            ),
            if (wrongQuestions.isNotEmpty)
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute(
                      builder: (_) => ExamScreen(
                        controller: widget.controller,
                        title: 'Yanlışları Tekrarla',
                        mode: ExamMode.mistakesReview,
                        questions: wrongQuestions,
                        instantFeedback: true,
                      ),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.amber,
                ),
                icon: const Icon(Icons.replay_rounded),
                label: Text(
                  'Yanlış Yaptığım ${wrongQuestions.length} Soruyu Şimdi Tekrar Çöz',
                ),
              ),
            const SizedBox(height: 16),
            // Topic breakdown card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Konu Bazlı Performansın',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ...breakdown.entries.map((entry) {
                      final total = entry.value.length;
                      final ok = entry.value.where((e) => e).length;
                      final ratio = ok / total;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    entry.key,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.textPrimary(context),
                                    ),
                                  ),
                                ),
                                Text(
                                  '$ok / $total',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: ratio >= 0.6
                                        ? AppTheme.emerald
                                        : AppTheme.danger,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            LinearProgressIndicator(
                              value: ratio,
                              minHeight: 6,
                              borderRadius: BorderRadius.circular(6),
                              backgroundColor: AppTheme.canvas,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                ratio >= 0.6 ? AppTheme.emerald : AppTheme.amber,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            // Filter toggle
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Soru & Çözüm İncelemesi',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.ink,
                    ),
                  ),
                ),
                ChoiceChip(
                  label: Text('Yanlışlar (${wrongQuestions.length})'),
                  selected: _onlyWrong,
                  onSelected: (_) => setState(() => _onlyWrong = true),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text('Tümü (${widget.questions.length})'),
                  selected: !_onlyWrong,
                  onSelected: (_) => setState(() => _onlyWrong = false),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (displayed.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'Harika! Hiç yanlış sorunuz yok.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppTheme.emerald,
                    ),
                  ),
                ),
              ),
            ...List.generate(displayed.length, (i) {
              final q = displayed[i];
              final chosen = widget.answers[q.id];
              final isCorrect = chosen == q.correctIndex;
              final canReadExplanation =
                  _allExplanationsUnlocked || widget.controller.isPro || i < 3;

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(15),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              isCorrect
                                  ? Icons.check_circle_rounded
                                  : Icons.cancel_rounded,
                              size: 18,
                              color:
                                  isCorrect ? AppTheme.emerald : AppTheme.danger,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                q.topic,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          q.question,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary(context),
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (!isCorrect && chosen != null)
                          Text(
                            'Senin cevabın: ${String.fromCharCode(65 + chosen)}) ${q.options[chosen]}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppTheme.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (chosen == null)
                          const Text(
                            'Boş bırakıldı',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppTheme.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        const SizedBox(height: 4),
                        Text(
                          'Doğru cevap: ${String.fromCharCode(65 + q.correctIndex)}) ${q.options[q.correctIndex]}',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppTheme.emerald,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (canReadExplanation)
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppTheme.softSurface(context),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              q.explanation,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.textPrimary(context),
                                height: 1.4,
                              ),
                            ),
                          )
                        else
                          OutlinedButton.icon(
                            onPressed: _unlockExplanations,
                            icon: const Icon(
                              Icons.lock_open_rounded,
                              size: 16,
                              color: AppTheme.amber,
                            ),
                            label: Text(
                              widget.controller.ads.isRewardedAdFeatureEnabled
                                  ? 'Çözüm Açıklamasını Aç (Pro veya 1 Video)'
                                  : 'Çözüm Açıklamasını Aç (SRC PRO)',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
