import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/daily_plan_override.dart';
import 'package:language_islands_app/core/models/fsrs_card_record.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/services/ai_coach/ai_coach_context_builder.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_context.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_engine.dart';
import 'package:language_islands_app/core/services/learning_engine/fsrs_review_service.dart';
import 'package:language_islands_app/data/repositories/daily_plan_override_repository.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ai_coach_v2_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  List<SentenceCollection> buildTestCollections() {
    return [
      SentenceCollection(
        id: 'col_ru_1',
        title: 'Rosyjski Podstawy',
        cefrLevel: 'A1',
        isCustomIsland: false,
        tags: const [],
        targetLanguage: 'ru',
        sentences: [
          Sentence(
            id: 's1',
            targetText: 'Привет',
            sourceText: 'Cześć',
            comprehensionScore: 4,
            speakingScore: 3,
            totalReps: 12,
          ),
          Sentence(
            id: 's2',
            targetText: 'Спасибо',
            sourceText: 'Dziękuję',
            comprehensionScore: 5,
            speakingScore: 5,
            totalReps: 20,
          ),
        ],
      ),
      SentenceCollection(
        id: 'col_ja_1',
        title: 'Japoński Inny',
        cefrLevel: 'N5',
        isCustomIsland: false,
        tags: const [],
        targetLanguage: 'ja',
        sentences: [
          Sentence(
            id: 'ja_s1',
            targetText: 'こんにちは',
            sourceText: 'Dzień dobry',
            comprehensionScore: 5,
            speakingScore: 5,
            totalReps: 10,
          ),
        ],
      ),
    ];
  }

  group('AiCoachContextBuilder v2 sections', () {
    test('includes fsrsSummary, planFeedbackSummary, roadmapProgress, and tomorrowNote isolated by language', () async {
      final nowUtc = DateTime.utc(2026, 5, 10, 18, 0);
      final nowLocal = DateTime(2026, 5, 10, 20, 0);
      final fsrsSvc = FsrsReviewService();
      final cols = buildTestCollections();

      final learningCard = fsrs.Card(cardId: 101)
        ..due = nowUtc.subtract(const Duration(hours: 2));
      final reviewed = fsrsSvc.reviewRecall(
        sentence: cols.first.sentences[1],
        collectionId: 'col_ru_1',
        languageCode: 'ru',
        stars: 5,
        allocatedCardId: 102,
        revealLatencyMs: 4000, // RT degraded -> Good
        reviewDateTimeUtc: nowUtc.subtract(const Duration(days: 5)),
      );
      final jaCard = fsrs.Card(cardId: 201);

      final fsrsRecords = <FsrsCardRecord>[
        FsrsCardRecord(
          collectionId: 'col_ru_1',
          sentenceId: 's1',
          languageCode: 'ru',
          cardId: 101,
          card: learningCard,
          lastRecallAtUtc: nowUtc.subtract(const Duration(days: 1)),
          rtDegradedCount: 0,
        ),
        reviewed.updatedRecord,
        FsrsCardRecord(
          collectionId: 'col_ja_1',
          sentenceId: 'ja_s1',
          languageCode: 'ja',
          cardId: 201,
          card: jaCard,
          rtDegradedCount: 5,
        ),
      ];

      final feedbackEvents = [
        PlanFeedbackEvent(
          suggestionId: 'sug_1',
          ruleId: 'morning_sleep_consolidation',
          languageCode: 'ru',
          dataBasis: 'twarde logi',
          timestampUtc: nowUtc.subtract(const Duration(days: 1)),
          action: PlanFeedbackAction.accepted,
        ),
        PlanFeedbackEvent(
          suggestionId: 'sug_2',
          ruleId: 'active_recall_priority',
          languageCode: 'ru',
          dataBasis: 'FSRS',
          timestampUtc: nowUtc.subtract(const Duration(hours: 4)),
          action: PlanFeedbackAction.swapped,
          chosenAlternative: 'shadowing_fallback',
        ),
        PlanFeedbackEvent(
          suggestionId: 'sug_ja',
          ruleId: 'active_recall_priority',
          languageCode: 'ja',
          dataBasis: 'FSRS',
          timestampUtc: nowUtc.subtract(const Duration(hours: 2)),
          action: PlanFeedbackAction.dismissed,
        ),
      ];

      final stage3FirstItemId =
          RoadmapStageDefinition.forStage(3).checklist.first.id;
      final roadmap = LanguageRoadmapState(
        languageCode: 'ru',
        currentStage: 3,
        stageStartedAtUtc: nowUtc.subtract(const Duration(days: 7)),
        activeDates: const ['2026-05-08', '2026-05-09', '2026-05-10'],
        completedChecklistItemIds: {stage3FirstItemId},
      );

      final context = AiCoachContextBuilder.buildContext(
        logs: const [],
        collections: buildTestCollections(),
        activeLanguageCode: 'ru',
        now: nowUtc,
        nowLocal: nowLocal,
        fsrsRecords: fsrsRecords,
        fsrsReviewService: fsrsSvc,
        planFeedbackEvents: feedbackEvents,
        roadmapState: roadmap,
        tomorrowNote: 'Jutro 3h pociągu, mało czasu wieczorem',
      );

      // 1. fsrsSummary — only 'ru' cards (2 cards, not 'ja' card with rtDegradedCount: 5)
      final fsrsSummary = context['fsrsSummary'] as Map<String, dynamic>?;
      expect(fsrsSummary, isNotNull);
      expect(fsrsSummary!['totalCards'], equals(2));
      expect(fsrsSummary['overdueCount'], greaterThanOrEqualTo(1));
      expect(fsrsSummary['rtDegradedCount'], equals(1));
      expect(fsrsSummary['averageRetrievability'], isA<num>());

      // 2. planFeedbackSummary — only 'ru' events
      final feedbackSummary =
          context['planFeedbackSummary'] as Map<String, dynamic>?;
      expect(feedbackSummary, isNotNull);
      expect(feedbackSummary!['totalEvents'], equals(2));
      final byRule = feedbackSummary['byRule'] as Map<String, dynamic>;
      expect(byRule['morning_sleep_consolidation']['accepted'], equals(1));
      expect(byRule['active_recall_priority']['swapped'], equals(1));
      expect(byRule['active_recall_priority']['dismissed'], equals(0));

      // 3. roadmapProgress
      final roadmapProgress =
          context['roadmapProgress'] as Map<String, dynamic>?;
      expect(roadmapProgress, isNotNull);
      expect(roadmapProgress!['currentStage'], equals(3));
      expect(roadmapProgress['activeDaysCount'], equals(3));
      expect(roadmapProgress['completedStageChecklistCount'], equals(1));
      expect(roadmapProgress['estimatedDaysRemaining'], isA<int>());

      // 4. tomorrowNote included when non-empty
      expect(
        context['tomorrowNote'],
        equals('Jutro 3h pociągu, mało czasu wieczorem'),
      );

      // When tomorrowNote is blank, it is omitted.
      final contextNoNote = AiCoachContextBuilder.buildContext(
        logs: const [],
        collections: buildTestCollections(),
        activeLanguageCode: 'ru',
        now: nowUtc,
        nowLocal: nowLocal,
        tomorrowNote: '   ',
      );
      expect(contextNoNote.containsKey('tomorrowNote'), isFalse);
    });
  });

  group('AiCoachContextBuilder.parseValidatedDailyPlanOverride', () {
    test('accepts valid future override and filters out unknown or other-language sentence IDs', () {
      final nowLocal = DateTime(2026, 5, 10, 20, 0);
      final rawJson = jsonEncode({
        'summaryMarkdown': 'Plan na pociąg.',
        'dailyPlanOverride': {
          'targetDateKey': '2026-05-11',
          'title': 'Shadowing w pociągu',
          'rationale': 'Lżejszy osłuch w trakcie podróży.',
          'note': '3h pociągu',
          'recommendedMode': 'shadowing',
          'recommendedReps': 3,
          'recommendedSpeed': 0.95,
          'collectionId': 'col_ru_1',
          'focusSentenceIds': ['s1', 'nonexistent_999', 'ja_s1'],
        },
      });

      final parsed = AiCoachContextBuilder.parseValidatedDailyPlanOverride(
        rawInput: rawJson,
        activeLanguage: 'ru',
        collections: buildTestCollections(),
        nowLocal: nowLocal,
      );

      expect(parsed, isNotNull);
      expect(parsed!.targetDateKey, equals('2026-05-11'));
      expect(parsed.languageCode, equals('ru'));
      expect(parsed.note, equals('3h pociągu'));
      expect(parsed.recommendation.focusSentenceIds, equals(['s1']));
      expect(parsed.recommendation.collectionId, equals('col_ru_1'));
      expect(parsed.recommendation.preset.mode, equals(PracticeMode.shadowing));
      expect(parsed.recommendation.preset.repsPerSentence, equals(3));
    });

    test('rejects past dates, malformed dates, and completely nonexistent IDs/collections', () {
      final nowLocal = DateTime(2026, 5, 10, 20, 0);
      final cols = buildTestCollections();

      // Past date
      final past = AiCoachContextBuilder.parseValidatedDailyPlanOverride(
        rawInput: jsonEncode({
          'dailyPlanOverride': {
            'targetDateKey': '2026-05-09',
            'focusSentenceIds': ['s1'],
          },
        }),
        activeLanguage: 'ru',
        collections: cols,
        nowLocal: nowLocal,
      );
      expect(past, isNull);

      // Malformed date
      final badDate = AiCoachContextBuilder.parseValidatedDailyPlanOverride(
        rawInput: jsonEncode({
          'dailyPlanOverride': {
            'targetDateKey': '11-05-2026',
            'focusSentenceIds': ['s1'],
          },
        }),
        activeLanguage: 'ru',
        collections: cols,
        nowLocal: nowLocal,
      );
      expect(badDate, isNull);

      // All sentence IDs unknown and collection invalid
      final unknownAll = AiCoachContextBuilder.parseValidatedDailyPlanOverride(
        rawInput: jsonEncode({
          'dailyPlanOverride': {
            'targetDateKey': '2026-05-11',
            'collectionId': 'col_missing',
            'focusSentenceIds': ['fake_1', 'ja_s1'],
          },
        }),
        activeLanguage: 'ru',
        collections: cols,
        nowLocal: nowLocal,
      );
      expect(unknownAll, isNull);
    });
  });

  group('DailyPlanOverrideRepository & DailyPlanEngine integration', () {
    test('saves atomically per language and auto-prunes expired entries after targetDateKey', () async {
      final repo = DailyPlanOverrideRepository(
        docsDirProvider: () async => tempDir,
      );
      final day1 = DateTime(2026, 5, 10, 20, 0);
      final day2 = DateTime(2026, 5, 11, 9, 0);
      final day3 = DateTime(2026, 5, 12, 8, 0);

      final overrideRu = DailyPlanOverride(
        languageCode: 'ru',
        targetDateKey: '2026-05-11',
        createdAtUtc: DateTime.utc(2026, 5, 10, 18, 0),
        note: 'Podróż pociągiem',
        recommendation: const DailyRecommendation(
          suggestionId: 'override_ru_2026-05-11',
          ruleId: 'daily_plan_override',
          title: 'Shadowing w pociągu',
          rationale: 'Lekki osłuch w podróży.',
          dataBasis: 'korekta planu na dziś (AI / notatka użytkownika)',
          preset: SessionPreset(
            mode: PracticeMode.shadowing,
            repsPerSentence: 2,
            playbackSpeed: 0.95,
          ),
          focusSentenceIds: ['s1'],
          sentenceOwnerCollectionIds: {'s1': 'col_ru_1'},
          collectionId: 'col_ru_1',
          targetLanguage: 'ru',
          isMorningLock: false,
        ),
      );

      await repo.saveOverride(overrideRu, nowLocal: day1);

      // On day 1 (before targetDateKey): visible in getOverrideForLanguage, NOT active yet for day 1.
      expect(
        await repo.getOverrideForLanguage(languageCode: 'ru', nowLocal: day1),
        isNotNull,
      );
      expect(
        await repo.getActiveOverrideForDate(languageCode: 'ru', nowLocal: day1),
        isNull,
      );
      // Isolated per language:
      expect(
        await repo.getOverrideForLanguage(languageCode: 'ja', nowLocal: day1),
        isNull,
      );

      // On day 2 (exact targetDateKey): active!
      final activeOnDay2 = await repo.getActiveOverrideForDate(
        languageCode: 'ru',
        nowLocal: day2,
      );
      expect(activeOnDay2, isNotNull);
      expect(activeOnDay2!.recommendation.title, equals('Shadowing w pociągu'));

      // On day 3 (past targetDateKey): auto-pruned and returns null!
      final afterExpiry = await repo.getActiveOverrideForDate(
        languageCode: 'ru',
        nowLocal: day3,
      );
      expect(afterExpiry, isNull);
      expect(
        await repo.getOverrideForLanguage(languageCode: 'ru', nowLocal: day3),
        isNull,
      );
    });

    test('DailyPlanEngine prioritizes active override as primary and keeps deterministic rule as alternative', () {
      final engine = DailyPlanEngine();
      final nowLocal = DateTime(2026, 5, 11, 16, 0);
      final nowUtc = DateTime.utc(2026, 5, 11, 14, 0);

      final activeOverride = DailyPlanOverride(
        languageCode: 'ru',
        targetDateKey: '2026-05-11',
        createdAtUtc: DateTime.utc(2026, 5, 10, 20, 0),
        note: '3h pociągu',
        recommendation: const DailyRecommendation(
          suggestionId: 'override_ru_2026-05-11',
          ruleId: 'daily_plan_override',
          title: 'Shadowing w pociągu',
          rationale: 'Lekki osłuch w trakcie podróży.',
          dataBasis: 'korekta planu na dziś (AI / notatka użytkownika)',
          preset: SessionPreset(
            mode: PracticeMode.shadowing,
            repsPerSentence: 2,
            playbackSpeed: 0.95,
          ),
          focusSentenceIds: ['s1'],
          sentenceOwnerCollectionIds: {'s1': 'col_ru_1'},
          collectionId: 'col_ru_1',
          targetLanguage: 'ru',
          isMorningLock: false,
        ),
      );

      final ctx = DailyPlanContext(
        nowLocal: nowLocal,
        nowUtc: nowUtc,
        activeLanguage: 'ru',
        collections: [buildTestCollections().first],
        scheduleSlots: const [],
        sessionLogs: const [],
        ratingEvents: const [],
        fsrsRecords: const [],
        roadmapState: LanguageRoadmapState.initial('ru', nowUtc: nowUtc),
        activeOverrideForToday: activeOverride,
      );

      final result = engine.evaluate(ctx);

      expect(result.primary.ruleId, equals('daily_plan_override'));
      expect(result.primary.title, equals('Shadowing w pociągu'));
      expect(
        result.primary.dataBasis,
        contains('korekta planu na dziś (AI / notatka użytkownika)'),
      );
      expect(result.alternative.ruleId, isNot(equals('daily_plan_override')));
    });
  });
}
