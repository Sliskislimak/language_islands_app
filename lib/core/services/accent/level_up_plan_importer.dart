import 'dart:convert';

import 'package:language_islands_app/core/models/native_vault_models.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';

class LevelUpVaultPackagePlan {
  const LevelUpVaultPackagePlan({
    required this.title,
    this.topicTag,
    required this.vaultIds,
    required this.resolvedItems,
    required this.transcriptIds,
  });

  final String title;
  final String? topicTag;
  final List<String> vaultIds;
  final List<VaultSentenceItem> resolvedItems;
  final Set<String> transcriptIds;
}

class LevelUpPlanImportResult {
  const LevelUpPlanImportResult({
    required this.targetCefrLevel,
    required this.vaultPackages,
    required this.ttsCollections,
    this.skippedReasons = const [],
  });

  final String targetCefrLevel;
  final List<LevelUpVaultPackagePlan> vaultPackages;
  final List<SentenceCollection> ttsCollections;
  final List<String> skippedReasons;
}

/// Strict parser and validator for dual-output `level_up_plan_v1` JSON
/// (`vaultPackages` + `ttsCollections`).
class LevelUpPlanImporter {
  const LevelUpPlanImporter();

  LevelUpPlanImportResult parseJson(
    String rawInput, {
    required String languageCode,
    required String fallbackTargetCefrLevel,
    required List<VaultSentenceItem> availableVaultItems,
    String translationLanguage = 'pl',
  }) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Wklejony plan awansu JSON jest pusty.');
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
        'Oczekiwano obiektu JSON w formacie level_up_plan_v1.',
      );
    }

    final root = Map<String, dynamic>.from(decoded);
    final skippedReasons = <String>[];

    final normLang = languageCode.trim().toLowerCase().isEmpty
        ? 'ru'
        : languageCode.trim().toLowerCase();
    final normTransLang = translationLanguage.trim().toLowerCase().isEmpty
        ? 'pl'
        : translationLanguage.trim().toLowerCase();
    final targetCefr =
        (_optionalString(root['targetCefrLevel']) ?? fallbackTargetCefrLevel)
            .trim()
            .toUpperCase();

    final availableById = <String, VaultSentenceItem>{
      for (final item in availableVaultItems)
        if (item.languageCode.trim().toLowerCase() == normLang)
          item.vaultId: item,
    };

    final vaultPackages = <LevelUpVaultPackagePlan>[];
    final rawPackages = root['vaultPackages'];
    if (rawPackages is List) {
      for (var i = 0; i < rawPackages.length; i++) {
        final entry = rawPackages[i];
        if (entry is! Map) {
          skippedReasons.add('vaultPackages[#${i + 1}]: wpis nie jest obiektem.');
          continue;
        }
        final map = Map<String, dynamic>.from(entry);
        final title = _optionalString(map['title']) ??
            'Paczka Native #${i + 1} ($targetCefr)';
        final topicTag = _optionalString(map['topicTag']);
        final rawIds = map['vaultIds'];
        if (rawIds is! List || rawIds.isEmpty) {
          skippedReasons.add('vaultPackages["$title"]: brak listy vaultIds.');
          continue;
        }

        final resolved = <VaultSentenceItem>[];
        final validIds = <String>[];
        final seenIds = <String>{};
        for (final rawId in rawIds) {
          final id = rawId?.toString().trim() ?? '';
          if (id.isEmpty || !seenIds.add(id)) continue;
          final matched = availableById[id];
          if (matched == null) {
            skippedReasons.add(
              'vaultPackages["$title"]: odrzucono nieznane lub obcojęzyczne vaultId "$id".',
            );
            continue;
          }
          validIds.add(id);
          resolved.add(matched);
        }

        if (resolved.isEmpty) {
          skippedReasons.add(
            'vaultPackages["$title"]: brak pasujących zdań w lokalnym Skarbcu.',
          );
          continue;
        }

        vaultPackages.add(
          LevelUpVaultPackagePlan(
            title: title,
            topicTag: topicTag,
            vaultIds: List<String>.unmodifiable(validIds),
            resolvedItems: List<VaultSentenceItem>.unmodifiable(resolved),
            transcriptIds: Set<String>.unmodifiable(
              resolved.map((e) => e.transcriptId),
            ),
          ),
        );
      }
    }

    final ttsCollections = <SentenceCollection>[];
    final rawCollections = root['ttsCollections'];
    if (rawCollections is List) {
      for (var i = 0; i < rawCollections.length; i++) {
        final entry = rawCollections[i];
        if (entry is! Map) {
          skippedReasons.add('ttsCollections[#${i + 1}]: wpis nie jest obiektem.');
          continue;
        }
        final map = Map<String, dynamic>.from(entry);
        final title = _optionalString(map['title']) ??
            'Wyspa $targetCefr #${i + 1}';
        final colCefr = (_optionalString(map['cefrLevel']) ?? targetCefr)
            .toUpperCase();
        final rawSentences = map['sentences'];
        if (rawSentences is! List || rawSentences.isEmpty) {
          skippedReasons.add('ttsCollections["$title"]: brak tablicy sentences.');
          continue;
        }

        final colId = _optionalString(map['id']) ??
            'lvl_${normLang}_${colCefr.toLowerCase()}_${i + 1}';
        final sentences = <Sentence>[];
        for (var sIdx = 0; sIdx < rawSentences.length; sIdx++) {
          final sEntry = rawSentences[sIdx];
          if (sEntry is! Map) continue;
          final sMap = Map<String, dynamic>.from(sEntry);
          final targetText = (sMap['targetText'] ?? '').toString().trim();
          final sourceText = (sMap['sourceText'] ?? '').toString().trim();
          if (targetText.isEmpty || sourceText.isEmpty) {
            skippedReasons.add(
              'ttsCollections["$title"][#${sIdx + 1}]: brak targetText lub sourceText.',
            );
            continue;
          }

          final emojis = <String>[];
          if (sMap['emojis'] is List) {
            for (final e in sMap['emojis'] as List) {
              final s = e?.toString().trim() ?? '';
              if (s.isNotEmpty && emojis.length < 3) emojis.add(s);
            }
          }

          sentences.add(
            Sentence(
              id: _optionalString(sMap['id']) ?? '${colId}_s${sIdx + 1}',
              targetText: targetText,
              phoneticReading: _optionalString(sMap['phoneticReading']),
              katakana: _optionalString(sMap['katakana']),
              sourceText: sourceText,
              notes: _optionalString(sMap['notes']),
              emojis: List<String>.unmodifiable(emojis),
              isNativeAudio: false,
            ),
          );
        }

        if (sentences.isEmpty) {
          skippedReasons.add(
            'ttsCollections["$title"]: brak poprawnych zdań po walidacji.',
          );
          continue;
        }

        final tags = <String>[];
        if (map['tags'] is List) {
          for (final t in map['tags'] as List) {
            final s = t?.toString().trim() ?? '';
            if (s.isNotEmpty) tags.add(s);
          }
        }
        if (tags.isEmpty) {
          tags.add(colCefr);
        }

        ttsCollections.add(
          SentenceCollection(
            id: colId,
            title: title,
            cefrLevel: colCefr,
            tags: List<String>.unmodifiable(tags),
            isCustomIsland: true,
            targetLanguage: normLang,
            translationLanguage:
                _optionalString(map['translationLanguage'])?.toLowerCase() ??
                    normTransLang,
            sentences: List<Sentence>.unmodifiable(sentences),
          ),
        );
      }
    }

    if (vaultPackages.isEmpty && ttsCollections.isEmpty) {
      throw const FormatException(
        'Plan awansu nie zawiera ani jednej poprawnej paczki vaultPackages, ani kolekcji ttsCollections.',
      );
    }

    return LevelUpPlanImportResult(
      targetCefrLevel: targetCefr,
      vaultPackages: List<LevelUpVaultPackagePlan>.unmodifiable(vaultPackages),
      ttsCollections: List<SentenceCollection>.unmodifiable(ttsCollections),
      skippedReasons: List<String>.unmodifiable(skippedReasons),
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

  String? _optionalString(Object? value) {
    if (value == null) return null;
    final s = value.toString().trim();
    return s.isEmpty ? null : s;
  }
}
