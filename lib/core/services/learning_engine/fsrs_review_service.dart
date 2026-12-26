import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:language_islands_app/core/config/learning_engine_config.dart';
import 'package:language_islands_app/core/models/fsrs_card_record.dart';
import 'package:language_islands_app/core/models/sentence.dart';

/// Wynik pojedynczej oceny Active Recall przeliczonej przez FSRS + ARTS.
class FsrsReviewOutcome {
  const FsrsReviewOutcome({
    required this.updatedRecord,
    required this.rawRating,
    required this.effectiveRating,
    required this.wasRtDegraded,
    required this.rtThresholdMs,
    required this.retrievabilityAfterReview,
  });

  final FsrsCardRecord updatedRecord;
  final fsrs.Rating rawRating;
  final fsrs.Rating effectiveRating;
  final bool wasRtDegraded;
  final int rtThresholdMs;
  final double retrievabilityAfterReview;
}

/// Czystodartowy silnik oceny pamięciowej FSRS-6 połączony z regułą degradacji
/// czasu reakcji ARTS (*Adaptive Response-Time-based Sequencing*).
class FsrsReviewService {
  FsrsReviewService({
    this.config = const LearningEngineConfig(),
    bool enableFuzzing = false,
  }) : _scheduler = fsrs.Scheduler(
          desiredRetention: config.desiredRetention,
          enableFuzzing: enableFuzzing,
        );

  final LearningEngineConfig config;
  final fsrs.Scheduler _scheduler;

  /// Mapuje ocenę gwiazdkową (`1..5★`) na bazową ocenę FSRS (`Rating`):
  /// `1–2★ -> Again`, `3★ -> Hard`, `4★ -> Good`, `5★ -> Easy`.
  static fsrs.Rating mapStarsToFsrsRating(int stars) {
    final clamped = stars.clamp(1, 5);
    if (clamped <= 2) return fsrs.Rating.again;
    if (clamped == 3) return fsrs.Rating.hard;
    if (clamped == 4) return fsrs.Rating.good;
    return fsrs.Rating.easy;
  }

  /// Oblicza aktualną szansę przypomnienia (`Retrievability`, `0.0..1.0`) dla karty.
  double getRetrievability(
    fsrs.Card card, {
    DateTime? nowUtc,
  }) {
    if (card.lastReview == null || card.stability == null) {
      return 0.0;
    }
    final utcNow = (nowUtc ?? DateTime.now().toUtc()).toUtc();
    return _scheduler
        .getCardRetrievability(
          FsrsCardRecord.cloneCard(card),
          currentDateTime: utcNow,
        )
        .clamp(0.0, 1.0);
  }

  /// Przelicza ocenę w trybie **Active Recall** (`1..5★`), nakładając degradację
  /// ARTS (`5★` + wolny `revealLatencyMs` → `Rating.good`) i zwracając nowy
  /// `FsrsCardRecord`.
  ///
  /// Jeśli podano `baseRecord` (np. migawkę sprzed pierwszego kliknięcia gwiazdki
  /// na bieżącej karcie), przelicza review czysto od tej migawki, dzięki czemu
  /// korekta pomyłkowej oceny na tej samej karcie nie nakłada drugiego review.
  FsrsReviewOutcome reviewRecall({
    required Sentence sentence,
    required String collectionId,
    required String languageCode,
    required int stars,
    required int allocatedCardId,
    FsrsCardRecord? baseRecord,
    int? revealLatencyMs,
    DateTime? reviewDateTimeUtc,
  }) {
    final clampedStars = stars.clamp(1, 5);
    final utcNow = (reviewDateTimeUtc ?? DateTime.now().toUtc()).toUtc();

    final startingRecord = baseRecord ??
        FsrsCardRecord.initial(
          collectionId: collectionId,
          sentenceId: sentence.id,
          languageCode: languageCode,
          cardId: allocatedCardId,
          nowUtc: utcNow,
        );

    final rawRating = mapStarsToFsrsRating(clampedStars);
    final thresholdMs = config.rtThresholdMsForSentence(sentence);
    final degrade = config.shouldDegradeFiveStar(
      stars: clampedStars,
      revealLatencyMs: revealLatencyMs,
      sentence: sentence,
    );
    final effectiveRating = degrade ? fsrs.Rating.good : rawRating;

    final validDuration = (revealLatencyMs != null &&
            revealLatencyMs >= 0 &&
            revealLatencyMs <= config.rtInvalidUpperBoundMs)
        ? revealLatencyMs
        : null;

    final reviewed = _scheduler.reviewCard(
      FsrsCardRecord.cloneCard(startingRecord.card),
      effectiveRating,
      reviewDateTime: utcNow,
      reviewDuration: validDuration,
    );

    final nextDegradedCount =
        startingRecord.rtDegradedCount + (degrade ? 1 : 0);

    final updatedRecord = startingRecord.copyWith(
      collectionId: collectionId.trim(),
      sentenceId: sentence.id.trim(),
      languageCode: languageCode.trim().toLowerCase(),
      cardId: startingRecord.cardId,
      card: reviewed.card,
      lastRecallAtUtc: utcNow,
      lastRevealLatencyMs: validDuration,
      clearLastRevealLatencyMs: validDuration == null,
      rtDegradedCount: nextDegradedCount,
    );

    final retrievability = getRetrievability(
      updatedRecord.card,
      nowUtc: utcNow,
    );

    return FsrsReviewOutcome(
      updatedRecord: updatedRecord,
      rawRating: rawRating,
      effectiveRating: effectiveRating,
      wasRtDegraded: degrade,
      rtThresholdMs: thresholdMs,
      retrievabilityAfterReview: retrievability,
    );
  }
}
