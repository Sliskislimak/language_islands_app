import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:language_islands_app/core/models/daily_schedule_slot.dart';
import 'package:language_islands_app/core/models/fsrs_card_record.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/session_telemetry.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_context.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_engine.dart';

SentenceCollection _buildCollection({
  required String id,
  required String lang,
  required List<Sentence> sentences,
}) {
  return SentenceCollection(
    id: id,
    title: 'Col $id',
    cefrLevel: 'A2',
    tags: const ['test'],
    isCustomIsland: true,
    targetLanguage: lang,
    translationLanguage: 'pl',
    sentences: sentences,
  );
}

Sentence _sent(
  String id, {
  int comp = 4,
  int speak = 3,
  int reps = 5,
}) {
  return Sentence(
    id: id,
    targetText: 'Фраза $id',
    sourceText: 'Zdanie $id',
    comprehensionScore: comp,
    speakingScore: speak,
    totalReps: reps,
  );
}

void main() {
  final engine = DailyPlanEngine();
  final middayLocal = DateTime(2026, 7, 10, 14, 0); // 14:00 (outside morning)
  final middayUtc = DateTime.utc(2026, 7, 10, 12, 0);
  final morningUtc = DateTime.utc(2026, 7, 10, 5, 15);

  group('DailyPlanEngine rules', () {
    test('ColdStartRule: empty language workspace suggests import; 0 reps suggests 0.9x 4x Shadowing', () {
      final emptyCtx = DailyPlanContext(
        nowLocal: middayLocal,
        nowUtc: middayUtc,
        activeLanguage: 'ru',
        collections: const [],
        scheduleSlots: DailyScheduleSlot.defaultCoreSlots,
        sessionLogs: const [],
        ratingEvents: const [],
        fsrsRecords: const [],
      );
      final emptyRes = engine.evaluate(emptyCtx);
      expect(emptyRes.primary.ruleId, 'cold_start');
      expect(emptyRes.primary.requiresImport, isTrue);

      final freshCol = _buildCollection(
        id: 'col_ru',
        lang: 'ru',
        sentences: List.generate(15, (i) => _sent('s$i', comp: 0, speak: 0, reps: 0)),
      );
      final zeroRepsCtx = DailyPlanContext(
        nowLocal: middayLocal,
        nowUtc: middayUtc,
        activeLanguage: 'ru',
        collections: [freshCol],
        scheduleSlots: DailyScheduleSlot.defaultCoreSlots,
        sessionLogs: const [],
        ratingEvents: const [],
        fsrsRecords: const [],
      );
      final zeroRes = engine.evaluate(zeroRepsCtx);
      expect(zeroRes.primary.ruleId, 'cold_start');
      expect(zeroRes.primary.requiresImport, isFalse);
      expect(zeroRes.primary.preset.mode, PracticeMode.shadowing);
      expect(zeroRes.primary.preset.playbackSpeed, 0.9);
      expect(zeroRes.primary.preset.repsPerSentence, 4);
      expect(zeroRes.primary.focusSentenceIds.length, 10);
    });

    test('ReturnAfterGapRule triggers after >= 3 days gap in active language with 0 new sentences', () {
      final col = _buildCollection(
        id: 'col_ru',
        lang: 'ru',
        sentences: [
          _sent('known_1', comp: 4, speak: 3, reps: 8),
          _sent('new_1', comp: 0, speak: 0, reps: 0),
        ],
      );
      final oldSession = CompletedSessionLog(
        sessionId: 'sess_old',
        startedAt: middayUtc.subtract(const Duration(days: 4, minutes: 10)),
        endedAt: middayUtc.subtract(const Duration(days: 4)),
        durationSeconds: 600,
        collectionIds: const ['col_ru'],
        modesUsed: const ['recall'],
        repsExecuted: 10,
        languageCode: 'ru',
      );
      final ctx = DailyPlanContext(
        nowLocal: middayLocal,
        nowUtc: middayUtc,
        activeLanguage: 'ru',
        collections: [col],
        scheduleSlots: DailyScheduleSlot.defaultCoreSlots,
        sessionLogs: [oldSession],
        ratingEvents: const [],
        fsrsRecords: const [],
      );

      final res = engine.evaluate(ctx);
      expect(res.primary.ruleId, 'return_after_gap');
      expect(res.primary.focusSentenceIds, contains('known_1'));
      expect(res.primary.focusSentenceIds, isNot(contains('new_1')));
    });

    test('MorningSleepConsolidationRule enforces morning no-Recall lock, respects custom schedule, and pulls Mazza 6-18h evening <4★', () {
      final col = _buildCollection(
        id: 'col_ru',
        lang: 'ru',
        sentences: [
          _sent('eve_weak', comp: 4, speak: 2, reps: 6),
          _sent('eve_ok', comp: 5, speak: 5, reps: 6),
          _sent('other', comp: 4, speak: 4, reps: 6),
        ],
      );

      // Evening events 10 hours before morningUtc (inside 6-18h Mazza window)
      final tenHoursAgo = morningUtc.subtract(const Duration(hours: 10));
      final events = [
        RatingChangeEvent(
          timestamp: tenHoursAgo,
          collectionId: 'col_ru',
          sentenceId: 'eve_weak',
          sentenceTargetText: 'Фраза eve_weak',
          mode: 'recall',
          previousStars: 4,
          newStars: 2,
          languageCode: 'ru',
        ),
        RatingChangeEvent(
          timestamp: tenHoursAgo,
          collectionId: 'col_ru',
          sentenceId: 'eve_ok',
          sentenceTargetText: 'Фраза eve_ok',
          mode: 'recall',
          previousStars: 4,
          newStars: 5,
          languageCode: 'ru',
        ),
      ];

      // Custom schedule with morning shifted to 05:30 - 09:30
      final customSlots = [
        DailyScheduleSlot.defaultCoreSlots.first.copyWith(
          timeWindow: '05:30 - 09:30',
        ),
        ...DailyScheduleSlot.defaultCoreSlots.skip(1),
      ];

      final ctx = DailyPlanContext(
        nowLocal: DateTime(2026, 7, 10, 5, 45),
        nowUtc: morningUtc,
        activeLanguage: 'ru',
        collections: [col],
        scheduleSlots: customSlots,
        sessionLogs: const [],
        ratingEvents: events,
        fsrsRecords: const [],
      );

      final res = engine.evaluate(ctx);
      expect(res.primary.ruleId, 'morning_sleep_consolidation');
      expect(res.primary.isMorningLock, isTrue);
      expect(res.primary.preset.mode, PracticeMode.shadowing);
      expect(res.alternative.preset.mode, PracticeMode.shadowing);
      // Weak evening card must be prioritized first
      expect(res.primary.focusSentenceIds.first, 'eve_weak');
    });

    test('ConsolidationModeRule triggers on energy <= 2 or >= 3 post-migration mastery losses, and ignores pre-migration regressions', () {
      final col = _buildCollection(
        id: 'col_ru',
        lang: 'ru',
        sentences: [
          _sent('s1', comp: 4, speak: 2, reps: 5),
          _sent('s2', comp: 4, speak: 3, reps: 5),
          _sent('s3', comp: 4, speak: 2, reps: 5),
        ],
      );

      final migrationUtc = middayUtc.subtract(const Duration(hours: 4));

      // Pre-migration session with 3 mastery losses -> MUST be ignored
      final preMigrationSession = CompletedSessionLog(
        sessionId: 'sess_pre',
        startedAt: migrationUtc.subtract(const Duration(hours: 2)),
        endedAt: migrationUtc.subtract(const Duration(hours: 1)),
        durationSeconds: 600,
        collectionIds: const ['col_ru'],
        modesUsed: const ['recall'],
        languageCode: 'ru',
        ratingEvents: List.generate(
          3,
          (i) => RatingChangeEvent(
            timestamp: migrationUtc.subtract(const Duration(hours: 1)),
            collectionId: 'col_ru',
            sentenceId: 's${i + 1}',
            sentenceTargetText: 'Фраза',
            mode: 'recall',
            previousStars: 5,
            newStars: 2,
            languageCode: 'ru',
          ),
        ),
      );

      final ctxPre = DailyPlanContext(
        nowLocal: middayLocal,
        nowUtc: middayUtc,
        activeLanguage: 'ru',
        collections: [col],
        scheduleSlots: DailyScheduleSlot.defaultCoreSlots,
        sessionLogs: [preMigrationSession],
        ratingEvents: preMigrationSession.ratingEvents,
        fsrsRecords: const [],
        migratedAtUtc: migrationUtc,
      );
      final resPre = engine.evaluate(ctxPre);
      expect(resPre.primary.ruleId, isNot('consolidation_mode'));

      // Post-migration session with low energy <= 2 -> triggers consolidation_mode
      final lowEnergySession = CompletedSessionLog(
        sessionId: 'sess_low_energy',
        startedAt: middayUtc.subtract(const Duration(hours: 2)),
        endedAt: middayUtc.subtract(const Duration(hours: 1)),
        durationSeconds: 300,
        collectionIds: const ['col_ru'],
        modesUsed: const ['shadowing'],
        languageCode: 'ru',
        selfAssessment: const SessionSelfAssessment(
          energyLevel: 2,
          jawFatigue: true,
          accentConfidence: 3,
        ),
      );
      final ctxLowEnergy = DailyPlanContext(
        nowLocal: middayLocal,
        nowUtc: middayUtc,
        activeLanguage: 'ru',
        collections: [col],
        scheduleSlots: DailyScheduleSlot.defaultCoreSlots,
        sessionLogs: [lowEnergySession],
        ratingEvents: const [],
        fsrsRecords: const [],
        migratedAtUtc: migrationUtc,
      );
      final resLow = engine.evaluate(ctxLowEnergy);
      expect(resLow.primary.ruleId, 'consolidation_mode');
      expect(resLow.primary.preset.mode, PracticeMode.shadowing);
    });

    test('UnratedBacklogRule detects >= 15 reps with 0★/0★ and proposes calibration Shadowing 1x', () {
      final col = _buildCollection(
        id: 'col_ru',
        lang: 'ru',
        sentences: [
          _sent('unrated_1', comp: 0, speak: 0, reps: 20),
          _sent('rated_1', comp: 4, speak: 4, reps: 10),
        ],
      );
      final ctx = DailyPlanContext(
        nowLocal: middayLocal,
        nowUtc: middayUtc,
        activeLanguage: 'ru',
        collections: [col],
        scheduleSlots: DailyScheduleSlot.defaultCoreSlots,
        sessionLogs: const [],
        ratingEvents: const [],
        fsrsRecords: const [],
      );
      final res = engine.evaluate(ctx);
      expect(res.primary.ruleId, 'unrated_backlog');
      expect(res.primary.preset.mode, PracticeMode.shadowing);
      expect(res.primary.preset.repsPerSentence, 1);
      expect(res.primary.preset.playbackSpeed, 1.0);
      expect(res.primary.focusSentenceIds, ['unrated_1']);
    });

    test('ActiveRecallPriorityRule caps batch at 10 and prioritizes masteryLoss -> lowest-R due FSRS -> weak <4★ -> new', () {
      final sentences = [
        _sent('loss_1', comp: 5, speak: 2, reps: 10),
        _sent('due_low_r', comp: 5, speak: 4, reps: 8),
        _sent('due_high_r', comp: 5, speak: 4, reps: 8),
        ...List.generate(5, (i) => _sent('weak_$i', comp: 4, speak: 2, reps: 4)),
        ...List.generate(6, (i) => _sent('new_$i', comp: 4, speak: 0, reps: 2)),
      ];
      final col = _buildCollection(id: 'col_ru', lang: 'ru', sentences: sentences);

      final lossEvent = RatingChangeEvent(
        timestamp: middayUtc.subtract(const Duration(hours: 6)),
        collectionId: 'col_ru',
        sentenceId: 'loss_1',
        sentenceTargetText: 'Фраза loss_1',
        mode: 'recall',
        previousStars: 5,
        newStars: 2,
        languageCode: 'ru',
      );

      final fsrsRecords = [
        FsrsCardRecord(
          collectionId: 'col_ru',
          sentenceId: 'due_low_r',
          languageCode: 'ru',
          cardId: 11,
          card: fsrs.Card(
            cardId: 11,
            state: fsrs.State.review,
            step: null,
            stability: 1.0,
            difficulty: 6.0,
            due: middayUtc.subtract(const Duration(days: 5)),
            lastReview: middayUtc.subtract(const Duration(days: 8)),
          ),
          lastRecallAtUtc: middayUtc.subtract(const Duration(days: 8)),
        ),
        FsrsCardRecord(
          collectionId: 'col_ru',
          sentenceId: 'due_high_r',
          languageCode: 'ru',
          cardId: 12,
          card: fsrs.Card(
            cardId: 12,
            state: fsrs.State.review,
            step: null,
            stability: 10.0,
            difficulty: 4.0,
            due: middayUtc.subtract(const Duration(hours: 1)),
            lastReview: middayUtc.subtract(const Duration(days: 2)),
          ),
          lastRecallAtUtc: middayUtc.subtract(const Duration(days: 2)),
        ),
      ];

      final ctx = DailyPlanContext(
        nowLocal: middayLocal,
        nowUtc: middayUtc,
        activeLanguage: 'ru',
        collections: [col],
        scheduleSlots: DailyScheduleSlot.defaultCoreSlots,
        sessionLogs: const [],
        ratingEvents: [lossEvent],
        fsrsRecords: fsrsRecords,
      );

      final res = engine.evaluate(ctx);
      expect(res.primary.ruleId, 'active_recall_priority');
      expect(res.primary.preset.mode, PracticeMode.recall);
      expect(res.primary.focusSentenceIds.length, 10);
      expect(res.primary.focusSentenceIds[0], 'loss_1');
      expect(res.primary.focusSentenceIds[1], 'due_low_r');
      expect(res.primary.focusSentenceIds[2], 'due_high_r');
      expect(res.alternative.preset.mode, PracticeMode.shadowing);
    });

    test('FiveStarAuditRule selects 5★ cards without contact >= 7 days with Think 2.0s', () {
      final col = _buildCollection(
        id: 'col_ru',
        lang: 'ru',
        sentences: [
          _sent('old_5star', comp: 5, speak: 5, reps: 20),
          _sent('fresh_5star', comp: 5, speak: 5, reps: 20),
        ],
      );
      final fsrsRecords = [
        FsrsCardRecord(
          collectionId: 'col_ru',
          sentenceId: 'old_5star',
          languageCode: 'ru',
          cardId: 21,
          card: fsrs.Card(
            cardId: 21,
            state: fsrs.State.review,
            step: null,
            stability: 12.0,
            difficulty: 3.0,
            due: middayUtc.add(const Duration(days: 4)),
            lastReview: middayUtc.subtract(const Duration(days: 9)),
          ),
          lastRecallAtUtc: middayUtc.subtract(const Duration(days: 9)),
        ),
        FsrsCardRecord(
          collectionId: 'col_ru',
          sentenceId: 'fresh_5star',
          languageCode: 'ru',
          cardId: 22,
          card: fsrs.Card(
            cardId: 22,
            state: fsrs.State.review,
            step: null,
            stability: 12.0,
            difficulty: 3.0,
            due: middayUtc.add(const Duration(days: 10)),
            lastReview: middayUtc.subtract(const Duration(days: 2)),
          ),
          lastRecallAtUtc: middayUtc.subtract(const Duration(days: 2)),
        ),
      ];
      final ctx = DailyPlanContext(
        nowLocal: middayLocal,
        nowUtc: middayUtc,
        activeLanguage: 'ru',
        collections: [col],
        scheduleSlots: DailyScheduleSlot.defaultCoreSlots,
        sessionLogs: const [],
        ratingEvents: const [],
        fsrsRecords: fsrsRecords,
      );

      final res = engine.evaluate(ctx);
      expect(res.primary.ruleId, 'five_star_audit');
      expect(res.primary.preset.mode, PracticeMode.recall);
      expect(res.primary.preset.recallThinkingDurationMs, 2000);
      expect(res.primary.focusSentenceIds, ['old_5star']);
    });

    test('3-layer degradation & JawFatigueAdvisory: null self-assessment triggers NO false alert; 3 assessed sessions with jawFatigue==false trigger advisory', () {
      final col = _buildCollection(
        id: 'col_ru',
        lang: 'ru',
        sentences: [_sent('s1', comp: 4, speak: 3, reps: 5)],
      );

      // 3 sessions WITHOUT selfAssessment -> NO jaw fatigue alert, explicit dataBasis
      final noAssessLogs = List.generate(
        3,
        (i) => CompletedSessionLog(
          sessionId: 'no_a_$i',
          startedAt: middayUtc.subtract(Duration(hours: (i + 1) * 3)),
          endedAt: middayUtc.subtract(Duration(hours: (i + 1) * 3 - 1)),
          durationSeconds: 600,
          collectionIds: const ['col_ru'],
          modesUsed: const ['recall'],
          languageCode: 'ru',
        ),
      );
      final ctxNoAssess = DailyPlanContext(
        nowLocal: middayLocal,
        nowUtc: middayUtc,
        activeLanguage: 'ru',
        collections: [col],
        scheduleSlots: DailyScheduleSlot.defaultCoreSlots,
        sessionLogs: noAssessLogs,
        ratingEvents: const [],
        fsrsRecords: const [],
      );
      final resNoAssess = engine.evaluate(ctxNoAssess);
      expect(resNoAssess.jawFatigueAdvisory, isNull);
      expect(resNoAssess.primary.dataBasis, contains('brak samooceny'));

      // 3 sessions WITH selfAssessment and jawFatigue == false -> advisory shown
      final assessedLogs = List.generate(
        3,
        (i) => CompletedSessionLog(
          sessionId: 'a_$i',
          startedAt: middayUtc.subtract(Duration(hours: (i + 1) * 3)),
          endedAt: middayUtc.subtract(Duration(hours: (i + 1) * 3 - 1)),
          durationSeconds: 600,
          collectionIds: const ['col_ru'],
          modesUsed: const ['recall'],
          languageCode: 'ru',
          selfAssessment: const SessionSelfAssessment(
            energyLevel: 4,
            jawFatigue: false,
            accentConfidence: 4,
          ),
        ),
      );
      final ctxAssessed = DailyPlanContext(
        nowLocal: middayLocal,
        nowUtc: middayUtc,
        activeLanguage: 'ru',
        collections: [col],
        scheduleSlots: DailyScheduleSlot.defaultCoreSlots,
        sessionLogs: assessedLogs,
        ratingEvents: const [],
        fsrsRecords: const [],
      );
      final resAssessed = engine.evaluate(ctxAssessed);
      expect(resAssessed.jawFatigueAdvisory, isNotNull);
      expect(resAssessed.jawFatigueAdvisory, contains('0.9x'));
    });

    test('strict per-language isolation ignores collections and logs of other languages', () {
      final colJa = _buildCollection(
        id: 'col_ja',
        lang: 'ja',
        sentences: [_sent('ja_1', comp: 0, speak: 0, reps: 30)],
      );
      final colRu = _buildCollection(
        id: 'col_ru',
        lang: 'ru',
        sentences: [_sent('ru_1', comp: 4, speak: 3, reps: 6)],
      );

      final ctxRu = DailyPlanContext(
        nowLocal: middayLocal,
        nowUtc: middayUtc,
        activeLanguage: 'ru',
        collections: [colJa, colRu],
        scheduleSlots: DailyScheduleSlot.defaultCoreSlots,
        sessionLogs: const [],
        ratingEvents: const [],
        fsrsRecords: const [],
      );

      final resRu = engine.evaluate(ctxRu);
      expect(resRu.primary.targetLanguage, 'ru');
      expect(resRu.primary.focusSentenceIds, ['ru_1']);
      expect(resRu.primary.focusSentenceIds, isNot(contains('ja_1')));
    });
  });
}
