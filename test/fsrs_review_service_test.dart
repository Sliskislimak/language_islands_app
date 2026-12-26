import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:language_islands_app/core/config/learning_engine_config.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/services/learning_engine/fsrs_review_service.dart';

void main() {
  Sentence makeSentence({
    String id = 's1',
    String targetText = 'Привет, как дела?',
    String? phoneticReading,
  }) {
    return Sentence(
      id: id,
      targetText: targetText,
      sourceText: 'Cześć, jak leci?',
      phoneticReading: phoneticReading,
      comprehensionScore: 0,
      speakingScore: 0,
      totalReps: 0,
    );
  }

  group('LearningEngineConfig RT thresholds', () {
    const config = LearningEngineConfig();

    test('applies max(2500, wordCount * 400).clamp(2500, 4500)', () {
      expect(
        config.rtThresholdMsForSentence(makeSentence(targetText: 'Привет')),
        2500,
      );
      expect(
        config.rtThresholdMsForSentence(
          makeSentence(targetText: 'Один два три четыре пять шесть семь восемь'),
        ),
        3200,
      );
      expect(
        config.rtThresholdMsForSentence(
          makeSentence(
            targetText:
                'Один два три четыре пять шесть семь восемь девять десять одиннадцать двенадцать',
          ),
        ),
        4500,
      );
    });

    test('handles CJK sentence without spaces via phonetic fallback or char heuristic', () {
      final jaWithRomaji = makeSentence(
        targetText: 'おはようございます',
        phoneticReading: 'ohayou gozaimasu',
      );
      expect(LearningEngineConfig.estimateWordCount(jaWithRomaji), 2);
      expect(config.rtThresholdMsForSentence(jaWithRomaji), 2500);

      final jaLongNoPhonetic = makeSentence(
        targetText: '今日はとてもいい天気ですね散歩に行きましょうか',
      );
      expect(
        LearningEngineConfig.estimateWordCount(jaLongNoPhonetic),
        greaterThanOrEqualTo(6),
      );
      expect(config.rtThresholdMsForSentence(jaLongNoPhonetic), greaterThanOrEqualTo(2500));
    });

    test('degrades 5-star only when RT is above threshold and <= 30000 ms', () {
      final s = makeSentence(targetText: 'Привет, как дела?'); // 3 words -> 2500 ms

      expect(
        config.shouldDegradeFiveStar(stars: 5, revealLatencyMs: 2500, sentence: s),
        isFalse,
      );
      expect(
        config.shouldDegradeFiveStar(stars: 5, revealLatencyMs: 2501, sentence: s),
        isTrue,
      );
      expect(
        config.shouldDegradeFiveStar(stars: 5, revealLatencyMs: 30000, sentence: s),
        isTrue,
      );
      expect(
        config.shouldDegradeFiveStar(stars: 5, revealLatencyMs: 30001, sentence: s),
        isFalse,
      );
      expect(
        config.shouldDegradeFiveStar(stars: 4, revealLatencyMs: 5000, sentence: s),
        isFalse,
      );
      expect(
        config.shouldDegradeFiveStar(stars: 5, revealLatencyMs: null, sentence: s),
        isFalse,
      );
    });
  });

  group('FsrsReviewService', () {
    final service = FsrsReviewService(enableFuzzing: false);
    final baseUtc = DateTime.utc(2026, 5, 1, 10, 0, 0);

    test('maps stars 1-2 -> Again, 3 -> Hard, 4 -> Good, 5 -> Easy', () {
      expect(FsrsReviewService.mapStarsToFsrsRating(1), fsrs.Rating.again);
      expect(FsrsReviewService.mapStarsToFsrsRating(2), fsrs.Rating.again);
      expect(FsrsReviewService.mapStarsToFsrsRating(3), fsrs.Rating.hard);
      expect(FsrsReviewService.mapStarsToFsrsRating(4), fsrs.Rating.good);
      expect(FsrsReviewService.mapStarsToFsrsRating(5), fsrs.Rating.easy);
    });

    test('degrades slow 5-star to Rating.good while fast 5-star stays Rating.easy', () {
      final sentence = makeSentence();

      final fast = service.reviewRecall(
        sentence: sentence,
        collectionId: 'col1',
        languageCode: 'ru',
        stars: 5,
        allocatedCardId: 101,
        revealLatencyMs: 1200,
        reviewDateTimeUtc: baseUtc,
      );
      expect(fast.rawRating, fsrs.Rating.easy);
      expect(fast.effectiveRating, fsrs.Rating.easy);
      expect(fast.wasRtDegraded, isFalse);
      expect(fast.updatedRecord.rtDegradedCount, 0);
      expect(fast.updatedRecord.card.state, fsrs.State.review);
      expect(fast.updatedRecord.card.due.isUtc, isTrue);

      final slow = service.reviewRecall(
        sentence: sentence,
        collectionId: 'col1',
        languageCode: 'ru',
        stars: 5,
        allocatedCardId: 101,
        revealLatencyMs: 3800,
        reviewDateTimeUtc: baseUtc,
      );
      expect(slow.rawRating, fsrs.Rating.easy);
      expect(slow.effectiveRating, fsrs.Rating.good);
      expect(slow.wasRtDegraded, isTrue);
      expect(slow.updatedRecord.rtDegradedCount, 1);
      expect(
        slow.updatedRecord.card.due.isBefore(fast.updatedRecord.card.due),
        isTrue,
      );
    });

    test('transitions Learning -> Review -> Relearning on lapse and decays retrievability', () {
      final sentence = makeSentence();

      // 1st review: 5★ fast -> jumps to Review
      final r1 = service.reviewRecall(
        sentence: sentence,
        collectionId: 'col1',
        languageCode: 'ru',
        stars: 5,
        allocatedCardId: 202,
        revealLatencyMs: 900,
        reviewDateTimeUtc: baseUtc,
      );
      expect(r1.updatedRecord.card.state, fsrs.State.review);
      expect(r1.retrievabilityAfterReview, closeTo(1.0, 0.01));

      // Retrievability after 10 days should drop significantly below 1.0
      final retLater = service.getRetrievability(
        r1.updatedRecord.card,
        nowUtc: baseUtc.add(const Duration(days: 10)),
      );
      expect(retLater, lessThan(0.95));
      expect(retLater, greaterThan(0.0));

      // Lapse with 2★ -> enters Relearning
      final r2 = service.reviewRecall(
        sentence: sentence,
        collectionId: 'col1',
        languageCode: 'ru',
        stars: 2,
        allocatedCardId: 202,
        baseRecord: r1.updatedRecord,
        revealLatencyMs: 2100,
        reviewDateTimeUtc: baseUtc.add(const Duration(days: 5)),
      );
      expect(r2.effectiveRating, fsrs.Rating.again);
      expect(r2.updatedRecord.card.state, fsrs.State.relearning);
    });

    test('recalculating from baseRecord does not double-apply review', () {
      final sentence = makeSentence();

      final initial = service.reviewRecall(
        sentence: sentence,
        collectionId: 'col1',
        languageCode: 'ru',
        stars: 4,
        allocatedCardId: 303,
        revealLatencyMs: 1400,
        reviewDateTimeUtc: baseUtc,
      );

      // Simulate misclick (2★) followed by correction (5★) using the same baseRecord
      final misclick = service.reviewRecall(
        sentence: sentence,
        collectionId: 'col1',
        languageCode: 'ru',
        stars: 2,
        allocatedCardId: 303,
        baseRecord: initial.updatedRecord,
        revealLatencyMs: 1100,
        reviewDateTimeUtc: baseUtc.add(const Duration(days: 1)),
      );
      expect(misclick.effectiveRating, fsrs.Rating.again);

      final corrected = service.reviewRecall(
        sentence: sentence,
        collectionId: 'col1',
        languageCode: 'ru',
        stars: 5,
        allocatedCardId: 303,
        baseRecord: initial.updatedRecord,
        revealLatencyMs: 1100,
        reviewDateTimeUtc: baseUtc.add(const Duration(days: 1)),
      );

      final directFive = service.reviewRecall(
        sentence: sentence,
        collectionId: 'col1',
        languageCode: 'ru',
        stars: 5,
        allocatedCardId: 303,
        baseRecord: initial.updatedRecord,
        revealLatencyMs: 1100,
        reviewDateTimeUtc: baseUtc.add(const Duration(days: 1)),
      );

      expect(corrected.updatedRecord.card.state, directFive.updatedRecord.card.state);
      expect(corrected.updatedRecord.card.due, directFive.updatedRecord.card.due);
      expect(
        corrected.updatedRecord.card.stability,
        directFive.updatedRecord.card.stability,
      );
    });
  });
}
