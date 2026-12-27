enum MediaBackendErrorType {
  offlineMode,
  notConfigured,
  unauthorized,
  unsupportedCapability,
  networkUnreachable,
  serverError,
  invalidPayload,
  cancelled,
}

class MediaBackendException implements Exception {
  const MediaBackendException(
    this.type,
    this.message, {
    this.statusCode,
  });

  final MediaBackendErrorType type;
  final String message;
  final int? statusCode;

  bool get isCancelled => type == MediaBackendErrorType.cancelled;
  bool get isUnauthorized => type == MediaBackendErrorType.unauthorized;
  bool get isOffline => type == MediaBackendErrorType.offlineMode;
  bool get isUnsupported => type == MediaBackendErrorType.unsupportedCapability;

  @override
  String toString() => message;
}

class MediaBackendCapabilities {
  const MediaBackendCapabilities({
    required this.status,
    required this.authVerified,
    required this.supportsIslands,
    required this.supportsTranscripts,
    required this.supportsSlice,
    required this.supportsCoach,
    this.maxUploadMb,
    required this.ffmpegAvailable,
    required this.whisperAvailable,
    required this.omnirouteConfigured,
    this.rawCapabilities = const {},
  });

  factory MediaBackendCapabilities.offline() {
    return const MediaBackendCapabilities(
      status: 'offline',
      authVerified: false,
      supportsIslands: false,
      supportsTranscripts: false,
      supportsSlice: false,
      supportsCoach: false,
      maxUploadMb: null,
      ffmpegAvailable: false,
      whisperAvailable: false,
      omnirouteConfigured: false,
      rawCapabilities: {},
    );
  }

  final String status;
  final bool authVerified;
  final bool supportsIslands;
  final bool supportsTranscripts;
  final bool supportsSlice;
  final bool supportsCoach;
  final int? maxUploadMb;
  final bool ffmpegAvailable;
  final bool whisperAvailable;
  final bool omnirouteConfigured;
  final Set<String> rawCapabilities;

  bool get isOk => status.toLowerCase() == 'ok';

  MediaBackendCapabilities copyWith({
    String? status,
    bool? authVerified,
    bool? supportsIslands,
    bool? supportsTranscripts,
    bool? supportsSlice,
    bool? supportsCoach,
    int? maxUploadMb,
    bool clearMaxUploadMb = false,
    bool? ffmpegAvailable,
    bool? whisperAvailable,
    bool? omnirouteConfigured,
    Set<String>? rawCapabilities,
  }) {
    return MediaBackendCapabilities(
      status: status ?? this.status,
      authVerified: authVerified ?? this.authVerified,
      supportsIslands: supportsIslands ?? this.supportsIslands,
      supportsTranscripts: supportsTranscripts ?? this.supportsTranscripts,
      supportsSlice: supportsSlice ?? this.supportsSlice,
      supportsCoach: supportsCoach ?? this.supportsCoach,
      maxUploadMb: clearMaxUploadMb ? null : (maxUploadMb ?? this.maxUploadMb),
      ffmpegAvailable: ffmpegAvailable ?? this.ffmpegAvailable,
      whisperAvailable: whisperAvailable ?? this.whisperAvailable,
      omnirouteConfigured: omnirouteConfigured ?? this.omnirouteConfigured,
      rawCapabilities: rawCapabilities ?? this.rawCapabilities,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'status': status,
      'authVerified': authVerified,
      'supportsIslands': supportsIslands,
      'supportsTranscripts': supportsTranscripts,
      'supportsSlice': supportsSlice,
      'supportsCoach': supportsCoach,
      if (maxUploadMb != null) 'maxUploadMb': maxUploadMb,
      'ffmpegAvailable': ffmpegAvailable,
      'whisperAvailable': whisperAvailable,
      'omnirouteConfigured': omnirouteConfigured,
      'capabilities': rawCapabilities.toList()..sort(),
    };
  }

  factory MediaBackendCapabilities.fromMap(Map<String, dynamic> map) {
    final rawCapsField = map['capabilities'];
    final hasExplicitCapabilities = rawCapsField is List;
    final parsedCaps = <String>{};
    if (rawCapsField is List) {
      for (final item in rawCapsField) {
        final normalized = item?.toString().trim().toLowerCase() ?? '';
        if (normalized.isNotEmpty) {
          parsedCaps.add(normalized);
        }
      }
    }

    final bool supportsIslands;
    final bool supportsTranscripts;
    final bool supportsSlice;
    final bool supportsCoach;

    if (hasExplicitCapabilities) {
      supportsIslands = parsedCaps.contains('islands');
      supportsTranscripts = parsedCaps.contains('transcripts');
      supportsSlice = parsedCaps.contains('slice');
      supportsCoach = parsedCaps.contains('coach');
    } else {
      supportsIslands = map.containsKey('supportsIslands')
          ? map['supportsIslands'] == true
          : true;
      supportsTranscripts = map['supportsTranscripts'] == true;
      supportsSlice = map['supportsSlice'] == true;
      supportsCoach = map['coach_enabled'] == true ||
          map['coachEnabled'] == true ||
          map['supportsCoach'] == true;
    }

    final rawMaxUpload = map['max_upload_mb'] ?? map['maxUploadMb'];
    final parsedMaxUpload =
        rawMaxUpload == null ? null : _asOptionalPositiveInt(rawMaxUpload);

    return MediaBackendCapabilities(
      status: (map['status'] ?? 'unknown').toString().trim(),
      authVerified: map['authVerified'] == true || map['auth_verified'] == true,
      supportsIslands: supportsIslands,
      supportsTranscripts: supportsTranscripts,
      supportsSlice: supportsSlice,
      supportsCoach: supportsCoach,
      maxUploadMb: parsedMaxUpload,
      ffmpegAvailable:
          map['ffmpegAvailable'] == true || map['ffmpeg'] == true,
      whisperAvailable:
          map['whisperAvailable'] == true || map['whisper'] == true,
      omnirouteConfigured: map['omnirouteConfigured'] == true ||
          map['omniroute_configured'] == true,
      rawCapabilities: Set<String>.unmodifiable(parsedCaps),
    );
  }
}

class TranscriptSegment {
  const TranscriptSegment({
    required this.index,
    required this.startMs,
    required this.endMs,
    required this.text,
  });

  final int index;
  final int startMs;
  final int endMs;
  final String text;

  int get durationMs => (endMs - startMs).clamp(0, 1 << 30);

  TranscriptSegment copyWith({
    int? index,
    int? startMs,
    int? endMs,
    String? text,
  }) {
    return TranscriptSegment(
      index: index ?? this.index,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      text: text ?? this.text,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'index': index,
      'startMs': startMs,
      'endMs': endMs,
      'text': text,
    };
  }

  factory TranscriptSegment.fromMap(Map<String, dynamic> map) {
    final start = _nonNegativeInt(map['startMs'] ?? map['start_ms']);
    final end = _nonNegativeInt(map['endMs'] ?? map['end_ms']);
    return TranscriptSegment(
      index: _nonNegativeInt(map['index']),
      startMs: start,
      endMs: end < start ? start : end,
      text: (map['text'] ?? '').toString().trim(),
    );
  }
}

class RemoteTranscriptSummary {
  const RemoteTranscriptSummary({
    required this.transcriptId,
    required this.title,
    required this.language,
    required this.durationMs,
    required this.segmentCount,
    this.createdAt,
    this.expiresAt,
  });

  final String transcriptId;
  final String title;
  final String language;
  final int durationMs;
  final int segmentCount;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  RemoteTranscriptSummary copyWith({
    String? transcriptId,
    String? title,
    String? language,
    int? durationMs,
    int? segmentCount,
    DateTime? createdAt,
    bool clearCreatedAt = false,
    DateTime? expiresAt,
    bool clearExpiresAt = false,
  }) {
    return RemoteTranscriptSummary(
      transcriptId: transcriptId ?? this.transcriptId,
      title: title ?? this.title,
      language: language ?? this.language,
      durationMs: durationMs ?? this.durationMs,
      segmentCount: segmentCount ?? this.segmentCount,
      createdAt: clearCreatedAt ? null : (createdAt ?? this.createdAt),
      expiresAt: clearExpiresAt ? null : (expiresAt ?? this.expiresAt),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'transcriptId': transcriptId,
      'title': title,
      'language': language,
      'durationMs': durationMs,
      'segmentCount': segmentCount,
      if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
      if (expiresAt != null) 'expiresAt': expiresAt!.toUtc().toIso8601String(),
    };
  }

  factory RemoteTranscriptSummary.fromMap(Map<String, dynamic> map) {
    final id = (map['transcriptId'] ?? map['transcript_id'] ?? map['id'] ?? '')
        .toString()
        .trim();
    if (id.isEmpty) {
      throw const MediaBackendException(
        MediaBackendErrorType.invalidPayload,
        'Brak pola transcriptId w podsumowaniu transkrypcji.',
      );
    }
    final title = (map['title'] ?? id).toString().trim();
    return RemoteTranscriptSummary(
      transcriptId: id,
      title: title.isEmpty ? id : title,
      language: (map['language'] ?? '').toString().trim().toLowerCase(),
      durationMs: _nonNegativeInt(map['durationMs'] ?? map['duration_ms']),
      segmentCount:
          _nonNegativeInt(map['segmentCount'] ?? map['segment_count']),
      createdAt: _parseOptionalDateTime(map['createdAt'] ?? map['created_at']),
      expiresAt: _parseOptionalDateTime(map['expiresAt'] ?? map['expires_at']),
    );
  }
}

class RemoteTranscript {
  const RemoteTranscript({
    required this.transcriptId,
    required this.title,
    required this.language,
    required this.durationMs,
    required this.segments,
  });

  final String transcriptId;
  final String title;
  final String language;
  final int durationMs;
  final List<TranscriptSegment> segments;

  RemoteTranscript copyWith({
    String? transcriptId,
    String? title,
    String? language,
    int? durationMs,
    List<TranscriptSegment>? segments,
  }) {
    return RemoteTranscript(
      transcriptId: transcriptId ?? this.transcriptId,
      title: title ?? this.title,
      language: language ?? this.language,
      durationMs: durationMs ?? this.durationMs,
      segments: segments ?? this.segments,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'transcriptId': transcriptId,
      'title': title,
      'language': language,
      'durationMs': durationMs,
      'segments': segments.map((s) => s.toMap()).toList(),
    };
  }

  factory RemoteTranscript.fromMap(Map<String, dynamic> map) {
    final id = (map['transcriptId'] ?? map['transcript_id'] ?? map['id'] ?? '')
        .toString()
        .trim();
    if (id.isEmpty) {
      throw const MediaBackendException(
        MediaBackendErrorType.invalidPayload,
        'Brak pola transcriptId w odpowiedzi transkrypcji.',
      );
    }
    final rawSegments = map['segments'];
    final parsedSegments = <TranscriptSegment>[];
    if (rawSegments is List) {
      for (var i = 0; i < rawSegments.length; i++) {
        final item = rawSegments[i];
        if (item is Map<String, dynamic>) {
          final seg = TranscriptSegment.fromMap(item);
          parsedSegments.add(
            item.containsKey('index') ? seg : seg.copyWith(index: i),
          );
        } else if (item is Map) {
          final converted = Map<String, dynamic>.from(item);
          final seg = TranscriptSegment.fromMap(converted);
          parsedSegments.add(
            converted.containsKey('index') ? seg : seg.copyWith(index: i),
          );
        }
      }
    }

    final title = (map['title'] ?? id).toString().trim();
    return RemoteTranscript(
      transcriptId: id,
      title: title.isEmpty ? id : title,
      language: (map['language'] ?? '').toString().trim().toLowerCase(),
      durationMs: _nonNegativeInt(map['durationMs'] ?? map['duration_ms']),
      segments: List<TranscriptSegment>.unmodifiable(parsedSegments),
    );
  }
}

class TranscriptJobStatus {
  const TranscriptJobStatus({
    required this.jobId,
    required this.status,
    required this.progress,
    this.transcriptId,
    this.error,
  });

  final String jobId;
  final String status;
  final int progress;
  final String? transcriptId;
  final String? error;

  bool get isReady => status == 'ready';
  bool get isFailed => status == 'failed';
  bool get isTerminal => isReady || isFailed;

  TranscriptJobStatus copyWith({
    String? jobId,
    String? status,
    int? progress,
    String? transcriptId,
    bool clearTranscriptId = false,
    String? error,
    bool clearError = false,
  }) {
    return TranscriptJobStatus(
      jobId: jobId ?? this.jobId,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      transcriptId:
          clearTranscriptId ? null : (transcriptId ?? this.transcriptId),
      error: clearError ? null : (error ?? this.error),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'jobId': jobId,
      'status': status,
      'progress': progress,
      if (transcriptId != null) 'transcriptId': transcriptId,
      if (error != null) 'error': error,
    };
  }

  factory TranscriptJobStatus.fromMap(Map<String, dynamic> map) {
    final id = (map['jobId'] ?? map['job_id'] ?? '').toString().trim();
    return TranscriptJobStatus(
      jobId: id,
      status: (map['status'] ?? 'queued').toString().trim().toLowerCase(),
      progress: _asInt(map['progress']).clamp(0, 100),
      transcriptId: _optionalString(map['transcriptId'] ?? map['transcript_id']),
      error: _optionalString(map['error']),
    );
  }
}

class TranscriptSliceItemRequest {
  const TranscriptSliceItemRequest({
    required this.vaultId,
    required this.startMs,
    required this.endMs,
    required this.targetText,
    this.phoneticReading,
    required this.sourceText,
    this.notes,
    this.emojis = const [],
  });

  final String vaultId;
  final int startMs;
  final int endMs;
  final String targetText;
  final String? phoneticReading;
  final String sourceText;
  final String? notes;
  final List<String> emojis;

  TranscriptSliceItemRequest copyWith({
    String? vaultId,
    int? startMs,
    int? endMs,
    String? targetText,
    String? phoneticReading,
    bool clearPhoneticReading = false,
    String? sourceText,
    String? notes,
    bool clearNotes = false,
    List<String>? emojis,
  }) {
    return TranscriptSliceItemRequest(
      vaultId: vaultId ?? this.vaultId,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      targetText: targetText ?? this.targetText,
      phoneticReading: clearPhoneticReading
          ? null
          : (phoneticReading ?? this.phoneticReading),
      sourceText: sourceText ?? this.sourceText,
      notes: clearNotes ? null : (notes ?? this.notes),
      emojis: emojis ?? this.emojis,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'vaultId': vaultId,
      'startMs': startMs,
      'endMs': endMs,
      'targetText': targetText,
      if (phoneticReading != null && phoneticReading!.trim().isNotEmpty)
        'phoneticReading': phoneticReading!.trim(),
      'sourceText': sourceText,
      if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
      'emojis': emojis,
    };
  }

  factory TranscriptSliceItemRequest.fromMap(Map<String, dynamic> map) {
    final emojis = <String>[];
    if (map['emojis'] is List) {
      for (final item in map['emojis'] as List) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) emojis.add(s);
      }
    }
    return TranscriptSliceItemRequest(
      vaultId: (map['vaultId'] ?? map['vault_id'] ?? '').toString().trim(),
      startMs: _nonNegativeInt(map['startMs'] ?? map['start_ms']),
      endMs: _nonNegativeInt(map['endMs'] ?? map['end_ms']),
      targetText: (map['targetText'] ?? map['target_text'] ?? '')
          .toString()
          .trim(),
      phoneticReading:
          _optionalString(map['phoneticReading'] ?? map['phonetic_reading']),
      sourceText: (map['sourceText'] ?? map['source_text'] ?? '')
          .toString()
          .trim(),
      notes: _optionalString(map['notes']),
      emojis: List<String>.unmodifiable(emojis),
    );
  }
}

class TranscriptSliceRequest {
  const TranscriptSliceRequest({
    required this.islandTitle,
    required this.targetLanguage,
    required this.translationLanguage,
    required this.cefrLevel,
    this.audioSourceLabel,
    this.paddingStartMs = 120,
    this.paddingEndMs = 150,
    this.extractWarmupClip = false,
    this.warmupStartMs,
    this.warmupEndMs,
    required this.items,
  });

  final String islandTitle;
  final String targetLanguage;
  final String translationLanguage;
  final String cefrLevel;
  final String? audioSourceLabel;
  final int paddingStartMs;
  final int paddingEndMs;
  final bool extractWarmupClip;
  final int? warmupStartMs;
  final int? warmupEndMs;
  final List<TranscriptSliceItemRequest> items;

  TranscriptSliceRequest copyWith({
    String? islandTitle,
    String? targetLanguage,
    String? translationLanguage,
    String? cefrLevel,
    String? audioSourceLabel,
    bool clearAudioSourceLabel = false,
    int? paddingStartMs,
    int? paddingEndMs,
    bool? extractWarmupClip,
    int? warmupStartMs,
    bool clearWarmupRange = false,
    int? warmupEndMs,
    List<TranscriptSliceItemRequest>? items,
  }) {
    return TranscriptSliceRequest(
      islandTitle: islandTitle ?? this.islandTitle,
      targetLanguage: targetLanguage ?? this.targetLanguage,
      translationLanguage: translationLanguage ?? this.translationLanguage,
      cefrLevel: cefrLevel ?? this.cefrLevel,
      audioSourceLabel: clearAudioSourceLabel
          ? null
          : (audioSourceLabel ?? this.audioSourceLabel),
      paddingStartMs: paddingStartMs ?? this.paddingStartMs,
      paddingEndMs: paddingEndMs ?? this.paddingEndMs,
      extractWarmupClip: extractWarmupClip ?? this.extractWarmupClip,
      warmupStartMs:
          clearWarmupRange ? null : (warmupStartMs ?? this.warmupStartMs),
      warmupEndMs: clearWarmupRange ? null : (warmupEndMs ?? this.warmupEndMs),
      items: items ?? this.items,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'islandTitle': islandTitle.trim(),
      'targetLanguage': targetLanguage.trim().toLowerCase(),
      'translationLanguage': translationLanguage.trim().toLowerCase(),
      'cefrLevel': cefrLevel.trim().toUpperCase(),
      if (audioSourceLabel != null && audioSourceLabel!.trim().isNotEmpty)
        'audioSourceLabel': audioSourceLabel!.trim(),
      'paddingStartMs': paddingStartMs,
      'paddingEndMs': paddingEndMs,
      'extractWarmupClip': extractWarmupClip,
      if (warmupStartMs != null && warmupEndMs != null)
        'warmupRangeMs': {
          'startMs': warmupStartMs,
          'endMs': warmupEndMs,
        },
      'items': items.map((item) => item.toMap()).toList(),
    };
  }

  factory TranscriptSliceRequest.fromMap(Map<String, dynamic> map) {
    final rawItems = map['items'];
    final parsedItems = <TranscriptSliceItemRequest>[];
    if (rawItems is List) {
      for (final item in rawItems) {
        if (item is Map<String, dynamic>) {
          parsedItems.add(TranscriptSliceItemRequest.fromMap(item));
        } else if (item is Map) {
          parsedItems.add(
            TranscriptSliceItemRequest.fromMap(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    int? warmupStart;
    int? warmupEnd;
    final rawWarmup = map['warmupRangeMs'];
    if (rawWarmup is Map) {
      final wMap = Map<String, dynamic>.from(rawWarmup);
      if (wMap['startMs'] != null && wMap['endMs'] != null) {
        warmupStart = _nonNegativeInt(wMap['startMs']);
        warmupEnd = _nonNegativeInt(wMap['endMs']);
      }
    }

    return TranscriptSliceRequest(
      islandTitle: (map['islandTitle'] ?? '').toString().trim(),
      targetLanguage:
          (map['targetLanguage'] ?? '').toString().trim().toLowerCase(),
      translationLanguage:
          (map['translationLanguage'] ?? '').toString().trim().toLowerCase(),
      cefrLevel: (map['cefrLevel'] ?? 'A1').toString().trim().toUpperCase(),
      audioSourceLabel: _optionalString(map['audioSourceLabel']),
      paddingStartMs: map.containsKey('paddingStartMs')
          ? _nonNegativeInt(map['paddingStartMs'])
          : 120,
      paddingEndMs: map.containsKey('paddingEndMs')
          ? _nonNegativeInt(map['paddingEndMs'])
          : 150,
      extractWarmupClip: map['extractWarmupClip'] == true,
      warmupStartMs: warmupStart,
      warmupEndMs: warmupEnd,
      items: List<TranscriptSliceItemRequest>.unmodifiable(parsedItems),
    );
  }
}

class TranscriptSliceResult {
  const TranscriptSliceResult({
    required this.islandId,
    this.readyUrl,
  });

  final String islandId;
  final String? readyUrl;

  TranscriptSliceResult copyWith({
    String? islandId,
    String? readyUrl,
    bool clearReadyUrl = false,
  }) {
    return TranscriptSliceResult(
      islandId: islandId ?? this.islandId,
      readyUrl: clearReadyUrl ? null : (readyUrl ?? this.readyUrl),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'islandId': islandId,
      if (readyUrl != null) 'readyUrl': readyUrl,
    };
  }

  factory TranscriptSliceResult.fromMap(Map<String, dynamic> map) {
    final id = (map['islandId'] ?? map['island_id'] ?? '').toString().trim();
    if (id.isEmpty) {
      throw const MediaBackendException(
        MediaBackendErrorType.invalidPayload,
        'Brak pola islandId w odpowiedzi cięcia audio.',
      );
    }
    return TranscriptSliceResult(
      islandId: id,
      readyUrl: _optionalString(map['readyUrl'] ?? map['ready_url']),
    );
  }
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

int _nonNegativeInt(Object? value) {
  final parsed = _asInt(value);
  return parsed < 0 ? 0 : parsed;
}

int? _asOptionalPositiveInt(Object? value) {
  final parsed = _asInt(value);
  return parsed > 0 ? parsed : null;
}

String? _optionalString(Object? value) {
  if (value == null) return null;
  final s = value.toString().trim();
  return s.isEmpty ? null : s;
}

DateTime? _parseOptionalDateTime(Object? value) {
  if (value == null) return null;
  final s = value.toString().trim();
  if (s.isEmpty) return null;
  return DateTime.tryParse(s);
}
