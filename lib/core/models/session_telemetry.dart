import 'dart:convert';

/// Zdarzenie zmiany oceny gwiazdkowej podczas sesji treningowej.
class RatingChangeEvent {
  const RatingChangeEvent({
    required this.timestamp,
    required this.collectionId,
    required this.sentenceId,
    required this.sentenceTargetText,
    required this.mode,
    required this.previousStars,
    required this.newStars,
    this.languageCode,
    this.revealLatencyMs,
    this.wasRtDegraded = false,
    this.fsrsEffectiveRating,
  });

  final DateTime timestamp;
  final String collectionId;
  final String sentenceId;
  final String sentenceTargetText;

  /// `'shadowing'` lub `'recall'`.
  final String mode;
  final int previousStars;
  final int newStars;
  final String? languageCode;

  /// Czas reakcji w milisekundach od wyświetlenia bodźca do ręcznego odsłonięcia
  /// odpowiedzi w trybie Active Recall (`null` przy auto-reveal lub pauzie w tle).
  final int? revealLatencyMs;

  /// Czy ocena `5★` została cicho zdegradowana w silniku FSRS z `Easy` do `Good`
  /// z powodu przekroczenia progu czasu reakcji ARTS.
  final bool wasRtDegraded;

  /// Efektywna ocena przekazana do FSRS (`'again'`, `'hard'`, `'good'`, `'easy'`),
  /// wyłącznie dla trybu `'recall'`.
  final String? fsrsEffectiveRating;

  int get delta => newStars - previousStars;

  bool get isRegression => newStars < previousStars;

  bool get isPromotion => newStars > previousStars;

  /// Utrata opanowania (5★ → 1..3★ lub 0★).
  bool get isMasteryLoss => previousStars == 5 && newStars < 4;

  RatingChangeEvent copyWith({
    DateTime? timestamp,
    String? collectionId,
    String? sentenceId,
    String? sentenceTargetText,
    String? mode,
    int? previousStars,
    int? newStars,
    String? languageCode,
    int? revealLatencyMs,
    bool clearRevealLatencyMs = false,
    bool? wasRtDegraded,
    String? fsrsEffectiveRating,
    bool clearFsrsEffectiveRating = false,
  }) {
    return RatingChangeEvent(
      timestamp: timestamp ?? this.timestamp,
      collectionId: collectionId ?? this.collectionId,
      sentenceId: sentenceId ?? this.sentenceId,
      sentenceTargetText: sentenceTargetText ?? this.sentenceTargetText,
      mode: mode ?? this.mode,
      previousStars: previousStars ?? this.previousStars,
      newStars: newStars ?? this.newStars,
      languageCode: languageCode ?? this.languageCode,
      revealLatencyMs: clearRevealLatencyMs
          ? null
          : (revealLatencyMs ?? this.revealLatencyMs),
      wasRtDegraded: wasRtDegraded ?? this.wasRtDegraded,
      fsrsEffectiveRating: clearFsrsEffectiveRating
          ? null
          : (fsrsEffectiveRating ?? this.fsrsEffectiveRating),
    );
  }

  Map<String, dynamic> toMap() {
    final normalizedLang = languageCode?.trim().toLowerCase();
    final normalizedFsrsRating = fsrsEffectiveRating?.trim().toLowerCase();
    return <String, dynamic>{
      'timestamp': timestamp.toUtc().toIso8601String(),
      'collectionId': collectionId,
      'sentenceId': sentenceId,
      'sentenceTargetText': sentenceTargetText,
      'mode': mode,
      'previousStars': previousStars,
      'newStars': newStars,
      'delta': delta,
      'isRegression': isRegression,
      if (normalizedLang != null && normalizedLang.isNotEmpty)
        'languageCode': normalizedLang,
      if (revealLatencyMs != null) 'revealLatencyMs': revealLatencyMs,
      if (wasRtDegraded) 'wasRtDegraded': true,
      if (normalizedFsrsRating != null && normalizedFsrsRating.isNotEmpty)
        'fsrsEffectiveRating': normalizedFsrsRating,
    };
  }

  factory RatingChangeEvent.fromMap(Map<String, dynamic> map) {
    final prev = _asInt(map['previousStars']).clamp(0, 5);
    final next = _asInt(map['newStars']).clamp(0, 5);
    final rawLang = _asNullableString(map['languageCode'])?.toLowerCase();
    final rawLatency = map['revealLatencyMs'];
    final parsedLatency = rawLatency == null
        ? null
        : _asInt(rawLatency, fallback: -1);
    final validLatency =
        (parsedLatency != null && parsedLatency >= 0) ? parsedLatency : null;
    final rawFsrs =
        _asNullableString(map['fsrsEffectiveRating'])?.toLowerCase();

    return RatingChangeEvent(
      timestamp: _asDateTime(map['timestamp']) ?? DateTime.now().toUtc(),
      collectionId: _asString(map['collectionId']),
      sentenceId: _asString(map['sentenceId']),
      sentenceTargetText: _asString(map['sentenceTargetText']),
      mode: _normalizeMode(_asString(map['mode'])),
      previousStars: prev,
      newStars: next,
      languageCode: rawLang,
      revealLatencyMs: validLatency,
      wasRtDegraded: map['wasRtDegraded'] == true,
      fsrsEffectiveRating: rawFsrs,
    );
  }

  static String _normalizeMode(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'recall' || lower == 'active_recall' || lower == 'activerecall') {
      return 'recall';
    }
    return 'shadowing';
  }
}

/// Opcjonalna samoocena użytkownika po zakończeniu sesji treningowej.
class SessionSelfAssessment {
  const SessionSelfAssessment({
    required this.energyLevel,
    required this.jawFatigue,
    required this.accentConfidence,
    this.freeTextNote,
  });

  /// Poziom energii 1..5.
  final int energyLevel;

  /// Zmęczenie mięśni aparatu mowy.
  final bool jawFatigue;

  /// Pewność akcentu / wymowy 1..5.
  final int accentConfidence;

  /// Opcjonalna krótka notatka.
  final String? freeTextNote;

  SessionSelfAssessment copyWith({
    int? energyLevel,
    bool? jawFatigue,
    int? accentConfidence,
    String? freeTextNote,
    bool clearNote = false,
  }) {
    return SessionSelfAssessment(
      energyLevel: energyLevel ?? this.energyLevel,
      jawFatigue: jawFatigue ?? this.jawFatigue,
      accentConfidence: accentConfidence ?? this.accentConfidence,
      freeTextNote: clearNote ? null : (freeTextNote ?? this.freeTextNote),
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'energyLevel': energyLevel.clamp(1, 5),
      'jawFatigue': jawFatigue,
      'accentConfidence': accentConfidence.clamp(1, 5),
      if (freeTextNote != null && freeTextNote!.trim().isNotEmpty)
        'freeTextNote': freeTextNote!.trim(),
    };
  }

  factory SessionSelfAssessment.fromMap(Map<String, dynamic> map) {
    final note = _asNullableString(map['freeTextNote']);
    return SessionSelfAssessment(
      energyLevel: _asInt(map['energyLevel'], fallback: 3).clamp(1, 5),
      jawFatigue: map['jawFatigue'] == true,
      accentConfidence: _asInt(map['accentConfidence'], fallback: 3).clamp(1, 5),
      freeTextNote: note,
    );
  }
}

/// Zapisany log zakończonej sesji treningowej w `logs/session_logs.json`.
class CompletedSessionLog {
  const CompletedSessionLog({
    required this.sessionId,
    required this.startedAt,
    required this.endedAt,
    required this.durationSeconds,
    required this.collectionIds,
    required this.modesUsed,
    this.accentWarmupSeconds = 0,
    this.repsExecuted = 0,
    this.uniqueSentencesPracticed = 0,
    this.ratingEvents = const [],
    this.selfAssessment,
    this.languageCode,
  });

  final String sessionId;
  final DateTime startedAt;
  final DateTime endedAt;
  final int durationSeconds;
  final List<String> collectionIds;
  final List<String> modesUsed;
  final int accentWarmupSeconds;
  final int repsExecuted;
  final int uniqueSentencesPracticed;
  final List<RatingChangeEvent> ratingEvents;
  final SessionSelfAssessment? selfAssessment;
  final String? languageCode;

  int get regressionsCount =>
      ratingEvents.where((event) => event.isRegression).length;

  int get masteryLossesCount =>
      ratingEvents.where((event) => event.isMasteryLoss).length;

  int get promotedToFiveCount => ratingEvents
      .where((event) => event.newStars == 5 && event.previousStars < 5)
      .length;

  CompletedSessionLog copyWith({
    String? sessionId,
    DateTime? startedAt,
    DateTime? endedAt,
    int? durationSeconds,
    List<String>? collectionIds,
    List<String>? modesUsed,
    int? accentWarmupSeconds,
    int? repsExecuted,
    int? uniqueSentencesPracticed,
    List<RatingChangeEvent>? ratingEvents,
    SessionSelfAssessment? selfAssessment,
    bool clearSelfAssessment = false,
    String? languageCode,
  }) {
    return CompletedSessionLog(
      sessionId: sessionId ?? this.sessionId,
      startedAt: startedAt ?? this.startedAt,
      endedAt: endedAt ?? this.endedAt,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      collectionIds: collectionIds ?? this.collectionIds,
      modesUsed: modesUsed ?? this.modesUsed,
      accentWarmupSeconds: accentWarmupSeconds ?? this.accentWarmupSeconds,
      repsExecuted: repsExecuted ?? this.repsExecuted,
      uniqueSentencesPracticed:
          uniqueSentencesPracticed ?? this.uniqueSentencesPracticed,
      ratingEvents: ratingEvents ?? this.ratingEvents,
      selfAssessment: clearSelfAssessment
          ? null
          : (selfAssessment ?? this.selfAssessment),
      languageCode: languageCode ?? this.languageCode,
    );
  }

  Map<String, dynamic> toMap() {
    final normalizedLang = languageCode?.trim().toLowerCase();
    return <String, dynamic>{
      'sessionId': sessionId,
      'startedAt': startedAt.toUtc().toIso8601String(),
      'endedAt': endedAt.toUtc().toIso8601String(),
      'durationSeconds': durationSeconds < 0 ? 0 : durationSeconds,
      'collectionIds': collectionIds,
      'modesUsed': modesUsed,
      'accentWarmupSeconds': accentWarmupSeconds < 0 ? 0 : accentWarmupSeconds,
      'repsExecuted': repsExecuted < 0 ? 0 : repsExecuted,
      'uniqueSentencesPracticed':
          uniqueSentencesPracticed < 0 ? 0 : uniqueSentencesPracticed,
      'ratingEvents': ratingEvents.map((e) => e.toMap()).toList(),
      if (selfAssessment != null) 'selfAssessment': selfAssessment!.toMap(),
      if (normalizedLang != null && normalizedLang.isNotEmpty)
        'languageCode': normalizedLang,
    };
  }

  factory CompletedSessionLog.fromMap(Map<String, dynamic> map) {
    final startedAt = _asDateTime(map['startedAt']) ?? DateTime.now().toUtc();
    final endedAt = _asDateTime(map['endedAt']) ?? startedAt;
    final computedDur = endedAt.difference(startedAt).inSeconds;
    final durationSeconds = map['durationSeconds'] != null
        ? _asInt(map['durationSeconds']).clamp(0, 86400 * 7)
        : (computedDur < 0 ? 0 : computedDur);

    final rawEvents = map['ratingEvents'];
    final events = <RatingChangeEvent>[];
    if (rawEvents is List) {
      for (final item in rawEvents) {
        if (item is Map) {
          events.add(
            RatingChangeEvent.fromMap(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    final rawAssessment = map['selfAssessment'];
    final assessment = rawAssessment is Map
        ? SessionSelfAssessment.fromMap(
            Map<String, dynamic>.from(rawAssessment),
          )
        : null;

    return CompletedSessionLog(
      sessionId: _asString(map['sessionId']),
      startedAt: startedAt,
      endedAt: endedAt,
      durationSeconds: durationSeconds,
      collectionIds: _asStringList(map['collectionIds']),
      modesUsed: _asStringList(map['modesUsed']),
      accentWarmupSeconds: _asInt(map['accentWarmupSeconds']).clamp(0, 86400),
      repsExecuted: _asInt(map['repsExecuted']).clamp(0, 1000000),
      uniqueSentencesPracticed:
          _asInt(map['uniqueSentencesPracticed']).clamp(0, 100000),
      ratingEvents: events,
      selfAssessment: assessment,
      languageCode: _asNullableString(map['languageCode'])?.toLowerCase(),
    );
  }

  String toJsonString() => jsonEncode(toMap());
}

String _asString(dynamic value) => value?.toString() ?? '';

String? _asNullableString(dynamic value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

int _asInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

DateTime? _asDateTime(dynamic value) {
  if (value is DateTime) return value.toUtc();
  if (value is String && value.trim().isNotEmpty) {
    return DateTime.tryParse(value.trim())?.toUtc();
  }
  return null;
}

List<String> _asStringList(dynamic value) {
  if (value is! List) return const [];
  return value
      .map((e) => e?.toString().trim() ?? '')
      .where((e) => e.isNotEmpty)
      .toList();
}
