import 'package:language_islands_app/core/models/daily_plan_models.dart';

/// Jednorazowe nadpisanie planu dnia na konkretną datę lokalną (`YYYY-MM-DD`),
/// np. wygenerowane ręcznie w AI Coach na podstawie notatki na jutro.
///
/// Automatycznie wygasa po minięciu `targetDateKey` w czasie lokalnym.
class DailyPlanOverride {
  const DailyPlanOverride({
    required this.languageCode,
    required this.targetDateKey,
    required this.createdAtUtc,
    this.note,
    required this.recommendation,
  });

  final String languageCode;

  /// Lokalna data docelowa w formacie `YYYY-MM-DD`.
  final String targetDateKey;
  final DateTime createdAtUtc;
  final String? note;
  final DailyRecommendation recommendation;

  static final RegExp dateKeyRegex = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  static bool isValidDateKey(String raw) => dateKeyRegex.hasMatch(raw.trim());

  /// `true` wyłącznie w dniu równym `targetDateKey` w czasie lokalnym.
  bool isActiveForLocalDate(DateTime nowLocal) {
    final todayKey = LanguageRoadmapState.formatLocalDateKey(nowLocal);
    return targetDateKey.trim() == todayKey;
  }

  /// `true`, gdy data `targetDateKey` już minęła względem czasu lokalnego.
  bool isExpiredForLocalDate(DateTime nowLocal) {
    final todayKey = LanguageRoadmapState.formatLocalDateKey(nowLocal);
    return targetDateKey.trim().compareTo(todayKey) < 0;
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'languageCode': languageCode.trim().toLowerCase(),
      'targetDateKey': targetDateKey.trim(),
      'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
      if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
      'recommendation': recommendation.toMap(),
    };
  }

  factory DailyPlanOverride.fromMap(Map<String, dynamic> map) {
    final recMap = map['recommendation'] is Map
        ? Map<String, dynamic>.from(map['recommendation'] as Map)
        : const <String, dynamic>{};
    final rawCreated = map['createdAtUtc'] as String?;
    final parsedCreated =
        rawCreated != null ? DateTime.tryParse(rawCreated)?.toUtc() : null;
    final lang = (map['languageCode'] as String? ?? 'ja').trim().toLowerCase();

    return DailyPlanOverride(
      languageCode: lang.isEmpty ? 'ja' : lang,
      targetDateKey: (map['targetDateKey'] as String? ?? '').trim(),
      createdAtUtc: parsedCreated ?? DateTime.now().toUtc(),
      note: (map['note'] as String?)?.trim(),
      recommendation: DailyRecommendation.fromMap(recMap),
    );
  }
}
