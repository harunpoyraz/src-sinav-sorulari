import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/ad_widgets.dart';
import '../widgets/visual_signs_cards.dart';

class SummariesTab extends StatefulWidget {
  const SummariesTab({
    super.key,
    required this.controller,
    this.initialSubTab = 0,
  });

  final AppController controller;
  final int initialSubTab;

  @override
  State<SummariesTab> createState() => _SummariesTabState();
}

class _SummariesTabState extends State<SummariesTab> {
  late int _subTab; // 0: Hap Özet, 1: Görsel Levhalar, 2: Soru Arama
  bool _showAllSrc = false;
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _subTab = widget.initialSubTab;
  }

  @override
  void didUpdateWidget(covariant SummariesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSubTab != widget.initialSubTab) {
      setState(() => _subTab = widget.initialSubTab);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final src = widget.controller.selectedSrcType;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(
              value: 0,
              label: Text('Özetler', style: TextStyle(fontSize: 12.5)),
              icon: Icon(Icons.menu_book_rounded, size: 17),
            ),
            ButtonSegment(
              value: 1,
              label: Text('Levhalar', style: TextStyle(fontSize: 12.5)),
              icon: Icon(Icons.traffic_rounded, size: 17),
            ),
            ButtonSegment(
              value: 2,
              label: Text('Soru Ara', style: TextStyle(fontSize: 12.5)),
              icon: Icon(Icons.search_rounded, size: 17),
            ),
          ],
          selected: {_subTab},
          onSelectionChanged: (s) {
            final next = s.first;
            if (next == _subTab) return;
            setState(() => _subTab = next);
            const names = ['summaries', 'signs', 'search'];
            widget.controller.triggerMenuInterstitial(
              placement: 'menu_guide_${names[next]}',
            );
          },
        ),
        const SizedBox(height: 14),
        if (_subTab == 0) ..._buildSummariesSection(context, src),
        if (_subTab == 1) const VisualSignsGallery(),
        if (_subTab == 2) ..._buildQuestionSearchSection(context, src),
      ],
    );
  }

  List<Widget> _buildSummariesSection(BuildContext context, dynamic src) {
    final summaries = _showAllSrc
        ? widget.controller.repository.allSummaries
        : widget.controller.repository.summariesFor(widget.controller.selectedSrcType);

    return [
      Row(
        children: [
          Expanded(
            child: Text(
              _showAllSrc
                  ? 'Tüm SRC Hap Özetleri (${summaries.length})'
                  : '${widget.controller.selectedSrcType.code} Hap Özetler (${summaries.length})',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary(context),
              ),
            ),
          ),
          FilterChip(
            label: const Text('Tümü'),
            selected: _showAllSrc,
            onSelected: (v) => setState(() => _showAllSrc = v),
          ),
        ],
      ),
      const SizedBox(height: 10),
      for (var i = 0; i < summaries.length; i++) ...[
        if (i == 2)
          MrecBannerAdSlot(
            controller: widget.controller,
            placement: 'guide_summaries_mrec',
            margin: const EdgeInsets.only(bottom: 12),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Card(
            child: ExpansionTile(
              initiallyExpanded: summaries[i].id == summaries.first.id,
              leading: CircleAvatar(
                backgroundColor: AppTheme.emerald.withValues(alpha: 0.14),
                child: Icon(summaries[i].icon, color: AppTheme.emerald, size: 20),
              ),
              title: Text(
                summaries[i].title,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary(context),
                ),
              ),
              subtitle: Text(
                summaries[i].subtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary(context),
                ),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: summaries[i].sections.map((section) {
                return Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        section.heading,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.isDark(context)
                              ? const Color(0xFF6EE7B7)
                              : AppTheme.navy,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ...section.items.map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 6),
                                child: Icon(
                                  Icons.circle,
                                  size: 6,
                                  color: AppTheme.emerald,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  item,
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
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ],
    ];
  }

  List<Widget> _buildQuestionSearchSection(BuildContext context, dynamic src) {
    final results = widget.controller.repository.searchQuestions(
      _searchQuery,
      onlySrc: _showAllSrc ? null : widget.controller.selectedSrcType,
    );

    return [
      TextField(
        controller: _searchCtrl,
        onChanged: (v) => setState(() => _searchQuery = v),
        decoration: InputDecoration(
          hintText: 'Ara: takograf, 1203, promil, K2, kontra, 60 puan...',
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _searchQuery = '');
                  },
                  icon: const Icon(Icons.close_rounded),
                )
              : null,
          filled: true,
          fillColor: AppTheme.cardBg(context),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: AppTheme.borderColor(context)),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: Text(
              '${results.length} soru bulundu',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppTheme.textSecondary(context),
              ),
            ),
          ),
          FilterChip(
            label: Text(
              'Tüm ${widget.controller.repository.allQuestions.length} Soruda Ara',
            ),
            selected: _showAllSrc,
            onSelected: (v) => setState(() => _showAllSrc = v),
          ),
        ],
      ),
      const SizedBox(height: 10),
      for (var i = 0; i < (results.length > 40 ? 40 : results.length); i++) ...[
        if (i == 2)
          MrecBannerAdSlot(
            controller: widget.controller,
            placement: 'guide_search_mrec',
            margin: const EdgeInsets.only(bottom: 10),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Card(
            child: ExpansionTile(
              tilePadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              title: Text(
                results[i].question,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary(context),
                ),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${results[i].topic} · ${results[i].srcTypes.join(", ")}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.textSecondary(context),
                  ),
                ),
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Doğru Cevap: ${results[i].options[results[i].correctIndex]}',
                    style: const TextStyle(
                      fontSize: 13,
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
                    results[i].explanation,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textPrimary(context),
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ];
  }
}
