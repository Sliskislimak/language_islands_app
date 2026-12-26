import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/fsrs_card_record.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_context.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_rule.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';

/// Główna reguła Active Recall (środek dnia / wieczór):
/// dobiera paczkę maks. `weakLoopBatchLimit` (`10` zdań wg *Production Effect*
/// `PMC4128297`) w ścisłej kolejności priorytetów:
/// 1. Świeże regresje `isMasteryLoss` po `migratedAtUtc`,
/// 2. Należne karty FSRS (`due <= nowUtc`) posortowane po najniższym `getCardRetrievability`,
/// 3. Oporne zdania `<4★` (w Recall),
/// 4. Zupełnie nowe zdania (`speakingScore == 0`) wyłącznie na wolne miejsca poniżej limitu `10`.
class ActiveRecallPriorityRule extends DailyPlanRule {
  const ActiveRecallPriorityRule();

  @override
  String get id => 'active_recall_priority';

  @override
  int get priority => 50;

  @override
  DailyRecommendation? evaluate(DailyPlanContext ctx) {
    if (ctx.isMorningWindow || ctx.allOwnedSentences.isEmpty) {
      return null;
    }

    final limit = ctx.config.weakLoopBatchLimit;
    final selected = <OwnedSentence>[];
    final seenIds = <String>{};

    var masteryLossCount = 0;
    var dueFsrsCount = 0;
    var weakCount = 0;
    var newCount = 0;

    // 1. Świeże regresje isMasteryLoss po migratedAtUtc (z ostatnich 72 h)
    final cutoff72h = ctx.nowUtc.subtract(const Duration(hours: 72));
    final recentLosses = ctx.postMigrationRatingEvents
        .where(
          (ev) =>
              ev.isMasteryLoss &&
              !ev.timestamp.toUtc().isBefore(cutoff72h),
        )
        .toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    for (final ev in recentLosses) {
      if (selected.length >= limit) break;
      final key =
          FsrsCardRecord.buildCompositeKey(ev.collectionId, ev.sentenceId);
      final owned =
          ctx.ownedByCompositeKey[key] ?? ctx.ownedBySentenceId[ev.sentenceId];
      if (owned == null || !seenIds.add(owned.sentence.id)) continue;
      selected.add(owned);
      masteryLossCount++;
    }

    // 2. Należne karty FSRS (due <= nowUtc) posortowane po najniższym retrievability R
    if (selected.length < limit) {
      final dueCandidates = <({OwnedSentence item, double r})>[];
      for (final item in ctx.allOwnedSentences) {
        if (seenIds.contains(item.sentence.id)) continue;
        final rec = ctx.fsrsRecordFor(item);
        if (rec == null || rec.card.lastReview == null) continue;
        if (rec.card.due.toUtc().isAfter(ctx.nowUtc)) continue;
        final r = ctx.retrievabilityFor(item) ?? 0.0;
        dueCandidates.add((item: item, r: r));
      }
      dueCandidates.sort((a, b) => a.r.compareTo(b.r));
      for (final c in dueCandidates) {
        if (selected.length >= limit) break;
        if (seenIds.add(c.item.sentence.id)) {
          selected.add(c.item);
          dueFsrsCount++;
        }
      }
    }

    // 3. Oporne zdania <4★ (ocenione w Recall na 1..3★)
    if (selected.length < limit) {
      final weakCandidates = ctx.allOwnedSentences
          .where(
            (item) =>
                !seenIds.contains(item.sentence.id) &&
                item.sentence.speakingScore > 0 &&
                item.sentence.speakingScore < 4,
          )
          .toList()
        ..sort((a, b) {
          final byStars =
              a.sentence.speakingScore.compareTo(b.sentence.speakingScore);
          if (byStars != 0) return byStars;
          final rA = ctx.retrievabilityFor(a) ?? 1.0;
          final rB = ctx.retrievabilityFor(b) ?? 1.0;
          return rA.compareTo(rB);
        });
      for (final item in weakCandidates) {
        if (selected.length >= limit) break;
        if (seenIds.add(item.sentence.id)) {
          selected.add(item);
          weakCount++;
        }
      }
    }

    // 4. Zupełnie nowe dla Recall (`speakingScore == 0`) wyłącznie na wolne miejsca < 10
    if (selected.length < limit) {
      final newCandidates = ctx.allOwnedSentences
          .where(
            (item) =>
                !seenIds.contains(item.sentence.id) &&
                item.sentence.speakingScore == 0,
          )
          .toList()
        ..sort(
          // Preferuj najpierw te już osłuchane w Shadowingu
          (a, b) => b.sentence.comprehensionScore
              .compareTo(a.sentence.comprehensionScore),
        );
      for (final item in newCandidates) {
        if (selected.length >= limit) break;
        if (seenIds.add(item.sentence.id)) {
          selected.add(item);
          newCount++;
        }
      }
    }

    // Fallback gdy wszystkie karty są 4-5★ i żadna nie jest due: weź najniższe R
    if (selected.isEmpty) {
      final sortedByR = List<OwnedSentence>.from(ctx.allOwnedSentences)
        ..sort((a, b) {
          final rA = ctx.retrievabilityFor(a) ?? 1.0;
          final rB = ctx.retrievabilityFor(b) ?? 1.0;
          return rA.compareTo(rB);
        });
      selected.addAll(sortedByR.take(limit));
    }

    final packed = ctx.packTargets(selected);

    final parts = <String>[
      if (masteryLossCount > 0) '$masteryLossCount utrat 5★',
      if (dueFsrsCount > 0) '$dueFsrsCount należnych FSRS',
      if (weakCount > 0) '$weakCount opornych <4★',
      if (newCount > 0) '$newCount nowych',
    ];
    final basisLead = parts.isNotEmpty
        ? parts.join(' · ')
        : '${packed.focusIds.length} kart wg najniższej retencji R';

    return DailyRecommendation(
      suggestionId: ctx.buildSuggestionId(id),
      ruleId: id,
      title: 'Active Recall Sprint (${packed.focusIds.length} zdań)',
      rationale:
          'Skoncentrowana paczka ${packed.focusIds.length} zdań priorytetowych z pomiarem czasu reakcji (ARTS) i harmonogramowaniem FSRS.',
      dataBasis: '$basisLead${ctx.dataBasisSuffix()}',
      preset: const SessionPreset(
        mode: PracticeMode.recall,
        playbackSpeed: 1.0,
        repsPerSentence: 2,
        recallThinkingDurationMs: 2500,
      ),
      focusSentenceIds: packed.focusIds,
      sentenceOwnerCollectionIds: packed.ownerMap,
      collectionId: packed.singleCollectionId,
      targetLanguage: ctx.activeLanguage,
      isMorningLock: false,
    );
  }
}
