import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/daily_schedule_slot.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/collections/presentation/collections_screen.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';
import 'package:language_islands_app/features/daily_plan/providers/daily_plan_controller.dart';
import 'package:language_islands_app/features/info/presentation/screens/study_plans_screen.dart';
import 'package:language_islands_app/features/info/providers/schedule_notifier.dart';
import 'package:language_islands_app/features/metrics/domain/level_calculator.dart';
import 'package:language_islands_app/features/metrics/providers/metrics_controller.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';
import 'package:language_islands_app/features/settings/providers/app_settings_controller.dart';

class _FakeAppSettingsController extends AppSettingsController {
  _FakeAppSettingsController(this._settings);
  final AppSettings _settings;

  @override
  Future<AppSettings> build() async => _settings;
}

class _FakeCollectionsController extends CollectionsController {
  _FakeCollectionsController(this._collections);
  final List<SentenceCollection> _collections;

  @override
  Future<List<SentenceCollection>> build() async => _collections;
}

class _FakeDefaultTargetLanguageController
    extends DefaultTargetLanguageController {
  _FakeDefaultTargetLanguageController(this._lang);
  final String _lang;

  @override
  Future<String> build() async => _lang;
}

class _FakeScheduleNotifier extends DailyScheduleNotifier {
  @override
  Future<List<DailyScheduleSlot>> build() async =>
      DailyScheduleSlot.defaultCoreSlots;
}

class _FakeMetricsController extends MetricsController {
  static const _zeroProgress = LevelProgress(
    currentLevel: 'A1',
    nextLevel: 'A2',
    progress: 0.0,
    masteredCount: 0,
    nextLevelTarget: 10,
  );

  @override
  Future<GlobalMetricsState> build() async => const GlobalMetricsState(
        totalReps: 6,
        practicedSentencesCount: 1,
        masteredComprehensionCount: 0,
        masteredSpeakingCount: 0,
        activeWordsCount: 3,
        todayReps: 0,
        todaySeconds: 0,
        todayPracticedCount: 0,
        todayMasteredSpeakingCount: 0,
        comprehensionProgress: _zeroProgress,
        speakingProgress: _zeroProgress,
        activeLanguageCode: 'ru',
      );
}

class _FakeRoadmapStateController extends RoadmapStateController {
  @override
  Future<LanguageRoadmapState> build() async =>
      LanguageRoadmapState.initial('ru', nowUtc: DateTime.utc(2026, 7, 10, 8));

  @override
  Future<void> toggleChecklistItem(String itemId) async {
    final current = state.valueOrNull;
    if (current == null) return;
    final next = Set<String>.from(current.completedChecklistItemIds);
    if (next.contains(itemId)) {
      next.remove(itemId);
    } else {
      next.add(itemId);
    }
    state = AsyncData(current.copyWith(completedChecklistItemIds: next));
  }

  @override
  Future<void> advanceToNextStage() async {
    final current = state.valueOrNull;
    if (current == null || !current.canAdvanceStage) return;
    state = AsyncData(current.copyWith(currentStage: current.currentStage + 1));
  }
}

class _FakeDailyPlanController extends DailyPlanController {
  final List<PlanFeedbackAction> recordedActions = [];

  @override
  Future<DailyPlanViewState> build() async => const DailyPlanViewState(
        result: DailyPlanResult(
          primary: DailyRecommendation(
            suggestionId: 'sug_primary',
            ruleId: 'active_recall_priority',
            title: 'Active Recall Sprint (1 zdanie)',
            rationale: 'Krótka powtórka w trybie Active Recall.',
            dataBasis: '1 oporne <4★ · twarde logi (brak samooceny z ostatnich 24 h)',
            preset: SessionPreset(mode: PracticeMode.recall, repsPerSentence: 2),
            focusSentenceIds: ['s1'],
            sentenceOwnerCollectionIds: {'s1': 'col_ru'},
            collectionId: 'col_ru',
            targetLanguage: 'ru',
          ),
          alternative: DailyRecommendation(
            suggestionId: 'sug_alt',
            ruleId: 'alt_light_shadowing',
            title: 'Alternatywa: Lżejszy Shadowing (1 zdanie)',
            rationale: 'Ten sam zestaw w trybie bezwysiłkowego Shadowingu.',
            dataBasis: 'Alternatywa Shadowing',
            preset: SessionPreset(mode: PracticeMode.shadowing, repsPerSentence: 2),
            focusSentenceIds: ['s1'],
            sentenceOwnerCollectionIds: {'s1': 'col_ru'},
            collectionId: 'col_ru',
            targetLanguage: 'ru',
          ),
          activeSlotId: 'core_midday',
          slotWindowLabel: 'Przerwa w ciągu dnia (13:00 - 13:20)',
        ),
      );

  @override
  Future<void> swap() async {
    final current = state.valueOrNull;
    if (current == null) return;
    recordedActions.add(PlanFeedbackAction.swapped);
    state = AsyncData(
      current.copyWith(showingAlternative: !current.showingAlternative),
    );
  }

  @override
  Future<void> dismissForCurrentSlot() async {
    final current = state.valueOrNull;
    if (current == null) return;
    recordedActions.add(PlanFeedbackAction.dismissed);
    state = AsyncData(current.copyWith(dismissedSlotKey: 'ru::core_midday'));
  }

  @override
  void restoreForCurrentSlot() {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(current.copyWith(clearDismissedSlotKey: true));
  }
}

void main() {
  const sampleCollection = SentenceCollection(
    id: 'col_ru',
    title: 'Wyspa RU',
    cefrLevel: 'A2',
    tags: ['test'],
    isCustomIsland: true,
    targetLanguage: 'ru',
    translationLanguage: 'pl',
    sentences: [
      Sentence(
        id: 's1',
        targetText: 'Привет, как дела?',
        sourceText: 'Cześć, jak się masz?',
        comprehensionScore: 4,
        speakingScore: 3,
        totalReps: 6,
      ),
    ],
  );

  List<Override> buildOverrides({
    required bool enableDailyPlan,
    _FakeDailyPlanController? dailyPlanFake,
  }) {
    return [
      appSettingsProvider.overrideWith(
        () => _FakeAppSettingsController(
          AppSettings(enableDailyPlan: enableDailyPlan),
        ),
      ),
      collectionsControllerProvider.overrideWith(
        () => _FakeCollectionsController([sampleCollection]),
      ),
      defaultTargetLanguageProvider.overrideWith(
        () => _FakeDefaultTargetLanguageController('ru'),
      ),
      dailyScheduleProvider.overrideWith(_FakeScheduleNotifier.new),
      metricsControllerProvider.overrideWith(_FakeMetricsController.new),
      roadmapStateProvider.overrideWith(_FakeRoadmapStateController.new),
      dailyPlanProvider.overrideWith(
        () => dailyPlanFake ?? _FakeDailyPlanController(),
      ),
    ];
  }

  testWidgets('NowRecommendationCard is hidden when enableDailyPlan == false', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: buildOverrides(enableDailyPlan: false),
        child: MaterialApp(
          theme: AppTheme.japaneseDarkTheme,
          home: const CollectionsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('now_recommendation_card')), findsNothing);
  });

  testWidgets('NowRecommendationCard is visible and supports Swap, Dismiss, and Restore when enableDailyPlan == true', (tester) async {
    final fakePlan = _FakeDailyPlanController();
    await tester.pumpWidget(
      ProviderScope(
        overrides: buildOverrides(
          enableDailyPlan: true,
          dailyPlanFake: fakePlan,
        ),
        child: MaterialApp(
          theme: AppTheme.japaneseDarkTheme,
          home: const CollectionsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('now_recommendation_card')), findsOneWidget);
    expect(find.text('NA TERAZ'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('now_card_swap_button')));
    await tester.pumpAndSettle();
    expect(find.text('NA TERAZ · ALTERNATYWA'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('now_card_dismiss_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('now_card_dismissed_bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('now_recommendation_card')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('now_card_restore_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('now_recommendation_card')), findsOneWidget);

    expect(
      fakePlan.recordedActions,
      [PlanFeedbackAction.swapped, PlanFeedbackAction.dismissed],
    );
  });

  testWidgets('RoadmapStagesSection is hidden when enableDailyPlan == false', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: buildOverrides(enableDailyPlan: false),
        child: MaterialApp(
          theme: AppTheme.japaneseDarkTheme,
          home: const StudyPlansScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('roadmap_stages_section')), findsNothing);
  });

  testWidgets('RoadmapStagesSection is visible and advances stage when enableDailyPlan == true', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: buildOverrides(enableDailyPlan: true),
        child: MaterialApp(
          theme: AppTheme.japaneseDarkTheme,
          home: const StudyPlansScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('roadmap_stages_section')), findsOneWidget);
    expect(find.textContaining('Etap 1/12'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('roadmap_advance_stage_button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Etap 2/12'), findsOneWidget);
  });
}
