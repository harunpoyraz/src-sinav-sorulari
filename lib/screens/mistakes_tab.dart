import 'package:material_ui/material_ui.dart';

import '../models/src_models.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/ad_widgets.dart';
import 'exam_screen.dart';

class MistakesTab extends StatefulWidget {
  const MistakesTab({super.key, required this.controller});

  final AppController controller;

  @override
  State<MistakesTab> createState() => _MistakesTabState();
}

class _MistakesTabState extends State<MistakesTab> {
  int _segment = 0; // 0 = Yanlışlarım, 1 = Kaydedilenler

  @override
  Widget build(BuildContext context) {
    final mistakes = widget.controller.activeMistakeQuestions;
    final favorites = widget.controller.activeFavoriteQuestions;
    final list = _segment == 0 ? mistakes : favorites;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        SegmentedButton<int>(
          segments: [
            ButtonSegment(
              value: 0,
              label: Text('Yanlışlarım (${mistakes.length})'),
              icon: const Icon(Icons.replay_rounded, size: 18),
            ),
            ButtonSegment(
              value: 1,
              label: Text('Kaydedilenler (${favorites.length})'),
              icon: const Icon(Icons.bookmark_rounded, size: 18),
            ),
          ],
          selected: {_segment},
          onSelectionChanged: (s) {
            final next = s.first;
            if (next == _segment) return;
            setState(() => _segment = next);
            widget.controller.triggerMenuInterstitial(
              placement: next == 0 ? 'menu_mistakes_list' : 'menu_favorites_list',
            );
          },
        ),
        const SizedBox(height: 14),
        if (_segment == 0 && mistakes.isNotEmpty) ...[
          ElevatedButton.icon(
            onPressed: () async {
              await widget.controller.triggerMenuInterstitial(
                placement: 'menu_start_mistakes_review',
              );
              if (!context.mounted) return;
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ExamScreen(
                    controller: widget.controller,
                    title: 'Yanlışlarım Tekrar Testi',
                    mode: ExamMode.mistakesReview,
                    questions: List<Question>.from(mistakes)..shuffle(),
                    instantFeedback: true,
                  ),
                ),
              );
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.amber),
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(
              '${mistakes.length} Yanlış Soruyu Anlık Çözümle Tekrarla',
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (list.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(
                    _segment == 0
                        ? Icons.check_circle_outline_rounded
                        : Icons.bookmark_border_rounded,
                    size: 44,
                    color: AppTheme.muted,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _segment == 0
                        ? 'Şu an yanlış yaptığın soru yok!'
                        : 'Henüz kaydettiğin bir soru yok.',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: AppTheme.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _segment == 0
                        ? 'Denemelerde yanlış yaptığın sorular otomatik olarak burada toplanır; doğru çözdüğünde listeden silinir.'
                        : 'Sınav veya konu testi çözerken "Kaydet" butonuna bastığın sorular burada listelenir.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13, color: AppTheme.muted),
                  ),
                ],
              ),
            ),
          ),
        MrecBannerAdSlot(
          controller: widget.controller,
          placement: 'mistakes_mrec',
          margin: const EdgeInsets.only(bottom: 12),
        ),
        ...list.map((q) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                title: Text(
                  q.question,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary(context),
                  ),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    q.topic,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary(context),
                    ),
                  ),
                ),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Doğru Cevap: ${q.options[q.correctIndex]}',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.emerald,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.softSurface(context),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      q.explanation,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textPrimary(context),
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}
