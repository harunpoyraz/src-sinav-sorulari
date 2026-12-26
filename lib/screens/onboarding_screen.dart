import 'package:material_ui/material_ui.dart';

import '../models/src_models.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/ad_widgets.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _step = 0; // 0: SRC pick, 1: Exam date, 2: 5Q diagnostic, 3: Plan + CTA
  SrcType _chosenSrc = SrcType.src4;
  int _daysPreset = 14;
  DateTime _chosenDate = DateTime.now().add(const Duration(days: 14));

  List<Question> _diagnosticQuestions = [];
  int _diagIndex = 0;
  final Map<String, int> _diagAnswers = {};

  int get _diagCorrectCount {
    int c = 0;
    for (final q in _diagnosticQuestions) {
      if (_diagAnswers[q.id] == q.correctIndex) c += 1;
    }
    return c;
  }

  void _goToDiagnostic() {
    _diagnosticQuestions =
        widget.controller.repository.buildDiagnosticQuiz(_chosenSrc, count: 5);
    _diagIndex = 0;
    _diagAnswers.clear();
    setState(() => _step = 2);
  }

  Future<void> _finishOnboarding({required bool openPaywall}) async {
    // Respect the user's explicit choice on Step 4 ("Ücretsiz Başla" goes
    // straight to Home without forcing a duplicate purchase prompt).
    await widget.controller.completeOnboarding(
      srcType: _chosenSrc,
      examDate: _chosenDate,
      diagnosticCorrect: _diagCorrectCount,
      requestPostOnboardingPaywall: openPaywall,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Progress header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Row(
                children: [
                  if (_step > 0 && _step < 3)
                    IconButton(
                      onPressed: () => setState(() => _step -= 1),
                      icon: const Icon(Icons.arrow_back_rounded),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  if (_step > 0 && _step < 3) const SizedBox(width: 12),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: LinearProgressIndicator(
                        value: (_step + 1) / 4,
                        minHeight: 7,
                        backgroundColor: AppTheme.border,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          AppTheme.emerald,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${_step + 1}/4',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.muted,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: switch (_step) {
                0 => _buildSrcStep(),
                1 => _buildDateStep(),
                2 => _buildDiagnosticStep(),
                _ => _buildPlanStep(),
              },
            ),
            AdaptiveBannerAdSlot(
              controller: widget.controller,
              placement: 'onboarding_bottom',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSrcStep() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: AppTheme.emeraldSoft,
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Text(
            'GÜNCEL 2026-2027 e-SINAV · 40 SORU / 60 PUAN',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: AppTheme.emerald,
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Hangi SRC Belgesine Hazırlanıyorsun?',
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w900,
            color: AppTheme.ink,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Soru bankası, hap özetler ve e-Sınav simülasyonu seçtiğin belgeye göre anında hazırlanır. Sonradan istediğin zaman değiştirebilirsin.',
          style: TextStyle(fontSize: 13.5, color: AppTheme.muted, height: 1.4),
        ),
        const SizedBox(height: 16),
        ...SrcType.values.map((type) {
          final selected = type == _chosenSrc;
          final count = widget.controller.repository.questionsFor(type).length;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: InkWell(
              onTap: () => setState(() => _chosenSrc = type),
              borderRadius: BorderRadius.circular(16),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: selected
                      ? AppTheme.navy.withValues(alpha: 0.06)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: selected ? AppTheme.navy : AppTheme.border,
                    width: selected ? 2.2 : 1.2,
                  ),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: type.color.withValues(alpha: 0.14),
                      child: Icon(type.icon, color: type.color, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                type.code,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15,
                                  color: AppTheme.ink,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '· ${type.shortName}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color: AppTheme.navy,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$count doğrulanmış soru · ${type.description}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.circle_outlined,
                      color: selected ? AppTheme.emerald : AppTheme.border,
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
        const SizedBox(height: 8),
        ElevatedButton(
          onPressed: () => setState(() => _step = 1),
          child: Text('${_chosenSrc.code} ile Devam Et'),
        ),
        const SizedBox(height: 10),
        const Text(
          'Bağımsız eğitim aracıdır; MEB veya UAB resmi uygulaması değildir.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: AppTheme.muted),
        ),
      ],
    );
  }

  Widget _buildDateStep() {
    const presets = [
      (7, '1 Hafta İçinde', 'Yoğun hızlandırılmış plan (Günde 3 deneme)'),
      (14, '2 Hafta İçinde', 'İdeal dengeli plan (Günde 2 deneme)'),
      (30, '1 Ay İçinde', 'Rahat pekiştirme planı (Günde 1 deneme)'),
      (60, 'Henüz Tarih Almadım', 'Konu konu temel oluşturma planı'),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${_chosenSrc.code} Sınavın Ne Zaman?',
            style: const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w900,
              color: AppTheme.ink,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Sınav tarihine göre günlük hedefini belirleyip sınava kadar hazır olmanı sağlıyoruz.',
            style: TextStyle(fontSize: 14, color: AppTheme.muted),
          ),
          const SizedBox(height: 20),
          ...presets.map((p) {
            final selected = _daysPreset == p.$1;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                onTap: () {
                  setState(() {
                    _daysPreset = p.$1;
                    _chosenDate = DateTime.now().add(Duration(days: p.$1));
                  });
                },
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: selected
                        ? AppTheme.navy.withValues(alpha: 0.06)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: selected ? AppTheme.navy : AppTheme.border,
                      width: selected ? 2.2 : 1.2,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.$2,
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              p.$3,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        color: selected ? AppTheme.emerald : AppTheme.border,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          const Spacer(),
          ElevatedButton(
            onPressed: _goToDiagnostic,
            child: const Text('60 Saniyelik Seviye Testine Geç (5 Soru)'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => setState(() => _step = 3),
            child: const Text('Testi Atla, Planımı Göster'),
          ),
        ],
      ),
    );
  }

  Widget _buildDiagnosticStep() {
    if (_diagnosticQuestions.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    final q = _diagnosticQuestions[_diagIndex];
    final chosen = _diagAnswers[q.id];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: [
        Text(
          'Hızlı Seviye Tespiti · Soru ${_diagIndex + 1}/${_diagnosticQuestions.length}',
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: AppTheme.emerald,
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              q.question,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppTheme.ink,
                height: 1.4,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        ...List.generate(q.options.length, (i) {
          final isSelected = chosen == i;
          final isCorrect = i == q.correctIndex;
          Color bg = Colors.white;
          Color border = AppTheme.border;
          if (chosen != null) {
            if (isCorrect) {
              bg = AppTheme.emeraldSoft;
              border = AppTheme.emerald;
            } else if (isSelected) {
              bg = AppTheme.dangerSoft;
              border = AppTheme.danger;
            }
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              onTap: chosen != null
                  ? null
                  : () => setState(() => _diagAnswers[q.id] = i),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: border, width: 1.6),
                ),
                child: Text(
                  '${String.fromCharCode(65 + i)}) ${q.options[i]}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.ink,
                  ),
                ),
              ),
            ),
          );
        }),
        if (chosen != null) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.canvas,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.border),
            ),
            child: Text(
              q.explanation,
              style: const TextStyle(
                fontSize: 13,
                color: AppTheme.ink,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton(
            onPressed: () {
              if (_diagIndex < _diagnosticQuestions.length - 1) {
                setState(() => _diagIndex += 1);
              } else {
                setState(() => _step = 3);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emerald),
            child: Text(
              _diagIndex < _diagnosticQuestions.length - 1
                  ? 'Sonraki Soru'
                  : 'Kişisel Planımı Oluştur',
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPlanStep() {
    final total = _diagnosticQuestions.length;
    final correct = _diagCorrectCount;
    final dailyExams = _daysPreset <= 7 ? 3 : (_daysPreset <= 14 ? 2 : 1);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                Text(
                  '${_chosenSrc.code} HAZIRLIK PLANIN HAZIR',
                  style: const TextStyle(
                    color: Color(0xFF6EE7B7),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  total > 0
                      ? 'Seviye Testi: $correct / $total Doğru'
                      : 'Günde $dailyExams Deneme ile 60+ Puan Hedefi',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Önündeki $_daysPreset günde günde $dailyExams tam 40 soruluk e-Sınav çözüp yanlışlarını tekrar ederek ilk seferde geçmeye odaklanıyoruz.',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text(
                    'Neden Bu Uygulama?',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.ink,
                    ),
                  ),
                  SizedBox(height: 10),
                  Text(
                    '• Uygulama sınavı kalktı — güncel 40 soruluk MEB e-Sınav formatı\n'
                    '• Sıfır hatalı doğrulanmış cevap anahtarı + detaylı çözüm notları\n'
                    '• SRC 1, 2, 3, 4, 5 (ADR) ve SRC Kurye hepsi tek uygulamada\n'
                    '• Yanlışlarım akıllı tekrar destesi, 148 Tuzak Soru ve Gece Modu',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: AppTheme.ink,
                      height: 1.55,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          ElevatedButton.icon(
            onPressed: () => _finishOnboarding(openPaywall: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.emerald,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            icon: const Icon(Icons.workspace_premium_rounded),
            label: const Text('Sınavı Geçme Paketini Gör (PRO)'),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => _finishOnboarding(openPaywall: false),
            child: const Text('Ücretsiz Başla (Günde 2 Tam e-Sınav)'),
          ),
        ],
      ),
    );
  }
}
