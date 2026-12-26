import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/fsrs_card_record.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_context.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_rule.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';

/// Reguła porannej konsolidacji snem (Mazza et al., 2016 — cykl „wieczór → sen → rano”):
/// - W oknie porannym obowiązuje **twardy zakaz** sugerowania Active Recall jako
///   propozycji głównej (`isMorningLock = true`).
/// - Automatycznie zasysa na początek kolejki Zombi-Shadowingu zdania z wieczornych
///   sesji z ostatnich `sleepConsolidationMinHours..sleepConsolidationMaxHours` (`6–18 h`),
///   szczególnie regresje `<4★` i świeżo ćwiczone zdania z poprzedniego wieczoru.
/// - Fallback: ostatnio ćwiczone `<4★` z ostatnich `72 h`, a dalej karty o najniższym
///   `retrievability` lub osłuchana baza (bez narzucania limitu paczki `10` na znany Shadowing).
class MorningSleepConsolidationRule extends DailyPlanRule {
  const MorningSleepConsolidationRule();

  @override
  String get id => 'morning_sleep_consolidation';

  @override
  int get priority => 85;

  @override
  DailyRecommendation? evaluate(DailyPlanContext ctx) {
    if (!ctx.isMorningWindow || ctx.allOwnedSentences.isEmpty) {
      return null;
    }

    final minAge = Duration(hours: ctx.config.sleepConsolidationMinHours);
    final maxAge = Duration(hours: ctx.config.sleepConsolidationMaxHours);
    final windowNewest = ctx.nowUtc.subtract(minAge);
    final windowOldest = ctx.nowUtc.subtract(maxAge);

    final eveningWeak = <OwnedSentence>[];
    final eveningOther = <OwnedSentence>[];
    final seenIds = <String>{};

    // 1. Zdarzenia z okna 6–18 h (Mazza et al., 2016)
    final eveningEvents = ctx.postMigrationRatingEvents.where((ev) {
      final ts = ev.timestamp.toUtc();
      return !ts.isBefore(windowOldest) && !ts.isAfter(windowNewest);
    }).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    for (final ev in eveningEvents) {
      final key = FsrsCardRecord.buildCompositeKey(ev.collectionId, ev.sentenceId);
      final owned =
          ctx.ownedByCompositeKey[key] ?? ctx.ownedBySentenceId[ev.sentenceId];
      if (owned == null || !seenIds.add(owned.sentence.id)) continue;
      if (ev.newStars < 4 || ev.isRegression) {
        eveningWeak.add(owned);
      } else {
        eveningOther.add(owned);
      }
    }

    // 2. Fallback: ostatnio ćwiczone <4★ z ostatnich 72 h
    final fallback72h = <OwnedSentence>[];
    if (eveningWeak.isEmpty && eveningOther.isEmpty) {
      final cutoff72h = ctx.nowUtc.subtract(const Duration(hours: 72));
      final recentEvents = ctx.postMigrationRatingEvents
          .where((ev) => !ev.timestamp.toUtc().isBefore(cutoff72h))
          .toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      for (final ev in recentEvents) {
        if (ev.newStars >= 4 && !ev.isRegression) continue;
        final key =
            FsrsCardRecord.buildCompositeKey(ev.collectionId, ev.sentenceId);
        final owned =
            ctx.ownedByCompositeKey[key] ?? ctx.ownedBySentenceId[ev.sentenceId];
        if (owned == null || !seenIds.add(owned.sentence.id)) continue;
        fallback72h.add(owned);
      }
    }

    // 3. Fallback końcowy: karty o najniższym R lub osłuchana baza
    final queue = <OwnedSentence>[
      ...eveningWeak,
      ...eveningOther,
      ...fallback72h,
    ];

    String basis;
    if (eveningWeak.isNotEmpty || eveningOther.isNotEmpty) {
      basis =
          '${eveningWeak.length} zdań <4★ i ${eveningOther.length} pozostałych z wieczornego okna ${ctx.config.sleepConsolidationMinHours}–${ctx.config.sleepConsolidationMaxHours} h (Mazza)${ctx.dataBasisSuffix()}';
    } else if (fallback72h.isNotEmpty) {
      basis =
          '${fallback72h.length} zdań <4★ z ostatnich 72 h (brak wieczornej sesji w oknie ${ctx.config.sleepConsolidationMinHours}–${ctx.config.sleepConsolidationMaxHours} h)${ctx.dataBasisSuffix()}';
    } else {
      final sortedPool = List<OwnedSentence>.from(ctx.allOwnedSentences)
        ..sort((a, b) {
          final rA = ctx.retrievabilityFor(a) ?? 1.0;
          final rB = ctx.retrievabilityFor(b) ?? 1.0;
          final byR = rA.compareTo(rB);
          if (byR != 0) return byR;
          return a.sentence.comprehensionScore
              .compareTo(b.sentence.comprehensionScore);
        });
      queue.addAll(sortedPool);
      basis =
          'Okno poranne (zakaz Active Recall) · osłuchana baza wg najniższej retencji R${ctx.dataBasisSuffix()}';
    }

    final packed = ctx.packTargets(queue);

    return DailyRecommendation(
      suggestionId: ctx.buildSuggestionId(id),
      ruleId: id,
      title: 'Poranny Zombi-Shadowing (Konsolidacja po śnie)',
      rationale:
          'Rano wyłącznie osłuch i lekkie powtarzanie (zakaz Active Recall) — utrwala ślad pamięciowy skonsolidowany podczas snu.',
      dataBasis: basis,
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
      isMorningLock: true,
    );
  }
}
