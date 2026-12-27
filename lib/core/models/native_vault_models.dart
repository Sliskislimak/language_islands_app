import 'dart:convert';

enum VaultItemStatus {
  vaulted,
  activated,
  archived;

  String toValue() => name;

  static VaultItemStatus fromString(String? raw) {
    if (raw == null) return VaultItemStatus.vaulted;
    return switch (raw.trim().toLowerCase()) {
      'activated' => VaultItemStatus.activated,
      'archived' => VaultItemStatus.archived,
      _ => VaultItemStatus.vaulted,
    };
  }
}

class VaultSentenceItem {
  const VaultSentenceItem({
    required this.vaultId,
    required this.transcriptId,
    required this.languageCode,
    required this.cefrLevel,
    required this.startMs,
    required this.endMs,
    required this.targetText,
    this.phoneticReading,
    required this.sourceText,
    this.topicTag,
    this.notes,
    this.emojis = const [],
    this.audioSourceLabel,
    this.status = VaultItemStatus.vaulted,
    this.activatedCollectionId,
    required this.createdAtUtc,
  });

  final String vaultId;
  final String transcriptId;
  final String languageCode;
  final String cefrLevel;
  final int startMs;
  final int endMs;
  final String targetText;
  final String? phoneticReading;
  final String sourceText;
  final String? topicTag;
  final String? notes;
  final List<String> emojis;
  final String? audioSourceLabel;
  final VaultItemStatus status;
  final String? activatedCollectionId;
  final DateTime createdAtUtc;

  bool get hasValidTimeRange => startMs >= 0 && endMs > startMs;

  VaultSentenceItem normalized() {
    return VaultSentenceItem(
      vaultId: vaultId.trim(),
      transcriptId: transcriptId.trim(),
      languageCode: languageCode.trim().toLowerCase(),
      cefrLevel: cefrLevel.trim().toUpperCase(),
      startMs: startMs,
      endMs: endMs,
      targetText: targetText.trim(),
      phoneticReading: _optionalString(phoneticReading),
      sourceText: sourceText.trim(),
      topicTag: _optionalString(topicTag),
      notes: _optionalString(notes),
      emojis: List<String>.unmodifiable(
        emojis.map((e) => e.trim()).where((e) => e.isNotEmpty),
      ),
      audioSourceLabel: _optionalString(audioSourceLabel),
      status: status,
      activatedCollectionId: _optionalString(activatedCollectionId),
      createdAtUtc: createdAtUtc.toUtc(),
    );
  }

  VaultSentenceItem copyWith({
    String? vaultId,
    String? transcriptId,
    String? languageCode,
    String? cefrLevel,
    int? startMs,
    int? endMs,
    String? targetText,
    String? phoneticReading,
    bool clearPhoneticReading = false,
    String? sourceText,
    String? topicTag,
    bool clearTopicTag = false,
    String? notes,
    bool clearNotes = false,
    List<String>? emojis,
    String? audioSourceLabel,
    bool clearAudioSourceLabel = false,
    VaultItemStatus? status,
    String? activatedCollectionId,
    bool clearActivatedCollectionId = false,
    DateTime? createdAtUtc,
  }) {
    return VaultSentenceItem(
      vaultId: vaultId ?? this.vaultId,
      transcriptId: transcriptId ?? this.transcriptId,
      languageCode: languageCode ?? this.languageCode,
      cefrLevel: cefrLevel ?? this.cefrLevel,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      targetText: targetText ?? this.targetText,
      phoneticReading: clearPhoneticReading
          ? null
          : (phoneticReading ?? this.phoneticReading),
      sourceText: sourceText ?? this.sourceText,
      topicTag: clearTopicTag ? null : (topicTag ?? this.topicTag),
      notes: clearNotes ? null : (notes ?? this.notes),
      emojis: emojis ?? this.emojis,
      audioSourceLabel: clearAudioSourceLabel
          ? null
          : (audioSourceLabel ?? this.audioSourceLabel),
      status: status ?? this.status,
      activatedCollectionId: clearActivatedCollectionId
          ? null
          : (activatedCollectionId ?? this.activatedCollectionId),
      createdAtUtc: createdAtUtc ?? this.createdAtUtc,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'vaultId': vaultId.trim(),
      'transcriptId': transcriptId.trim(),
      'languageCode': languageCode.trim().toLowerCase(),
      'cefrLevel': cefrLevel.trim().toUpperCase(),
      'startMs': startMs,
      'endMs': endMs,
      'targetText': targetText,
      if (phoneticReading != null && phoneticReading!.trim().isNotEmpty)
        'phoneticReading': phoneticReading!.trim(),
      'sourceText': sourceText,
      if (topicTag != null && topicTag!.trim().isNotEmpty)
        'topicTag': topicTag!.trim(),
      if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
      'emojis': emojis,
      if (audioSourceLabel != null && audioSourceLabel!.trim().isNotEmpty)
        'audioSourceLabel': audioSourceLabel!.trim(),
      'status': status.toValue(),
      if (activatedCollectionId != null &&
          activatedCollectionId!.trim().isNotEmpty)
        'activatedCollectionId': activatedCollectionId!.trim(),
      'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    };
  }

  factory VaultSentenceItem.fromMap(Map<String, dynamic> map) {
    final emojis = <String>[];
    if (map['emojis'] is List) {
      for (final item in map['emojis'] as List) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) emojis.add(s);
      }
    }

    final parsedCreated = DateTime.tryParse(
          (map['createdAtUtc'] ?? map['createdAt'] ?? '').toString().trim(),
        )?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

    return VaultSentenceItem(
      vaultId: (map['vaultId'] ?? '').toString().trim(),
      transcriptId: (map['transcriptId'] ?? '').toString().trim(),
      languageCode: (map['languageCode'] ?? '').toString().trim().toLowerCase(),
      cefrLevel: (map['cefrLevel'] ?? 'A1').toString().trim().toUpperCase(),
      startMs: _asInt(map['startMs']),
      endMs: _asInt(map['endMs']),
      targetText: (map['targetText'] ?? '').toString().trim(),
      phoneticReading: _optionalString(map['phoneticReading']),
      sourceText: (map['sourceText'] ?? '').toString().trim(),
      topicTag: _optionalString(map['topicTag']),
      notes: _optionalString(map['notes']),
      emojis: List<String>.unmodifiable(emojis),
      audioSourceLabel: _optionalString(map['audioSourceLabel']),
      status: VaultItemStatus.fromString(map['status']?.toString()),
      activatedCollectionId: _optionalString(map['activatedCollectionId']),
      createdAtUtc: parsedCreated,
    );
  }
}

class VaultAccentLoop {
  const VaultAccentLoop({
    required this.loopId,
    required this.transcriptId,
    required this.languageCode,
    required this.title,
    required this.startMs,
    required this.endMs,
    required this.targetText,
    this.phoneticReading,
    required this.sourceText,
    this.phoneticFocusNote,
    required this.createdAtUtc,
  });

  final String loopId;
  final String transcriptId;
  final String languageCode;
  final String title;
  final int startMs;
  final int endMs;
  final String targetText;
  final String? phoneticReading;
  final String sourceText;
  final String? phoneticFocusNote;
  final DateTime createdAtUtc;

  bool get hasValidTimeRange => startMs >= 0 && endMs > startMs;

  VaultAccentLoop normalized() {
    return VaultAccentLoop(
      loopId: loopId.trim(),
      transcriptId: transcriptId.trim(),
      languageCode: languageCode.trim().toLowerCase(),
      title: title.trim(),
      startMs: startMs,
      endMs: endMs,
      targetText: targetText.trim(),
      phoneticReading: _optionalString(phoneticReading),
      sourceText: sourceText.trim(),
      phoneticFocusNote: _optionalString(phoneticFocusNote),
      createdAtUtc: createdAtUtc.toUtc(),
    );
  }

  VaultAccentLoop copyWith({
    String? loopId,
    String? transcriptId,
    String? languageCode,
    String? title,
    int? startMs,
    int? endMs,
    String? targetText,
    String? phoneticReading,
    bool clearPhoneticReading = false,
    String? sourceText,
    String? phoneticFocusNote,
    bool clearPhoneticFocusNote = false,
    DateTime? createdAtUtc,
  }) {
    return VaultAccentLoop(
      loopId: loopId ?? this.loopId,
      transcriptId: transcriptId ?? this.transcriptId,
      languageCode: languageCode ?? this.languageCode,
      title: title ?? this.title,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      targetText: targetText ?? this.targetText,
      phoneticReading: clearPhoneticReading
          ? null
          : (phoneticReading ?? this.phoneticReading),
      sourceText: sourceText ?? this.sourceText,
      phoneticFocusNote: clearPhoneticFocusNote
          ? null
          : (phoneticFocusNote ?? this.phoneticFocusNote),
      createdAtUtc: createdAtUtc ?? this.createdAtUtc,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'loopId': loopId.trim(),
      'transcriptId': transcriptId.trim(),
      'languageCode': languageCode.trim().toLowerCase(),
      'title': title.trim(),
      'startMs': startMs,
      'endMs': endMs,
      'targetText': targetText,
      if (phoneticReading != null && phoneticReading!.trim().isNotEmpty)
        'phoneticReading': phoneticReading!.trim(),
      'sourceText': sourceText,
      if (phoneticFocusNote != null && phoneticFocusNote!.trim().isNotEmpty)
        'phoneticFocusNote': phoneticFocusNote!.trim(),
      'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    };
  }

  factory VaultAccentLoop.fromMap(Map<String, dynamic> map) {
    final parsedCreated = DateTime.tryParse(
          (map['createdAtUtc'] ?? map['createdAt'] ?? '').toString().trim(),
        )?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

    return VaultAccentLoop(
      loopId: (map['loopId'] ?? '').toString().trim(),
      transcriptId: (map['transcriptId'] ?? '').toString().trim(),
      languageCode: (map['languageCode'] ?? '').toString().trim().toLowerCase(),
      title: (map['title'] ?? '').toString().trim(),
      startMs: _asInt(map['startMs']),
      endMs: _asInt(map['endMs']),
      targetText: (map['targetText'] ?? '').toString().trim(),
      phoneticReading: _optionalString(map['phoneticReading']),
      sourceText: (map['sourceText'] ?? '').toString().trim(),
      phoneticFocusNote: _optionalString(map['phoneticFocusNote']),
      createdAtUtc: parsedCreated,
    );
  }
}

class NativeVaultData {
  const NativeVaultData({
    this.schemaVersion = 1,
    this.sentences = const [],
    this.accentLoops = const [],
    this.dismissedLevelUpKeys = const {},
    this.updatedAtUtc,
  });

  static String levelUpKey(String languageCode, String targetCefrLevel) =>
      '${languageCode.trim().toLowerCase()}:${targetCefrLevel.trim().toUpperCase()}';

  final int schemaVersion;
  final List<VaultSentenceItem> sentences;
  final List<VaultAccentLoop> accentLoops;
  final Set<String> dismissedLevelUpKeys;
  final DateTime? updatedAtUtc;

  NativeVaultData copyWith({
    int? schemaVersion,
    List<VaultSentenceItem>? sentences,
    List<VaultAccentLoop>? accentLoops,
    Set<String>? dismissedLevelUpKeys,
    DateTime? updatedAtUtc,
    bool clearUpdatedAtUtc = false,
  }) {
    return NativeVaultData(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      sentences: sentences ?? this.sentences,
      accentLoops: accentLoops ?? this.accentLoops,
      dismissedLevelUpKeys:
          dismissedLevelUpKeys ?? this.dismissedLevelUpKeys,
      updatedAtUtc:
          clearUpdatedAtUtc ? null : (updatedAtUtc ?? this.updatedAtUtc),
    );
  }

  Map<String, dynamic> toMap() {
    final sortedDismissed = dismissedLevelUpKeys.toList()..sort();
    return {
      'schemaVersion': schemaVersion,
      'sentences': sentences.map((s) => s.toMap()).toList(),
      'accentLoops': accentLoops.map((l) => l.toMap()).toList(),
      if (sortedDismissed.isNotEmpty) 'dismissedLevelUpKeys': sortedDismissed,
      if (updatedAtUtc != null)
        'updatedAtUtc': updatedAtUtc!.toUtc().toIso8601String(),
    };
  }

  factory NativeVaultData.fromMap(Map<String, dynamic> map) {
    final sentences = <VaultSentenceItem>[];
    if (map['sentences'] is List) {
      for (final item in map['sentences'] as List) {
        if (item is Map<String, dynamic>) {
          final parsed = VaultSentenceItem.fromMap(item);
          if (parsed.vaultId.isNotEmpty) sentences.add(parsed);
        } else if (item is Map) {
          final parsed =
              VaultSentenceItem.fromMap(Map<String, dynamic>.from(item));
          if (parsed.vaultId.isNotEmpty) sentences.add(parsed);
        }
      }
    }

    final accentLoops = <VaultAccentLoop>[];
    if (map['accentLoops'] is List) {
      for (final item in map['accentLoops'] as List) {
        if (item is Map<String, dynamic>) {
          final parsed = VaultAccentLoop.fromMap(item);
          if (parsed.loopId.isNotEmpty) accentLoops.add(parsed);
        } else if (item is Map) {
          final parsed =
              VaultAccentLoop.fromMap(Map<String, dynamic>.from(item));
          if (parsed.loopId.isNotEmpty) accentLoops.add(parsed);
        }
      }
    }

    final dismissedKeys = <String>{};
    if (map['dismissedLevelUpKeys'] is List) {
      for (final item in map['dismissedLevelUpKeys'] as List) {
        final key = item?.toString().trim() ?? '';
        if (key.isNotEmpty) dismissedKeys.add(key);
      }
    }

    final rawSchema = _asInt(map['schemaVersion']);
    final updatedAt = map['updatedAtUtc'] != null
        ? DateTime.tryParse(map['updatedAtUtc'].toString().trim())?.toUtc()
        : null;

    return NativeVaultData(
      schemaVersion: rawSchema > 0 ? rawSchema : 1,
      sentences: List<VaultSentenceItem>.unmodifiable(sentences),
      accentLoops: List<VaultAccentLoop>.unmodifiable(accentLoops),
      dismissedLevelUpKeys: Set<String>.unmodifiable(dismissedKeys),
      updatedAtUtc: updatedAt,
    );
  }

  String toJsonString({bool pretty = true}) {
    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(toMap());
    }
    return jsonEncode(toMap());
  }

  factory NativeVaultData.fromJsonString(String jsonStr) {
    final decoded = jsonDecode(jsonStr);
    if (decoded is Map<String, dynamic>) {
      return NativeVaultData.fromMap(decoded);
    }
    if (decoded is Map) {
      return NativeVaultData.fromMap(Map<String, dynamic>.from(decoded));
    }
    throw const FormatException('NativeVaultData JSON must be an object.');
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
