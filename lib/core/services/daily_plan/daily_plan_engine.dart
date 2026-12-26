import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_context.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_rule.dart';
import 'package:language_islands_app/core/services/daily_plan/rules/active_recall_priority_rule.dart';
import 'package:language_islands_app/core/services/daily_plan/rules/cold_start_rule.dart';
import 'package:language_islands_app/core/services/daily_plan/rules/consolidation_mode_rule.dart';
import 'package:language_islands_app/core/services/daily_plan/rules/five_star_audit_rule.dart';
import 'package:language_islands_app/core/services/daily_plan/rules/jaw_fatigue_advisory.dart';
import 'package:language_islands_app/core/services/daily_plan/rules/morning_sleep_consolidation_rule.dart';
import 'package:language_islands_app/core/services/daily_plan/rules/return_after_gap_rule.dart';
import 'package:language_islands_app/core/services/daily_plan/rules/unrated_backlog_rule.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';

/// Czystodartowy orkiestrator reguł Adaptacyjnego Planu Dnia (Zero-Tokenów,
/// 100% offline).
///
/// Ewaluuje niezależne reguły wg priorytetu, zwraca propozycję główną (`primary`)
/// oraz bezpresyjną alternatywę (`alternative`), respektując 3-warstwową degradację
/// przy braku danych oraz opcjonalne nadpisanie na dziś (`overrideRecommendation`
/// przygotowane pod Krok C).
class DailyPlanEngine {
  DailyPlanEngine({
    List<DailyPlanRule>? rules,
    JawFatigueAdvisory? jawFatigueAdvisory,
  })  : _rules = List<DailyPlanRule>.unmodifiable(
          (rules ?? defaultRules)
            ..sort((a, b) => b.priority.compareTo(a.priority)),
        ),
        _jawFatigueAdvisory = jawFatigueAdvisory ?? const JawFatigueAdvisory();

  static List<DailyPlanRule> get defaultRules => <DailyPlanRule>[
        const ColdStartRule(),
        const ReturnAfterGapRule(),
        const MorningSleepConsolidationRule(),
        const ConsolidationModeRule(),
        const UnratedBacklogRule(),
        const FiveStarAuditRule(),
        const ActiveRecallPriorityRule(),
      ];

  final List<DailyPlanRule> _rules;
  final JawFatigueAdvisory _jawFatigueAdvisory;

  DailyPlanResult evaluate(
    DailyPlanContext ctx, {
    DailyRecommendation? overrideRecommendation,
  }) {
    final advisory = _jawFatigueAdvisory.evaluate(ctx);
    final activeSlot = ctx.activeSchedule.slot;

    DailyRecommendation? deterministicPrimary;
    for (final rule in _rules) {
      final candidate = rule.evaluate(ctx);
      if (candidate != null) {
        deterministicPrimary = advisory != null && candidate.advisoryNote == null
            ? candidate.copyWith(advisoryNote: advisory)
            : candidate;
        break;
      }
    }
    deterministicPrimary ??= _buildFallbackShadowing(ctx, advisory: advisory);

    final ctxOverride = ctx.activeOverrideForToday;
    final effectiveOverride = overrideRecommendation ??
        (ctxOverride != null && ctxOverride.isActiveForLocalDate(ctx.nowLocal)
            ? ctxOverride.recommendation.copyWith(
                dataBasis:
                    'korekta planu na dziś (AI / notatka użytkownika)',
              )
            : null);

    if (effectiveOverride != null) {
      final primaryWithAdvisory =
          advisory != null && effectiveOverride.advisoryNote == null
              ? effectiveOverride.copyWith(advisoryNote: advisory)
              : effectiveOverride;
      return DailyPlanResult(
        primary: primaryWithAdvisory,
        alternative: deterministicPrimary,
        activeSlotId: activeSlot.id,
        slotWindowLabel: '${activeSlot.title} (${activeSlot.timeWindow})',
        jawFatigueAdvisory: advisory,
      );
    }

    final alternative =
        _buildAlternative(ctx, deterministicPrimary, advisory: advisory);

    return DailyPlanResult(
      primary: deterministicPrimary,
      alternative: alternative,
      activeSlotId: activeSlot.id,
      slotWindowLabel: '${activeSlot.title} (${activeSlot.timeWindow})',
      jawFatigueAdvisory: advisory,
    );
  }

  DailyRecommendation _buildAlternative(
    DailyPlanContext ctx,
    DailyRecommendation primary, {
    String? advisory,
  }) {
    // Brak kolekcji — alternatywą również jest import.
    if (primary.requiresImport || ctx.allOwnedSentences.isEmpty) {
      return primary;
    }

    // Gdy propozycja główna to Active Recall → alternatywa to lżejszy Shadowing.
    if (primary.preset.mode == PracticeMode.recall) {
      return _buildLightShadowingAlternative(ctx, primary, advisory: advisory);
    }

    // W oknie porannym obowiązuje zakaz sugerowania Active Recall —
    // alternatywą jest spokojny osłuch (0.9x, Reps 1x) całej znanej bazy.
    if (ctx.isMorningWindow || primary.isMorningLock) {
      final familiar = ctx.allOwnedSentences
          .where((i) => i.sentence.totalReps > 0)
          .toList();
      final pool = familiar.isNotEmpty ? familiar : ctx.allOwnedSentences;
      final packed = ctx.packTargets(pool);
      return DailyRecommendation(
        suggestionId: ctx.buildSuggestionId('alt_morning_calm_shadowing'),
        ruleId: 'alt_morning_calm_shadowing',
        title: 'Alternatywa: Spokojny osłuch (0.9x · 1x)',
        rationale:
            'Lżejsza runda Shadowingu bez presji tempa — czysta ekspozycja na dźwięk.',
        dataBasis:
            'Alternatywa poranna · ${packed.focusIds.length} zdań${ctx.dataBasisSuffix()}',
        preset: const SessionPreset(
          mode: PracticeMode.shadowing,
          playbackSpeed: 0.9,
          repsPerSentence: 1,
          pauseBetweenRepsMs: 1500,
        ),
        focusSentenceIds: packed.focusIds,
        sentenceOwnerCollectionIds: packed.ownerMap,
        collectionId: packed.singleCollectionId,
        targetLanguage: ctx.activeLanguage,
        isMorningLock: true,
        advisoryNote: advisory,
      );
    }

    // Poza porankiem, gdy propozycja główna to Shadowing (np. powrót po przerwie,
    // konsolidacja, kalibracja) → alternatywa to lekki 5-zdaniowy Recall.
    final sorted = List<OwnedSentence>.from(ctx.allOwnedSentences)
      ..sort((a, b) {
        final rA = ctx.retrievabilityFor(a) ?? 1.0;
        final rB = ctx.retrievabilityFor(b) ?? 1.0;
        final byR = rA.compareTo(rB);
        if (byR != 0) return byR;
        return a.sentence.speakingScore.compareTo(b.sentence.speakingScore);
      });
    final miniBatch = sorted.take(5).toList();
    final packed = ctx.packTargets(miniBatch);

    return DailyRecommendation(
      suggestionId: ctx.buildSuggestionId('alt_light_recall'),
      ruleId: 'alt_light_recall',
      title: 'Alternatywa: Lekki Recall (${packed.focusIds.length} zdań)',
      rationale:
          'Krótki test aktywnego przywoływania na ${packed.focusIds.length} zdaniach o najniższej retencji.',
      dataBasis:
          'Alternatywa Recall · ${packed.focusIds.length} zdań${ctx.dataBasisSuffix()}',
      preset: const SessionPreset(
        mode: PracticeMode.recall,
        playbackSpeed: 1.0,
        repsPerSentence: 1,
        recallThinkingDurationMs: 2500,
      ),
      focusSentenceIds: packed.focusIds,
      sentenceOwnerCollectionIds: packed.ownerMap,
      collectionId: packed.singleCollectionId,
      targetLanguage: ctx.activeLanguage,
      isMorningLock: false,
      advisoryNote: advisory,
    );
  }

  DailyRecommendation _buildLightShadowingAlternative(
    DailyPlanContext ctx,
    DailyRecommendation primary, {
    String? advisory,
  }) {
    final focusIds = primary.focusSentenceIds;
    final owners = primary.sentenceOwnerCollectionIds;

    return DailyRecommendation(
      suggestionId: ctx.buildSuggestionId('alt_light_shadowing'),
      ruleId: 'alt_light_shadowing',
      title: 'Alternatywa: Lżejszy Shadowing (${focusIds.length} zdań)',
      rationale:
          'Ten sam zestaw zdań w trybie bezwysiłkowego Shadowingu (tekst widoczny, 0.95x), gdy masz mniej energii.',
      dataBasis:
          'Alternatywa Shadowing · ${focusIds.length} zdań${ctx.dataBasisSuffix()}',
      preset: const SessionPreset(
        mode: PracticeMode.shadowing,
        playbackSpeed: 0.95,
        repsPerSentence: 2,
        pauseBetweenRepsMs: 1500,
      ),
      focusSentenceIds: focusIds,
      sentenceOwnerCollectionIds: owners,
      collectionId: primary.collectionId,
      targetLanguage: ctx.activeLanguage,
      isMorningLock: false,
      advisoryNote: advisory,
    );
  }

  DailyRecommendation _buildFallbackShadowing(
    DailyPlanContext ctx, {
    String? advisory,
  }) {
    final packed = ctx.packTargets(
      ctx.allOwnedSentences.take(ctx.config.weakLoopBatchLimit),
    );
    return DailyRecommendation(
      suggestionId: ctx.buildSuggestionId('fallback_shadowing'),
      ruleId: 'fallback_shadowing',
      title: 'Krótki Shadowing (${packed.focusIds.length} zdań)',
      rationale: 'Płynne powtarzanie osłuchanej bazy bez presji.',
      dataBasis:
          '${packed.focusIds.length} zdań z aktywnego języka${ctx.dataBasisSuffix()}',
      preset: const SessionPreset(
        mode: PracticeMode.shadowing,
        playbackSpeed: 1.0,
        repsPerSentence: 2,
        pauseBetweenRepsMs: 1500,
      ),
      focusSentenceIds: packed.focusIds,
      sentenceOwnerCollectionIds: packed.ownerMap,
      collectionId: packed.singleCollectionId,
      targetLanguage: ctx.activeLanguage,
      isMorningLock: ctx.isMorningWindow,
      advisoryNote: advisory,
    );
  }
}
