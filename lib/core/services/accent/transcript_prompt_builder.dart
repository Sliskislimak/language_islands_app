import 'package:language_islands_app/core/models/media_backend_models.dart';

/// Deterministic, 0-LLM-token prompt builder generating a self-contained
/// multi-level extraction prompt (`native_vault_v1`) from a [RemoteTranscript].
class TranscriptPromptBuilder {
  const TranscriptPromptBuilder();

  String buildMultiLevelExtractionPrompt({
    required RemoteTranscript transcript,
    required String activeCefrLevel,
    String translationLanguage = 'pl',
    List<String> userBlindSpots = const [],
    int maxSentencesPerLevel = 15,
    int maxAccentLoops = 8,
  }) {
    final lang = transcript.language.trim().toLowerCase();
    final effectiveLang = lang.isEmpty ? 'ru' : lang;
    final transLang = translationLanguage.trim().toLowerCase().isEmpty
        ? 'pl'
        : translationLanguage.trim().toLowerCase();
    final cefr = activeCefrLevel.trim().toUpperCase().isEmpty
        ? 'A1'
        : activeCefrLevel.trim().toUpperCase();
    final safeTitle = _sanitizeText(transcript.title);
    final safeTranscriptId = _sanitizeText(transcript.transcriptId);
    final clampedMaxPerLevel = maxSentencesPerLevel.clamp(1, 40);
    final clampedMaxLoops = maxAccentLoops.clamp(1, 20);
    final cleanedBlindSpots = userBlindSpots
        .map(_sanitizeText)
        .where((s) => s.isNotEmpty)
        .toList();

    final buffer = StringBuffer()
      ..writeln(
        'Jesteś metodykiem nauki języków (metoda Language Islands + Comprehensible Input i+1) oraz fonetykiem.',
      )
      ..writeln(
        'Twoim zadaniem jest wyekstrahowanie z poniższej transkrypcji nagrania native speakera:',
      )
      ..writeln(
        '1. Samodzielnych, naturalnych zdań konwersacyjnych (optymalnie 4–8 słów, maks. $clampedMaxPerLevel zdań na poziom) rozdzielonych JEDNOCZEŚNIE na 4 koszyki CEFR: A1, A2, B1, B2.',
      )
      ..writeln(
        '2. Krótkich pętli fonetycznych (3–6 sekund, maks. $clampedMaxLoops sztuk) idealnych do shadowingu i naśladowania prozodii (accentLoops).',
      )
      ..writeln()
      ..writeln('### Kontekst uczącego się')
      ..writeln('- Język docelowy: `$effectiveLang`')
      ..writeln('- Język tłumaczenia: `$transLang`')
      ..writeln(
        '- Aktualny poziom użytkownika: `$cefr` (zdania z poziomów wyższych zostaną uśpione w lokalnym Skarbcu Native na późniejszy awans i+1 — nie pomijaj ich, jeśli są wartościowe).',
      );

    if (cleanedBlindSpots.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('### Ślepe punkty użytkownika (priorytet w accentLoops i notes)')
        ..writeln(cleanedBlindSpots.map((b) => '- $b').join('\n'));
    }

    buffer
      ..writeln()
      ..writeln('### TWARDA ZASADA TIMESTAMPÓW (KRYTYCZNE)')
      ..writeln(
        '- ZAKAZ zgadywania lub wymyślania własnych czasów `startMs` / `endMs`.',
      )
      ..writeln(
        '- Przepisuj WYŁĄCZNIE dokładne wartości `startMs` i `endMs` z ponumerowanych segmentów poniżej.',
      )
      ..writeln(
        '- Jeśli łączysz 2 sąsiednie krótkie segmenty w jedno pełne zdanie, użyj `startMs` pierwszego segmentu i `endMs` ostatniego segmentu.',
      )
      ..writeln('- Zawsze musi zachodzić `startMs >= 0` oraz `endMs > startMs`.')
      ..writeln()
      ..writeln('### Reguły fonetyki (`phoneticReading`)')
      ..writeln(_phoneticsRulesForLanguage(effectiveLang))
      ..writeln()
      ..writeln('### Wymagany format wyjściowy (WYŁĄCZNIE poprawny JSON `native_vault_v1`)')
      ..writeln('Zwróć wyłącznie jeden blok JSON zgodny ze schematem poniżej (bez komentarzy w JSON):')
      ..writeln('```json')
      ..writeln('{')
      ..writeln('  "schemaVersion": "native_vault_v1",')
      ..writeln('  "transcriptId": "$safeTranscriptId",')
      ..writeln('  "languageCode": "$effectiveLang",')
      ..writeln('  "sourceLabel": "$safeTitle",')
      ..writeln('  "accentLoops": [')
      ..writeln('    {')
      ..writeln('      "title": "Krótki tytuł pętli",')
      ..writeln('      "startMs": 12400,')
      ..writeln('      "endMs": 15820,')
      ..writeln('      "targetText": "Dokładny cytat z transkrypcji",')
      ..writeln('      "phoneticReading": "Zapis wymowy z akcentem",')
      ..writeln('      "sourceText": "Naturalne tłumaczenie ($transLang)",')
      ..writeln('      "phoneticFocusNote": "Na co zwrócić uwagę w wymowie/prozodii"')
      ..writeln('    }')
      ..writeln('  ],')
      ..writeln('  "levels": {')
      ..writeln('    "A1": [')
      ..writeln('      {')
      ..writeln('        "startMs": 12400,')
      ..writeln('        "endMs": 15820,')
      ..writeln('        "targetText": "Zdanie w języku docelowym",')
      ..writeln('        "phoneticReading": "Zapis wymowy z akcentem",')
      ..writeln('        "sourceText": "Tłumaczenie ($transLang)",')
      ..writeln('        "topicTag": "krótki_tag_tematu",')
      ..writeln('        "notes": "Opcjonalna wskazówka gramatyczna/fonetyczna",')
      ..writeln('        "emojis": ["🎧"]')
      ..writeln('      }')
      ..writeln('    ],')
      ..writeln('    "A2": [],')
      ..writeln('    "B1": [],')
      ..writeln('    "B2": []')
      ..writeln('  }')
      ..writeln('}')
      ..writeln('```')
      ..writeln()
      ..writeln('### Transkrypcja źródłowa ($safeTitle)')
      ..writeln('Format linii: `[#nr] [startMs-endMs] tekst`');

    for (var i = 0; i < transcript.segments.length; i++) {
      final seg = transcript.segments[i];
      final cleanText = seg.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (cleanText.isEmpty) continue;
      buffer.writeln('[#${i + 1}] [${seg.startMs}-${seg.endMs}] $cleanText');
    }

    return buffer.toString().trimRight();
  }

  String _phoneticsRulesForLanguage(String lang) {
    return switch (lang) {
      'ru' => '- Zawsze zachowuj literę `ё` (nie zamieniaj na `е`).\n'
          '- W `phoneticReading` oznaczaj akcentowaną sylabę WIELKIMI literami (np. `си-ВОД-ня`).\n'
          '- Odwzoruj redukcję samogłosek nieakcentowanych (akanie, ikanie) oraz ubezdźwięcznienia spółgłosek na końcu wyrazu i w grupach spółgłoskowych.',
      'ja' => '- W `phoneticReading` podaj czytelny zapis kana (hiragana/katakana) oraz romaji z wyraźnym podziałem moraicznym.\n'
          '- Zaznacz długie samogłoski i geminaty (っ).',
      _ => '- W `phoneticReading` podaj przejrzysty zapis wymowy dopasowany do użytkownika polskojęzycznego z akcentowaną sylabą oznaczoną WIELKIMI literami.',
    };
  }

  String _sanitizeText(String input) {
    final trimmed = input.trim().replaceAll('"', "'");
    if (trimmed.isEmpty) return '';
    // Strip accidental filesystem paths or bearer tokens.
    final withoutPaths = trimmed.replaceAll(
      RegExp(r'([A-Za-z]:\\[^\s]+|/home/[^\s]+|/Users/[^\s]+|file://[^\s]+)'),
      '[path]',
    );
    return withoutPaths.replaceAll(
      RegExp(r'Bearer\s+[A-Za-z0-9._\-]+', caseSensitive: false),
      'Bearer [REDACTED]',
    );
  }
}
