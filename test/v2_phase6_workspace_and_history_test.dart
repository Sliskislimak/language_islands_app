import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:language_islands_app/core/models/accent_idol.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/daily_sentence_entry.dart';
import 'package:language_islands_app/core/models/kanji_entry.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/session_telemetry.dart';
import 'package:language_islands_app/core/models/user_metrics.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/ai_coach/ai_coach_context_builder.dart';
import 'package:language_islands_app/core/services/audio_playback_service.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/data/datasets/katakana_data.dart';
import 'package:language_islands_app/data/repositories/collection_repository.dart';
import 'package:language_islands_app/data/repositories/rating_history_repository.dart';
import 'package:language_islands_app/data/repositories/user_metrics_repository.dart';
import 'package:language_islands_app/features/accent_lab/providers/accent_idols_controller.dart';
import 'package:language_islands_app/features/ai_coach/providers/ai_coach_controller.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';
import 'package:language_islands_app/features/hiragana/presentation/screens/hiragana_screen.dart';
import 'package:language_islands_app/features/kanji/providers/kanji_controller.dart';
import 'package:language_islands_app/features/main/presentation/main_navigation_screen.dart';
import 'package:language_islands_app/features/metrics/providers/metrics_controller.dart';
import 'package:language_islands_app/features/practice/presentation/widgets/sentence_history_sheet.dart';
import 'package:language_islands_app/features/practice/providers/practice_session_notifier.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';
import 'package:language_islands_app/features/settings/providers/app_settings_controller.dart';

class _MutableTargetLangController extends DefaultTargetLanguageController {
  _MutableTargetLangController(this._lang);
  String _lang;

  @override
  Future<String> build() async => _lang;

  @override
  Future<void> setLanguage(String code) async {
    _lang = code.trim().toLowerCase();
    state = AsyncData(_lang);
  }
}

class _FakeAppSettingsController extends AppSettingsController {
  _FakeAppSettingsController(this._initial);
  final AppSettings _initial;

  @override
  Future<AppSettings> build() async => _initial;

  @override
  Future<void> updateSettings(AppSettings next) async {
    state = AsyncData(next);
  }
}

class _FakeCollectionsController extends CollectionsController {
  _FakeCollectionsController([this._items = const []]);
  final List<SentenceCollection> _items;

  @override
  Future<List<SentenceCollection>> build() async => _items;
}

class _FakeKanjiController extends KanjiController {
  @override
  Future<List<KanjiEntry>> build() async => const [];
}

class _FakeAccentIdolsController extends AccentIdolsController {
  @override
  Future<List<AccentIdol>> build() async => const [];
}

class _FakeAiCoachController extends AiCoachController {
  @override
  AiCoachState build() => const AiCoachState(isLoading: false);

  @override
  Future<void> refresh() async {}
}

class _NoopAudioPlaybackService extends AudioPlaybackService {
  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

class _InMemoryCollectionRepository extends CollectionRepository {
  _InMemoryCollectionRepository(List<SentenceCollection> initial)
      : _store = {for (final c in initial) c.id: c};

  final Map<String, SentenceCollection> _store;

  @override
  Future<List<SentenceCollection>> loadAll() async => _store.values.toList();

  @override
  Future<SentenceCollection?> getById(String id) async => _store[id];

  @override
  Future<void> updateSentence(String collectionId, Sentence updated) async {
    final col = _store[collectionId];
    if (col == null) return;
    final nextSentences = col.sentences
        .map((s) => s.id == updated.id ? updated : s)
        .toList();
    _store[collectionId] = col.copyWith(sentences: nextSentences);
  }
}

class _InMemoryMetricsRepository extends UserMetricsRepository {
  final UserMetrics _metrics = const UserMetrics();

  @override
  Future<UserMetrics> loadMetrics() async => _metrics;

  @override
  Future<void> logSentenceRating({
    required String sentenceId,
    required String targetText,
    required String sourceText,
    required int stars,
    String? mode,
    String? languageCode,
    DateTime? now,
  }) async {}

  @override
  Future<void> logRepetition({
    required int count,
    String? sentenceId,
    String? targetText,
    String? sourceText,
    String? mode,
    String? languageCode,
    DateTime? now,
  }) async {}

  @override
  Future<void> logSpeakingRating({
    required String sentenceId,
    required int stars,
  }) async {}
}

class _InMemoryRatingHistoryRepository extends RatingHistoryRepository {
  final List<RatingChangeEvent> _events = [];

  @override
  Future<void> recordEvent(RatingChangeEvent event) async {
    _events.add(event);
  }

  @override
  Future<List<RatingChangeEvent>> getEventsForSentence(
    String sentenceId, {
    String? collectionId,
  }) async {
    return _events
        .where((e) =>
            e.sentenceId == sentenceId &&
            (collectionId == null || e.collectionId == collectionId))
        .toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  }
}

void main() {
  group('Phase 6: Katakana dataset & Dynamic MainNavigationScreen', () {
    test('KatakanaData has complete seion (46), dakuon (25), yoon (33)', () {
      expect(KatakanaData.seionList.length, 46);
      expect(KatakanaData.dakuonList.length, 25);
      expect(KatakanaData.yoonList.length, 33);
    });

    testWidgets(
      'Dynamic tabs for ja/ru/en, safe hide of bottom bar when < 2 tabs, and safe switch from Kanji at 375x812',
      (tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        late ProviderContainer container;
        final langController = _MutableTargetLangController('ja');

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              defaultTargetLanguageProvider.overrideWith(() => langController),
              appSettingsProvider.overrideWith(
                () => _FakeAppSettingsController(
                  const AppSettings(
                    enableAccentLab: false,
                    enableAiCoach: false,
                  ),
                ),
              ),
              collectionsControllerProvider
                  .overrideWith(_FakeCollectionsController.new),
              kanjiControllerProvider.overrideWith(_FakeKanjiController.new),
              accentIdolsControllerProvider
                  .overrideWith(_FakeAccentIdolsController.new),
              availableAccentClipsProvider.overrideWith((_) async => const []),
              aiCoachControllerProvider.overrideWith(_FakeAiCoachController.new),
              audioPlaybackServiceProvider
                  .overrideWithValue(_NoopAudioPlaybackService()),
            ],
            child: Builder(
              builder: (context) {
                container = ProviderScope.containerOf(context);
                return MaterialApp(
                  theme: AppTheme.japaneseDarkTheme,
                  home: const MainNavigationScreen(),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Japanese: Listy, Kana, Kanji (brak Cyrylicy)
        expect(find.byType(BottomNavigationBar), findsOneWidget);
        expect(find.text('Listy'), findsOneWidget);
        expect(find.text('Kana'), findsOneWidget);
        expect(find.text('Kanji'), findsOneWidget);
        expect(find.text('Cyrylica'), findsNothing);
        expect(tester.takeException(), isNull);

        // Switch to Kana and toggle Hiragana -> Katakana
        await tester.tap(find.text('Kana'));
        await tester.pumpAndSettle();
        expect(find.byType(HiraganaScreen), findsOneWidget);
        expect(find.text('Hiragana · ひらがな'), findsOneWidget);
        await tester.tap(find.text('Katakana'));
        await tester.pumpAndSettle();
        expect(find.text('Katakana · カタカナ'), findsOneWidget);
        expect(find.text('ア'), findsOneWidget);

        // Switch to Kanji
        await tester.tap(find.text('Kanji'));
        await tester.pumpAndSettle();
        expect(find.text('Nauka Kanji · 漢字'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 2. Switch active language ja -> ru while on Kanji tab:
        // Zero RangeError, falls back to Listy, Cyrylica appears, Kana/Kanji gone
        await container
            .read(defaultTargetLanguageProvider.notifier)
            .setLanguage('ru');
        await tester.pumpAndSettle();

        expect(find.byType(BottomNavigationBar), findsOneWidget);
        expect(find.text('Cyrylica'), findsOneWidget);
        expect(find.text('Kana'), findsNothing);
        expect(find.text('Kanji'), findsNothing);
        expect(find.text('Language Islands'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 3. Switch active language ru -> en with AccentLab=false & AiCoach=false:
        // < 2 tabs => bottomNavigationBar is null (zero AssertionError!)
        await container
            .read(defaultTargetLanguageProvider.notifier)
            .setLanguage('en');
        await tester.pumpAndSettle();

        expect(find.byType(BottomNavigationBar), findsNothing);
        expect(find.text('Language Islands'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Phase 6: Language Isolation (CEFR metrics, Daily Notes, AI Coach)', () {
    test('GlobalMetricsState isolates CEFR counts by activeLanguageCode', () {
      final jaCol = SentenceCollection(
        id: 'col_ja',
        title: 'Japanese Island',
        cefrLevel: 'A1',
        isCustomIsland: true,
        tags: const [],
        targetLanguage: 'ja',
        sentences: const [
          Sentence(
            id: 'ja_1',
            targetText: 'おはようございます',
            sourceText: 'Dzień dobry',
            comprehensionScore: 5,
            speakingScore: 5,
            totalReps: 10,
          ),
        ],
      );
      final ruCol = SentenceCollection(
        id: 'col_ru',
        title: 'Russian Island',
        cefrLevel: 'A1',
        isCustomIsland: true,
        tags: const [],
        targetLanguage: 'ru',
        sentences: const [
          Sentence(
            id: 'ru_1',
            targetText: 'Привет, как дела?',
            sourceText: 'Cześć, jak się masz?',
            comprehensionScore: 5,
            speakingScore: 2,
            totalReps: 4,
          ),
          Sentence(
            id: 'ru_2',
            targetText: 'Спасибо большое',
            sourceText: 'Dziękuję bardzo',
            comprehensionScore: 5,
            speakingScore: 5,
            totalReps: 6,
          ),
        ],
      );

      final jaMetrics = GlobalMetricsState.aggregate(
        collections: [jaCol, ruCol],
        metrics: const UserMetrics(),
        activeLanguageCode: 'ja',
      );
      final ruMetrics = GlobalMetricsState.aggregate(
        collections: [jaCol, ruCol],
        metrics: const UserMetrics(),
        activeLanguageCode: 'ru',
      );

      expect(jaMetrics.totalReps, 10);
      expect(jaMetrics.masteredComprehensionCount, 1);
      expect(jaMetrics.masteredSpeakingCount, 1);

      expect(ruMetrics.totalReps, 10);
      expect(ruMetrics.masteredComprehensionCount, 2);
      expect(ruMetrics.masteredSpeakingCount, 1);
    });

    test('UserMetrics isolates daily notes per language with legacy fallback', () {
      const legacy = UserMetrics(
        dailyNotes: {'2026-12-10': 'Stara notatka japońska'},
        dailyDayRatings: {'2026-12-10': 4},
      );

      // Legacy fallback matches inferred language 'ja', does NOT leak to 'ru'
      expect(
        legacy.noteForDay('2026-12-10', 'ja', inferredDayLanguage: 'ja'),
        'Stara notatka japońska',
      );
      expect(
        legacy.noteForDay('2026-12-10', 'ru', inferredDayLanguage: 'ja'),
        '',
      );
      expect(
        legacy.ratingForDay('2026-12-10', 'ja', inferredDayLanguage: 'ja'),
        4,
      );
      expect(
        legacy.ratingForDay('2026-12-10', 'ru', inferredDayLanguage: 'ja'),
        0,
      );

      // Per-language notes never overwrite each other
      final separated = UserMetrics(
        dailyNotesByLanguage: const {
          'ja:2026-12-19': 'Notatka JA',
          'ru:2026-12-19': 'Notatka RU',
        },
        dailyDayRatingsByLanguage: const {
          'ja:2026-12-19': 5,
          'ru:2026-12-19': 3,
        },
        dailySentenceEntries: {
          '2026-12-19': [
            DailySentenceEntry(
              sentenceId: 's1',
              targetText: 'こんにちは',
              sourceText: 'Cześć',
              timestamp: DateTime(2026, 12, 19),
              languageCode: 'ja',
            ),
          ],
        },
      );

      expect(separated.noteForDay('2026-12-19', 'ja'), 'Notatka JA');
      expect(separated.noteForDay('2026-12-19', 'ru'), 'Notatka RU');
      expect(separated.ratingForDay('2026-12-19', 'ja'), 5);
      expect(separated.ratingForDay('2026-12-19', 'ru'), 3);
    });

    test('AiCoachContextBuilder isolates logs, collections, and idol per language', () {
      final now = DateTime.utc(2026, 12, 19, 10, 0);
      final jaCol = SentenceCollection(
        id: 'col_ja',
        title: 'JA Island',
        cefrLevel: 'A1',
        isCustomIsland: true,
        tags: const [],
        targetLanguage: 'ja',
        sentences: const [
          Sentence(
            id: 'ja_s1',
            targetText: 'ありがとう',
            sourceText: 'Dziękuję',
            comprehensionScore: 2,
            speakingScore: 1,
          ),
        ],
      );
      final ruCol = SentenceCollection(
        id: 'col_ru',
        title: 'RU Island',
        cefrLevel: 'A1',
        isCustomIsland: true,
        tags: const [],
        targetLanguage: 'ru',
        sentences: const [
          Sentence(
            id: 'ru_s1',
            targetText: 'Спасибо',
            sourceText: 'Dziękuję',
            comprehensionScore: 2,
            speakingScore: 1,
          ),
        ],
      );
      final jaLog = CompletedSessionLog(
        sessionId: 'sess_ja',
        startedAt: now.subtract(const Duration(hours: 2)),
        endedAt: now.subtract(const Duration(hours: 1)),
        durationSeconds: 3600,
        collectionIds: const ['col_ja'],
        modesUsed: const ['shadowing'],
        languageCode: 'ja',
      );
      final ruLogLegacy = CompletedSessionLog(
        sessionId: 'sess_ru_legacy',
        startedAt: now.subtract(const Duration(hours: 3)),
        endedAt: now.subtract(const Duration(hours: 2)),
        durationSeconds: 3600,
        collectionIds: const ['col_ru'],
        modesUsed: const ['recall'],
      );
      final ruIdol = AccentIdol(
        id: 'idol_ru',
        name: 'Ivan',
        languageCode: 'ru',
        createdAt: now,
        isActiveForLanguage: true,
      );

      final ctxRu = AiCoachContextBuilder.buildContext(
        logs: [jaLog, ruLogLegacy],
        collections: [jaCol, ruCol],
        activeIdol: ruIdol,
        activeLanguageCode: 'ru',
        now: now,
      );

      expect(ctxRu['activeLanguage'], 'ru');
      final sessions = ctxRu['recentSessions'] as List;
      expect(sessions.length, 1);
      expect((sessions.first as Map)['sessionId'], 'sess_ru_legacy');

      final colSummaries = ctxRu['collectionsSummary'] as List;
      expect(colSummaries.length, 1);
      expect((colSummaries.first as Map)['collectionId'], 'col_ru');
      expect((ctxRu['activeIdol'] as Map)['id'], 'idol_ru');
    });
  });

  group('Phase 6: Immediate RatingHistoryRepository & SentenceHistorySheet', () {
    test(
      'PracticeSessionNotifier.rateSentence persists 5★ -> 2★ immediately without finalizeSessionLog (including focused session)',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('rating_hist_');
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final ratingRepo = RatingHistoryRepository(
          docsDirProvider: () async => tempDir,
        );
        const sentence = Sentence(
          id: 's_focus_1',
          targetText: 'それは本当ですか？',
          sourceText: 'Czy to prawda?',
          comprehensionScore: 5,
          speakingScore: 5,
          totalReps: 12,
        );
        final ownerCol = SentenceCollection(
          id: 'col_owner_ja',
          title: 'Owner JA',
          cefrLevel: 'A1',
          isCustomIsland: true,
          tags: const [],
          targetLanguage: 'ja',
          sentences: const [sentence],
        );

        final container = ProviderContainer(
          overrides: [
            ratingHistoryRepositoryProvider.overrideWithValue(ratingRepo),
            collectionRepositoryProvider.overrideWithValue(
              _InMemoryCollectionRepository([ownerCol]),
            ),
            userMetricsRepositoryProvider
                .overrideWithValue(_InMemoryMetricsRepository()),
            audioPlaybackServiceProvider
                .overrideWithValue(_NoopAudioPlaybackService()),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(practiceSessionProvider.notifier);
        notifier.startSession(
          ownerCol,
          preset: const SessionPreset(mode: PracticeMode.recall),
          focusSentenceIds: const ['s_focus_1'],
          sentenceOwnerCollectionIds: const {'s_focus_1': 'col_owner_ja'},
        );

        await notifier.rateSentence(sentence, 2);

        // Bez wywoływania finalizeSessionLog(): zdarzenie jest już na dysku!
        final events = await ratingRepo.getEventsForSentence(
          's_focus_1',
          collectionId: 'col_owner_ja',
        );
        expect(events.length, 1);
        expect(events.first.previousStars, 5);
        expect(events.first.newStars, 2);
        expect(events.first.isRegression, isTrue);
        expect(events.first.isMasteryLoss, isTrue);
        expect(events.first.languageCode, 'ja');
      },
    );

    testWidgets(
      'SentenceHistorySheet shows totalReps, 5★ -> 2★ regression, and empty state',
      (tester) async {
        final ratingRepo = _InMemoryRatingHistoryRepository();
        await ratingRepo.recordEvent(
          RatingChangeEvent(
            timestamp: DateTime.utc(2026, 12, 19, 9, 30),
            collectionId: 'col_ja',
            sentenceId: 's_1',
            sentenceTargetText: 'おはよう',
            mode: 'recall',
            previousStars: 5,
            newStars: 2,
            languageCode: 'ja',
          ),
        );

        const sentenceWithHistory = Sentence(
          id: 's_1',
          targetText: 'おはよう',
          sourceText: 'Dzień dobry',
          comprehensionScore: 5,
          speakingScore: 2,
          totalReps: 14,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ratingHistoryRepositoryProvider.overrideWithValue(ratingRepo),
            ],
            child: MaterialApp(
              theme: AppTheme.japaneseDarkTheme,
              home: const Scaffold(
                body: SentenceHistorySheet(
                  sentence: sentenceWithHistory,
                  collectionId: 'col_ja',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('14'), findsOneWidget);
        expect(find.text('5★ → 2★'), findsOneWidget);
        expect(find.text('-3 · Regresja'), findsOneWidget);
        expect(find.text('Utrata 5★'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Empty state for sentence without history
        const emptySentence = Sentence(
          id: 's_empty',
          targetText: 'さようなら',
          sourceText: 'Do widzenia',
          totalReps: 0,
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ratingHistoryRepositoryProvider.overrideWithValue(ratingRepo),
            ],
            child: MaterialApp(
              theme: AppTheme.japaneseDarkTheme,
              home: const Scaffold(
                body: SentenceHistorySheet(
                  sentence: emptySentence,
                  collectionId: 'col_ja',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Brak zapisanych zmian oceny dla tej fiszki'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
