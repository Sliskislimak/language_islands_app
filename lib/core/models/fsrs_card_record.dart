import 'package:fsrs/fsrs.dart' as fsrs;

/// Zapisany stan pojedynczej karty FSRS powiązanej ze zdaniem (`Speaking` / Active Recall).
class FsrsCardRecord {
  const FsrsCardRecord({
    required this.collectionId,
    required this.sentenceId,
    required this.languageCode,
    required this.cardId,
    required this.card,
    this.lastRecallAtUtc,
    this.lastRevealLatencyMs,
    this.rtDegradedCount = 0,
  });

  final String collectionId;
  final String sentenceId;
  final String languageCode;
  final int cardId;
  final fsrs.Card card;
  final DateTime? lastRecallAtUtc;
  final int? lastRevealLatencyMs;
  final int rtDegradedCount;

  String get compositeKey => buildCompositeKey(collectionId, sentenceId);

  static String buildCompositeKey(String collectionId, String sentenceId) {
    return '${collectionId.trim()}::${sentenceId.trim()}';
  }

  /// Tworzy głęboką, bezpieczną kopię `fsrs.Card` (z zachowaniem strefy UTC).
  static fsrs.Card cloneCard(fsrs.Card source) {
    return fsrs.Card(
      cardId: source.cardId,
      state: source.state,
      step: source.state == fsrs.State.review ? null : source.step,
      stability: source.stability,
      difficulty: source.difficulty,
      due: source.due.toUtc(),
      lastReview: source.lastReview?.toUtc(),
    );
  }

  /// Inicjalizuje nową, czystą kartę FSRS w stanie `State.learning` (UTC).
  factory FsrsCardRecord.initial({
    required String collectionId,
    required String sentenceId,
    required String languageCode,
    required int cardId,
    DateTime? nowUtc,
  }) {
    final utcNow = (nowUtc ?? DateTime.now().toUtc()).toUtc();
    return FsrsCardRecord(
      collectionId: collectionId.trim(),
      sentenceId: sentenceId.trim(),
      languageCode: languageCode.trim().toLowerCase(),
      cardId: cardId,
      card: fsrs.Card(
        cardId: cardId,
        state: fsrs.State.learning,
        step: 0,
        due: utcNow,
      ),
    );
  }

  FsrsCardRecord copyWith({
    String? collectionId,
    String? sentenceId,
    String? languageCode,
    int? cardId,
    fsrs.Card? card,
    DateTime? lastRecallAtUtc,
    bool clearLastRecallAtUtc = false,
    int? lastRevealLatencyMs,
    bool clearLastRevealLatencyMs = false,
    int? rtDegradedCount,
  }) {
    return FsrsCardRecord(
      collectionId: collectionId ?? this.collectionId,
      sentenceId: sentenceId ?? this.sentenceId,
      languageCode: languageCode ?? this.languageCode,
      cardId: cardId ?? this.cardId,
      card: card != null ? cloneCard(card) : cloneCard(this.card),
      lastRecallAtUtc: clearLastRecallAtUtc
          ? null
          : (lastRecallAtUtc ?? this.lastRecallAtUtc),
      lastRevealLatencyMs: clearLastRevealLatencyMs
          ? null
          : (lastRevealLatencyMs ?? this.lastRevealLatencyMs),
      rtDegradedCount: rtDegradedCount ?? this.rtDegradedCount,
    );
  }

  Map<String, dynamic> toMap() {
    final cardCopy = cloneCard(card);
    return <String, dynamic>{
      'collectionId': collectionId,
      'sentenceId': sentenceId,
      'languageCode': languageCode.trim().toLowerCase(),
      'cardId': cardId,
      if (lastRecallAtUtc != null)
        'lastRecallAtUtc': lastRecallAtUtc!.toUtc().toIso8601String(),
      if (lastRevealLatencyMs != null)
        'lastRevealLatencyMs': lastRevealLatencyMs,
      'rtDegradedCount': rtDegradedCount < 0 ? 0 : rtDegradedCount,
      'fsrsCard': <String, dynamic>{
        'cardId': cardCopy.cardId,
        'state': cardCopy.state.value,
        'step': cardCopy.step,
        'stability': cardCopy.stability,
        'difficulty': cardCopy.difficulty,
        'due': cardCopy.due.toUtc().toIso8601String(),
        'lastReview': cardCopy.lastReview?.toUtc().toIso8601String(),
      },
    };
  }

  factory FsrsCardRecord.fromMap(
    Map<String, dynamic> map, {
    String? fallbackKey,
  }) {
    var colId = (map['collectionId']?.toString() ?? '').trim();
    var sentId = (map['sentenceId']?.toString() ?? '').trim();
    if ((colId.isEmpty || sentId.isEmpty) && fallbackKey != null) {
      final sep = fallbackKey.indexOf('::');
      if (sep >= 0) {
        if (colId.isEmpty) colId = fallbackKey.substring(0, sep).trim();
        if (sentId.isEmpty) sentId = fallbackKey.substring(sep + 2).trim();
      }
    }

    final lang = (map['languageCode']?.toString() ?? 'ja').trim().toLowerCase();
    final parsedCardId = _asPositiveCardId(map['cardId']);
    final lastRecall = _asUtcDateTime(map['lastRecallAtUtc']);
    final rawLatency = map['lastRevealLatencyMs'];
    final parsedLatency = rawLatency == null ? null : _asInt(rawLatency, fallback: -1);
    final validLatency =
        (parsedLatency != null && parsedLatency >= 0) ? parsedLatency : null;
    final degradedCount = _asInt(map['rtDegradedCount']).clamp(0, 1000000);

    final rawCard = map['fsrsCard'];
    final cardMap = rawCard is Map
        ? Map<String, dynamic>.from(rawCard)
        : const <String, dynamic>{};

    final stateVal = _asInt(cardMap['state'], fallback: 1).clamp(1, 3);
    final state = fsrs.State.fromValue(stateVal);
    final rawStep = cardMap['step'];
    final step = state == fsrs.State.review
        ? null
        : (rawStep == null ? 0 : _asInt(rawStep).clamp(0, 100));
    final stability = _asNullableDouble(cardMap['stability']);
    final difficulty = _asNullableDouble(cardMap['difficulty']);
    final due =
        _asUtcDateTime(cardMap['due']) ?? DateTime.now().toUtc();
    final lastReview = _asUtcDateTime(cardMap['lastReview']);
    final effectiveCardId = _asPositiveCardId(
      cardMap['cardId'],
      fallback: parsedCardId,
    );

    final parsedCard = fsrs.Card(
      cardId: effectiveCardId,
      state: state,
      step: step,
      stability: stability,
      difficulty: difficulty,
      due: due,
      lastReview: lastReview,
    );

    return FsrsCardRecord(
      collectionId: colId,
      sentenceId: sentId,
      languageCode: lang.isEmpty ? 'ja' : lang,
      cardId: effectiveCardId,
      card: parsedCard,
      lastRecallAtUtc: lastRecall,
      lastRevealLatencyMs: validLatency,
      rtDegradedCount: degradedCount,
    );
  }
}

/// Całościowy snapshot pliku `{Documents}/logs/fsrs_state.json`.
class FsrsStateSnapshot {
  const FsrsStateSnapshot({
    this.version = 1,
    this.migratedAtUtc,
    this.cards = const {},
  });

  final int version;
  final DateTime? migratedAtUtc;
  final Map<String, FsrsCardRecord> cards;

  FsrsStateSnapshot copyWith({
    int? version,
    DateTime? migratedAtUtc,
    bool clearMigratedAtUtc = false,
    Map<String, FsrsCardRecord>? cards,
  }) {
    return FsrsStateSnapshot(
      version: version ?? this.version,
      migratedAtUtc:
          clearMigratedAtUtc ? null : (migratedAtUtc ?? this.migratedAtUtc),
      cards: cards ?? this.cards,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'version': version,
      if (migratedAtUtc != null)
        'migratedAtUtc': migratedAtUtc!.toUtc().toIso8601String(),
      'cards': <String, dynamic>{
        for (final entry in cards.entries) entry.key: entry.value.toMap(),
      },
    };
  }

  factory FsrsStateSnapshot.fromMap(Map<String, dynamic> map) {
    final version = _asInt(map['version'], fallback: 1);
    final migratedAt = _asUtcDateTime(map['migratedAtUtc']);
    final rawCards = map['cards'];
    final parsedCards = <String, FsrsCardRecord>{};
    if (rawCards is Map) {
      rawCards.forEach((key, value) {
        if (key is! String || value is! Map) return;
        final record = FsrsCardRecord.fromMap(
          Map<String, dynamic>.from(value),
          fallbackKey: key,
        );
        if (record.sentenceId.isNotEmpty) {
          parsedCards[record.compositeKey] = record;
        }
      });
    }
    return FsrsStateSnapshot(
      version: version < 1 ? 1 : version,
      migratedAtUtc: migratedAt,
      cards: parsedCards,
    );
  }
}

int _asInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

int _asPositiveCardId(dynamic value, {int fallback = 1}) {
  final parsed = _asInt(value, fallback: fallback) & 0x7FFFFFFF;
  return parsed == 0 ? 1 : parsed;
}

double? _asNullableDouble(dynamic value) {
  if (value == null) return null;
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}

DateTime? _asUtcDateTime(dynamic value) {
  if (value is DateTime) return value.toUtc();
  if (value is String && value.trim().isNotEmpty) {
    return DateTime.tryParse(value.trim())?.toUtc();
  }
  return null;
}
