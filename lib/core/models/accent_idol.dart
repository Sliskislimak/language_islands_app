class AccentExternalLink {
  const AccentExternalLink({
    required this.id,
    required this.label,
    required this.url,
    this.timestampHint,
    this.note,
  });

  final String id;
  final String label;
  final String url;
  final String? timestampHint;
  final String? note;

  AccentExternalLink copyWith({
    String? id,
    String? label,
    String? url,
    String? timestampHint,
    bool clearTimestampHint = false,
    String? note,
    bool clearNote = false,
  }) {
    return AccentExternalLink(
      id: id ?? this.id,
      label: label ?? this.label,
      url: url ?? this.url,
      timestampHint:
          clearTimestampHint ? null : (timestampHint ?? this.timestampHint),
      note: clearNote ? null : (note ?? this.note),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'label': label,
      'url': url,
      if (timestampHint != null && timestampHint!.trim().isNotEmpty)
        'timestampHint': timestampHint!.trim(),
      if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
    };
  }

  factory AccentExternalLink.fromMap(Map<String, dynamic> map) {
    return AccentExternalLink(
      id: (map['id'] ?? '').toString().trim(),
      label: (map['label'] ?? '').toString().trim(),
      url: (map['url'] ?? '').toString().trim(),
      timestampHint: _optionalString(map['timestampHint']),
      note: _optionalString(map['note']),
    );
  }
}

class AccentClipBookmark {
  const AccentClipBookmark({
    required this.id,
    required this.label,
    required this.clipRelativePath,
    required this.startMs,
    required this.endMs,
    this.defaultSpeed = 0.9,
    this.transcript,
    this.pronunciationFocus,
  });

  final String id;
  final String label;
  final String clipRelativePath;
  final int startMs;
  final int endMs;
  final double defaultSpeed;
  final String? transcript;
  final String? pronunciationFocus;

  AccentClipBookmark copyWith({
    String? id,
    String? label,
    String? clipRelativePath,
    int? startMs,
    int? endMs,
    double? defaultSpeed,
    String? transcript,
    bool clearTranscript = false,
    String? pronunciationFocus,
    bool clearPronunciationFocus = false,
  }) {
    return AccentClipBookmark(
      id: id ?? this.id,
      label: label ?? this.label,
      clipRelativePath: clipRelativePath ?? this.clipRelativePath,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      defaultSpeed: defaultSpeed ?? this.defaultSpeed,
      transcript: clearTranscript ? null : (transcript ?? this.transcript),
      pronunciationFocus: clearPronunciationFocus
          ? null
          : (pronunciationFocus ?? this.pronunciationFocus),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'label': label,
      'clipRelativePath': clipRelativePath,
      'startMs': startMs,
      'endMs': endMs,
      'defaultSpeed': defaultSpeed,
      if (transcript != null && transcript!.trim().isNotEmpty)
        'transcript': transcript!.trim(),
      if (pronunciationFocus != null && pronunciationFocus!.trim().isNotEmpty)
        'pronunciationFocus': pronunciationFocus!.trim(),
    };
  }

  factory AccentClipBookmark.fromMap(Map<String, dynamic> map) {
    final start = _nonNegativeInt(map['startMs']);
    final end = _nonNegativeInt(map['endMs']);
    final rawSpeed = map['defaultSpeed'];
    final speed = (rawSpeed is num
            ? rawSpeed.toDouble()
            : double.tryParse(rawSpeed?.toString() ?? '') ?? 0.9)
        .clamp(0.6, 1.2);

    return AccentClipBookmark(
      id: (map['id'] ?? '').toString().trim(),
      label: (map['label'] ?? '').toString().trim(),
      clipRelativePath: (map['clipRelativePath'] ?? '').toString().trim(),
      startMs: start,
      endMs: end > start ? end : start + 300,
      defaultSpeed: speed,
      transcript: _optionalString(map['transcript']),
      pronunciationFocus: _optionalString(map['pronunciationFocus']),
    );
  }
}

class AccentIdol {
  const AccentIdol({
    required this.id,
    required this.name,
    required this.languageCode,
    this.voiceNotes = '',
    this.blindSpots = const [],
    this.isActiveForLanguage = false,
    this.clipBookmarks = const [],
    this.externalLinks = const [],
    required this.createdAt,
  });

  final String id;
  final String name;
  final String languageCode;
  final String voiceNotes;
  final List<String> blindSpots;
  final bool isActiveForLanguage;
  final List<AccentClipBookmark> clipBookmarks;
  final List<AccentExternalLink> externalLinks;
  final DateTime createdAt;

  AccentIdol copyWith({
    String? id,
    String? name,
    String? languageCode,
    String? voiceNotes,
    List<String>? blindSpots,
    bool? isActiveForLanguage,
    List<AccentClipBookmark>? clipBookmarks,
    List<AccentExternalLink>? externalLinks,
    DateTime? createdAt,
  }) {
    return AccentIdol(
      id: id ?? this.id,
      name: name ?? this.name,
      languageCode: languageCode ?? this.languageCode,
      voiceNotes: voiceNotes ?? this.voiceNotes,
      blindSpots: blindSpots ?? this.blindSpots,
      isActiveForLanguage: isActiveForLanguage ?? this.isActiveForLanguage,
      clipBookmarks: clipBookmarks ?? this.clipBookmarks,
      externalLinks: externalLinks ?? this.externalLinks,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'languageCode': languageCode.trim().toLowerCase(),
      'voiceNotes': voiceNotes,
      'blindSpots': blindSpots,
      'isActiveForLanguage': isActiveForLanguage,
      'clipBookmarks': clipBookmarks.map((b) => b.toMap()).toList(),
      'externalLinks': externalLinks.map((l) => l.toMap()).toList(),
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory AccentIdol.fromMap(Map<String, dynamic> map) {
    final blindSpots = <String>[];
    if (map['blindSpots'] is List) {
      for (final item in map['blindSpots'] as List) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) blindSpots.add(s);
      }
    }

    final bookmarks = <AccentClipBookmark>[];
    if (map['clipBookmarks'] is List) {
      for (final item in map['clipBookmarks'] as List) {
        if (item is Map<String, dynamic>) {
          final b = AccentClipBookmark.fromMap(item);
          if (b.id.isNotEmpty && b.clipRelativePath.isNotEmpty) bookmarks.add(b);
        } else if (item is Map) {
          final b = AccentClipBookmark.fromMap(Map<String, dynamic>.from(item));
          if (b.id.isNotEmpty && b.clipRelativePath.isNotEmpty) bookmarks.add(b);
        }
      }
    }

    final links = <AccentExternalLink>[];
    if (map['externalLinks'] is List) {
      for (final item in map['externalLinks'] as List) {
        if (item is Map<String, dynamic>) {
          final l = AccentExternalLink.fromMap(item);
          if (l.id.isNotEmpty && l.url.isNotEmpty) links.add(l);
        } else if (item is Map) {
          final l = AccentExternalLink.fromMap(Map<String, dynamic>.from(item));
          if (l.id.isNotEmpty && l.url.isNotEmpty) links.add(l);
        }
      }
    }

    final rawCreated = map['createdAt']?.toString();
    final parsedCreated = rawCreated != null
        ? (DateTime.tryParse(rawCreated) ?? DateTime.now())
        : DateTime.now();

    return AccentIdol(
      id: (map['id'] ?? '').toString().trim(),
      name: (map['name'] ?? '').toString().trim(),
      languageCode:
          (map['languageCode'] ?? 'ru').toString().trim().toLowerCase(),
      voiceNotes: (map['voiceNotes'] ?? '').toString().trim(),
      blindSpots: blindSpots,
      isActiveForLanguage: map['isActiveForLanguage'] == true,
      clipBookmarks: bookmarks,
      externalLinks: links,
      createdAt: parsedCreated,
    );
  }
}

String? _optionalString(Object? value) {
  if (value == null) return null;
  final s = value.toString().trim();
  return s.isEmpty ? null : s;
}

int _nonNegativeInt(Object? value) {
  if (value is int) return value < 0 ? 0 : value;
  if (value is num) {
    final i = value.toInt();
    return i < 0 ? 0 : i;
  }
  final parsed = int.tryParse(value?.toString() ?? '') ?? 0;
  return parsed < 0 ? 0 : parsed;
}
