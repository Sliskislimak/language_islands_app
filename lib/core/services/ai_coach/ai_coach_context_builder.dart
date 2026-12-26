import 'dart:convert';

import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:language_islands_app/core/models/accent_idol.dart';
import 'package:language_islands_app/core/models/ai_coach_models.dart';
import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/daily_plan_override.dart';
import 'package:language_islands_app/core/models/fsrs_card_record.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/session_telemetry.dart';
import 'package:language_islands_app/core/services/learning_engine/fsrs_review_service.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';

/// Buduje zanonimizowany kontekst JSON dla AI Coach (Oracle lub kopiowanie do schowka).
///
/// Gwarantuje brak kluczy API, tokenów oraz absolutnych ścieżek dyskowych.
class AiCoachContextBuilder {
  const AiCoachContextBuilder._();

  static Map<String, dynamic> buildContext({
    required List<CompletedSessionLog> logs,
    required List<SentenceCollection> collections,
    AccentIdol? activeIdol,
    String? activeLanguageCode,
    int daysWindow = 14,
    int maxSessions = 30,
    int maxWeakCandidates = 50,
    DateTime? now,
    DateTime? nowLocal,
    List<FsrsCardRecord> fsrsRecords = const [],
    FsrsReviewService? fsrsReviewService,
    List<PlanFeedbackEvent> planFeedbackEvents = const [],
    LanguageRoadmapState? roadmapState,
    String? tomorrowNote,
  }) {
    final referenceNow = (now ?? DateTime.now().toUtc()).toUtc();
    final referenceLocal = nowLocal ?? referenceNow.toLocal();
    final cutoff = referenceNow.subtract(Duration(days: daysWindow));

    final normalizedActiveLang = activeLanguageCode?.trim().toLowerCase();
    final filterByLang =
        normalizedActiveLang != null && normalizedActiveLang.isNotEmpty;

    final collectionLangById = <String, String>{
      for (final col in collections)
        col.id: col.effectiveTargetLanguage.trim().toLowerCase(),
    };

    final scopedCollections = filterByLang
        ? collections
            .where(
              (c) =>
                  c.effectiveTargetLanguage.trim().toLowerCase() ==
                  normalizedActiveLang,
            )
            .toList()
        : collections;

    bool matchesLogLanguage(CompletedSessionLog log) {
      if (!filterByLang) return true;
      final explicit = log.languageCode?.trim().toLowerCase();
      if (explicit != null && explicit.isNotEmpty) {
        return explicit == normalizedActiveLang;
      }
      if (log.collectionIds.isNotEmpty) {
        for (final colId in log.collectionIds) {
          final colLang = collectionLangById[colId];
          if (colLang == normalizedActiveLang) return true;
        }
        final hasAnyKnown =
            log.collectionIds.any((id) => collectionLangById.containsKey(id));
        if (hasAnyKnown) return false;
      }
      return false;
    }

    final filteredLogs = logs
        .where(
          (l) => !l.startedAt.toUtc().isBefore(cutoff) && matchesLogLanguage(l),
        )
        .toList()
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    final recentSessions = filteredLogs.take(maxSessions).toList();

    final masteryLossEvents = <Map<String, dynamic>>[];
    final otherRegressionEvents = <Map<String, dynamic>>[];
    final regressedSentenceIds = <String>{};

    for (final session in recentSessions) {
      for (final event in session.ratingEvents) {
        if (!event.isRegression) continue;
        regressedSentenceIds.add(event.sentenceId);
        final serialized = {
          'timestamp': event.timestamp.toUtc().toIso8601String(),
          'collectionId': event.collectionId,
          'sentenceId': event.sentenceId,
          'sentenceTargetText': event.sentenceTargetText,
          'mode': event.mode,
          'previousStars': event.previousStars,
          'newStars': event.newStars,
          'delta': event.delta,
          'isMasteryLoss': event.isMasteryLoss,
        };
        if (event.isMasteryLoss) {
          masteryLossEvents.add(serialized);
        } else {
          otherRegressionEvents.add(serialized);
        }
      }
    }

    // Zbiorcze statystyki kolekcji (bez ścieżek audio).
    final collectionSummaries = scopedCollections.map((col) {
      final total = col.sentences.length;
      final masteredShadowing =
          col.sentences.where((s) => s.comprehensionScore >= 5).length;
      final masteredRecall =
          col.sentences.where((s) => s.speakingScore >= 5).length;
      final weakCount = col.sentences
          .where((s) => s.comprehensionScore < 4 || s.speakingScore < 4)
          .length;
      return <String, dynamic>{
        'collectionId': col.id,
        'title': col.title,
        'targetLanguage': col.targetLanguage ?? 'unknown',
        'cefrLevel': col.cefrLevel,
        'sentenceCount': total,
        'masteredShadowingCount': masteredShadowing,
        'masteredRecallCount': masteredRecall,
        'weakCount': weakCount,
      };
    }).toList();

    // Kandydaci słabych zdań posortowani wg priorytetu:
    // 1. zdania z regresją, 2. ocena < 4★, 3. najmniejsze totalReps.
    final candidates = <_WeakCandidate>[];
    for (final col in scopedCollections) {
      for (final s in col.sentences) {
        final hasRegression = regressedSentenceIds.contains(s.id);
        final minScore = s.comprehensionScore < s.speakingScore
            ? s.comprehensionScore
            : s.speakingScore;
        final isWeak = minScore < 4;
        if (!hasRegression && !isWeak && s.totalReps > 0) continue;
        candidates.add(
          _WeakCandidate(
            collectionId: col.id,
            sentenceId: s.id,
            targetText: s.targetText,
            sourceText: s.sourceText,
            comprehensionScore: s.comprehensionScore,
            speakingScore: s.speakingScore,
            totalReps: s.totalReps,
            hasRegression: hasRegression,
            minScore: minScore,
          ),
        );
      }
    }

    candidates.sort((a, b) {
      if (a.hasRegression != b.hasRegression) {
        return a.hasRegression ? -1 : 1;
      }
      final aWeak = a.minScore < 4;
      final bWeak = b.minScore < 4;
      if (aWeak != bWeak) {
        return aWeak ? -1 : 1;
      }
      final scoreCmp = a.minScore.compareTo(b.minScore);
      if (scoreCmp != 0) return scoreCmp;
      return a.totalReps.compareTo(b.totalReps);
    });

    final weakCandidateMaps = candidates
        .take(maxWeakCandidates)
        .map(
          (c) => <String, dynamic>{
            'collectionId': c.collectionId,
            'sentenceId': c.sentenceId,
            'targetText': c.targetText,
            'sourceText': c.sourceText,
            'comprehensionScore': c.comprehensionScore,
            'speakingScore': c.speakingScore,
            'totalReps': c.totalReps,
            'hadRecentRegression': c.hasRegression,
          },
        )
        .toList();

    final effectiveIdol = (activeIdol != null &&
            (!filterByLang ||
                activeIdol.languageCode.trim().toLowerCase() ==
                    normalizedActiveLang))
        ? activeIdol
        : null;

    Map<String, dynamic>? idolContext;
    if (effectiveIdol != null) {
      final safeBookmarks = effectiveIdol.clipBookmarks
          .map((bm) {
            final safeRelPath = _sanitizeRelativeClipPath(bm.clipRelativePath);
            return <String, dynamic>{
              'id': bm.id,
              'label': bm.label,
              if (safeRelPath != null) 'clipRelativePath': safeRelPath,
              'startMs': bm.startMs,
              'endMs': bm.endMs,
              'defaultSpeed': bm.defaultSpeed,
              if (bm.pronunciationFocus != null &&
                  bm.pronunciationFocus!.trim().isNotEmpty)
                'pronunciationFocus': bm.pronunciationFocus!.trim(),
            };
          })
          .toList();

      idolContext = <String, dynamic>{
        'id': effectiveIdol.id,
        'name': effectiveIdol.name,
        'languageCode': effectiveIdol.languageCode,
        'blindSpots': effectiveIdol.blindSpots,
        'clipBookmarks': safeBookmarks,
      };
    }

    // 1. Sekcja FSRS Summary (per activeLanguage)
    final scopedFsrs = filterByLang
        ? fsrsRecords
            .where(
              (r) => r.languageCode.trim().toLowerCase() == normalizedActiveLang,
            )
            .toList()
        : fsrsRecords;
    Map<String, dynamic>? fsrsSummary;
    if (scopedFsrs.isNotEmpty) {
      final reviewSvc = fsrsReviewService ?? FsrsReviewService();
      var learningCount = 0;
      var reviewCount = 0;
      var relearningCount = 0;
      var overdueCount = 0;
      var totalRtDegraded = 0;
      var retrievabilitySum = 0.0;
      var reviewedCardsCount = 0;

      for (final rec in scopedFsrs) {
        switch (rec.card.state) {
          case fsrs.State.learning:
            learningCount++;
          case fsrs.State.review:
            reviewCount++;
          case fsrs.State.relearning:
            relearningCount++;
        }
        totalRtDegraded += rec.rtDegradedCount;
        if (rec.card.lastReview != null) {
          reviewedCardsCount++;
          retrievabilitySum += reviewSvc.getRetrievability(
            rec.card,
            nowUtc: referenceNow,
          );
          if (!rec.card.due.toUtc().isAfter(referenceNow)) {
            overdueCount++;
          }
        }
      }

      final avgR = reviewedCardsCount == 0
          ? 0.0
          : double.parse(
              (retrievabilitySum / reviewedCardsCount).toStringAsFixed(3),
            );
      fsrsSummary = <String, dynamic>{
        'totalCards': scopedFsrs.length,
        'learningCount': learningCount,
        'reviewCount': reviewCount,
        'relearningCount': relearningCount,
        'averageRetrievability': avgR,
        'overdueCount': overdueCount,
        'rtDegradedCount': totalRtDegraded,
      };
    }

    // 2. Sekcja Plan Feedback Summary (per ruleId)
    final scopedFeedback = filterByLang
        ? planFeedbackEvents
            .where(
              (e) => e.languageCode.trim().toLowerCase() == normalizedActiveLang,
            )
            .toList()
        : planFeedbackEvents;
    Map<String, dynamic>? planFeedbackSummary;
    if (scopedFeedback.isNotEmpty) {
      final byRule = <String, Map<String, int>>{};
      for (final ev in scopedFeedback) {
        final key = ev.ruleId.trim().isEmpty ? 'unknown' : ev.ruleId.trim();
        final counts = byRule.putIfAbsent(
          key,
          () => {'accepted': 0, 'swapped': 0, 'dismissed': 0},
        );
        counts[ev.action.name] = (counts[ev.action.name] ?? 0) + 1;
      }
      planFeedbackSummary = <String, dynamic>{
        'totalEvents': scopedFeedback.length,
        'byRule': byRule,
      };
    }

    // 3. Sekcja Roadmap Progress (12 etapów)
    Map<String, dynamic>? roadmapProgress;
    if (roadmapState != null &&
        (!filterByLang ||
            roadmapState.languageCode.trim().toLowerCase() ==
                normalizedActiveLang)) {
      final stage = roadmapState.stageDefinition;
      final completedInStage = stage.checklist
          .where((c) => roadmapState.completedChecklistItemIds.contains(c.id))
          .length;
      roadmapProgress = <String, dynamic>{
        'currentStage': roadmapState.currentStage,
        'totalStages': RoadmapStageDefinition.allStages.length,
        'activeDaysCount': roadmapState.activeDates.length,
        'targetActiveDays': LanguageRoadmapState.targetActiveDays,
        'estimatedDaysRemaining':
            roadmapState.estimatedCalendarDaysRemaining(referenceLocal),
        'completedStageChecklistCount': completedInStage,
        'totalStageChecklistCount': stage.checklist.length,
      };
    }

    // 4. Opcjonalna notatka użytkownika na jutro
    final trimmedNote = tomorrowNote?.trim();

    return <String, dynamic>{
      'generatedAt': referenceNow.toIso8601String(),
      if (filterByLang) 'activeLanguage': normalizedActiveLang,
      'windowDays': daysWindow,
      'summary': <String, dynamic>{
        'sessionsCount': recentSessions.length,
        'totalReps': recentSessions.fold<int>(0, (sum, s) => sum + s.repsExecuted),
        'masteryLossesCount': masteryLossEvents.length,
        'otherRegressionsCount': otherRegressionEvents.length,
        'jawFatigueSessionsCount': recentSessions
            .where((s) => s.selfAssessment?.jawFatigue == true)
            .length,
      },
      if (fsrsSummary != null) 'fsrsSummary': fsrsSummary,
      if (planFeedbackSummary != null)
        'planFeedbackSummary': planFeedbackSummary,
      if (roadmapProgress != null) 'roadmapProgress': roadmapProgress,
      if (trimmedNote != null && trimmedNote.isNotEmpty)
        'tomorrowNote': trimmedNote,
      'recentSessions': recentSessions.map((s) => s.toMap()).toList(),
      'regressions': <String, dynamic>{
        'masteryLosses': masteryLossEvents,
        'otherRegressions': otherRegressionEvents,
      },
      'collectionsSummary': collectionSummaries,
      'weakSentenceCandidates': weakCandidateMaps,
      if (idolContext != null) 'activeIdol': idolContext,
    };
  }

  /// Tworzy gotowy, surowy prompt + sformatowany JSON do wklejenia w zewnętrzny czat AI.
  static String buildClipboardPrompt({
    required Map<String, dynamic> contextJson,
    required String action,
  }) {
    final prettyJson = const JsonEncoder.withIndent('  ').convert(contextJson);
    final taskInstruction = action == 'dynamics_report'
        ? 'Przeanalizuj dynamikę nauki, statystyki FSRS, utraty opanowania (5★ → <4★), zmęczenie aparatu mowy i zaproponuj konkretny plan kolejnej sesji.'
        : 'Zaprojektuj optymalny, celowany plan następnej sesji treningowej na podstawie FSRS, regresji i najsłabszych zdań.';

    return '''Jesteś analitycznym trenerem metody Language Islands (Shadowing + Active Recall + FSRS + Accent Lab).
Odpowiadaj rzeczowo, bez gamifikacji i bez lania wody.

ZADANIE:
$taskInstruction
Jeśli w danych wejściowych podano `tomorrowNote`, dołącz także opcjonalne pole `dailyPlanOverride` na jutrzejszą datę lokalną (`YYYY-MM-DD`).

WYMAGANY FORMAT ODPOWIEDZI:
1. Krótki raport wniosków po polsku (maks. 6 punktów).
2. Na końcu dołącz blok ```json``` dokładnie z poniższym schematem (używaj WYŁĄCZNIE istniejących `collectionId` i `sentenceId` z danych wejściowych):

```json
{
  "nextSessionPlan": {
    "collectionId": "id_kolekcji_lub_null",
    "focusSentenceIds": ["s_01", "s_02"],
    "recommendedMode": "recall",
    "recommendedReps": 3,
    "recommendedSpeed": 0.9,
    "recommendedPauseMs": 1200,
    "recommendedThinkMs": 2500,
    "warmupClipRelativePath": "accent_clips/opcjonalny_klip.mp3",
    "recommendedWarmupMinutes": 3,
    "coachRationale": "Krótkie uzasadnienie doboru zdań i parametrów."
  },
  "dailyPlanOverride": {
    "targetDateKey": "YYYY-MM-DD",
    "note": "Opcjonalna notatka z kontekstu użytkownika",
    "title": "Krótki tytuł korekty na jutro",
    "rationale": "Jednozdaniowe uzasadnienie korekty.",
    "collectionId": "id_kolekcji_lub_null",
    "focusSentenceIds": ["s_01", "s_02"],
    "recommendedMode": "shadowing",
    "recommendedReps": 2,
    "recommendedSpeed": 0.95,
    "recommendedThinkMs": 2500
  }
}
```

DANE WEJŚCIOWE (JSON):
$prettyJson
''';
  }

  /// Parsuje i ściśle waliduje opcjonalne pole `dailyPlanOverride` z odpowiedzi AI
  /// (odrzuca błędne daty, daty z przeszłości oraz nieistniejące ID zdań/kolekcji).
  static DailyPlanOverride? parseValidatedDailyPlanOverride({
    required String rawInput,
    required String activeLanguage,
    required List<SentenceCollection> collections,
    DateTime? nowLocal,
    DateTime? nowUtc,
  }) {
    final rootMap = NextSessionPlan.extractJsonObject(rawInput);
    if (rootMap == null) return null;

    final rawOverride = rootMap['dailyPlanOverride'];
    if (rawOverride is! Map) return null;
    final overrideMap = Map<String, dynamic>.from(rawOverride);

    final targetDateKey =
        (overrideMap['targetDateKey'] as String? ?? '').trim();
    if (!DailyPlanOverride.isValidDateKey(targetDateKey)) {
      return null;
    }

    final localRef = nowLocal ?? DateTime.now();
    final todayKey = LanguageRoadmapState.formatLocalDateKey(localRef);
    // Odrzuć nadpisania z przeszłości.
    if (targetDateKey.compareTo(todayKey) < 0) {
      return null;
    }

    final normLang = activeLanguage.trim().toLowerCase();
    final langCollections = collections
        .where((c) => c.effectiveTargetLanguage.trim().toLowerCase() == normLang)
        .toList();
    final colById = {for (final c in langCollections) c.id: c};

    final rawColId = (overrideMap['collectionId'] as String?)?.trim();
    final validPreferredCol =
        (rawColId != null && colById.containsKey(rawColId))
            ? colById[rawColId]
            : null;

    // Przefiltruj focusSentenceIds wyłącznie do zdań istniejących w kolekcjach activeLanguage.
    final rawIds = overrideMap['focusSentenceIds'];
    final validatedFocusIds = <String>[];
    final ownerMap = <String, String>{};
    final ownersSeen = <String>{};
    final seenIds = <String>{};

    if (rawIds is List) {
      for (final item in rawIds) {
        final id = item?.toString().trim() ?? '';
        if (id.isEmpty || !seenIds.add(id)) continue;

        String? ownerId;
        if (validPreferredCol != null &&
            validPreferredCol.sentences.any((s) => s.id == id)) {
          ownerId = validPreferredCol.id;
        } else {
          for (final col in langCollections) {
            if (col.sentences.any((s) => s.id == id)) {
              ownerId = col.id;
              break;
            }
          }
        }
        if (ownerId != null) {
          validatedFocusIds.add(id);
          ownerMap[id] = ownerId;
          ownersSeen.add(ownerId);
        }
      }
    }

    // Jeśli podano focusSentenceIds, ale żadne nie istnieje lokalnie, i brak poprawnej kolekcji → odrzuć.
    if (validatedFocusIds.isEmpty && validPreferredCol == null) {
      return null;
    }

    final rawMode =
        (overrideMap['recommendedMode'] ?? overrideMap['mode'] ?? 'shadowing')
            .toString()
            .trim()
            .toLowerCase();
    final mode = (rawMode == 'recall' || rawMode == 'active_recall')
        ? PracticeMode.recall
        : PracticeMode.shadowing;

    final reps = ((overrideMap['recommendedReps'] ??
                overrideMap['repsPerSentence']) as num?)
            ?.toInt()
            .clamp(1, 10) ??
        2;
    final speed = ((overrideMap['recommendedSpeed'] ??
                overrideMap['playbackSpeed']) as num?)
            ?.toDouble()
            .clamp(0.6, 1.5) ??
        1.0;
    final thinkMs = ((overrideMap['recommendedThinkMs'] ??
                overrideMap['recallThinkingDurationMs']) as num?)
            ?.toInt()
            .clamp(500, 10000) ??
        2500;

    final title = (overrideMap['title'] as String?)?.trim();
    final rationale = (overrideMap['rationale'] ??
            overrideMap['coachRationale'] as String?)
        ?.toString()
        .trim();
    final note = (overrideMap['note'] as String?)?.trim();

    final effectiveCollectionId = ownersSeen.length == 1
        ? ownersSeen.first
        : validPreferredCol?.id;

    final recommendation = DailyRecommendation(
      suggestionId: 'override_${normLang}_$targetDateKey',
      ruleId: 'daily_plan_override',
      title: (title != null && title.isNotEmpty)
          ? title
          : 'Korekta planu na $targetDateKey',
      rationale: (rationale != null && rationale.isNotEmpty)
          ? rationale
          : 'Jednorazowy plan wygenerowany ręcznie na podstawie notatki użytkownika.',
      dataBasis: 'korekta planu na dziś (AI / notatka użytkownika)',
      preset: SessionPreset(
        mode: mode,
        repsPerSentence: reps,
        playbackSpeed: speed,
        recallThinkingDurationMs: thinkMs,
      ),
      focusSentenceIds: validatedFocusIds,
      sentenceOwnerCollectionIds: ownerMap,
      collectionId: effectiveCollectionId,
      targetLanguage: normLang,
      isMorningLock: false,
    );

    return DailyPlanOverride(
      languageCode: normLang,
      targetDateKey: targetDateKey,
      createdAtUtc: (nowUtc ?? DateTime.now().toUtc()).toUtc(),
      note: (note != null && note.isNotEmpty) ? note : null,
      recommendation: recommendation,
    );
  }

  /// Odrzuca absolutne ścieżki dyskowe (`C:\`, `/Users/`, `/var/`, `/data/`, `/home/`),
  /// przepuszczając wyłącznie bezpieczne ścieżki relatywne.
  static String? _sanitizeRelativeClipPath(String rawPath) {
    final normalized = rawPath.trim().replaceAll('\\', '/');
    if (normalized.isEmpty) return null;
    if (normalized.startsWith('/')) return null;
    if (RegExp(r'^[a-zA-Z]:/').hasMatch(normalized)) return null;
    if (normalized.contains('..')) return null;
    return normalized;
  }
}

class _WeakCandidate {
  const _WeakCandidate({
    required this.collectionId,
    required this.sentenceId,
    required this.targetText,
    required this.sourceText,
    required this.comprehensionScore,
    required this.speakingScore,
    required this.totalReps,
    required this.hasRegression,
    required this.minScore,
  });

  final String collectionId;
  final String sentenceId;
  final String targetText;
  final String sourceText;
  final int comprehensionScore;
  final int speakingScore;
  final int totalReps;
  final bool hasRegression;
  final int minScore;
}
