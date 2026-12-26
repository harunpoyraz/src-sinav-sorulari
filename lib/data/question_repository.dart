import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';

import '../models/src_models.dart';

class QuestionRepository {
  static const List<String> _questionAssetPaths = [
    'assets/data/questions/common_traffic.json',
    'assets/data/questions/tachograph_laws.json',
    'assets/data/questions/first_aid_vehicle.json',
    'assets/data/questions/passenger_src1_src2.json',
    'assets/data/questions/cargo_src3_src4.json',
    'assets/data/questions/international_src1_src3.json',
    'assets/data/questions/adr_src5.json',
    'assets/data/questions/adr_src5_specialist.json',
    'assets/data/questions/kurye_src.json',
    'assets/data/questions/traffic_signs_scenarios.json',
    'assets/data/questions/src_advanced_laws_cases.json',
    'assets/data/questions/kurye_passenger_cargo_extra.json',
    'assets/data/questions/meb_curriculum_complete.json',
    'assets/data/questions/src_law_customs_passenger_expansion.json',
    'assets/data/questions/kurye_adr_specialist_expansion.json',
  ];

  static const String _summaryAssetPath = 'assets/data/summaries.json';

  final List<Question> _allQuestions = [];
  final List<SummarySheet> _allSummaries = [];
  bool _loaded = false;

  bool get isLoaded => _loaded;
  List<Question> get allQuestions => List.unmodifiable(_allQuestions);
  List<SummarySheet> get allSummaries => List.unmodifiable(_allSummaries);

  Future<void> loadAll() async {
    if (_loaded) return;

    final loadedQuestions = <Question>[];
    for (final path in _questionAssetPaths) {
      final raw = await rootBundle.loadString(path);
      final list = jsonDecode(raw) as List<dynamic>;
      loadedQuestions.addAll(
        list.map((e) => Question.fromJson(e as Map<String, dynamic>)),
      );
    }

    final rawSummaries = await rootBundle.loadString(_summaryAssetPath);
    final summaryList = jsonDecode(rawSummaries) as List<dynamic>;
    final loadedSummaries = summaryList
        .map((e) => SummarySheet.fromJson(e as Map<String, dynamic>))
        .toList();

    _allQuestions
      ..clear()
      ..addAll(loadedQuestions);
    _allSummaries
      ..clear()
      ..addAll(loadedSummaries);
    _loaded = true;
  }

  List<Question> questionsFor(SrcType srcType) {
    return _allQuestions.where((q) => q.appliesTo(srcType)).toList();
  }

  List<Question> trapQuestionsFor(SrcType srcType) {
    return _allQuestions
        .where((q) => q.appliesTo(srcType) && q.isTrap)
        .toList();
  }

  Map<String, List<Question>> topicsFor(SrcType srcType) {
    final grouped = <String, List<Question>>{};
    for (final q in questionsFor(srcType)) {
      grouped.putIfAbsent(q.topic, () => []).add(q);
    }
    return grouped;
  }

  List<SummarySheet> summariesFor(SrcType srcType) {
    return _allSummaries.where((s) => s.appliesTo(srcType)).toList();
  }

  List<Question> searchQuestions(String query, {SrcType? onlySrc}) {
    final qNorm = query.trim().toLowerCase();
    final source = onlySrc != null ? questionsFor(onlySrc) : _allQuestions;
    if (qNorm.isEmpty) return source.take(30).toList();
    return source.where((item) {
      return item.question.toLowerCase().contains(qNorm) ||
          item.explanation.toLowerCase().contains(qNorm) ||
          item.topic.toLowerCase().contains(qNorm) ||
          item.options.any((o) => o.toLowerCase().contains(qNorm));
    }).toList();
  }

  Question? findById(String id) {
    for (final q in _allQuestions) {
      if (q.id == id) return q;
    }
    return null;
  }

  /// Generates a balanced 40-question MEB e-Sınav prioritizing unseen questions
  /// and including up to 8 recent mistakes for active recall.
  List<Question> buildOfficialExam({
    required SrcType srcType,
    required Set<String> solvedIds,
    required Set<String> mistakeIds,
    int count = 40,
    int? seed,
  }) {
    final rng = Random(seed);
    final pool = questionsFor(srcType);
    if (pool.length <= count) {
      final copy = List<Question>.from(pool)..shuffle(rng);
      return copy.map((q) => q.withShuffledOptions(rng)).toList();
    }

    final mistakes = pool.where((q) => mistakeIds.contains(q.id)).toList()
      ..shuffle(rng);
    final unseen = pool
        .where((q) => !solvedIds.contains(q.id) && !mistakeIds.contains(q.id))
        .toList()
      ..shuffle(rng);
    final seen = pool
        .where((q) => solvedIds.contains(q.id) && !mistakeIds.contains(q.id))
        .toList()
      ..shuffle(rng);

    final selected = <Question>[];
    final mistakeTake = min(8, mistakes.length);
    selected.addAll(mistakes.take(mistakeTake));

    final remainingAfterMistakes = count - selected.length;
    selected.addAll(unseen.take(remainingAfterMistakes));

    if (selected.length < count) {
      selected.addAll(seen.take(count - selected.length));
    }
    if (selected.length < count) {
      final usedIds = selected.map((e) => e.id).toSet();
      final leftovers =
          pool.where((q) => !usedIds.contains(q.id)).toList()..shuffle(rng);
      selected.addAll(leftovers.take(count - selected.length));
    }

    selected.shuffle(rng);
    return selected.map((q) => q.withShuffledOptions(rng)).toList();
  }

  /// Builds a quick 10-question mini test (ideal for short breaks).
  List<Question> buildQuickQuiz({
    required SrcType srcType,
    required Set<String> solvedIds,
    int count = 10,
    int? seed,
  }) {
    final rng = Random(seed);
    final pool = questionsFor(srcType);
    final unseen = pool.where((q) => !solvedIds.contains(q.id)).toList()
      ..shuffle(rng);
    final seen = pool.where((q) => solvedIds.contains(q.id)).toList()
      ..shuffle(rng);
    final combined = [...unseen, ...seen];
    return combined
        .take(min(count, combined.length))
        .map((q) => q.withShuffledOptions(rng))
        .toList();
  }

  /// Builds a punchy 5-question diagnostic onboarding quiz highlighting
  /// high-signal trap questions specific to the chosen SRC type.
  List<Question> buildDiagnosticQuiz(
    SrcType srcType, {
    int count = 5,
    int? seed,
  }) {
    final rng = Random(seed);
    final pool = questionsFor(srcType);
    final specialized = pool
        .where((q) => q.srcTypes.length <= 2 && q.isTrap)
        .toList();
    final traps = pool.where((q) => q.isTrap).toList();

    final picked = <Question>[];
    for (final list in [specialized, traps, pool]) {
      for (final q in list) {
        if (picked.length >= count) break;
        if (!picked.any((existing) => existing.id == q.id)) {
          picked.add(q);
        }
      }
    }
    return picked.map((q) => q.withShuffledOptions(rng)).toList();
  }
}
