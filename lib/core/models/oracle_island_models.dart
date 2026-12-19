enum OracleApiErrorType {
  notConfigured,
  unauthorized,
  networkUnreachable,
  serverError,
  invalidPayload,
  cancelled,
}

class OracleApiException implements Exception {
  const OracleApiException(
    this.type,
    this.message, {
    this.statusCode,
  });

  final OracleApiErrorType type;
  final String message;
  final int? statusCode;

  bool get isCancelled => type == OracleApiErrorType.cancelled;
  bool get isUnauthorized => type == OracleApiErrorType.unauthorized;

  @override
  String toString() => message;
}

class OracleHealthStatus {
  const OracleHealthStatus({
    required this.status,
    required this.ffmpeg,
    required this.whisper,
    required this.omnirouteConfigured,
    this.authVerified = false,
  });

  final String status;
  final bool ffmpeg;
  final bool whisper;
  final bool omnirouteConfigured;
  final bool authVerified;

  bool get isOk => status.toLowerCase() == 'ok';

  OracleHealthStatus copyWith({
    String? status,
    bool? ffmpeg,
    bool? whisper,
    bool? omnirouteConfigured,
    bool? authVerified,
  }) {
    return OracleHealthStatus(
      status: status ?? this.status,
      ffmpeg: ffmpeg ?? this.ffmpeg,
      whisper: whisper ?? this.whisper,
      omnirouteConfigured: omnirouteConfigured ?? this.omnirouteConfigured,
      authVerified: authVerified ?? this.authVerified,
    );
  }

  factory OracleHealthStatus.fromMap(Map<String, dynamic> map) {
    return OracleHealthStatus(
      status: (map['status'] ?? 'unknown').toString().trim(),
      ffmpeg: map['ffmpeg'] == true,
      whisper: map['whisper'] == true,
      omnirouteConfigured: map['omniroute_configured'] == true ||
          map['omnirouteConfigured'] == true,
      authVerified: map['authVerified'] == true,
    );
  }
}

class OracleReadyIsland {
  const OracleReadyIsland({
    required this.islandId,
    required this.title,
    required this.targetLanguage,
    required this.cefrLevel,
    required this.sentenceCount,
    required this.totalSizeBytes,
    required this.hasWarmupClip,
    required this.sourceType,
    this.createdAt,
  });

  final String islandId;
  final String title;
  final String targetLanguage;
  final String cefrLevel;
  final int sentenceCount;
  final int totalSizeBytes;
  final bool hasWarmupClip;
  final String sourceType;
  final DateTime? createdAt;

  bool get isFromSecondBrain => sourceType == 'second_brain';

  factory OracleReadyIsland.fromMap(Map<String, dynamic> map) {
    final id = (map['islandId'] ?? map['id'] ?? '').toString().trim();
    if (id.isEmpty) {
      throw const OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Brak pola islandId w odpowiedzi serwera.',
      );
    }
    return OracleReadyIsland(
      islandId: id,
      title: (map['title'] ?? id).toString().trim(),
      targetLanguage:
          (map['targetLanguage'] ?? 'ru').toString().trim().toLowerCase(),
      cefrLevel: (map['cefrLevel'] ?? 'A2').toString().trim().toUpperCase(),
      sentenceCount: _asInt(map['sentenceCount']),
      totalSizeBytes: _asInt(map['totalSizeBytes']),
      hasWarmupClip: map['hasWarmupClip'] == true,
      sourceType: (map['sourceType'] ?? 'app_upload').toString().trim(),
      createdAt: map['createdAt'] != null
          ? DateTime.tryParse(map['createdAt'].toString())
          : null,
    );
  }
}

class OracleJobStatus {
  const OracleJobStatus({
    required this.jobId,
    required this.status,
    required this.progress,
    this.islandId,
    this.error,
  });

  final String jobId;
  final String status;
  final int progress;
  final String? islandId;
  final String? error;

  bool get isReady => status == 'ready';
  bool get isFailed => status == 'failed';
  bool get isTerminal => isReady || isFailed;

  String get polishStatusLabel => switch (status) {
        'queued' => 'W kolejce',
        'transcribing' => 'Transkrypcja audio (STT)',
        'extracting' => 'Ekstrakcja i wzbogacanie zdań',
        'slicing' => 'Cięcie klipów audio (ffmpeg)',
        'ready' => 'Gotowe do pobrania',
        'failed' => 'Błąd przetwarzania',
        _ => status,
      };

  factory OracleJobStatus.fromMap(Map<String, dynamic> map) {
    final id = (map['jobId'] ?? map['job_id'] ?? '').toString().trim();
    return OracleJobStatus(
      jobId: id,
      status: (map['status'] ?? 'queued').toString().trim().toLowerCase(),
      progress: _asInt(map['progress']).clamp(0, 100),
      islandId: _optionalString(map['islandId'] ?? map['island_id']),
      error: _optionalString(map['error']),
    );
  }
}

class OracleManifestSentence {
  const OracleManifestSentence({
    required this.id,
    required this.targetText,
    this.katakana,
    this.phoneticReading,
    required this.sourceText,
    this.notes,
    this.emojis = const [],
    this.isNativeAudio = true,
    this.audioSourceLabel,
    this.nativeAudioFilename,
  });

  final String id;
  final String targetText;
  final String? katakana;
  final String? phoneticReading;
  final String sourceText;
  final String? notes;
  final List<String> emojis;
  final bool isNativeAudio;
  final String? audioSourceLabel;
  final String? nativeAudioFilename;

  factory OracleManifestSentence.fromMap(Map<String, dynamic> map) {
    final id = (map['id'] ?? '').toString().trim();
    final targetText = (map['targetText'] ?? '').toString().trim();
    if (id.isEmpty || targetText.isEmpty) {
      throw const OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Niekompletne zdanie w manifeście wyspy (brak id lub targetText).',
      );
    }

    final rawEmojis = map['emojis'];
    final emojis = <String>[];
    if (rawEmojis is List) {
      for (final item in rawEmojis) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) emojis.add(s);
      }
    }

    return OracleManifestSentence(
      id: id,
      targetText: targetText,
      katakana: _optionalString(map['katakana']),
      phoneticReading: _optionalString(map['phoneticReading']),
      sourceText: (map['sourceText'] ?? targetText).toString().trim(),
      notes: _optionalString(map['notes']),
      emojis: emojis,
      isNativeAudio:
          map.containsKey('isNativeAudio') ? map['isNativeAudio'] == true : true,
      audioSourceLabel: _optionalString(map['audioSourceLabel']),
      nativeAudioFilename: _optionalString(
        map['nativeAudioFilename'] ?? map['audioFilename'],
      ),
    );
  }
}

class OracleIslandManifest {
  const OracleIslandManifest({
    required this.id,
    required this.title,
    required this.cefrLevel,
    required this.tags,
    required this.isCustomIsland,
    required this.targetLanguage,
    required this.translationLanguage,
    this.warmupAudioFilename,
    required this.sentences,
  });

  final String id;
  final String title;
  final String cefrLevel;
  final List<String> tags;
  final bool isCustomIsland;
  final String targetLanguage;
  final String translationLanguage;
  final String? warmupAudioFilename;
  final List<OracleManifestSentence> sentences;

  factory OracleIslandManifest.fromMap(Map<String, dynamic> map) {
    final id = (map['id'] ?? map['islandId'] ?? '').toString().trim();
    final title = (map['title'] ?? id).toString().trim();
    if (id.isEmpty) {
      throw const OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Manifest wyspy nie zawiera poprawnego pola id.',
      );
    }
    final rawSentences = map['sentences'];
    if (rawSentences is! List) {
      throw const OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Manifest wyspy nie zawiera tablicy sentences.',
      );
    }

    final tags = <String>[];
    if (map['tags'] is List) {
      for (final t in map['tags'] as List) {
        final s = t?.toString().trim() ?? '';
        if (s.isNotEmpty) tags.add(s);
      }
    }

    final sentences = <OracleManifestSentence>[];
    for (final item in rawSentences) {
      if (item is Map<String, dynamic>) {
        sentences.add(OracleManifestSentence.fromMap(item));
      } else if (item is Map) {
        sentences.add(
          OracleManifestSentence.fromMap(Map<String, dynamic>.from(item)),
        );
      }
    }

    return OracleIslandManifest(
      id: id,
      title: title.isNotEmpty ? title : id,
      cefrLevel: (map['cefrLevel'] ?? 'A2').toString().trim().toUpperCase(),
      tags: tags,
      isCustomIsland:
          map.containsKey('isCustomIsland') ? map['isCustomIsland'] == true : true,
      targetLanguage:
          (map['targetLanguage'] ?? 'ru').toString().trim().toLowerCase(),
      translationLanguage:
          (map['translationLanguage'] ?? 'pl').toString().trim().toLowerCase(),
      warmupAudioFilename: _optionalString(map['warmupAudioFilename']),
      sentences: sentences,
    );
  }
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

String? _optionalString(Object? value) {
  if (value == null) return null;
  final s = value.toString().trim();
  return s.isEmpty ? null : s;
}
