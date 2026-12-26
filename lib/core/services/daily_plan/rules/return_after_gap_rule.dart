import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_context.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_rule.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';

/// Reguła powrotu po przerwie (`ReturnAfterGapRule`, inspirowana HLR / spacing effect):
/// gdy przerwa w aktywnym języku wynosi `>= returnAfterGapDays` (domyślnie 3 dni),
/// proponuje bezpresyjną Sesję Rozruchową (`0` nowych zdań, krótki Shadowing
/// osłuchanej bazy lub lekki Recall poza oknem porannym na kartach o najniższym R / 3–4★).
class ReturnAfterGapRule extends DailyPlanRule {
  const ReturnAfterGapRule();

  @override
  String get id => 'return_after_gap';

  @override
  int get priority => 90;

  @override
  DailyRecommendation? evaluate(DailyPlanContext ctx) {
    final gapDays = ctx.daysSinceLastActivity;
    if (gapDays == null || gapDays < ctx.config.returnAfterGapDays) {
      return null;
    }

    // Wyłącznie znany/osłuchany materiał (0 nowych zdań): totalReps > 0 lub ocenione.
    final familiar = ctx.allOwnedSentences
        .where(
          (item) =>
              item.sentence.totalReps > 0 ||
              item.sentence.comprehensionScore > 0 ||
              item.sentence.speakingScore > 0,
        )
        .toList();

    final pool = familiar.isNotEmpty ? familiar : ctx.allOwnedSentences;

    // Sortuj wg najniższej retencji R (jeśli dostępna), a potem po strefie 3–4★ / liczbie powtórek.
    pool.sort((a, b) {
      final rA = ctx.retrievabilityFor(a) ?? 1.0;
      final rB = ctx.retrievabilityFor(b) ?? 1.0;
      final byR = rA.compareTo(rB);
      if (byR != 0) return byR;

      final midZoneA =
          (a.sentence.speakingScore >= 3 && a.sentence.speakingScore <= 4)
              ? 0
              : 1;
      final midZoneB =
          (b.sentence.speakingScore >= 3 && b.sentence.speakingScore <= 4)
              ? 0
              : 1;
      final byZone = midZoneA.compareTo(midZoneB);
      if (byZone != 0) return byZone;

      return b.sentence.totalReps.compareTo(a.sentence.totalReps);
    });

    final batch = pool.take(ctx.config.weakLoopBatchLimit).toList();
    final packed = ctx.packTargets(batch);

    // Rano zawsze Shadowing (twardy zakaz Active Recall rano);
    // po przerwie domyślnie krótki Shadowing rozruchowy (0 nowych zdań).
    return DailyRecommendation(
      suggestionId: ctx.buildSuggestionId(id),
      ruleId: id,
      title: 'Sesja Rozruchowa po przerwie (Shadowing)',
      rationale:
          'Spokojny powrót bez nowego materiału: ${packed.focusIds.length} znanych zdań w trybie Shadowing dla odświeżenia śladu pamięciowego.',
      dataBasis:
          'Przerwa $gapDays dni w języku ${ctx.activeLanguage.toUpperCase()} · 0 nowych zdań${ctx.dataBasisSuffix()}',
      preset: const SessionPreset(
        mode: PracticeMode.shadowing,
        playbackSpeed: 0.95,
        repsPerSentence: 2,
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
