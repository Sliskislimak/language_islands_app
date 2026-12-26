import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_context.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_rule.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';

/// Reguła Audytu `5★` (Nelson & Dunlosky, 1991 — *Delayed-JOL Effect*):
/// poza oknem porannym wyszukuje zdania ocenione na `5★` w Recall, które nie miały
/// kontaktu przez co najmniej `fiveStarAuditDays` (domyślnie 7 dni), i proponuje
/// szybką odroczoną weryfikację po samym bodźcu (`Recall`, `Think 2.0s`).
class FiveStarAuditRule extends DailyPlanRule {
  const FiveStarAuditRule();

  @override
  String get id => 'five_star_audit';

  @override
  int get priority => 55;

  @override
  DailyRecommendation? evaluate(DailyPlanContext ctx) {
    if (ctx.isMorningWindow || ctx.allOwnedSentences.isEmpty) {
      return null;
    }

    final cutoffUtc =
        ctx.nowUtc.subtract(Duration(days: ctx.config.fiveStarAuditDays));

    // Zbierz najnowszy znacznik kontaktu z rating_history dla każdej pary (colId, sentId)
    final latestRecallEventBySentence = <String, DateTime>{};
    for (final ev in ctx.postMigrationRatingEvents) {
      if (ev.mode != 'recall') continue;
      final ts = ev.timestamp.toUtc();
      final existing = latestRecallEventBySentence[ev.sentenceId];
      if (existing == null || ts.isAfter(existing)) {
        latestRecallEventBySentence[ev.sentenceId] = ts;
      }
    }

    final candidates = <({OwnedSentence item, DateTime? lastContact, double r})>[];
    for (final item in ctx.allOwnedSentences) {
      if (item.sentence.speakingScore < 5) continue;
      final fsrsRec = ctx.fsrsRecordFor(item);
      final lastContact = fsrsRec?.lastRecallAtUtc?.toUtc() ??
          fsrsRec?.card.lastReview?.toUtc() ??
          latestRecallEventBySentence[item.sentence.id];

      final isStale = lastContact == null || !lastContact.isAfter(cutoffUtc);
      if (!isStale) continue;

      final r = ctx.retrievabilityFor(item) ?? 0.5;
      candidates.add((item: item, lastContact: lastContact, r: r));
    }

    if (candidates.isEmpty) return null;

    // Priorytet: najniższe retrievability R, potem najstarszy kontakt
    candidates.sort((a, b) {
      final byR = a.r.compareTo(b.r);
      if (byR != 0) return byR;
      final aTs = a.lastContact ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      final bTs = b.lastContact ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      return aTs.compareTo(bTs);
    });

    final batch = candidates
        .take(ctx.config.weakLoopBatchLimit)
        .map((c) => c.item)
        .toList();
    final packed = ctx.packTargets(batch);

    return DailyRecommendation(
      suggestionId: ctx.buildSuggestionId(id),
      ruleId: id,
      title: 'Szybki Audyt 5★ (Delayed-JOL · Recall)',
      rationale:
          'Odroczona weryfikacja ${packed.focusIds.length} zdań 5★ po >=${ctx.config.fiveStarAuditDays} dniach bez kontaktu — oddziela trwały ślad od iluzji kompetencji.',
      dataBasis:
          '${candidates.length} kart 5★ bez kontaktu >=${ctx.config.fiveStarAuditDays} dni${ctx.dataBasisSuffix()}',
      preset: const SessionPreset(
        mode: PracticeMode.recall,
        playbackSpeed: 1.0,
        repsPerSentence: 1,
        recallThinkingDurationMs: 2000,
      ),
      focusSentenceIds: packed.focusIds,
      sentenceOwnerCollectionIds: packed.ownerMap,
      collectionId: packed.singleCollectionId,
      targetLanguage: ctx.activeLanguage,
      isMorningLock: false,
    );
  }
}
