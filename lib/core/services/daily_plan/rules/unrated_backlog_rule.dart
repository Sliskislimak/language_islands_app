import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_context.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_rule.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';

/// Reguła „niemych powtórzeń” (`UnratedBacklogRule`):
/// wykrywa zdania osłuchane wielokrotnie (`totalReps >= unratedBacklogMinReps`, domyślnie 15),
/// które nadal nie mają żadnej oceny gwiazdkowej (`comprehensionScore == 0 && speakingScore == 0`),
/// i proponuje szybką 5-min rundę kalibracyjną (Shadowing, `Reps 1x`, `1.0x`).
class UnratedBacklogRule extends DailyPlanRule {
  const UnratedBacklogRule();

  @override
  String get id => 'unrated_backlog';

  @override
  int get priority => 70;

  @override
  DailyRecommendation? evaluate(DailyPlanContext ctx) {
    final unrated = ctx.allOwnedSentences.where((item) {
      final s = item.sentence;
      return s.totalReps >= ctx.config.unratedBacklogMinReps &&
          s.comprehensionScore == 0 &&
          s.speakingScore == 0;
    }).toList();

    if (unrated.isEmpty) return null;

    unrated.sort(
      (a, b) => b.sentence.totalReps.compareTo(a.sentence.totalReps),
    );
    final batch = unrated.take(ctx.config.weakLoopBatchLimit).toList();
    final packed = ctx.packTargets(batch);

    return DailyRecommendation(
      suggestionId: ctx.buildSuggestionId(id),
      ruleId: id,
      title: 'Runda kalibracyjna (5 min · Shadowing 1x)',
      rationale:
          'Wystaw szybkie gwiazdki dla ${packed.focusIds.length} wielokrotnie powtarzanych zdań bez oceny, aby skalibrować plan.',
      dataBasis:
          '${unrated.length} zdań z >=${ctx.config.unratedBacklogMinReps} REPS i oceną 0★/0★${ctx.dataBasisSuffix()}',
      preset: const SessionPreset(
        mode: PracticeMode.shadowing,
        playbackSpeed: 1.0,
        repsPerSentence: 1,
        pauseBetweenRepsMs: 1000,
      ),
      focusSentenceIds: packed.focusIds,
      sentenceOwnerCollectionIds: packed.ownerMap,
      collectionId: packed.singleCollectionId,
      targetLanguage: ctx.activeLanguage,
      isMorningLock: ctx.isMorningWindow,
    );
  }
}
