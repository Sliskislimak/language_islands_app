class DailySentenceEntry {
  const DailySentenceEntry({
    required this.sentenceId,
    required this.targetText,
    required this.sourceText,
    this.stars = 0,
    this.mode,
    this.reps = 0,
    required this.timestamp,
    this.languageCode,
  });

  final String sentenceId;
  final String targetText;
  final String sourceText;
  final int stars;
  final String? mode;
  final int reps;
  final DateTime timestamp;
  final String? languageCode;

  DailySentenceEntry copyWith({
    String? sentenceId,
    String? targetText,
    String? sourceText,
    int? stars,
    String? mode,
    int? reps,
    DateTime? timestamp,
    String? languageCode,
  }) {
    return DailySentenceEntry(
      sentenceId: sentenceId ?? this.sentenceId,
      targetText: targetText ?? this.targetText,
      sourceText: sourceText ?? this.sourceText,
      stars: stars ?? this.stars,
      mode: mode ?? this.mode,
      reps: reps ?? this.reps,
      timestamp: timestamp ?? this.timestamp,
      languageCode: languageCode ?? this.languageCode,
    );
  }

  Map<String, dynamic> toMap() {
    final normalizedLang = languageCode?.trim().toLowerCase();
    return {
      'sentenceId': sentenceId,
      'targetText': targetText,
      'sourceText': sourceText,
      'stars': stars,
      if (mode != null) 'mode': mode,
      'reps': reps,
      'timestamp': timestamp.toIso8601String(),
      if (normalizedLang != null && normalizedLang.isNotEmpty)
        'languageCode': normalizedLang,
    };
  }

  factory DailySentenceEntry.fromMap(Map<String, dynamic> map) {
    final rawLang = map['languageCode'] as String?;
    final normalizedLang = rawLang?.trim().toLowerCase();
    return DailySentenceEntry(
      sentenceId: map['sentenceId'] as String? ?? '',
      targetText: map['targetText'] as String? ?? '',
      sourceText: map['sourceText'] as String? ?? '',
      stars: (map['stars'] as num?)?.toInt() ?? 0,
      mode: map['mode'] as String?,
      reps: (map['reps'] as num?)?.toInt() ?? 0,
      timestamp: map['timestamp'] != null
          ? (DateTime.tryParse(map['timestamp'] as String) ?? DateTime.now())
          : DateTime.now(),
      languageCode:
          (normalizedLang != null && normalizedLang.isNotEmpty)
              ? normalizedLang
              : null,
    );
  }
}
