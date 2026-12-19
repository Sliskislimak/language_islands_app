import 'dart:convert';

import 'package:language_islands_app/core/models/accent_idol.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/session_telemetry.dart';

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
  }) {
    final referenceNow = (now ?? DateTime.now().toUtc()).toUtc();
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
        ? 'Przeanalizuj dynamikę nauki, utraty opanowania (5★ → <4★), zmęczenie aparatu mowy i zaproponuj konkretny plan kolejnej sesji.'
        : 'Zaprojektuj optymalny, celowany plan następnej sesji treningowej na podstawie regresji i najsłabszych zdań.';

    return '''Jesteś analitycznym trenerem metody Language Islands (Shadowing + Active Recall + Accent Lab).
Odpowiadaj rzeczowo, bez gamifikacji i bez lania wody.

ZADANIE:
$taskInstruction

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
  }
}
```

DANE WEJŚCIOWE (JSON):
$prettyJson
''';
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
