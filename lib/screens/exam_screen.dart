import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../models/src_models.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/ad_widgets.dart';
import 'exam_result_screen.dart';

class ExamScreen extends StatefulWidget {
  const ExamScreen({
    super.key,
    required this.controller,
    required this.title,
    required this.mode,
    required this.questions,
    this.timeLimitMinutes,
    this.instantFeedback = false,
    this.shuffleOptions = true,
  });

  final AppController controller;
  final String title;
  final ExamMode mode;
  final List<Question> questions;
  final int? timeLimitMinutes;
  final bool instantFeedback;
  final bool shuffleOptions;

  @override
  State<ExamScreen> createState() => _ExamScreenState();
}

class _ExamScreenState extends State<ExamScreen> {
  late final List<Question> _questions;
  int _currentIndex = 0;
  final Map<String, int> _answers = {};
  final Set<String> _flaggedIds = {};
  Timer? _timer;
  late int _remainingSeconds;
  late DateTime _startedAt;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    final rng = Random();
    _questions = widget.shuffleOptions
        ? widget.questions
            .map((q) => q.withShuffledOptions(rng))
            .toList(growable: false)
        : List<Question>.unmodifiable(widget.questions);
    _startedAt = DateTime.now();
    _remainingSeconds = (widget.timeLimitMinutes ?? 0) * 60;
    widget.controller.ads.setInActiveExam(true);
    // Preload BOTH Interstitial (for exam exit/finish) AND MREC (for ExamResultScreen)
    // while the user is taking the exam so both display in 0ms on completion!
    widget.controller.ads.preloadInterstitial(isPro: widget.controller.isPro);
    widget.controller.ads.ensureMrecPreloaded(isPro: widget.controller.isPro);
    widget.controller.recordExamStarted(widget.mode);

    if (widget.timeLimitMinutes != null && widget.timeLimitMinutes! > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        if (_remainingSeconds <= 1) {
          t.cancel();
          _finishExam(autoTimeUp: true);
        } else {
          setState(() => _remainingSeconds -= 1);
        }
      });
    }
  }

  @override
  void dispose() {
    widget.controller.ads.setInActiveExam(false);
    _timer?.cancel();
    super.dispose();
  }

  Question get _currentQuestion => _questions[_currentIndex];

  String _formatTime(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _confirmAndFinish() async {
    final unanswered = _questions.length - _answers.length;
    final shouldFinish = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sınavı Bitir'),
        content: Text(
          unanswered > 0
              ? '$unanswered adet boş sorunuz var. Unutmayın: SRC e-Sınavında yanlış cevaplar doğruyu götürmez! Yine de sınavı bitirmek istiyor musunuz?'
              : 'Tüm soruları yanıtladınız. Sınavı bitirip puanınızı görmek istiyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Geri Dön'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sınavı Bitir'),
          ),
        ],
      ),
    );

    if (shouldFinish == true) {
      await _finishExam();
    }
  }

  Future<void> _finishExam({bool autoTimeUp = false}) async {
    if (_finishing) return;
    _finishing = true;
    _timer?.cancel();

    final elapsed = DateTime.now().difference(_startedAt).inSeconds;
    final result = await widget.controller.recordExamCompleted(
      mode: widget.mode,
      questions: _questions,
      answers: _answers,
      durationSeconds: elapsed,
    );

    if (!mounted) return;
    if (autoTimeUp) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Süre doldu! Sınavınız otomatik kaydedildi.')),
      );
    }

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ExamResultScreen(
          controller: widget.controller,
          title: widget.title,
          mode: widget.mode,
          questions: _questions,
          answers: Map<String, int>.from(_answers),
          result: result,
        ),
      ),
    );
  }

  void _openPaletteSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Soru Paleti (${_answers.length}/${_questions.length} Cevaplı)',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.ink,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: GridView.builder(
                  shrinkWrap: true,
                  itemCount: _questions.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 6,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemBuilder: (_, idx) {
                    final q = _questions[idx];
                    final answered = _answers.containsKey(q.id);
                    final flagged = _flaggedIds.contains(q.id);
                    final isCurrent = idx == _currentIndex;

                    Color bg = AppTheme.canvas;
                    Color fg = AppTheme.ink;
                    if (answered) {
                      bg = AppTheme.emeraldSoft;
                      fg = AppTheme.emerald;
                    }
                    if (flagged) {
                      bg = AppTheme.amberSoft;
                      fg = AppTheme.amber;
                    }
                    if (isCurrent) {
                      bg = AppTheme.navy;
                      fg = Colors.white;
                    }

                    return InkWell(
                      onTap: () {
                        setState(() => _currentIndex = idx);
                        Navigator.of(ctx).pop();
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isCurrent
                                ? AppTheme.navy
                                : AppTheme.border,
                          ),
                        ),
                        child: Text(
                          '${idx + 1}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: fg,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openReportDialog(Question q) async {
    const reasons = [
      'Cevap anahtarı hatalı olabilir',
      'Soru metninde yazım hatası var',
      'Mevzuat güncellenmiş olabilir',
      'Açıklama yetersiz',
    ];
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Hatalı Soru Bildir'),
        children: reasons
            .map(
              (r) => SimpleDialogOption(
                onPressed: () => Navigator.of(ctx).pop(r),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(r, style: const TextStyle(fontSize: 14)),
                ),
              ),
            )
            .toList(),
      ),
    );
    if (chosen != null) {
      await widget.controller.reportQuestion(q.id, chosen);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bildiriminiz alındı — içerik ekibimiz inceleyecek. Teşekkürler!'),
          backgroundColor: AppTheme.emerald,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _currentQuestion;
    final chosen = _answers[q.id];
    final isFav = widget.controller.favoriteIds.contains(q.id);
    final isFlagged = _flaggedIds.contains(q.id);
    final progress = (_currentIndex + 1) / _questions.length;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final exit = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Sınavdan Çıkılsın mı?'),
            content: const Text(
              'Çıkarsanız bu denemedeki ilerlemeniz kaydedilmeyecek.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Devam Et'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text(
                  'Çık',
                  style: TextStyle(color: AppTheme.danger),
                ),
              ),
            ],
          ),
        );
        if (exit == true && context.mounted) {
          widget.controller.ads.setInActiveExam(false);
          await widget.controller.triggerExamExitInterstitial(
            placement: 'exam_abandoned',
          );
          if (context.mounted) {
            Navigator.of(context).pop();
          }
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              Text(
                'Soru ${_currentIndex + 1} / ${_questions.length}',
                style: const TextStyle(fontSize: 12, color: AppTheme.muted),
              ),
            ],
          ),
          actions: [
            if (widget.timeLimitMinutes != null && widget.timeLimitMinutes! > 0)
              Container(
                margin: const EdgeInsets.only(right: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: _remainingSeconds < 300
                      ? AppTheme.dangerSoft
                      : AppTheme.canvas,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.timer_outlined,
                      size: 16,
                      color: _remainingSeconds < 300
                          ? AppTheme.danger
                          : AppTheme.navy,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _formatTime(_remainingSeconds),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: _remainingSeconds < 300
                            ? AppTheme.danger
                            : AppTheme.navy,
                      ),
                    ),
                  ],
                ),
              ),
            IconButton(
              onPressed: _openPaletteSheet,
              icon: const Icon(Icons.grid_view_rounded),
              tooltip: 'Soru Paleti',
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              backgroundColor: AppTheme.border,
              valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.emerald),
            ),
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              AdaptiveBannerAdSlot(
                controller: widget.controller,
                placement: 'exam_top_adaptive',
                isTopDocked: true,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Meta chips row + font size controls
                      Row(
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.emerald
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    q.topic,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.isDark(context)
                                          ? const Color(0xFF6EE7B7)
                                          : AppTheme.navy,
                                    ),
                                  ),
                                ),
                                if (q.isTrap)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.amber
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: AppTheme.amber
                                            .withValues(alpha: 0.45),
                                      ),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.bolt_rounded,
                                          size: 14,
                                          color: AppTheme.amber,
                                        ),
                                        SizedBox(width: 3),
                                        Text(
                                          'Tuzak Soru',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: AppTheme.amber,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () =>
                                widget.controller.adjustFontScale(-0.1),
                            icon: const Text(
                              'A-',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            tooltip: 'Yazıyı Küçült',
                            visualDensity: VisualDensity.compact,
                          ),
                          IconButton(
                            onPressed: () =>
                                widget.controller.adjustFontScale(0.1),
                            icon: const Text(
                              'A+',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            tooltip: 'Yazıyı Büyüt',
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Question stem card
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                q.question,
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPrimary(context),
                                  height: 1.45,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  TextButton.icon(
                                    onPressed: () {
                                      setState(() {
                                        if (isFlagged) {
                                          _flaggedIds.remove(q.id);
                                        } else {
                                          _flaggedIds.add(q.id);
                                        }
                                      });
                                    },
                                    icon: Icon(
                                      isFlagged
                                          ? Icons.flag_rounded
                                          : Icons.outlined_flag_rounded,
                                      size: 18,
                                      color: isFlagged
                                          ? AppTheme.amber
                                          : AppTheme.muted,
                                    ),
                                    label: Text(
                                      isFlagged ? 'İşaretlendi' : 'İşaretle',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isFlagged
                                            ? AppTheme.amber
                                            : AppTheme.muted,
                                      ),
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: () async {
                                      await widget.controller
                                          .toggleFavorite(q.id);
                                      if (mounted) setState(() {});
                                    },
                                    icon: Icon(
                                      isFav
                                          ? Icons.bookmark_rounded
                                          : Icons.bookmark_border_rounded,
                                      size: 18,
                                      color: isFav
                                          ? AppTheme.navy
                                          : AppTheme.muted,
                                    ),
                                    label: Text(
                                      isFav ? 'Kaydedildi' : 'Kaydet',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isFav
                                            ? AppTheme.navy
                                            : AppTheme.muted,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    onPressed: () => _openReportDialog(q),
                                    icon: const Icon(
                                      Icons.report_gmailerrorred_rounded,
                                      size: 20,
                                      color: AppTheme.muted,
                                    ),
                                    tooltip: 'Hatalı Soru Bildir',
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      // 4 Options
                      ...List.generate(q.options.length, (optIdx) {
                        final letter = String.fromCharCode(65 + optIdx);
                        final isSelected = chosen == optIdx;
                        final showResult =
                            widget.instantFeedback && chosen != null;
                        final isCorrectOpt = optIdx == q.correctIndex;

                        Color borderColor = AppTheme.borderColor(context);
                        Color bgColor = AppTheme.cardBg(context);
                        Color badgeBg = AppTheme.softSurface(context);
                        Color badgeFg = AppTheme.textPrimary(context);

                        if (showResult) {
                          if (isCorrectOpt) {
                            borderColor = AppTheme.emerald;
                            bgColor = AppTheme.emerald.withValues(alpha: 0.14);
                            badgeBg = AppTheme.emerald;
                            badgeFg = Colors.white;
                          } else if (isSelected) {
                            borderColor = AppTheme.danger;
                            bgColor = AppTheme.danger.withValues(alpha: 0.14);
                            badgeBg = AppTheme.danger;
                            badgeFg = Colors.white;
                          }
                        } else if (isSelected) {
                          borderColor = AppTheme.emerald;
                          bgColor = AppTheme.emerald.withValues(alpha: 0.12);
                          badgeBg = AppTheme.emerald;
                          badgeFg = Colors.white;
                        }

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: InkWell(
                            onTap: (widget.instantFeedback && chosen != null)
                                ? null
                                : () => setState(() => _answers[q.id] = optIdx),
                            borderRadius: BorderRadius.circular(14),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: bgColor,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: borderColor,
                                  width: isSelected || (showResult && isCorrectOpt)
                                      ? 2
                                      : 1.2,
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 30,
                                    height: 30,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: badgeBg,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      letter,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: badgeFg,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text(
                                        q.options[optIdx],
                                        style: TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppTheme.textPrimary(context),
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                      // Instant verified explanation in practice modes
                      if (widget.instantFeedback && chosen != null) ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: chosen == q.correctIndex
                                ? AppTheme.emerald.withValues(alpha: 0.14)
                                : AppTheme.amber.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: chosen == q.correctIndex
                                  ? AppTheme.emerald.withValues(alpha: 0.45)
                                  : AppTheme.amber.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    chosen == q.correctIndex
                                        ? Icons.check_circle_rounded
                                        : Icons.lightbulb_rounded,
                                    size: 18,
                                    color: chosen == q.correctIndex
                                        ? AppTheme.emerald
                                        : AppTheme.amber,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    chosen == q.correctIndex
                                        ? 'Doğru! Çözüm Açıklaması'
                                        : 'Doğrulanmış Çözüm Açıklaması',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: chosen == q.correctIndex
                                          ? AppTheme.emerald
                                          : AppTheme.amber,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                q.explanation,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: AppTheme.textPrimary(context),
                                  height: 1.45,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              // Bottom Navigation Bar
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: BoxDecoration(
                  color: AppTheme.cardBg(context),
                  border: Border(
                    top: BorderSide(color: AppTheme.borderColor(context)),
                  ),
                ),
                child: Row(
                  children: [
                    if (_currentIndex > 0)
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () =>
                              setState(() => _currentIndex -= 1),
                          child: const Text('Önceki'),
                        ),
                      )
                    else
                      const Spacer(),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        onPressed: _currentIndex < _questions.length - 1
                            ? () => setState(() => _currentIndex += 1)
                            : _confirmAndFinish,
                        style: ElevatedButton.styleFrom(
                          backgroundColor:
                              _currentIndex < _questions.length - 1
                                  ? AppTheme.navy
                                  : AppTheme.emerald,
                        ),
                        child: Text(
                          _currentIndex < _questions.length - 1
                              ? 'Sonraki Soru'
                              : 'Sınavı Bitir ve Puanı Gör',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
