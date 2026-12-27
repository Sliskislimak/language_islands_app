import 'dart:convert';

import 'package:language_islands_app/core/models/native_vault_models.dart';

class NativeVaultImportResult {
  const NativeVaultImportResult({
    required this.transcriptId,
    required this.languageCode,
    this.sourceLabel,
    required this.sentences,
    required this.accentLoops,
    this.skippedReasons = const [],
    this.countsByLevel = const {},
  });

  final String transcriptId;
  final String languageCode;
  final String? sourceLabel;
  final List<VaultSentenceItem> sentences;
  final List<VaultAccentLoop> accentLoops;
  final List<String> skippedReasons;
  final Map<String, int> countsByLevel;

  int get totalImported => sentences.length + accentLoops.length;
}

/// Strict parser and validator for multi-level `native_vault_v1` JSON payloads
/// pasted from external AI chats or imported locally offline.
class NativeVaultImporter {
  const NativeVaultImporter();

  static const Set<String> _supportedLevels = {'A1', 'A2', 'B1', 'B2'};

  NativeVaultImportResult parseJson(
    String rawInput, {
    required String fallbackLanguageCode,
    String? fallbackTranscriptId,
    int? maxDurationMs,
  }) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Wklejony tekst JSON jest pusty.');
    }

    final jsonPayload = _extractJsonObjectString(trimmed);
    final dynamic decoded;
    try {
      decoded = jsonDecode(jsonPayload);
    } catch (e) {
      throw FormatException('Niepoprawna składnia JSON: $e');
    }

    if (decoded is! Map) {
      throw const FormatException(
        'Oczekiwano obiektu JSON w formacie native_vault_v1.',
      );
    }

    final root = Map<String, dynamic>.from(decoded);
    final skippedReasons = <String>[];

    final schemaVersion = _optionalString(root['schemaVersion']);
    if (schemaVersion == null) {
      skippedReasons.add(
        'Ostrzeżenie: brak pola schemaVersion (przyjęto zgodność z native_vault_v1).',
      );
    } else if (schemaVersion != 'native_vault_v1') {
      skippedReasons.add(
        'Ostrzeżenie: nieznane schemaVersion "$schemaVersion" (oczekiwano native_vault_v1).',
      );
    }

    final resolvedTranscriptId = _optionalString(root['transcriptId']) ??
        _optionalString(fallbackTranscriptId) ??
        'manual_import';
    final resolvedLanguageCode = (_optionalString(root['languageCode']) ??
            fallbackLanguageCode.trim())
        .toLowerCase();
    final effectiveLang =
        resolvedLanguageCode.isEmpty ? 'ru' : resolvedLanguageCode;
    final sourceLabel = _optionalString(root['sourceLabel']);
    final nowUtc = DateTime.now().toUtc();

    final parsedSentences = <VaultSentenceItem>[];
    final countsByLevel = <String, int>{};

    final rawLevels = root['levels'];
    if (rawLevels is Map) {
      rawLevels.forEach((rawLevelKey, rawItems) {
        final level = rawLevelKey.toString().trim().toUpperCase();
        if (!_supportedLevels.contains(level)) {
          skippedReasons.add('Pominięto nieobsługiwany poziom CEFR: "$level".');
          return;
        }
        if (rawItems is! List) {
          skippedReasons.add('Poziom $level nie jest tablicą JSON.');
          return;
        }

        for (var i = 0; i < rawItems.length; i++) {
          final entry = rawItems[i];
          if (entry is! Map) {
            skippedReasons.add('$level[#${i + 1}]: wpis nie jest obiektem.');
            continue;
          }
          final map = Map<String, dynamic>.from(entry);
          final targetText = (map['targetText'] ?? '').toString().trim();
          final sourceText = (map['sourceText'] ?? '').toString().trim();
          if (targetText.isEmpty || sourceText.isEmpty) {
            skippedReasons.add(
              '$level[#${i + 1}]: brak wymaganego pola targetText lub sourceText.',
            );
            continue;
          }

          final startMs = _tryParseInt(map['startMs']);
          final endMs = _tryParseInt(map['endMs']);
          if (startMs == null || endMs == null || startMs < 0 || endMs <= startMs) {
            skippedReasons.add(
              '$level[#${i + 1}] ("$targetText"): niepoprawny zakres czasu [$startMs-$endMs].',
            );
            continue;
          }
          if (maxDurationMs != null &&
              maxDurationMs > 0 &&
              endMs > maxDurationMs + 1000) {
            skippedReasons.add(
              '$level[#${i + 1}] ("$targetText"): endMs ($endMs) przekracza długość nagrania ($maxDurationMs ms).',
            );
            continue;
          }

          final emojis = <String>[];
          if (map['emojis'] is List) {
            for (final item in map['emojis'] as List) {
              final e = item?.toString().trim() ?? '';
              if (e.isNotEmpty && emojis.length < 3) {
                emojis.add(e);
              }
            }
          }

          final vaultId = _optionalString(map['vaultId']) ??
              _buildDeterministicVaultId(
                transcriptId: resolvedTranscriptId,
                cefrLevel: level,
                startMs: startMs,
                endMs: endMs,
              );

          parsedSentences.add(
            VaultSentenceItem(
              vaultId: vaultId,
              transcriptId: resolvedTranscriptId,
              languageCode: effectiveLang,
              cefrLevel: level,
              startMs: startMs,
              endMs: endMs,
              targetText: targetText,
              phoneticReading: _optionalString(map['phoneticReading']),
              sourceText: sourceText,
              topicTag: _optionalString(map['topicTag']),
              notes: _optionalString(map['notes']),
              emojis: List<String>.unmodifiable(emojis),
              audioSourceLabel:
                  _optionalString(map['audioSourceLabel']) ?? sourceLabel,
              status: VaultItemStatus.vaulted,
              createdAtUtc: nowUtc,
            ),
          );
          countsByLevel[level] = (countsByLevel[level] ?? 0) + 1;
        }
      });
    }

    final parsedLoops = <VaultAccentLoop>[];
    final rawLoops = root['accentLoops'];
    if (rawLoops is List) {
      for (var i = 0; i < rawLoops.length; i++) {
        final entry = rawLoops[i];
        if (entry is! Map) {
          skippedReasons.add('accentLoops[#${i + 1}]: wpis nie jest obiektem.');
          continue;
        }
        final map = Map<String, dynamic>.from(entry);
        final title = (map['title'] ?? '').toString().trim();
        final targetText = (map['targetText'] ?? '').toString().trim();
        if (title.isEmpty || targetText.isEmpty) {
          skippedReasons.add(
            'accentLoops[#${i + 1}]: brak wymaganego pola title lub targetText.',
          );
          continue;
        }

        final startMs = _tryParseInt(map['startMs']);
        final endMs = _tryParseInt(map['endMs']);
        if (startMs == null || endMs == null || startMs < 0 || endMs <= startMs) {
          skippedReasons.add(
            'accentLoops[#${i + 1}] ("$title"): niepoprawny zakres czasu [$startMs-$endMs].',
          );
          continue;
        }
        if (maxDurationMs != null &&
            maxDurationMs > 0 &&
            endMs > maxDurationMs + 1000) {
          skippedReasons.add(
            'accentLoops[#${i + 1}] ("$title"): endMs ($endMs) przekracza długość nagrania ($maxDurationMs ms).',
          );
          continue;
        }

        final loopId = _optionalString(map['loopId']) ??
            _buildDeterministicLoopId(
              transcriptId: resolvedTranscriptId,
              startMs: startMs,
              endMs: endMs,
            );

        parsedLoops.add(
          VaultAccentLoop(
            loopId: loopId,
            transcriptId: resolvedTranscriptId,
            languageCode: effectiveLang,
            title: title,
            startMs: startMs,
            endMs: endMs,
            targetText: targetText,
            phoneticReading: _optionalString(map['phoneticReading']),
            sourceText: (map['sourceText'] ?? '').toString().trim(),
            phoneticFocusNote: _optionalString(map['phoneticFocusNote']),
            createdAtUtc: nowUtc,
          ),
        );
      }
    }

    if (parsedSentences.isEmpty && parsedLoops.isEmpty) {
      throw const FormatException(
        'JSON nie zawiera żadnego poprawnego zdania ani pętli akcentowej.',
      );
    }

    return NativeVaultImportResult(
      transcriptId: resolvedTranscriptId,
      languageCode: effectiveLang,
      sourceLabel: sourceLabel,
      sentences: List<VaultSentenceItem>.unmodifiable(parsedSentences),
      accentLoops: List<VaultAccentLoop>.unmodifiable(parsedLoops),
      skippedReasons: List<String>.unmodifiable(skippedReasons),
      countsByLevel: Map<String, int>.unmodifiable(countsByLevel),
    );
  }

  String _extractJsonObjectString(String input) {
    final fencedMatch = RegExp(
      r'```(?:json)?\s*([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(input);
    if (fencedMatch != null) {
      final candidate = fencedMatch.group(1)?.trim() ?? '';
      if (candidate.isNotEmpty) return candidate;
    }

    final firstBrace = input.indexOf('{');
    final lastBrace = input.lastIndexOf('}');
    if (firstBrace >= 0 && lastBrace > firstBrace) {
      return input.substring(firstBrace, lastBrace + 1).trim();
    }
    return input;
  }

  String _buildDeterministicVaultId({
    required String transcriptId,
    required String cefrLevel,
    required int startMs,
    required int endMs,
  }) {
    final safeTr = transcriptId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'v_${safeTr}_${cefrLevel.toLowerCase()}_${startMs}_$endMs';
  }

  String _buildDeterministicLoopId({
    required String transcriptId,
    required int startMs,
    required int endMs,
  }) {
    final safeTr = transcriptId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'loop_${safeTr}_${startMs}_$endMs';
  }

  int? _tryParseInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  String? _optionalString(Object? value) {
    if (value == null) return null;
    final s = value.toString().trim();
    return s.isEmpty ? null : s;
  }
}
