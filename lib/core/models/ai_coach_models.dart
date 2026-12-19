import 'dart:convert';

import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';

/// Plan następnej sesji wygenerowany przez AI Coach (Oracle lub wklejony ręcznie).
class NextSessionPlan {
  const NextSessionPlan({
    this.collectionId,
    this.focusSentenceIds = const [],
    this.recommendedMode = PracticeMode.shadowing,
    this.recommendedReps = 3,
    this.recommendedSpeed = 1.0,
    this.recommendedPauseMs = 1000,
    this.recommendedThinkMs = 2500,
    this.warmupClipRelativePath,
    this.recommendedWarmupMinutes = 0,
    this.coachRationale = '',
  });

  final String? collectionId;
  final List<String> focusSentenceIds;
  final PracticeMode recommendedMode;
  final int recommendedReps;
  final double recommendedSpeed;
  final int recommendedPauseMs;
  final int recommendedThinkMs;
  final String? warmupClipRelativePath;
  final int recommendedWarmupMinutes;
  final String coachRationale;

  SessionPreset toSessionPreset() {
    return SessionPreset(
      mode: recommendedMode,
      repsPerSentence: recommendedReps,
      playbackSpeed: recommendedSpeed,
      pauseBetweenRepsMs: recommendedPauseMs,
      recallThinkingDurationMs: recommendedThinkMs,
      warmupClipRelativePath: warmupClipRelativePath,
    );
  }

  NextSessionPlan copyWith({
    String? collectionId,
    List<String>? focusSentenceIds,
    PracticeMode? recommendedMode,
    int? recommendedReps,
    double? recommendedSpeed,
    int? recommendedPauseMs,
    int? recommendedThinkMs,
    String? warmupClipRelativePath,
    int? recommendedWarmupMinutes,
    String? coachRationale,
  }) {
    return NextSessionPlan(
      collectionId: collectionId ?? this.collectionId,
      focusSentenceIds: focusSentenceIds ?? this.focusSentenceIds,
      recommendedMode: recommendedMode ?? this.recommendedMode,
      recommendedReps: recommendedReps ?? this.recommendedReps,
      recommendedSpeed: recommendedSpeed ?? this.recommendedSpeed,
      recommendedPauseMs: recommendedPauseMs ?? this.recommendedPauseMs,
      recommendedThinkMs: recommendedThinkMs ?? this.recommendedThinkMs,
      warmupClipRelativePath:
          warmupClipRelativePath ?? this.warmupClipRelativePath,
      recommendedWarmupMinutes:
          recommendedWarmupMinutes ?? this.recommendedWarmupMinutes,
      coachRationale: coachRationale ?? this.coachRationale,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (collectionId != null && collectionId!.isNotEmpty)
        'collectionId': collectionId,
      'focusSentenceIds': focusSentenceIds,
      'recommendedMode':
          recommendedMode == PracticeMode.recall ? 'recall' : 'shadowing',
      'recommendedReps': recommendedReps,
      'recommendedSpeed': recommendedSpeed,
      'recommendedPauseMs': recommendedPauseMs,
      'recommendedThinkMs': recommendedThinkMs,
      if (warmupClipRelativePath != null && warmupClipRelativePath!.isNotEmpty)
        'warmupClipRelativePath': warmupClipRelativePath,
      'recommendedWarmupMinutes': recommendedWarmupMinutes,
      'coachRationale': coachRationale,
    };
  }

  factory NextSessionPlan.fromMap(Map<String, dynamic> map) {
    final rawIds = map['focusSentenceIds'];
    final ids = <String>[];
    if (rawIds is List) {
      final seen = <String>{};
      for (final item in rawIds) {
        final id = item?.toString().trim() ?? '';
        if (id.isNotEmpty && seen.add(id)) {
          ids.add(id);
        }
      }
    }

    final rawCollectionId = map['collectionId']?.toString().trim();
    final rawWarmup = map['warmupClipRelativePath']?.toString().trim();

    return NextSessionPlan(
      collectionId: (rawCollectionId == null || rawCollectionId.isEmpty)
          ? null
          : rawCollectionId,
      focusSentenceIds: ids,
      recommendedMode: _parsePracticeMode(
        map['recommendedMode'] ?? map['mode'],
      ),
      recommendedReps: _parseInt(
        map['recommendedReps'] ?? map['repsPerSentence'],
        fallback: 3,
      ).clamp(1, 20),
      recommendedSpeed: _parseDouble(
        map['recommendedSpeed'] ?? map['playbackSpeed'],
        fallback: 1.0,
      ).clamp(0.6, 1.5),
      recommendedPauseMs: _parseInt(
        map['recommendedPauseMs'] ?? map['pauseBetweenRepsMs'],
        fallback: 1000,
      ).clamp(250, 4000),
      recommendedThinkMs: _parseInt(
        map['recommendedThinkMs'] ?? map['recallThinkingDurationMs'],
        fallback: 2500,
      ).clamp(500, 15000),
      warmupClipRelativePath:
          (rawWarmup == null || rawWarmup.isEmpty) ? null : rawWarmup,
      recommendedWarmupMinutes: _parseInt(
        map['recommendedWarmupMinutes'],
        fallback: 0,
      ).clamp(0, 30),
      coachRationale: (map['coachRationale'] ?? map['rationale'] ?? '')
          .toString()
          .trim(),
    );
  }

  /// Wyciąga JSON z surowego tekstu (obsługuje bloki ```json ... ``` i tekst otaczający)
  /// oraz zarówno obiekt płaski, jak i zagnieżdżony `{ "nextSessionPlan": { ... } }`.
  static NextSessionPlan parseFromRawText(String rawInput) {
    final jsonMap = extractJsonObject(rawInput);
    if (jsonMap == null) {
      throw const FormatException(
        'Nie znaleziono poprawnego obiektu JSON w tekście planu.',
      );
    }

    final nested = jsonMap['nextSessionPlan'];
    final targetMap = nested is Map
        ? Map<String, dynamic>.from(nested)
        : jsonMap;

    final hasAnyPlanKey = targetMap.containsKey('focusSentenceIds') ||
        targetMap.containsKey('collectionId') ||
        targetMap.containsKey('recommendedMode') ||
        targetMap.containsKey('mode') ||
        targetMap.containsKey('recommendedReps');
    if (!hasAnyPlanKey) {
      throw const FormatException(
        'Obiekt JSON nie zawiera pól planu sesji (np. focusSentenceIds, recommendedMode).',
      );
    }

    return NextSessionPlan.fromMap(targetMap);
  }

  static Map<String, dynamic>? extractJsonObject(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return null;

    // 1. Blok markdown ```json ... ``` lub ``` ... ```
    final fenceRegex = RegExp(
      r'```(?:json)?\s*([\s\S]*?)```',
      caseSensitive: false,
    );
    for (final match in fenceRegex.allMatches(trimmed)) {
      final candidate = match.group(1)?.trim() ?? '';
      final parsed = _tryDecodeMap(candidate);
      if (parsed != null) return parsed;
    }

    // 2. Bezpośredni JSON
    final direct = _tryDecodeMap(trimmed);
    if (direct != null) return direct;

    // 3. Fragment między pierwszym '{' a ostatnim '}'
    final firstBrace = trimmed.indexOf('{');
    final lastBrace = trimmed.lastIndexOf('}');
    if (firstBrace >= 0 && lastBrace > firstBrace) {
      final slice = trimmed.substring(firstBrace, lastBrace + 1);
      final parsed = _tryDecodeMap(slice);
      if (parsed != null) return parsed;
    }

    return null;
  }

  static Map<String, dynamic>? _tryDecodeMap(String candidate) {
    if (candidate.isEmpty) return null;
    try {
      final decoded = jsonDecode(candidate);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  static PracticeMode _parsePracticeMode(dynamic raw) {
    final text = (raw?.toString() ?? '').trim().toLowerCase();
    switch (text) {
      case 'recall':
      case 'active_recall':
      case 'activerecall':
      case 'active recall':
        return PracticeMode.recall;
      case 'shadowing':
      default:
        return PracticeMode.shadowing;
    }
  }
}

/// Zapisany raport lub plan wygenerowany przez AI Coach (`logs/ai_reports.json`).
class AiCoachReport {
  const AiCoachReport({
    required this.id,
    required this.createdAt,
    required this.reportType,
    required this.source,
    required this.summaryMarkdown,
    this.keyFindings = const [],
    this.nextSessionPlan,
    this.regressionsAnalyzed = 0,
    this.sessionsAnalyzed = 0,
    this.languageCode,
  });

  final String id;
  final DateTime createdAt;

  /// `'dynamics_report'` | `'next_session_plan'` | `'manual_import'`
  final String reportType;

  /// `'oracle_omniroute'` | `'manual_clipboard'`
  final String source;
  final String summaryMarkdown;
  final List<String> keyFindings;
  final NextSessionPlan? nextSessionPlan;
  final int regressionsAnalyzed;
  final int sessionsAnalyzed;
  final String? languageCode;

  AiCoachReport copyWith({
    String? id,
    DateTime? createdAt,
    String? reportType,
    String? source,
    String? summaryMarkdown,
    List<String>? keyFindings,
    NextSessionPlan? nextSessionPlan,
    int? regressionsAnalyzed,
    int? sessionsAnalyzed,
    String? languageCode,
  }) {
    return AiCoachReport(
      id: id ?? this.id,
      createdAt: createdAt ?? this.createdAt,
      reportType: reportType ?? this.reportType,
      source: source ?? this.source,
      summaryMarkdown: summaryMarkdown ?? this.summaryMarkdown,
      keyFindings: keyFindings ?? this.keyFindings,
      nextSessionPlan: nextSessionPlan ?? this.nextSessionPlan,
      regressionsAnalyzed: regressionsAnalyzed ?? this.regressionsAnalyzed,
      sessionsAnalyzed: sessionsAnalyzed ?? this.sessionsAnalyzed,
      languageCode: languageCode ?? this.languageCode,
    );
  }

  Map<String, dynamic> toMap() {
    final normalizedLang = languageCode?.trim().toLowerCase();
    return <String, dynamic>{
      'id': id,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'reportType': reportType,
      'source': source,
      'summaryMarkdown': summaryMarkdown,
      'keyFindings': keyFindings,
      if (nextSessionPlan != null) 'nextSessionPlan': nextSessionPlan!.toMap(),
      'regressionsAnalyzed': regressionsAnalyzed,
      'sessionsAnalyzed': sessionsAnalyzed,
      if (normalizedLang != null && normalizedLang.isNotEmpty)
        'languageCode': normalizedLang,
    };
  }

  factory AiCoachReport.fromMap(Map<String, dynamic> map) {
    final rawFindings = map['keyFindings'];
    final findings = rawFindings is List
        ? rawFindings
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];

    final rawPlan = map['nextSessionPlan'];
    final plan = rawPlan is Map
        ? NextSessionPlan.fromMap(Map<String, dynamic>.from(rawPlan))
        : null;

    final createdAtStr = map['createdAt']?.toString().trim();
    final createdAt = (createdAtStr != null && createdAtStr.isNotEmpty)
        ? (DateTime.tryParse(createdAtStr)?.toUtc() ?? DateTime.now().toUtc())
        : DateTime.now().toUtc();

    final rawLang = map['languageCode']?.toString().trim().toLowerCase();

    return AiCoachReport(
      id: (map['id']?.toString().trim().isNotEmpty == true)
          ? map['id'].toString().trim()
          : 'rep_${DateTime.now().microsecondsSinceEpoch}',
      createdAt: createdAt,
      reportType: (map['reportType']?.toString().trim().isNotEmpty == true)
          ? map['reportType'].toString().trim()
          : 'dynamics_report',
      source: (map['source']?.toString().trim().isNotEmpty == true)
          ? map['source'].toString().trim()
          : 'oracle_omniroute',
      summaryMarkdown: (map['summaryMarkdown'] ?? '').toString(),
      keyFindings: findings,
      nextSessionPlan: plan,
      regressionsAnalyzed: _parseInt(map['regressionsAnalyzed']).clamp(0, 100000),
      sessionsAnalyzed: _parseInt(map['sessionsAnalyzed']).clamp(0, 100000),
      languageCode: (rawLang != null && rawLang.isNotEmpty) ? rawLang : null,
    );
  }
}

int _parseInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

double _parseDouble(dynamic value, {double fallback = 1.0}) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) {
    return double.tryParse(value.trim().replaceAll(',', '.')) ?? fallback;
  }
  return fallback;
}
