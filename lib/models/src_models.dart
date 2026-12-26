import 'dart:math';

import 'package:material_ui/material_ui.dart';

enum SrcType {
  src1(
    key: 'SRC1',
    code: 'SRC 1',
    shortName: 'Uluslararası Yolcu',
    description: 'Uluslararası ve yurt içi yolcu taşımacılığı (SRC 2 dahil)',
    colorValue: 0xFF1D4ED8,
    icon: Icons.directions_bus_filled_rounded,
  ),
  src2(
    key: 'SRC2',
    code: 'SRC 2',
    shortName: 'Yurt İçi Yolcu',
    description: 'Şehirlerarası ve yurt içi yolcu taşımacılığı',
    colorValue: 0xFF0284C7,
    icon: Icons.airport_shuttle_rounded,
  ),
  src3(
    key: 'SRC3',
    code: 'SRC 3',
    shortName: 'Uluslararası Eşya',
    description: 'Uluslararası ve yurt içi eşya-kargo taşımacılığı (SRC 4 dahil)',
    colorValue: 0xFF047857,
    icon: Icons.public_rounded,
  ),
  src4(
    key: 'SRC4',
    code: 'SRC 4',
    shortName: 'Yurt İçi Eşya',
    description: 'Yurt içi eşya, yük ve kargo taşımacılığı',
    colorValue: 0xFF0E9F6E,
    icon: Icons.local_shipping_rounded,
  ),
  src5(
    key: 'SRC5',
    code: 'SRC 5',
    shortName: 'Tehlikeli Madde (ADR)',
    description: 'ADR tehlikeli madde, tanker ve sınıf 1-9 taşımacılığı',
    colorValue: 0xFFDC2626,
    icon: Icons.warning_amber_rounded,
  ),
  srcKurye(
    key: 'SRC_KURYE',
    code: 'SRC Kurye',
    shortName: 'Motosiklet Kurye',
    description: 'Motosiklet ve moped ile şehir içi ticari paket dağıtımı',
    colorValue: 0xFFD97706,
    icon: Icons.two_wheeler_rounded,
  );

  const SrcType({
    required this.key,
    required this.code,
    required this.shortName,
    required this.description,
    required this.colorValue,
    required this.icon,
  });

  final String key;
  final String code;
  final String shortName;
  final String description;
  final int colorValue;
  final IconData icon;

  Color get color => Color(colorValue);

  static SrcType fromKey(String value) {
    return SrcType.values.firstWhere(
      (e) => e.key == value,
      orElse: () => SrcType.src4,
    );
  }
}

class Question {
  const Question({
    required this.id,
    required this.srcTypes,
    required this.topic,
    required this.question,
    required this.options,
    required this.correctIndex,
    required this.explanation,
    required this.difficulty,
    required this.isTrap,
  });

  final String id;
  final List<String> srcTypes;
  final String topic;
  final String question;
  final List<String> options;
  final int correctIndex;
  final String explanation;
  final String difficulty;
  final bool isTrap;

  bool appliesTo(SrcType type) => srcTypes.contains(type.key);

  /// Returns a copy of this question with its answer options randomly shuffled
  /// while updating [correctIndex] to track the exact correct answer text.
  Question withShuffledOptions([Random? rng]) {
    if (options.length <= 1) return this;
    final random = rng ?? Random();
    final indices = List<int>.generate(options.length, (i) => i)
      ..shuffle(random);
    final shuffledOptions = [for (final idx in indices) options[idx]];
    final newCorrectIndex = indices.indexOf(correctIndex);
    return Question(
      id: id,
      srcTypes: srcTypes,
      topic: topic,
      question: question,
      options: shuffledOptions,
      correctIndex: newCorrectIndex >= 0 ? newCorrectIndex : correctIndex,
      explanation: explanation,
      difficulty: difficulty,
      isTrap: isTrap,
    );
  }

  factory Question.fromJson(Map<String, dynamic> json) {
    return Question(
      id: json['id'] as String,
      srcTypes: List<String>.from(json['srcTypes'] as List<dynamic>),
      topic: json['topic'] as String,
      question: json['question'] as String,
      options: List<String>.from(json['options'] as List<dynamic>),
      correctIndex: json['correctIndex'] as int,
      explanation: json['explanation'] as String,
      difficulty: (json['difficulty'] as String?) ?? 'medium',
      isTrap: (json['isTrap'] as bool?) ?? false,
    );
  }
}

class SummarySection {
  const SummarySection({required this.heading, required this.items});

  final String heading;
  final List<String> items;

  factory SummarySection.fromJson(Map<String, dynamic> json) {
    return SummarySection(
      heading: json['heading'] as String,
      items: List<String>.from(json['items'] as List<dynamic>),
    );
  }
}

class SummarySheet {
  const SummarySheet({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.iconName,
    required this.srcTypes,
    required this.sections,
  });

  final String id;
  final String title;
  final String subtitle;
  final String iconName;
  final List<String> srcTypes;
  final List<SummarySection> sections;

  bool appliesTo(SrcType type) => srcTypes.contains(type.key);

  IconData get icon {
    switch (iconName) {
      case 'school':
        return Icons.school_rounded;
      case 'timer':
        return Icons.timer_rounded;
      case 'speed':
        return Icons.speed_rounded;
      case 'badge':
        return Icons.badge_rounded;
      case 'warning':
        return Icons.warning_amber_rounded;
      case 'medical_services':
        return Icons.medical_services_rounded;
      case 'local_shipping':
        return Icons.local_shipping_rounded;
      case 'two_wheeler':
        return Icons.two_wheeler_rounded;
      case 'traffic':
        return Icons.traffic_rounded;
      case 'science':
        return Icons.science_rounded;
      case 'public':
        return Icons.public_rounded;
      case 'tips_and_updates':
        return Icons.tips_and_updates_rounded;
      default:
        return Icons.menu_book_rounded;
    }
  }

  factory SummarySheet.fromJson(Map<String, dynamic> json) {
    return SummarySheet(
      id: json['id'] as String,
      title: json['title'] as String,
      subtitle: json['subtitle'] as String,
      iconName: (json['icon'] as String?) ?? 'menu_book',
      srcTypes: List<String>.from(json['srcTypes'] as List<dynamic>),
      sections: (json['sections'] as List<dynamic>)
          .map((e) => SummarySection.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

enum ExamMode {
  officialSimulation,
  topicPractice,
  trapQuestions,
  mistakesReview,
  diagnostic,
}

class ExamResult {
  const ExamResult({
    required this.id,
    required this.srcTypeKey,
    required this.mode,
    required this.timestampIso,
    required this.totalQuestions,
    required this.correctCount,
    required this.durationSeconds,
    required this.wrongQuestionIds,
  });

  final String id;
  final String srcTypeKey;
  final String mode;
  final String timestampIso;
  final int totalQuestions;
  final int correctCount;
  final int durationSeconds;
  final List<String> wrongQuestionIds;

  double get score =>
      totalQuestions == 0 ? 0 : (correctCount / totalQuestions) * 100.0;

  bool get passed => score >= 60.0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'srcTypeKey': srcTypeKey,
        'mode': mode,
        'timestampIso': timestampIso,
        'totalQuestions': totalQuestions,
        'correctCount': correctCount,
        'durationSeconds': durationSeconds,
        'wrongQuestionIds': wrongQuestionIds,
      };

  factory ExamResult.fromJson(Map<String, dynamic> json) {
    return ExamResult(
      id: json['id'] as String,
      srcTypeKey: json['srcTypeKey'] as String,
      mode: json['mode'] as String,
      timestampIso: json['timestampIso'] as String,
      totalQuestions: json['totalQuestions'] as int,
      correctCount: json['correctCount'] as int,
      durationSeconds: json['durationSeconds'] as int,
      wrongQuestionIds:
          List<String>.from((json['wrongQuestionIds'] as List<dynamic>?) ?? []),
    );
  }
}

class PaywallPackage {
  const PaywallPackage({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.priceTry,
    required this.periodLabel,
    required this.badge,
    required this.isRecommended,
    this.storePriceLabel,
  });

  final String id;
  final String title;
  final String subtitle;
  final double priceTry;
  final String periodLabel;
  final String? badge;
  final bool isRecommended;
  final String? storePriceLabel;

  String get formattedPrice {
    if (storePriceLabel != null && storePriceLabel!.isNotEmpty) {
      return storePriceLabel!;
    }
    final fixed = priceTry.toStringAsFixed(2).replaceAll('.', ',');
    return '₺$fixed';
  }
}

class RoasEventLog {
  const RoasEventLog({
    required this.name,
    required this.timestampIso,
    required this.params,
  });

  final String name;
  final String timestampIso;
  final Map<String, Object> params;

  Map<String, dynamic> toJson() => {
        'name': name,
        'timestampIso': timestampIso,
        'params': params,
      };

  factory RoasEventLog.fromJson(Map<String, dynamic> json) {
    final rawParams = (json['params'] as Map<String, dynamic>?) ?? {};
    return RoasEventLog(
      name: json['name'] as String,
      timestampIso: json['timestampIso'] as String,
      params: rawParams.map((k, v) => MapEntry(k, v as Object)),
    );
  }
}
