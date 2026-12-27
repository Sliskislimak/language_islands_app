import 'package:language_islands_app/core/models/native_vault_models.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';

class LevelUpPromptInput {
  const LevelUpPromptInput({
    required this.languageCode,
    this.translationLanguage = 'pl',
    required this.previousCefrLevel,
    required this.targetCefrLevel,
    required this.collections,
    required this.vaultItemsForTargetLevel,
    this.regressedSentenceIds = const {},
    this.maxVaultItemsInBatch = 60,
    this.maxMasteredSamples = 5,
    this.maxStrugglingSamples = 8,
  });

  final String languageCode;
  final String translationLanguage;
  final String previousCefrLevel;
  final String targetCefrLevel;
  final List<SentenceCollection> collections;
  final List<VaultSentenceItem> vaultItemsForTargetLevel;
  final Set<String> regressedSentenceIds;
  final int maxVaultItemsInBatch;
  final int maxMasteredSamples;
  final int maxStrugglingSamples;
}

/// Deterministic, 0-LLM-token 3-block prompt generator for CEFR level-up
/// transitions (`level_up_plan_v1`, dual-output: `vaultPackages` + `ttsCollections`).
class LevelUpPromptBuilder {
  const LevelUpPromptBuilder();

  String buildLevelUpPrompt(LevelUpPromptInput input) {
    final lang = input.languageCode.trim().toLowerCase().isEmpty
        ? 'ru'
        : input.languageCode.trim().toLowerCase();
    final transLang = input.translationLanguage.trim().toLowerCase().isEmpty
        ? 'pl'
        : input.translationLanguage.trim().toLowerCase();
    final prevCefr = input.previousCefrLevel.trim().toUpperCase().isEmpty
        ? 'A1'
        : input.previousCefrLevel.trim().toUpperCase();
    final targetCefr = input.targetCefrLevel.trim().toUpperCase().isEmpty
        ? 'A2'
        : input.targetCefrLevel.trim().toUpperCase();

    final langCollections = input.collections
        .where((c) => c.effectiveTargetLanguage.trim().toLowerCase() == lang)
        .toList();

    final collectionTitles = <String>[];
    final uniqueTags = <String>{};
    final masteredSamples = <Sentence>[];
    final regressedSamples = <Sentence>[];
    final lowScoreSamples = <Sentence>[];
    final seenSentenceIds = <String>{};

    for (final col in langCollections) {
      final cleanTitle = _sanitize(col.title);
      if (cleanTitle.isNotEmpty) {
        collectionTitles.add('$cleanTitle (${col.cefrLevel.toUpperCase()})');
      }
      for (final tag in col.tags) {
        final cleanTag = _sanitize(tag);
        if (cleanTag.isNotEmpty) uniqueTags.add(cleanTag);
      }

      for (final s in col.sentences) {
        if (!seenSentenceIds.add(s.id)) continue;
        if (s.speakingScore >= 5 || s.comprehensionScore >= 5) {
          masteredSamples.add(s);
        }
        if (input.regressedSentenceIds.contains(s.id)) {
          regressedSamples.add(s);
        } else if ((s.speakingScore > 0 && s.speakingScore < 4) ||
            (s.comprehensionScore > 0 && s.comprehensionScore < 4)) {
          lowScoreSamples.add(s);
        }
      }
    }

    final limitedMastered =
        masteredSamples.take(input.maxMasteredSamples.clamp(1, 20)).toList();
    final strugglingCombined = <Sentence>[
      ...regressedSamples,
      ...lowScoreSamples,
    ].take(input.maxStrugglingSamples.clamp(1, 20)).toList();

    final eligibleVault = input.vaultItemsForTargetLevel
        .where(
          (v) =>
              v.languageCode.trim().toLowerCase() == lang &&
              v.cefrLevel.trim().toUpperCase() == targetCefr &&
              v.status == VaultItemStatus.vaulted,
        )
        .toList();
    final batchLimit = input.maxVaultItemsInBatch.clamp(1, 120);
    final shownVault = eligibleVault.take(batchLimit).toList();

    final buf = StringBuffer()
      ..writeln(
        'Jesteś metodykiem nauki języków (Language Islands + Comprehensible Input i+1).',
      )
      ..writeln(
        'Użytkownik przechodzi z poziomu `$prevCefr` na `$targetCefr` w języku `$lang` (tłumaczenia: `$transLang`).',
      )
      ..writeln()
      ..writeln('## BLOK 1 — Kompaktowy profil ukończonego poziomu ($prevCefr)')
      ..writeln(
        '- Tematy i wyspy użytkownika: ${collectionTitles.isEmpty ? '(brak ukończonych wysp)' : collectionTitles.join('; ')}',
      )
      ..writeln(
        '- Unikalne tagi: ${uniqueTags.isEmpty ? '(brak)' : (uniqueTags.toList()..sort()).join(', ')}',
      );

    if (limitedMastered.isNotEmpty) {
      buf.writeln('- Przykłady zdań opanowanych (sufit trudności):');
      for (final s in limitedMastered) {
        buf.writeln('  * ${_sanitize(s.targetText)}');
      }
    }
    if (strugglingCombined.isNotEmpty) {
      buf.writeln(
        '- Przykłady zdań opornych / z regresją (przemyć te konstrukcje w nowych zdaniach $targetCefr):',
      );
      for (final s in strugglingCombined) {
        buf.writeln('  * ${_sanitize(s.targetText)}');
      }
    }

    buf
      ..writeln()
      ..writeln(
        '## BLOK 2 — Uśpione zdania ze Skarbca Native dla poziomu $targetCefr',
      );

    if (shownVault.isEmpty) {
      buf.writeln('(Brak uśpionych zdań dla poziomu $targetCefr.)');
    } else {
      for (final item in shownVault) {
        final metaParts = <String>[
          if (item.audioSourceLabel != null &&
              item.audioSourceLabel!.trim().isNotEmpty)
            _sanitize(item.audioSourceLabel!),
          if (item.topicTag != null && item.topicTag!.trim().isNotEmpty)
            _sanitize(item.topicTag!),
        ];
        final suffix = metaParts.isEmpty ? '' : ' — (${metaParts.join(' / ')})';
        buf.writeln(
          '[${_sanitize(item.vaultId)}] ${_sanitize(item.targetText)}$suffix',
        );
      }
      if (eligibleVault.length > shownVault.length) {
        buf.writeln(
          '(pokazano ${shownVault.length} z ${eligibleVault.length} uśpionych zdań — pozostałe w kolejnej partii)',
        );
      }
    }

    buf
      ..writeln()
      ..writeln('## BLOK 3 — Instrukcja wyjściowa i kontrakt JSON (`level_up_plan_v1`)')
      ..writeln(
        'Zwróć WYŁĄCZNIE poprawny obiekt JSON w formacie `level_up_plan_v1` z dwoma sekcjami:',
      )
      ..writeln(
        '1. `vaultPackages`: tematyczne paczki (po 8–15 zdań) złożone WYŁĄCZNIE z istniejących `vaultId` z Bloku 2 (do pocięcia na serwerze bez dublowania).',
      )
      ..writeln(
        '2. `ttsCollections`: nowe kolekcje edukacyjne ($targetCefr) WYŁĄCZNIE na luki tematyczne, których brakuje w `vaultPackages`, w formacie zgodnym z `SentenceCollection`.',
      )
      ..writeln()
      ..writeln('### Reguły fonetyki (`phoneticReading`) dla `$lang`')
      ..writeln(_phoneticsRules(lang))
      ..writeln()
      ..writeln('```json')
      ..writeln('{')
      ..writeln('  "schemaVersion": "level_up_plan_v1",')
      ..writeln('  "languageCode": "$lang",')
      ..writeln('  "targetCefrLevel": "$targetCefr",')
      ..writeln('  "vaultPackages": [')
      ..writeln('    {')
      ..writeln('      "title": "Nazwa paczki Native ($targetCefr)",')
      ..writeln('      "topicTag": "temat",')
      ..writeln('      "vaultIds": ["vault_id_z_bloku_2"]')
      ..writeln('    }')
      ..writeln('  ],')
      ..writeln('  "ttsCollections": [')
      ..writeln('    {')
      ..writeln('      "id": "lvl_${lang}_${targetCefr.toLowerCase()}_1",')
      ..writeln('      "title": "Nowa wyspa TTS ($targetCefr)",')
      ..writeln('      "cefrLevel": "$targetCefr",')
      ..writeln('      "tags": ["$targetCefr", "luka_tematyczna"],')
      ..writeln('      "isCustomIsland": true,')
      ..writeln('      "targetLanguage": "$lang",')
      ..writeln('      "translationLanguage": "$transLang",')
      ..writeln('      "sentences": [')
      ..writeln('        {')
      ..writeln('          "id": "s_1",')
      ..writeln('          "targetText": "Zdanie w języku docelowym",')
      ..writeln('          "phoneticReading": "Zapis wymowy z akcentem",')
      ..writeln('          "sourceText": "Tłumaczenie ($transLang)",')
      ..writeln('          "notes": "Opcjonalna wskazówka",')
      ..writeln('          "emojis": ["🌿"]')
      ..writeln('        }')
      ..writeln('      ]')
      ..writeln('    }')
      ..writeln('  ]')
      ..writeln('}')
      ..writeln('```');

    return buf.toString().trimRight();
  }

  String _phoneticsRules(String lang) {
    return switch (lang) {
      'ru' => '- Zawsze zachowuj literę `ё` (nie zamieniaj na `е`).\n'
          '- W `phoneticReading` oznaczaj akcentowaną sylabę WIELKIMI literami (np. `па-га-ва-РИМ`).\n'
          '- Odwzoruj akanie/ikanie oraz ubezdźwięcznienia spółgłosek.',
      'ja' => '- W `phoneticReading` podaj kana (hiragana/katakana) oraz romaji z wyraźnym podziałem moraicznym.',
      _ => '- W `phoneticReading` podaj czytelny zapis wymowy z akcentowaną sylabą oznaczoną WIELKIMI literami.',
    };
  }

  String _sanitize(String input) {
    var cleaned = input.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty) return '';
    // Redact URLs, filesystem paths, and auth tokens.
    cleaned = cleaned.replaceAll(
      RegExp(r'https?://[^\s]+', caseSensitive: false),
      '[url]',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'([A-Za-z]:\\[^\s]+|/home/[^\s]+|/Users/[^\s]+|file://[^\s]+)'),
      '[path]',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'Bearer\s+[A-Za-z0-9._\-]+', caseSensitive: false),
      'Bearer [REDACTED]',
    );
    return cleaned;
  }
}
