import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:language_islands_app/core/models/accent_idol.dart';
import 'package:language_islands_app/core/models/ai_coach_models.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/session_telemetry.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/ai_coach/ai_coach_context_builder.dart';
import 'package:language_islands_app/core/services/ai_coach/ai_coach_service.dart';
import 'package:language_islands_app/data/repositories/ai_report_repository.dart';
import 'package:language_islands_app/data/repositories/collection_repository.dart';
import 'package:language_islands_app/data/repositories/session_log_repository.dart';
import 'package:language_islands_app/data/repositories/user_metrics_repository.dart';
import 'package:language_islands_app/features/accent_lab/providers/accent_idols_controller.dart';
import 'package:language_islands_app/features/ai_coach/providers/ai_coach_controller.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/main/presentation/main_navigation_screen.dart';
import 'package:language_islands_app/features/practice/providers/practice_session_notifier.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';
import 'package:language_islands_app/features/settings/providers/app_settings_controller.dart';
import 'package:path/path.dart' as p;

class _FakeCollectionsController extends CollectionsController {
  @override
  Future<List<SentenceCollection>> build() async => const [];
}

class _FakeAppSettingsController extends AppSettingsController {
  _FakeAppSettingsController(this._initial);

  final AppSettings _initial;

  @override
  Future<AppSettings> build() async => _initial;

  @override
  Future<void> updateSettings(AppSettings updated) async {
    state = AsyncData(updated);
  }
}

class _FakeAccentIdolsController extends AccentIdolsController {
  @override
  Future<List<AccentIdol>> build() async => const [];
}

class _FakeAiCoachController extends AiCoachController {
  @override
  AiCoachState build() => const AiCoachState(isLoading: false);
}

SentenceCollection _buildSampleCollection({
  required String id,
  required int count,
  String prefix = 's',
}) {
  return SentenceCollection(
    id: id,
    title: 'Kolekcja $id',
    cefrLevel: 'A2',
    tags: const ['test'],
    isCustomIsland: true,
    targetLanguage: 'ru',
    translationLanguage: 'pl',
    sentences: List.generate(
      count,
      (i) => Sentence(
        id: '${prefix}_${i + 1}',
        targetText: 'Фраза номер ${i + 1}',
        sourceText: 'Zdanie numer ${i + 1}',
        comprehensionScore: i == 1 ? 5 : 2,
        speakingScore: i == 1 ? 5 : 2,
        totalReps: i,
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SessionLogRepository & Telemetry Models', () {
    late Directory tempDir;
    late SessionLogRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('session_log_repo_test_');
      repo = SessionLogRepository(docsDirProvider: () async => tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('atomic save/load, regression delta/masteryLoss and selfAssessment update', () async {
      final now = DateTime.utc(2026, 12, 18, 12, 0);
      final log = CompletedSessionLog(
        sessionId: 'sess_1',
        startedAt: now.subtract(const Duration(minutes: 10)),
        endedAt: now,
        durationSeconds: 600,
        collectionIds: const ['col_ru'],
        modesUsed: const ['recall'],
        repsExecuted: 12,
        uniqueSentencesPracticed: 4,
        ratingEvents: [
          RatingChangeEvent(
            timestamp: now,
            collectionId: 'col_ru',
            sentenceId: 's_2',
            sentenceTargetText: 'Привет, как дела?',
            mode: 'recall',
            previousStars: 5,
            newStars: 2,
          ),
          RatingChangeEvent(
            timestamp: now,
            collectionId: 'col_ru',
            sentenceId: 's_3',
            sentenceTargetText: 'Спасибо большое.',
            mode: 'recall',
            previousStars: 3,
            newStars: 5,
          ),
        ],
      );

      expect(log.ratingEvents.first.delta, -3);
      expect(log.ratingEvents.first.isRegression, isTrue);
      expect(log.ratingEvents.first.isMasteryLoss, isTrue);
      expect(log.regressionsCount, 1);
      expect(log.masteryLossesCount, 1);
      expect(log.promotedToFiveCount, 1);

      await repo.appendLog(log);
      await repo.updateSelfAssessment(
        'sess_1',
        const SessionSelfAssessment(
          energyLevel: 4,
          jawFatigue: true,
          accentConfidence: 3,
          freeTextNote: 'Trudne akcenty',
        ),
      );

      final loaded = await repo.loadLogs();
      expect(loaded, hasLength(1));
      expect(loaded.single.selfAssessment?.jawFatigue, isTrue);
      expect(loaded.single.selfAssessment?.energyLevel, 4);
      expect(loaded.single.ratingEvents.first.isMasteryLoss, isTrue);

      final file = File(p.join(tempDir.path, 'logs', 'session_logs.json'));
      expect(await file.exists(), isTrue);
    });
  });

  group('PracticeSessionNotifier Smart Launcher & Collection Protection', () {
    late Directory tempDir;
    late CollectionRepository collectionRepo;
    late SessionLogRepository sessionLogRepo;
    late UserMetricsRepository metricsRepo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('smart_launcher_test_');
      collectionRepo = CollectionRepository(
        collectionsDirectoryOverride: Directory(p.join(tempDir.path, 'collections')),
      );
      sessionLogRepo = SessionLogRepository(
        docsDirProvider: () async => tempDir,
      );
      metricsRepo = UserMetricsRepository(
        metricsFileOverride: File(p.join(tempDir.path, 'user_metrics.json')),
      );
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('focused session preserves all 5 sentences in repository and logs regression once', () async {
      final original = _buildSampleCollection(id: 'col_5', count: 5);
      await collectionRepo.updateCollection(original);

      final container = ProviderContainer(
        overrides: [
          collectionRepositoryProvider.overrideWithValue(collectionRepo),
          sessionLogRepositoryProvider.overrideWithValue(sessionLogRepo),
          userMetricsRepositoryProvider.overrideWithValue(metricsRepo),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(practiceSessionProvider.notifier);
      notifier.startSession(
        original,
        focusSentenceIds: const ['s_4', 's_2'],
        preset: const SessionPreset(
          mode: PracticeMode.recall,
          repsPerSentence: 4,
          playbackSpeed: 0.9,
          pauseBetweenRepsMs: 1200,
          recallThinkingDurationMs: 3000,
        ),
      );

      final startedState = container.read(practiceSessionProvider)!;
      expect(startedState.isFocusedSession, isTrue);
      expect(
        startedState.collection.sentences.map((s) => s.id).toList(),
        equals(['s_4', 's_2']),
      );
      expect(startedState.mode, PracticeMode.recall);
      expect(startedState.repsPerSentence, 4);

      // Zmiana oceny s_2 z 5★ → 2★ (utrata opanowania).
      final targetSentence =
          startedState.collection.sentences.firstWhere((s) => s.id == 's_2');
      await notifier.rateSentence(targetSentence, 2);

      // Weryfikacja (a): na dysku w CollectionRepository nadal są WSZYSTKIE 5 zdań!
      final diskCollection = await collectionRepo.getById('col_5');
      expect(diskCollection, isNotNull);
      expect(diskCollection!.sentences, hasLength(5));
      expect(
        diskCollection.sentences.firstWhere((s) => s.id == 's_2').speakingScore,
        2,
      );

      // Weryfikacja (b): finalizeSessionLog zapisuje regresję z delta == -3 i isMasteryLoss == true.
      final savedLog = await notifier.finalizeSessionLog();
      expect(savedLog, isNotNull);
      expect(savedLog!.ratingEvents, hasLength(1));
      expect(savedLog.ratingEvents.single.delta, -3);
      expect(savedLog.ratingEvents.single.isMasteryLoss, isTrue);

      // Powtórne wywołanie finalizeSessionLog nie tworzy duplikatu.
      final duplicate = await notifier.finalizeSessionLog();
      expect(duplicate, isNull);
      final allLogs = await sessionLogRepo.loadLogs();
      expect(allLogs, hasLength(1));
    });
  });

  group('AiCoachContextBuilder, AiCoachService & Smart Launch Resolution', () {
    test('context and clipboard prompt never contain secrets or absolute disk paths', () {
      final col = _buildSampleCollection(id: 'col_ru', count: 3);
      final idol = AccentIdol(
        id: 'idol_1',
        name: 'Ник',
        languageCode: 'ru',
        blindSpots: const ['akanie'],
        isActiveForLanguage: true,
        clipBookmarks: const [
          AccentClipBookmark(
            id: 'bm_ok',
            label: 'Safe',
            clipRelativePath: 'accent_clips/warmup_1.mp3',
            startMs: 0,
            endMs: 3000,
          ),
          AccentClipBookmark(
            id: 'bm_abs',
            label: 'Absolute',
            clipRelativePath: r'C:\Users\secret\audio.mp3',
            startMs: 0,
            endMs: 3000,
          ),
        ],
        createdAt: DateTime.utc(2026, 1, 1),
      );

      final ctx = AiCoachContextBuilder.buildContext(
        logs: const [],
        collections: [col],
        activeIdol: idol,
      );
      final prompt = AiCoachContextBuilder.buildClipboardPrompt(
        contextJson: ctx,
        action: 'next_session_plan',
      );

      expect(prompt, contains('accent_clips/warmup_1.mp3'));
      expect(prompt, isNot(contains(r'C:\Users\')));
      expect(prompt, isNot(contains('/var/mobile')));
      expect(prompt, isNot(contains('oracleAuthToken')));
      expect(prompt, isNot(contains('elevenLabsApiKey')));
    });

    test('parses markdown-fenced NextSessionPlan with mode alias and clamps bounds', () {
      final service = AiCoachService();
      addTearDown(service.dispose);

      const raw = '''
Oto analiza Twoich ostatnich sesji:
```json
{
  "nextSessionPlan": {
    "collectionId": "col_ru",
    "focusSentenceIds": ["s_2", "s_1", "s_2"],
    "recommendedMode": "ACTIVE_RECALL",
    "recommendedReps": 99,
    "recommendedSpeed": 0.2,
    "recommendedPauseMs": 99999,
    "recommendedThinkMs": 100,
    "recommendedWarmupMinutes": 50,
    "coachRationale": "Powtórz zdania po utracie 5 gwiazdek."
  }
}
```
''';

      final plan = service.parseImportedPlanJson(raw);
      expect(plan.collectionId, 'col_ru');
      expect(plan.focusSentenceIds, equals(['s_2', 's_1']));
      expect(plan.recommendedMode, PracticeMode.recall);
      expect(plan.recommendedReps, 20);
      expect(plan.recommendedSpeed, 0.6);
      expect(plan.recommendedPauseMs, 4000);
      expect(plan.recommendedThinkMs, 500);
      expect(plan.recommendedWarmupMinutes, 30);
    });

    test('requestOracleAnalysis handles 200, 401 and 404 cleanly', () async {
      final mockClient = MockClient((request) async {
        final auth = request.headers['Authorization'];
        if (auth == 'Bearer bad_token') {
          return http.Response('Unauthorized', 401);
        }
        if (request.url.host == 'missing.local') {
          return http.Response('Not Found', 404);
        }
        final payload = jsonEncode({
          'summaryMarkdown': 'Spadek na zdaniu s_2. Zalecany Active Recall.',
          'keyFindings': ['1 utrata 5★'],
          'nextSessionPlan': {
            'collectionId': 'col_ru',
            'focusSentenceIds': ['s_2'],
            'recommendedMode': 'recall',
            'recommendedReps': 3,
            'recommendedSpeed': 0.9,
          },
        });
        return http.Response.bytes(utf8.encode(payload), 200);
      });

      final service = AiCoachService(httpClient: mockClient);
      addTearDown(service.dispose);

      // 200 OK
      final report = await service.requestOracleAnalysis(
        baseUrl: 'https://oracle.local:8449/',
        authToken: 'good_token',
        action: 'dynamics_report',
        contextPayload: const {'summary': {'sessionsCount': 3}},
      );
      expect(report.summaryMarkdown, contains('Active Recall'));
      expect(report.nextSessionPlan?.focusSentenceIds, equals(['s_2']));

      // 401 Unauthorized
      await expectLater(
        () => service.requestOracleAnalysis(
          baseUrl: 'https://oracle.local:8449',
          authToken: 'bad_token',
          action: 'dynamics_report',
          contextPayload: const {},
        ),
        throwsA(
          isA<AiCoachException>()
              .having((e) => e.code, 'code', AiCoachErrorCode.unauthorized),
        ),
      );

      // 404 endpointUnavailable
      await expectLater(
        () => service.requestOracleAnalysis(
          baseUrl: 'https://missing.local',
          authToken: 'good_token',
          action: 'dynamics_report',
          contextPayload: const {},
        ),
        throwsA(
          isA<AiCoachException>().having(
            (e) => e.code,
            'code',
            AiCoachErrorCode.endpointUnavailable,
          ),
        ),
      );
    });

    test('resolveLaunchTarget builds cross-collection synthetic session with owner map', () {
      final colA = _buildSampleCollection(id: 'col_a', count: 2, prefix: 'a');
      final colB = _buildSampleCollection(id: 'col_b', count: 2, prefix: 'b');

      const plan = NextSessionPlan(
        focusSentenceIds: ['b_2', 'a_1', 'non_existent'],
        recommendedMode: PracticeMode.recall,
        recommendedReps: 3,
      );

      final target = AiCoachController.resolveLaunchTarget(plan, [colA, colB]);
      expect(target.focusSentenceIds, equals(['b_2', 'a_1']));
      expect(target.sentenceOwnerCollectionIds['b_2'], 'col_b');
      expect(target.sentenceOwnerCollectionIds['a_1'], 'col_a');
      expect(target.collection.sentences.map((s) => s.id).toList(), equals(['b_2', 'a_1']));

      expect(
        () => AiCoachController.resolveLaunchTarget(
          const NextSessionPlan(focusSentenceIds: ['missing_id']),
          [colA, colB],
        ),
        throwsStateError,
      );
    });
  });

  group('AiReportRepository', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('ai_report_repo_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('atomic save, load and delete in logs/ai_reports.json', () async {
      final repo = AiReportRepository(docsDirProvider: () async => tempDir);
      final report = AiCoachReport(
        id: 'rep_1',
        createdAt: DateTime.utc(2026, 12, 18),
        reportType: 'manual_import',
        source: 'manual_clipboard',
        summaryMarkdown: 'Plan testowy',
      );
      await repo.saveReport(report);
      expect((await repo.loadReports()), hasLength(1));

      await repo.deleteReport('rep_1');
      expect((await repo.loadReports()), isEmpty);
    });
  });

  group('MainNavigationScreen 6-tab responsiveness & AI Coach flag', () {
    testWidgets(
      'renders all 6 tabs cleanly at 375x812 with zero overflow and hides Coach safely when toggled false',
      (tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        late ProviderContainer container;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appSettingsProvider.overrideWith(
                () => _FakeAppSettingsController(
                  const AppSettings(
                    enableAccentLab: true,
                    enableAiCoach: true,
                  ),
                ),
              ),
              accentIdolsControllerProvider
                  .overrideWith(_FakeAccentIdolsController.new),
              availableAccentClipsProvider.overrideWith((_) async => const []),
              collectionsControllerProvider
                  .overrideWith(_FakeCollectionsController.new),
              aiCoachControllerProvider.overrideWith(_FakeAiCoachController.new),
            ],
            child: Builder(
              builder: (context) {
                container = ProviderScope.containerOf(context);
                return const MaterialApp(
                  home: MainNavigationScreen(),
                );
              },
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Coach'), findsOneWidget);
        expect(find.text('Akcent'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Przejdź na 6. zakładkę (Coach).
        await tester.tap(find.text('Coach'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text('AI Coach'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Wyłącz enableAiCoach będąc na zakładce Coach — brak RangeError.
        await container.read(appSettingsProvider.notifier).updateSettings(
              const AppSettings(
                enableAccentLab: true,
                enableAiCoach: false,
              ),
            );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        expect(find.text('Coach'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
