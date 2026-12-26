import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_context.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_rule.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';

/// Reguła startowa (Cold Start):
/// - brak kolekcji / zdań w aktywnym języku → wskazanie importu wyspy JSON,
/// - kolekcje istnieją, ale `totalReps == 0` → 10-min runda wprowadzająca
///   Shadowing na pierwszych 10 zdaniach (`0.9x`, `Reps 4x`, tłumaczenie widoczne).
class ColdStartRule extends DailyPlanRule {
  const ColdStartRule();

  @override
  String get id => 'cold_start';

  @override
  int get priority => 100;

  @override
  DailyRecommendation? evaluate(DailyPlanContext ctx) {
    if (ctx.allOwnedSentences.isEmpty) {
      return DailyRecommendation(
        suggestionId: ctx.buildSuggestionId(id),
        ruleId: id,
        title: 'Dodaj pierwszą Wyspę Językową',
        rationale:
            'Brak zdań w aktywnym języku (${ctx.activeLanguage.toUpperCase()}) — zaimportuj plik JSON, aby rozpocząć sesję.',
        dataBasis:
            '0 kolekcji w języku ${ctx.activeLanguage.toUpperCase()}${ctx.dataBasisSuffix()}',
        preset: const SessionPreset(
          mode: PracticeMode.shadowing,
          playbackSpeed: 0.9,
          repsPerSentence: 4,
        ),
        focusSentenceIds: const [],
        sentenceOwnerCollectionIds: const {},
        collectionId: null,
        targetLanguage: ctx.activeLanguage,
        isMorningLock: ctx.isMorningWindow,
        requiresImport: true,
      );
    }

    if (ctx.totalCumulativeReps > 0) {
      return null;
    }

    final batch = ctx.allOwnedSentences.take(ctx.config.weakLoopBatchLimit);
    final packed = ctx.packTargets(batch);

    return DailyRecommendation(
      suggestionId: ctx.buildSuggestionId(id),
      ruleId: id,
      title: 'Runda wprowadzająca (Shadowing 0.9x)',
      rationale:
          'Pierwszy kontakt z materiałem: 10 zdań w zwolnionym tempie 0.9x (Reps 4x) z widocznym tłumaczeniem.',
      dataBasis:
          '0 powtórzeń w języku ${ctx.activeLanguage.toUpperCase()} · ${packed.focusIds.length} zdań startowych${ctx.dataBasisSuffix()}',
      preset: const SessionPreset(
        mode: PracticeMode.shadowing,
        playbackSpeed: 0.9,
        repsPerSentence: 4,
        pauseBetweenRepsMs: 1500,
      ),
      focusSentenceIds: packed.focusIds,
      sentenceOwnerCollectionIds: packed.ownerMap,
      collectionId: packed.singleCollectionId,
      targetLanguage: ctx.activeLanguage,
      isMorningLock: ctx.isMorningWindow,
    );
  }
}
