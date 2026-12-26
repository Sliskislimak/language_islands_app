import 'package:language_islands_app/core/config/learning_engine_config.dart';
import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/daily_plan_override.dart';
import 'package:language_islands_app/core/models/daily_schedule_slot.dart';
import 'package:language_islands_app/core/models/fsrs_card_record.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/session_telemetry.dart';
import 'package:language_islands_app/core/models/user_metrics.dart';
import 'package:language_islands_app/core/services/learning_engine/fsrs_review_service.dart';

/// Para `(zdanie, id kolekcji właściciela)` używana w regułach `DailyPlanEngine`.
class OwnedSentence {
  const OwnedSentence({
    required this.sentence,
    required this.collectionId,
  });

  final Sentence sentence;
  final String collectionId;

  String get compositeKey =>
      FsrsCardRecord.buildCompositeKey(collectionId, sentence.id);
}

/// Niemutowalny snapshot wejściowy dla czystodartowych reguł `DailyPlanEngine`
/// (zero zależności od Fluttera/Riverpoda).
class DailyPlanContext {
  DailyPlanContext({
    required this.nowLocal,
    required this.nowUtc,
    required String activeLanguage,
    required List<SentenceCollection> collections,
    required this.scheduleSlots,
    required List<CompletedSessionLog> sessionLogs,
    required List<RatingChangeEvent> ratingEvents,
    required List<FsrsCardRecord> fsrsRecords,
    this.migratedAtUtc,
    this.userMetrics,
    this.roadmapState,
    this.activeOverrideForToday,
    this.config = const LearningEngineConfig(),
    FsrsReviewService? fsrsReviewService,
  })  : activeLanguage = _normLang(activeLanguage),
        collections = collections
            .where(
              (c) =>
                  _normLang(c.effectiveTargetLanguage) ==
                  _normLang(activeLanguage),
            )
            .toList(),
        sessionLogs = _filterSessionLogs(
          sessionLogs,
          collections,
          _normLang(activeLanguage),
        ),
        ratingEvents = _filterRatingEvents(
          ratingEvents,
          collections,
          _normLang(activeLanguage),
        ),
        fsrsRecordsByKey = {
          for (final r in fsrsRecords)
            if (_normLang(r.languageCode) == _normLang(activeLanguage))
              r.compositeKey: r,
        },
        fsrsReviewService =
            fsrsReviewService ?? FsrsReviewService(config: config);

  final DateTime nowLocal;
  final DateTime nowUtc;
  final String activeLanguage;
  final List<SentenceCollection> collections;
  final List<DailyScheduleSlot> scheduleSlots;
  final List<CompletedSessionLog> sessionLogs;
  final List<RatingChangeEvent> ratingEvents;
  final Map<String, FsrsCardRecord> fsrsRecordsByKey;
  final DateTime? migratedAtUtc;
  final UserMetrics? userMetrics;
  final LanguageRoadmapState? roadmapState;
  final DailyPlanOverride? activeOverrideForToday;
  final LearningEngineConfig config;
  final FsrsReviewService fsrsReviewService;

  late final ActiveScheduleResolution activeSchedule =
      DailyScheduleSlot.resolveActiveSlot(scheduleSlots, nowLocal);

  late final bool isMorningWindow =
      DailyScheduleSlot.isMorningWindow(scheduleSlots, nowLocal);

  late final List<OwnedSentence> allOwnedSentences = [
    for (final col in collections)
      for (final s in col.sentences)
        OwnedSentence(sentence: s, collectionId: col.id),
  ];

  late final Map<String, OwnedSentence> ownedBySentenceId = {
    for (final item in allOwnedSentences) item.sentence.id: item,
  };

  late final Map<String, OwnedSentence> ownedByCompositeKey = {
    for (final item in allOwnedSentences) item.compositeKey: item,
  };

  int get totalCumulativeReps =>
      allOwnedSentences.fold(0, (sum, item) => sum + item.sentence.totalReps);

  /// Zdarzenia ocen z uwzględnieniem granicy czystej migracji (`timestamp >= migratedAtUtc`).
  late final List<RatingChangeEvent> postMigrationRatingEvents =
      migratedAtUtc == null
          ? ratingEvents
          : ratingEvents
              .where((e) => !e.timestamp.toUtc().isBefore(migratedAtUtc!.toUtc()))
              .toList();

  /// Sesje po czystej migracji (`endedAt >= migratedAtUtc`), posortowane od najnowszej.
  late final List<CompletedSessionLog> postMigrationSessionLogs = () {
    final filtered = migratedAtUtc == null
        ? List<CompletedSessionLog>.from(sessionLogs)
        : sessionLogs
            .where((s) => !s.endedAt.toUtc().isBefore(migratedAtUtc!.toUtc()))
            .toList();
    filtered.sort((a, b) => b.endedAt.compareTo(a.endedAt));
    return filtered;
  }();

  /// Najnowsza samoocena użytkownika z ostatnich 24 h (Warstwa 3).
  /// Zwraca `null`, gdy brak ankiety lub jest starsza niż 24 h (stan neutralny).
  SessionSelfAssessment? get latestSelfAssessmentWithin24h {
    final cutoff = nowUtc.subtract(const Duration(hours: 24));
    for (final log in postMigrationSessionLogs) {
      if (log.endedAt.toUtc().isBefore(cutoff)) break;
      if (log.selfAssessment != null) {
        return log.selfAssessment;
      }
    }
    return null;
  }

  /// Czy brak świeżej samooceny z ostatnich 24 h (jawna informacja w `dataBasis`).
  bool get hasFreshSelfAssessment => latestSelfAssessmentWithin24h != null;

  /// Najnowszy znacznik aktywności w aktywnym języku (z sesji, ocen lub FSRS).
  DateTime? get lastActivityAtUtc {
    DateTime? latest;
    for (final log in sessionLogs) {
      final ts = log.endedAt.toUtc();
      if (latest == null || ts.isAfter(latest)) latest = ts;
    }
    for (final ev in ratingEvents) {
      final ts = ev.timestamp.toUtc();
      if (latest == null || ts.isAfter(latest)) latest = ts;
    }
    for (final rec in fsrsRecordsByKey.values) {
      final ts = rec.lastRecallAtUtc?.toUtc() ?? rec.card.lastReview?.toUtc();
      if (ts != null && (latest == null || ts.isAfter(latest))) {
        latest = ts;
      }
    }
    return latest;
  }

  /// Liczba pełnych dni od ostatniej aktywności w aktywnym języku (`null` gdy brak historii).
  int? get daysSinceLastActivity {
    final last = lastActivityAtUtc;
    if (last == null) return null;
    final diff = nowUtc.difference(last);
    if (diff.isNegative) return 0;
    return diff.inDays;
  }

  /// Aktualna retencja `R` (`0.0..1.0`) dla wskazanego zdania (`null` jeśli karta nie była oceniana).
  double? retrievabilityFor(OwnedSentence item) {
    final rec = fsrsRecordsByKey[item.compositeKey];
    if (rec == null || rec.card.lastReview == null) return null;
    return fsrsReviewService.getRetrievability(rec.card, nowUtc: nowUtc);
  }

  FsrsCardRecord? fsrsRecordFor(OwnedSentence item) =>
      fsrsRecordsByKey[item.compositeKey];

  /// Deterministyczne ID propozycji na dany slot i dzień (ułatwia logowanie i testowanie).
  String buildSuggestionId(String ruleId) {
    final dateKey = LanguageRoadmapState.formatLocalDateKey(nowLocal);
    return '${activeLanguage}_${dateKey}_${activeSchedule.slot.id}_$ruleId';
  }

  /// Składa mapę właścicieli i listę ID zdań dla rekomendacji (bez duplikatów).
  ({
    List<String> focusIds,
    Map<String, String> ownerMap,
    String? singleCollectionId,
  }) packTargets(Iterable<OwnedSentence> items) {
    final focusIds = <String>[];
    final ownerMap = <String, String>{};
    final owners = <String>{};
    final seen = <String>{};

    for (final item in items) {
      if (!seen.add(item.sentence.id)) continue;
      focusIds.add(item.sentence.id);
      ownerMap[item.sentence.id] = item.collectionId;
      owners.add(item.collectionId);
    }

    return (
      focusIds: focusIds,
      ownerMap: ownerMap,
      singleCollectionId: owners.length == 1 ? owners.first : null,
    );
  }

  String dataBasisSuffix() {
    return hasFreshSelfAssessment
        ? ''
        : ' · twarde logi (brak samooceny z ostatnich 24 h)';
  }

  static String _normLang(String code) {
    final trimmed = code.trim().toLowerCase();
    return trimmed.isEmpty ? 'ja' : trimmed;
  }

  static List<CompletedSessionLog> _filterSessionLogs(
    List<CompletedSessionLog> logs,
    List<SentenceCollection> allCollections,
    String targetLang,
  ) {
    final langCollectionIds = {
      for (final c in allCollections)
        if (_normLang(c.effectiveTargetLanguage) == targetLang) c.id,
    };
    return logs.where((log) {
      if (log.languageCode != null && log.languageCode!.trim().isNotEmpty) {
        return _normLang(log.languageCode!) == targetLang;
      }
      return log.collectionIds.any(langCollectionIds.contains);
    }).toList();
  }

  static List<RatingChangeEvent> _filterRatingEvents(
    List<RatingChangeEvent> events,
    List<SentenceCollection> allCollections,
    String targetLang,
  ) {
    final langCollectionIds = {
      for (final c in allCollections)
        if (_normLang(c.effectiveTargetLanguage) == targetLang) c.id,
    };
    return events.where((ev) {
      if (ev.languageCode != null && ev.languageCode!.trim().isNotEmpty) {
        return _normLang(ev.languageCode!) == targetLang;
      }
      return langCollectionIds.contains(ev.collectionId);
    }).toList();
  }
}
