import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/daily_plan_override.dart';
import 'package:language_islands_app/core/models/daily_schedule_slot.dart';
import 'package:language_islands_app/core/models/fsrs_card_record.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/session_telemetry.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_context.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_launcher.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';
import 'package:language_islands_app/features/info/providers/schedule_notifier.dart';
import 'package:language_islands_app/features/metrics/providers/metrics_controller.dart';

/// Stan karty „Na teraz” w UI (wybór primary/alternative oraz zwinięcie na bieżący slot).
class DailyPlanViewState {
  const DailyPlanViewState({
    required this.result,
    this.showingAlternative = false,
    this.dismissedSlotKey,
  });

  final DailyPlanResult result;
  final bool showingAlternative;
  final String? dismissedSlotKey;

  DailyRecommendation get activeRecommendation =>
      showingAlternative ? result.alternative : result.primary;

  bool get isDismissedForCurrentSlot =>
      dismissedSlotKey == _slotKey(result.primary.targetLanguage, result.activeSlotId);

  DailyPlanViewState copyWith({
    DailyPlanResult? result,
    bool? showingAlternative,
    String? dismissedSlotKey,
    bool clearDismissedSlotKey = false,
  }) {
    return DailyPlanViewState(
      result: result ?? this.result,
      showingAlternative: showingAlternative ?? this.showingAlternative,
      dismissedSlotKey: clearDismissedSlotKey
          ? null
          : (dismissedSlotKey ?? this.dismissedSlotKey),
    );
  }

  static String _slotKey(String languageCode, String slotId) =>
      '${languageCode.trim().toLowerCase()}::$slotId';
}

final roadmapStateProvider =
    AsyncNotifierProvider<RoadmapStateController, LanguageRoadmapState>(
  RoadmapStateController.new,
);

class RoadmapStateController extends AsyncNotifier<LanguageRoadmapState> {
  @override
  Future<LanguageRoadmapState> build() async {
    final rawLang = ref.watch(defaultTargetLanguageProvider).valueOrNull ??
        ref
            .read(languageSettingsRepositoryProvider)
            .currentDefaultTargetLanguage;
    final activeLang = _normLang(rawLang);
    // Reaguj na odświeżenie metryk/kolekcji
    ref.watch(collectionsControllerProvider);

    final repo = ref.read(roadmapStateRepositoryProvider);
    var roadmap = await repo.loadForLanguage(activeLang);

    // Zsynchronizuj aktywne dni z logów sesji w aktywnym języku (bez zapisywania pustych).
    try {
      final collections =
          ref.read(collectionsControllerProvider).valueOrNull ?? const [];
      final langColIds = {
        for (final c in collections)
          if (_normLang(c.effectiveTargetLanguage) == activeLang) c.id,
      };
      final logs = await ref.read(sessionLogRepositoryProvider).loadLogs();
      final derivedDates = <String>{};
      for (final log in logs) {
        final matchesLang = (log.languageCode != null &&
                log.languageCode!.trim().isNotEmpty)
            ? _normLang(log.languageCode!) == activeLang
            : log.collectionIds.any(langColIds.contains);
        if (matchesLang) {
          derivedDates.add(
            LanguageRoadmapState.formatLocalDateKey(log.endedAt.toLocal()),
          );
        }
      }
      if (derivedDates.isNotEmpty) {
        roadmap = await repo.recordActiveDates(
          languageCode: activeLang,
          dateKeys: derivedDates,
        );
      }
    } catch (_) {
      // Brak pliku logów w środowisku testowym — zostawiamy obecny stan.
    }

    return roadmap;
  }

  Future<void> toggleChecklistItem(String itemId) async {
    final current = state.valueOrNull;
    if (current == null) return;
    final updated = await ref
        .read(roadmapStateRepositoryProvider)
        .toggleChecklistItem(
          languageCode: current.languageCode,
          itemId: itemId,
        );
    state = AsyncData(updated);
  }

  Future<void> advanceToNextStage() async {
    final current = state.valueOrNull;
    if (current == null || !current.canAdvanceStage) return;
    final updated = await ref
        .read(roadmapStateRepositoryProvider)
        .advanceStage(languageCode: current.languageCode);
    state = AsyncData(updated);
  }

  static String _normLang(String code) {
    final trimmed = code.trim().toLowerCase();
    return trimmed.isEmpty ? 'ja' : trimmed;
  }
}

final dailyPlanProvider =
    AsyncNotifierProvider<DailyPlanController, DailyPlanViewState>(
  DailyPlanController.new,
);

class DailyPlanController extends AsyncNotifier<DailyPlanViewState> {
  String? _dismissedSlotKey;
  bool _showingAlternative = false;

  @override
  Future<DailyPlanViewState> build() async {
    final rawLang = ref.watch(defaultTargetLanguageProvider).valueOrNull ??
        ref
            .read(languageSettingsRepositoryProvider)
            .currentDefaultTargetLanguage;
    final activeLang = _normLang(rawLang);

    final collections =
        ref.watch(collectionsControllerProvider).valueOrNull ??
            const <SentenceCollection>[];
    final scheduleSlots = ref.watch(dailyScheduleProvider).valueOrNull ??
        DailyScheduleSlot.defaultCoreSlots;
    // Reaguj na odświeżenie metryk po zakończonej sesji.
    ref.watch(metricsControllerProvider);
    final roadmap = ref.watch(roadmapStateProvider).valueOrNull;

    List<CompletedSessionLog> sessionLogs = const [];
    try {
      sessionLogs = await ref.read(sessionLogRepositoryProvider).loadLogs();
    } catch (_) {}

    List<RatingChangeEvent> ratingEvents = const [];
    try {
      ratingEvents = await ref
          .read(ratingHistoryRepositoryProvider)
          .getRecentEvents(days: 90);
    } catch (_) {}

    FsrsStateSnapshot fsrsSnapshot = const FsrsStateSnapshot();
    try {
      fsrsSnapshot = await ref.read(fsrsStateRepositoryProvider).loadSnapshot();
    } catch (_) {}

    final nowLocal = DateTime.now();
    final nowUtc = nowLocal.toUtc();

    DailyPlanOverride? activeOverride;
    try {
      activeOverride = await ref
          .read(dailyPlanOverrideRepositoryProvider)
          .getActiveOverrideForDate(
            languageCode: activeLang,
            nowLocal: nowLocal,
          );
    } catch (_) {}

    final config = ref.read(learningEngineConfigProvider);
    final fsrsService = ref.read(fsrsReviewServiceProvider);
    final engine = ref.read(dailyPlanEngineProvider);

    final ctx = DailyPlanContext(
      nowLocal: nowLocal,
      nowUtc: nowUtc,
      activeLanguage: activeLang,
      collections: collections,
      scheduleSlots: scheduleSlots,
      sessionLogs: sessionLogs,
      ratingEvents: ratingEvents,
      fsrsRecords: fsrsSnapshot.cards.values.toList(),
      migratedAtUtc: fsrsSnapshot.migratedAtUtc,
      roadmapState: roadmap,
      activeOverrideForToday: activeOverride,
      config: config,
      fsrsReviewService: fsrsService,
    );

    final result = engine.evaluate(ctx);
    return DailyPlanViewState(
      result: result,
      showingAlternative: _showingAlternative,
      dismissedSlotKey: _dismissedSlotKey,
    );
  }

  /// Usuwa aktywne nadpisanie planu dla bieżącego języka i odświeża plan zero-tokenów.
  Future<void> clearActiveOverride() async {
    final rawLang = ref.read(defaultTargetLanguageProvider).valueOrNull ??
        ref
            .read(languageSettingsRepositoryProvider)
            .currentDefaultTargetLanguage;
    final activeLang = _normLang(rawLang);
    try {
      await ref.read(dailyPlanOverrideRepositoryProvider).clearOverride(activeLang);
    } catch (_) {}
    _showingAlternative = false;
    ref.invalidateSelf();
  }

  /// Zapisuje akceptację i rozwiązuje `CoachLaunchTarget` pod Smart Session Launcher.
  Future<CoachLaunchTarget?> acceptAndResolveLaunchTarget(
    DailyRecommendation recommendation,
  ) async {
    try {
      await ref.read(planFeedbackRepositoryProvider).recordEvent(
            PlanFeedbackEvent(
              suggestionId: recommendation.suggestionId,
              ruleId: recommendation.ruleId,
              languageCode: recommendation.targetLanguage,
              dataBasis: recommendation.dataBasis,
              timestampUtc: DateTime.now().toUtc(),
              action: PlanFeedbackAction.accepted,
            ),
          );
    } catch (_) {}

    if (recommendation.requiresImport) return null;

    final collections =
        ref.read(collectionsControllerProvider).valueOrNull ?? const [];
    return DailyPlanLauncher.resolveFromRecommendation(
      recommendation,
      collections,
    );
  }

  /// Przełącza kartę między propozycją główną a alternatywą i loguje `swapped`.
  Future<void> swap() async {
    final current = state.valueOrNull;
    if (current == null) return;

    final nextShowingAlt = !current.showingAlternative;
    _showingAlternative = nextShowingAlt;
    final fromRec = current.activeRecommendation;
    final toRec =
        nextShowingAlt ? current.result.alternative : current.result.primary;

    state = AsyncData(current.copyWith(showingAlternative: nextShowingAlt));

    try {
      await ref.read(planFeedbackRepositoryProvider).recordEvent(
            PlanFeedbackEvent(
              suggestionId: fromRec.suggestionId,
              ruleId: fromRec.ruleId,
              languageCode: fromRec.targetLanguage,
              dataBasis: fromRec.dataBasis,
              timestampUtc: DateTime.now().toUtc(),
              action: PlanFeedbackAction.swapped,
              chosenAlternative: toRec.ruleId,
            ),
          );
    } catch (_) {}
  }

  /// Zwija kartę na bieżący slot (z możliwością przywrócenia) i loguje `dismissed`.
  Future<void> dismissForCurrentSlot() async {
    final current = state.valueOrNull;
    if (current == null) return;

    final activeRec = current.activeRecommendation;
    final slotKey = DailyPlanViewState._slotKey(
      activeRec.targetLanguage,
      current.result.activeSlotId,
    );
    _dismissedSlotKey = slotKey;
    state = AsyncData(current.copyWith(dismissedSlotKey: slotKey));

    try {
      await ref.read(planFeedbackRepositoryProvider).recordEvent(
            PlanFeedbackEvent(
              suggestionId: activeRec.suggestionId,
              ruleId: activeRec.ruleId,
              languageCode: activeRec.targetLanguage,
              dataBasis: activeRec.dataBasis,
              timestampUtc: DateTime.now().toUtc(),
              action: PlanFeedbackAction.dismissed,
            ),
          );
    } catch (_) {}
  }

  /// Przywraca zwiniętą kartę „Na teraz”.
  void restoreForCurrentSlot() {
    final current = state.valueOrNull;
    if (current == null) return;
    _dismissedSlotKey = null;
    state = AsyncData(current.copyWith(clearDismissedSlotKey: true));
  }

  static String _normLang(String code) {
    final trimmed = code.trim().toLowerCase();
    return trimmed.isEmpty ? 'ja' : trimmed;
  }
}
