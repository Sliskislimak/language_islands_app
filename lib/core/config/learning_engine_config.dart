import 'dart:math' as math;

import 'package:language_islands_app/core/models/sentence.dart';

/// Centralna, niemutowalna konfiguracja progów heurystycznych Adaptacyjnego
/// Silnika Nauki (FSRS + ARTS + DailyPlanEngine).
class LearningEngineConfig {
  const LearningEngineConfig({
    this.desiredRetention = 0.90,
    this.rtDegradationBaseMs = 2500,
    this.rtPerWordMs = 400,
    this.rtMaxThresholdMs = 4500,
    this.rtInvalidUpperBoundMs = 30000,
    this.enforcedDelayCards = 3,
    this.maxEnforcedDelayReinforcements = 2,
    this.returnAfterGapDays = 3,
    this.sleepConsolidationMinHours = 6,
    this.sleepConsolidationMaxHours = 18,
    this.fiveStarAuditDays = 7,
    this.unratedBacklogMinReps = 15,
    this.weakLoopBatchLimit = 10,
  });

  /// Docelowa retencja w FSRS-6 (`0.90` domyślnie).
  final double desiredRetention;

  /// Bazowy próg czasu reakcji (ms), powyżej którego ręczne `5★` ulega
  /// degradacji ARTS do `Rating.good` w FSRS.
  final int rtDegradationBaseMs;

  /// Mnożnik czasu reakcji (ms) na jedno słowo w zdaniu.
  final int rtPerWordMs;

  /// Górny pułap progu degradacji RT (ms) dla długich zdań.
  final int rtMaxThresholdMs;

  /// Pomiar powyżej tej granicy (ms) jest traktowany jako przerwa/rozproszenie
  /// i ignorowany przez mechanizm degradacji ARTS.
  final int rtInvalidUpperBoundMs;

  /// Minimalna liczba innych zdań w kolejce przed powrotem błędnej karty (`1–2★`).
  final int enforcedDelayCards;

  /// Maksymalna liczba ponownych wstawień tego samego zdania przez `Enforced Delay`
  /// w ramach pojedynczej sesji `FocusMode`.
  final int maxEnforcedDelayReinforcements;

  /// Minimalna liczba dni bez aktywności w aktywnym języku uruchamiająca
  /// `ReturnAfterGapRule`.
  final int returnAfterGapDays;

  /// Dolna granica okna konsolidacji snem Mazzy (godziny).
  final int sleepConsolidationMinHours;

  /// Górna granica okna konsolidacji snem Mazzy (godziny).
  final int sleepConsolidationMaxHours;

  /// Liczba dni bez kontaktu z kartą `5★`, po której kwalifikuje się do Audytu `5★`.
  final int fiveStarAuditDays;

  /// Minimalna liczba powtórzeń (`totalReps`) bez ocen gwiazdkowych (`0★/0★`)
  /// wykrywana jako „nieme powtórzenia”.
  final int unratedBacklogMinReps;

  /// Optymalna wielkość paczki trudnych zdań (`<4★`) dla Active Recall / głośnego
  /// pętlenia zgodnie z *Production Effect*.
  final int weakLoopBatchLimit;

  /// Wylicza próg degradacji ARTS w milisekundach dla zadanej liczby słów:
  /// `max(rtDegradationBaseMs, wordCount * rtPerWordMs).clamp(rtDegradationBaseMs, rtMaxThresholdMs)`.
  int rtThresholdMsForWordCount(int wordCount) {
    final safeWords = wordCount < 0 ? 0 : wordCount;
    final raw = math.max(rtDegradationBaseMs, safeWords * rtPerWordMs);
    return raw.clamp(rtDegradationBaseMs, rtMaxThresholdMs);
  }

  /// Szacuje liczbę słów w zdaniu docelowym (obsługuje języki spacyjno-wyrazowe
  /// oraz zapisy CJK bez spacji z fallbackiem do `phoneticReading` lub liczby znaków).
  static int estimateWordCount(Sentence sentence) {
    final cleanedTarget = _stripPunctuation(sentence.targetText);
    if (cleanedTarget.isEmpty) return 1;

    final targetTokens = cleanedTarget
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (targetTokens.length >= 2) {
      return targetTokens.length;
    }

    final phonetic = _stripPunctuation(sentence.phoneticReading ?? '');
    if (phonetic.isNotEmpty) {
      final phoneticTokens =
          phonetic.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      if (phoneticTokens.length >= 2) {
        return phoneticTokens.length;
      }
    }

    final runeCount = cleanedTarget.runes.length;
    final hasCjk = RegExp(
      r'[\u3040-\u30FF\u3400-\u4DBF\u4E00-\u9FFF\uAC00-\uD7AF]',
    ).hasMatch(cleanedTarget);
    if (hasCjk && runeCount > 2) {
      return (runeCount / 3.0).ceil();
    }

    return targetTokens.isEmpty ? 1 : targetTokens.length;
  }

  /// Wylicza próg degradacji ARTS dla konkretnego obiektu [Sentence].
  int rtThresholdMsForSentence(Sentence sentence) {
    return rtThresholdMsForWordCount(estimateWordCount(sentence));
  }

  /// Sprawdza, czy podany pomiar `revealLatencyMs` kwalifikuje ocenę `5★`
  /// do cichej degradacji ARTS (`Rating.easy` -> `Rating.good`).
  bool shouldDegradeFiveStar({
    required int stars,
    required int? revealLatencyMs,
    required Sentence sentence,
  }) {
    if (stars != 5 || revealLatencyMs == null) return false;
    if (revealLatencyMs < 0 || revealLatencyMs > rtInvalidUpperBoundMs) {
      return false;
    }
    return revealLatencyMs > rtThresholdMsForSentence(sentence);
  }

  static String _stripPunctuation(String input) {
    return input
        .replaceAll(
          RegExp(r'[.,!?;:„”"«»()\[\]{}—–\-…/\\|¡¿。、！？「」『』（）・…]'),
          ' ',
        )
        .trim();
  }
}
