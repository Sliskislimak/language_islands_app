import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';

/// Deterministic, offline language detector for [SentenceCollection].
///
/// Strict priority order:
/// 1. Script in `sentences[*].targetText` (Hiragana/Katakana/Kanji -> `ja`,
///    Cyrillic -> `ru`, Polish diacritics without Cyrillic/Kana -> `pl`).
/// 2. Explicit tags / title (e.g. `polski-dla-japonczykow` -> `pl`, NOT `ja`).
/// 3. `sentence.katakana != null` ONLY as a weak fallback when 1 and 2 are
///    inconclusive.
/// 4. Explicit `explicitTargetLanguage` or [fallbackLanguage].
class LanguageDetector {
  const LanguageDetector._();

  static const Set<int> _polishDiacriticRunes = {
    0x0105, // ą
    0x0107, // ć
    0x0119, // ę
    0x0142, // ł
    0x0144, // ń
    0x00F3, // ó
    0x015B, // ś
    0x017A, // ź
    0x017C, // ż
    0x0104, // Ą
    0x0106, // Ć
    0x0118, // Ę
    0x0141, // Ł
    0x0143, // Ń
    0x00D3, // Ó
    0x015A, // Ś
    0x0179, // Ź
    0x017B, // Ż
  };

  static bool _isJapaneseRune(int rune) {
    // Hiragana + Katakana (0x3040..0x30FF) and CJK Unified Ideographs (0x4E00..0x9FFF)
    return (rune >= 0x3040 && rune <= 0x30FF) ||
        (rune >= 0x4E00 && rune <= 0x9FFF);
  }

  static bool _isCyrillicRune(int rune) {
    return rune >= 0x0400 && rune <= 0x04FF;
  }

  static bool _isPolishDiacriticRune(int rune) {
    return _polishDiacriticRunes.contains(rune);
  }

  static bool _isBasicLatinLetter(int rune) {
    return (rune >= 0x0041 && rune <= 0x005A) ||
        (rune >= 0x0061 && rune <= 0x007A);
  }

  /// Classifies a single `targetText` string strictly by its script.
  /// Returns `'ja'`, `'ru'`, `'pl'`, or `null` if pure ASCII/Latin or empty.
  static String? detectTextScript(String text) {
    if (text.trim().isEmpty) return null;

    var jaChars = 0;
    var ruChars = 0;
    var plChars = 0;

    for (final rune in text.runes) {
      if (_isJapaneseRune(rune)) {
        jaChars++;
      } else if (_isCyrillicRune(rune)) {
        ruChars++;
      } else if (_isPolishDiacriticRune(rune)) {
        plChars++;
      }
    }

    if (jaChars > 0 && jaChars >= ruChars) {
      return 'ja';
    }
    if (ruChars > 0 && ruChars > jaChars) {
      return 'ru';
    }
    if (plChars > 0 && jaChars == 0 && ruChars == 0) {
      return 'pl';
    }
    return null;
  }

  /// Priority 1: Detects language from the script of `sentences[*].targetText`.
  static String? detectFromScript(List<Sentence> sentences) {
    var jaSentences = 0;
    var ruSentences = 0;
    var plSentences = 0;
    var jaCharsTotal = 0;
    var ruCharsTotal = 0;
    var plCharsTotal = 0;

    for (final s in sentences) {
      final text = s.targetText.trim();
      if (text.isEmpty) continue;

      var jaChars = 0;
      var ruChars = 0;
      var plChars = 0;
      for (final rune in text.runes) {
        if (_isJapaneseRune(rune)) {
          jaChars++;
        } else if (_isCyrillicRune(rune)) {
          ruChars++;
        } else if (_isPolishDiacriticRune(rune)) {
          plChars++;
        }
      }

      jaCharsTotal += jaChars;
      ruCharsTotal += ruChars;
      plCharsTotal += plChars;

      if (jaChars > 0 && jaChars >= ruChars) {
        jaSentences++;
      } else if (ruChars > 0 && ruChars > jaChars) {
        ruSentences++;
      } else if (plChars > 0 && jaChars == 0 && ruChars == 0) {
        plSentences++;
      }
    }

    if (jaSentences == 0 && ruSentences == 0 && plSentences == 0) {
      return null;
    }

    if (jaSentences > ruSentences && jaSentences > plSentences) return 'ja';
    if (ruSentences > jaSentences && ruSentences > plSentences) return 'ru';
    if (plSentences > jaSentences && plSentences > ruSentences) return 'pl';

    // Tie-breaker by total matching script characters
    if (jaCharsTotal >= ruCharsTotal && jaCharsTotal >= plCharsTotal && jaCharsTotal > 0) {
      return 'ja';
    }
    if (ruCharsTotal >= jaCharsTotal && ruCharsTotal >= plCharsTotal && ruCharsTotal > 0) {
      return 'ru';
    }
    if (plCharsTotal > 0) {
      return 'pl';
    }
    return null;
  }

  /// Priority 2: Detects language from explicit tags or title when script is
  /// empty or pure Latin without Polish diacritics.
  static String? detectFromMetadata({
    required String title,
    required List<String> tags,
  }) {
    final normalizedTags = tags.map((t) => t.trim().toLowerCase()).toList();
    final combinedRaw = '${normalizedTags.join(' ')} ${title.trim().toLowerCase()}';
    if (combinedRaw.trim().isEmpty) return null;

    // 1. Check Polish-for-X / Polish markers FIRST so e.g.
    // "Pierwsze dni w Polsce (Dla Japończyków)" + tag "polski-dla-japonczykow"
    // is ALWAYS recognized as Polish ('pl'), never Japanese ('ja').
    if (normalizedTags.any(
          (t) =>
              t.contains('polski-dla-') ||
              t.contains('polish-for-') ||
              t == 'pl' ||
              t == 'polski' ||
              t == 'polish',
        ) ||
        RegExp(
          r'(polski-dla-|polish-for-|po polsku|język polski|jezyk polski|w polsce|\bpolish\b|\bpolski\b)',
        ).hasMatch(combinedRaw)) {
      return 'pl';
    }

    // Remove audience qualifiers like "dla japończyków" / "for japanese"
    // so the learner's native language doesn't masquerade as the target language.
    final cleaned = combinedRaw
        .replaceAll(
          RegExp(
            r'(dla\s+japo[ńn]czyk[óo]w|for\s+japanese|dla\s+rosjan|for\s+russian|dla\s+polak[óo]w|for\s+polish)',
          ),
          ' ',
        )
        .replaceAll(RegExp(r'-dla-[a-z0-9ąćęłńóśźż-]+'), ' ');

    if (normalizedTags.any(
          (t) => t == 'ja' || t == 'jp' || t == 'japanese' || t == 'japonski' || t == 'japoński',
        ) ||
        RegExp(
          r'(język japoński|jezyk japonski|\bjapo[ńn]sk\w*|\bjapanese\b|\bnihongo\b|日本語|\bhiragana\b|\bkatakana\b|\bkanji\b)',
        ).hasMatch(cleaned)) {
      return 'ja';
    }

    if (normalizedTags.any(
          (t) => t == 'ru' || t == 'russian' || t == 'rosyjski',
        ) ||
        RegExp(
          r'(język rosyjski|jezyk rosyjski|\brosyjsk\w*|\brussian\b|русский|\bcyrylica\b|\bcyrillic\b)',
        ).hasMatch(cleaned)) {
      return 'ru';
    }

    if (normalizedTags.any((t) => t == 'en' || t == 'english' || t == 'angielski') ||
        RegExp(r'(język angielski|jezyk angielski|\bangielsk\w*|\benglish\b)').hasMatch(cleaned)) {
      return 'en';
    }

    if (normalizedTags.any((t) => t == 'de' || t == 'german' || t == 'niemiecki') ||
        RegExp(r'(język niemiecki|jezyk niemiecki|\bniemieck\w*|\bgerman\b|\bdeutsch\b)').hasMatch(cleaned)) {
      return 'de';
    }

    if (normalizedTags.any((t) => t == 'es' || t == 'spanish' || t == 'hiszpanski' || t == 'hiszpański') ||
        RegExp(r'(język hiszpański|jezyk hiszpanski|\bhiszpa[ńn]sk\w*|\bspanish\b|\bespañol\b)').hasMatch(cleaned)) {
      return 'es';
    }

    if (normalizedTags.any((t) => t == 'fr' || t == 'french' || t == 'francuski') ||
        RegExp(r'(język francuski|jezyk francuski|\bfrancusk\w*|\bfrench\b|\bfrançais\b)').hasMatch(cleaned)) {
      return 'fr';
    }

    if (normalizedTags.any((t) => t == 'it' || t == 'italian' || t == 'wloski' || t == 'włoski') ||
        RegExp(r'(język włoski|jezyk wloski|\bw[łl]osk\w*|\bitalian\b|\bitaliano\b)').hasMatch(cleaned)) {
      return 'it';
    }

    if (normalizedTags.any((t) => t == 'uk' || t == 'ukrainian' || t == 'ukrainski' || t == 'ukraiński') ||
        RegExp(r'(język ukraiński|jezyk ukrainski|\bukrai[ńn]sk\w*|\bukrainian\b)').hasMatch(cleaned)) {
      return 'uk';
    }

    if (normalizedTags.any((t) => t == 'zh' || t == 'chinese' || t == 'chinski' || t == 'chiński') ||
        RegExp(r'(język chiński|jezyk chinski|\bchi[ńn]sk\w*|\bchinese\b)').hasMatch(cleaned)) {
      return 'zh';
    }

    if (normalizedTags.any((t) => t == 'ko' || t == 'korean' || t == 'koreanski' || t == 'koreański') ||
        RegExp(r'(język koreański|jezyk koreanski|\bkorea[ńn]sk\w*|\bkorean\b)').hasMatch(cleaned)) {
      return 'ko';
    }

    return null;
  }

  /// Priority 3: Weak fallback — only used if both script and metadata are
  /// completely inconclusive.
  static String? detectFromKatakanaFallback(List<Sentence> sentences) {
    for (final s in sentences) {
      if (s.katakana != null && s.katakana!.trim().isNotEmpty) {
        return 'ja';
      }
    }
    return null;
  }

  /// Full deterministic language detection following strict priority order:
  /// 1) `targetText` script -> 2) tags/title -> 3) `katakana` weak fallback ->
  /// 4) `explicitTargetLanguage` -> 5) `fallbackLanguage`.
  static String detect({
    required List<Sentence> sentences,
    String title = '',
    List<String> tags = const [],
    String? explicitTargetLanguage,
    String fallbackLanguage = 'en',
  }) {
    final fromScript = detectFromScript(sentences);
    if (fromScript != null) return fromScript;

    final fromMeta = detectFromMetadata(title: title, tags: tags);
    if (fromMeta != null) return fromMeta;

    final fromKatakana = detectFromKatakanaFallback(sentences);
    if (fromKatakana != null) return fromKatakana;

    final explicit = explicitTargetLanguage?.trim().toLowerCase();
    if (explicit != null && explicit.isNotEmpty) return explicit;

    final fallback = fallbackLanguage.trim().toLowerCase();
    return fallback.isNotEmpty ? fallback : 'en';
  }

  /// Convenience wrapper for an existing [SentenceCollection].
  static String detectForCollection(
    SentenceCollection collection, {
    String fallbackLanguage = 'en',
  }) {
    return detect(
      sentences: collection.sentences,
      title: collection.title,
      tags: collection.tags,
      explicitTargetLanguage: collection.targetLanguage,
      fallbackLanguage: fallbackLanguage,
    );
  }

  /// Returns a corrected language code if [collection] is missing
  /// `targetLanguage` OR >60% of its non-empty sentences unambiguously belong
  /// to a different script than its stored `targetLanguage` (e.g. after v2.1.0
  /// global language overwrite bug). Returns `null` if no repair is needed.
  static String? suggestedRepairLanguage(
    SentenceCollection collection, {
    bool hadExplicitTargetLanguage = true,
  }) {
    final stored = collection.targetLanguage?.trim().toLowerCase() ?? '';
    if (!hadExplicitTargetLanguage || stored.isEmpty) {
      return detect(
        sentences: collection.sentences,
        title: collection.title,
        tags: collection.tags,
        fallbackLanguage: 'ja',
      );
    }

    final nonEmpty = collection.sentences
        .where((s) => s.targetText.trim().isNotEmpty)
        .toList();
    if (nonEmpty.isEmpty) return null;

    var jaCount = 0;
    var ruCount = 0;
    var plCount = 0;
    var latinOnlyCount = 0;

    for (final s in nonEmpty) {
      final script = detectTextScript(s.targetText);
      if (script == 'ja') {
        jaCount++;
      } else if (script == 'ru') {
        ruCount++;
      } else if (script == 'pl') {
        plCount++;
      } else {
        final hasLatin = s.targetText.runes.any(_isBasicLatinLetter);
        if (hasLatin) latinOnlyCount++;
      }
    }

    final total = nonEmpty.length;
    if (jaCount / total > 0.6 && stored != 'ja') {
      return 'ja';
    }
    if (ruCount / total > 0.6 && stored != 'ru') {
      return 'ru';
    }
    if (plCount / total > 0.6 && stored != 'pl') {
      return 'pl';
    }

    // If stored language requires non-Latin script ('ru' or 'ja') but 0% of
    // sentences contain that script and >60% are Latin script, consult
    // deterministic detector (script diacritics + metadata) to repair.
    if ((stored == 'ru' && ruCount == 0) || (stored == 'ja' && jaCount == 0)) {
      if ((plCount + latinOnlyCount) / total > 0.6) {
        final detected = detectFromScript(collection.sentences) ??
            detectFromMetadata(title: collection.title, tags: collection.tags);
        if (detected != null && detected != stored) {
          return detected;
        }
      }
    }

    return null;
  }
}
