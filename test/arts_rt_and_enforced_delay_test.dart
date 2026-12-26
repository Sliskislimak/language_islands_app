import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/data/repositories/collection_repository.dart';
import 'package:language_islands_app/data/repositories/fsrs_state_repository.dart';
import 'package:language_islands_app/data/repositories/rating_history_repository.dart';
import 'package:language_islands_app/data/repositories/session_log_repository.dart';
import 'package:language_islands_app/data/repositories/user_metrics_repository.dart';
import 'package:language_islands_app/features/practice/providers/practice_session_notifier.dart';
import 'package:path/path.dart' as p;

SentenceCollection _makeCollection({int count = 6}) {
  return SentenceCollection(
    id: 'col_ru_1',
    title: 'Test RU',
    cefrLevel: 'A2',
    tags: const ['test'],
    isCustomIsland: true,
    targetLanguage: 'ru',
    translationLanguage: 'pl',
    sentences: List.generate(
      count,
      (i) => Sentence(
        id: 's_${i + 1}',
        targetText: 'Фраза ${i + 1}',
        sourceText: 'Zdanie ${i + 1}',
        comprehensionScore: 0,
        speakingScore: 0,
        totalReps: 0,
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late CollectionRepository collectionRepo;
  late FsrsStateRepository fsrsRepo;
  late RatingHistoryRepository ratingHistoryRepo;
  late SessionLogRepository sessionLogRepo;
  late UserMetricsRepository metricsRepo;
  late ProviderContainer container;
  late DateTime fakeNowUtc;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('arts_enforced_delay_test_');
    collectionRepo = CollectionRepository(
      collectionsDirectoryOverride: Directory(p.join(tempDir.path, 'collections')),
    );
    fsrsRepo = FsrsStateRepository(docsDirProvider: () async => tempDir);
    ratingHistoryRepo =
        RatingHistoryRepository(docsDirProvider: () async => tempDir);
    sessionLogRepo = SessionLogRepository(docsDirProvider: () async => tempDir);
    metricsRepo = UserMetricsRepository(
      metricsFileOverride: File(p.join(tempDir.path, 'user_metrics.json')),
    );

    final col = _makeCollection(count: 6);
    await collectionRepo.updateCollection(col);

    fakeNowUtc = DateTime.utc(2026, 6, 1, 10, 0, 0);

    container = ProviderContainer(
      overrides: [
        collectionRepositoryProvider.overrideWithValue(collectionRepo),
        fsrsStateRepositoryProvider.overrideWithValue(fsrsRepo),
        ratingHistoryRepositoryProvider.overrideWithValue(ratingHistoryRepo),
        sessionLogRepositoryProvider.overrideWithValue(sessionLogRepo),
        userMetricsRepositoryProvider.overrideWithValue(metricsRepo),
      ],
    );

    final notifier = container.read(practiceSessionProvider.notifier);
    notifier.debugSetClock(() => fakeNowUtc);
    notifier.startSession(col);
  });

  tearDown(() async {
    container.dispose();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('Delayed-JOL: Shadowing rating updates comprehensionScore and NEVER writes FSRS', () async {
    final notifier = container.read(practiceSessionProvider.notifier);
    final sentence = container.read(practiceSessionProvider)!.collection.sentences.first;

    expect(container.read(practiceSessionProvider)!.mode, PracticeMode.shadowing);
    await notifier.rateSentence(sentence, 5);

    final updated = container.read(practiceSessionProvider)!.collection.sentences.first;
    expect(updated.comprehensionScore, 5);
    expect(updated.speakingScore, 0);

    final fsrsCard = await fsrsRepo.getRecord(
      collectionId: 'col_ru_1',
      sentenceId: sentence.id,
    );
    expect(fsrsCard, isNull);
  });

  test('ARTS RT degrades slow 5-star to Good in FSRS and logs delta == 0 without inflating promotions', () async {
    final notifier = container.read(practiceSessionProvider.notifier);
    notifier.setMode(PracticeMode.recall);
    notifier.enterFocusMode(initialVisibleIndex: 0);

    // 1st presentation: slow reveal (3200 ms > 2500 ms threshold) -> 5★ degraded to Good
    fakeNowUtc = fakeNowUtc.add(const Duration(milliseconds: 3200));
    final s1 = container.read(practiceSessionProvider)!.focusQueueSentences.first;
    notifier.toggleReveal(s1.id);
    await notifier.rateSentence(s1, 5);

    final recordAfterFirst = await fsrsRepo.getRecord(
      collectionId: 'col_ru_1',
      sentenceId: s1.id,
    );
    expect(recordAfterFirst, isNotNull);
    expect(recordAfterFirst!.rtDegradedCount, 1);
    expect(recordAfterFirst.lastRevealLatencyMs, 3200);

    var events = await ratingHistoryRepo.getEventsForSentence(
      s1.id,
      collectionId: 'col_ru_1',
    );
    expect(events.length, 1);
    expect(events.first.previousStars, 0);
    expect(events.first.newStars, 5);
    expect(events.first.revealLatencyMs, 3200);
    expect(events.first.wasRtDegraded, isTrue);
    expect(events.first.fsrsEffectiveRating, 'good');

    // Move away and return to s1 for a 2nd presentation: fast 5★ -> 5★ (delta == 0)
    notifier.setFocusQueueIndex(1);
    fakeNowUtc = fakeNowUtc.add(const Duration(minutes: 5));
    notifier.setFocusQueueIndex(0);
    fakeNowUtc = fakeNowUtc.add(const Duration(milliseconds: 900));
    final s1Again = container.read(practiceSessionProvider)!.focusQueueSentences.first;
    notifier.toggleReveal(s1Again.id);
    await notifier.rateSentence(s1Again, 5);

    events = await ratingHistoryRepo.getEventsForSentence(
      s1.id,
      collectionId: 'col_ru_1',
    );
    expect(events.length, 2);
    expect(events.first.previousStars, 5);
    expect(events.first.newStars, 5);
    expect(events.first.delta, 0);
    expect(events.first.revealLatencyMs, 900);
    expect(events.first.wasRtDegraded, isFalse);
    expect(events.first.fsrsEffectiveRating, 'easy');

    final log = await notifier.finalizeSessionLog();
    expect(log, isNotNull);
    // Only the 0 -> 5 transition counts as promotion to 5★, NOT 5 -> 5
    expect(log!.promotedToFiveCount, 1);
  });

  test('AppLifecycleState.paused invalidates current RT measurement so 5-star is not degraded', () async {
    final notifier = container.read(practiceSessionProvider.notifier);
    notifier.setMode(PracticeMode.recall);
    notifier.enterFocusMode(initialVisibleIndex: 0);

    // Simulate backgrounding for 5 seconds before reveal
    fakeNowUtc = fakeNowUtc.add(const Duration(seconds: 5));
    notifier.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    notifier.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    final s1 = container.read(practiceSessionProvider)!.focusQueueSentences.first;
    notifier.toggleReveal(s1.id);
    await notifier.rateSentence(s1, 5);

    final events = await ratingHistoryRepo.getEventsForSentence(
      s1.id,
      collectionId: 'col_ru_1',
    );
    expect(events.length, 1);
    expect(events.first.revealLatencyMs, isNull);
    expect(events.first.wasRtDegraded, isFalse);
    expect(events.first.fsrsEffectiveRating, 'easy');
  });

  test('Safeguard #1: correcting misclick on same card recalculates FSRS from snapshot and rolls back Enforced Delay', () async {
    final notifier = container.read(practiceSessionProvider.notifier);
    notifier.setMode(PracticeMode.recall);
    notifier.enterFocusMode(initialVisibleIndex: 0);

    fakeNowUtc = fakeNowUtc.add(const Duration(milliseconds: 1100));
    final s1 = container.read(practiceSessionProvider)!.focusQueueSentences.first;
    notifier.toggleReveal(s1.id);

    // Accidental 2★ -> inserts Enforced Delay copy and schedules Again
    await notifier.rateSentence(s1, 2);
    final afterMisclick = container.read(practiceSessionProvider)!;
    expect(afterMisclick.focusQueueSentenceIds.length, 7);
    expect(afterMisclick.reinforcementCountBySentenceId[s1.id], 1);

    // Immediate correction to 5★ before advancing
    await notifier.rateSentence(s1, 5);
    final afterFix = container.read(practiceSessionProvider)!;
    expect(afterFix.focusQueueSentenceIds.length, 6);
    expect(afterFix.reinforcementCountBySentenceId[s1.id] ?? 0, 0);

    final record = await fsrsRepo.getRecord(
      collectionId: 'col_ru_1',
      sentenceId: s1.id,
    );
    expect(record, isNotNull);
    expect(record!.card.state, fsrs.State.review);

    final events = await ratingHistoryRepo.getEventsForSentence(
      s1.id,
      collectionId: 'col_ru_1',
    );
    expect(events.length, 1);
    expect(events.first.newStars, 5);
    expect(events.first.fsrsEffectiveRating, 'easy');
  });

  test('Enforced Delay inserts after 3 intervening cards and caps reinforcements at 2 per sentence', () async {
    final notifier = container.read(practiceSessionProvider.notifier);
    notifier.setMode(PracticeMode.recall);
    notifier.enterFocusMode(initialVisibleIndex: 0);

    // 1st failure on s_1 at index 0 -> inserted after s_2, s_3, s_4 (index 4)
    final s1 = container.read(practiceSessionProvider)!.focusQueueSentences[0];
    notifier.toggleReveal(s1.id);
    await notifier.rateSentence(s1, 2);

    var state = container.read(practiceSessionProvider)!;
    expect(state.collection.sentences.length, 6); // never duplicates collection
    expect(state.focusQueueSentenceIds, [
      's_1',
      's_2',
      's_3',
      's_4',
      's_1',
      's_5',
      's_6',
    ]);
    expect(state.reinforcementCountBySentenceId['s_1'], 1);

    // Advance to the returning s_1 at index 4 -> must be re-hidden automatically
    notifier.setFocusQueueIndex(4);
    state = container.read(practiceSessionProvider)!;
    expect(state.revealedSentenceIds.contains('s_1'), isFalse);

    // 2nd failure on s_1 at index 4 -> remaining after current = 2 (s_5, s_6),
    // effectiveDelay = min(3, 2) = 2 -> inserted at end (index 7)
    notifier.toggleReveal('s_1');
    await notifier.rateSentence(s1, 1);
    state = container.read(practiceSessionProvider)!;
    expect(state.focusQueueSentenceIds, [
      's_1',
      's_2',
      's_3',
      's_4',
      's_1',
      's_5',
      's_6',
      's_1',
    ]);
    expect(state.reinforcementCountBySentenceId['s_1'], 2);

    // Advance to 3rd occurrence at index 7 and fail again -> cap of 2 prevents infinite loop
    notifier.setFocusQueueIndex(7);
    notifier.toggleReveal('s_1');
    await notifier.rateSentence(s1, 1);
    state = container.read(practiceSessionProvider)!;
    expect(state.focusQueueSentenceIds.length, 8);
    expect(state.reinforcementCountBySentenceId['s_1'], 2);
  });
}
