import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_context.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_rule.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';

/// Reguła Trybu Konsolidacji (Warstwa 3 + twarde regresje po migracji):
/// uruchamia się, gdy:
/// - w ostatnich 24 h użytkownik zgłosił niski poziom energii (`energyLevel <= 2`), ALBO
/// - w ostatniej sesji po `migratedAtUtc` wystąpiły `>= 3` regresje `isMasteryLoss` (`5★ → <4★`).
///
/// Proponuje `0` nowych zdań: naprawę słabych punktów + lżejszy Shadowing.
class ConsolidationModeRule extends DailyPlanRule {
  const ConsolidationModeRule();

  static const int minMasteryLossesThreshold = 3;

  @override
  String get id => 'consolidation_mode';

  @override
  int get priority => 80;

  @override
  DailyRecommendation? evaluate(DailyPlanContext ctx) {
    if (ctx.allOwnedSentences.isEmpty) return null;

    final selfAssessment = ctx.latestSelfAssessmentWithin24h;
    final lowEnergy =
        selfAssessment != null && selfAssessment.energyLevel <= 2;

    final latestSession = ctx.postMigrationSessionLogs.isNotEmpty
        ? ctx.postMigrationSessionLogs.first
        : null;
    final latestSessionMasteryLosses = latestSession == null
        ? 0
        : latestSession.ratingEvents.where((e) {
            final afterMigration = ctx.migratedAtUtc == null ||
                !e.timestamp.toUtc().isBefore(ctx.migratedAtUtc!.toUtc());
            return afterMigration && e.isMasteryLoss;
          }).length;

    final highMasteryLoss =
        latestSessionMasteryLosses >= minMasteryLossesThreshold;

    if (!lowEnergy && !highMasteryLoss) {
      return null;
    }

    // Wyłącznie znany/słaby materiał (<4★ lub najniższe R), 0 nowych zdań.
    final weakKnown = ctx.allOwnedSentences.where((item) {
      final s = item.sentence;
      final known = s.totalReps > 0 ||
          s.comprehensionScore > 0 ||
          s.speakingScore > 0;
      if (!known) return false;
      return s.speakingScore < 4 || s.comprehensionScore < 4;
    }).toList();

    final pool = weakKnown.isNotEmpty
        ? weakKnown
        : ctx.allOwnedSentences
            .where((item) => item.sentence.totalReps > 0)
            .toList();
    final effectivePool = pool.isNotEmpty ? pool : ctx.allOwnedSentences;

    effectivePool.sort((a, b) {
      final rA = ctx.retrievabilityFor(a) ?? 1.0;
      final rB = ctx.retrievabilityFor(b) ?? 1.0;
      final byR = rA.compareTo(rB);
      if (byR != 0) return byR;
      return a.sentence.speakingScore.compareTo(b.sentence.speakingScore);
    });

    final batch =
        effectivePool.take(ctx.config.weakLoopBatchLimit).toList();
    final packed = ctx.packTargets(batch);

    final reasons = <String>[
      if (lowEnergy) 'energia ${selfAssessment.energyLevel}/5 (ostatnie 24 h)',
      if (highMasteryLoss)
        '$latestSessionMasteryLosses utrat 5★ w ostatniej sesji',
    ];

    return DailyRecommendation(
      suggestionId: ctx.buildSuggestionId(id),
      ruleId: id,
      title: 'Tryb Konsolidacji (Lekki Shadowing · 0 nowych)',
      rationale:
          'Obniżone obciążenie poznawcze: utrwalenie ${packed.focusIds.length} słabszych zdań bez dokładania nowego materiału.',
      dataBasis: '${reasons.join(' · ')} · 0 nowych zdań',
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
