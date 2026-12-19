import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/accent_idol.dart';
import 'package:language_islands_app/core/models/ai_coach_models.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/session_telemetry.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/ai_coach/ai_coach_context_builder.dart';
import 'package:language_islands_app/core/services/ai_coach/ai_coach_service.dart';
import 'package:language_islands_app/features/accent_lab/providers/accent_idols_controller.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';
import 'package:language_islands_app/features/settings/providers/app_settings_controller.dart';

/// Wynik rozwiązania celu uruchomienia sesji z `NextSessionPlan`.
class CoachLaunchTarget {
  const CoachLaunchTarget({
    required this.collection,
    required this.focusSentenceIds,
    required this.sentenceOwnerCollectionIds,
    required this.preset,
  });

  final SentenceCollection collection;
  final List<String> focusSentenceIds;
  final Map<String, String> sentenceOwnerCollectionIds;
  final SessionPreset preset;
}

class AiCoachMetrics14d {
  const AiCoachMetrics14d({
    this.sessionsCount = 0,
    this.masteryLossesCount = 0,
    this.promotedToFiveCount = 0,
    this.jawFatigueCount = 0,
  });

  final int sessionsCount;
  final int masteryLossesCount;
  final int promotedToFiveCount;
  final int jawFatigueCount;
}

class AiCoachState {
  const AiCoachState({
    this.reports = const [],
    this.recentLogs = const [],
    this.metrics = const AiCoachMetrics14d(),
    this.isLoading = false,
    this.isRequestingOracle = false,
    this.errorMessage,
    this.infoMessage,
  });

  final List<AiCoachReport> reports;
  final List<CompletedSessionLog> recentLogs;
  final AiCoachMetrics14d metrics;
  final bool isLoading;
  final bool isRequestingOracle;
  final String? errorMessage;
  final String? infoMessage;

  AiCoachReport? get latestReportWithPlan {
    for (final report in reports) {
      if (report.nextSessionPlan != null) return report;
    }
    return null;
  }

  AiCoachState copyWith({
    List<AiCoachReport>? reports,
    List<CompletedSessionLog>? recentLogs,
    AiCoachMetrics14d? metrics,
    bool? isLoading,
    bool? isRequestingOracle,
    String? errorMessage,
    bool clearError = false,
    String? infoMessage,
    bool clearInfo = false,
  }) {
    return AiCoachState(
      reports: reports ?? this.reports,
      recentLogs: recentLogs ?? this.recentLogs,
      metrics: metrics ?? this.metrics,
      isLoading: isLoading ?? this.isLoading,
      isRequestingOracle: isRequestingOracle ?? this.isRequestingOracle,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
    );
  }
}

final aiCoachControllerProvider =
    NotifierProvider<AiCoachController, AiCoachState>(
  AiCoachController.new,
);

class AiCoachController extends Notifier<AiCoachState> {
  @override
  AiCoachState build() {
    ref.watch(defaultTargetLanguageProvider);
    unawaited(refresh());
    return const AiCoachState(isLoading: true);
  }

  String _activeLanguage() {
    final raw = ref.read(defaultTargetLanguageProvider).valueOrNull ??
        ref
            .read(languageSettingsRepositoryProvider)
            .currentDefaultTargetLanguage;
    final normalized = raw.trim().toLowerCase();
    return normalized.isEmpty ? 'ja' : normalized;
  }

  bool _matchesLogLanguage(
    CompletedSessionLog log,
    String activeLang,
    Map<String, String> collectionLangById,
  ) {
    final explicit = log.languageCode?.trim().toLowerCase();
    if (explicit != null && explicit.isNotEmpty) {
      return explicit == activeLang;
    }
    if (log.collectionIds.isNotEmpty) {
      for (final colId in log.collectionIds) {
        if (collectionLangById[colId] == activeLang) return true;
      }
      if (log.collectionIds.any((id) => collectionLangById.containsKey(id))) {
        return false;
      }
    }
    return false;
  }

  bool _matchesReportLanguage(
    AiCoachReport report,
    String activeLang,
    Map<String, String> collectionLangById,
  ) {
    final explicit = report.languageCode?.trim().toLowerCase();
    if (explicit != null && explicit.isNotEmpty) {
      return explicit == activeLang;
    }
    final planColId = report.nextSessionPlan?.collectionId;
    if (planColId != null && collectionLangById.containsKey(planColId)) {
      return collectionLangById[planColId] == activeLang;
    }
    return activeLang == 'ja';
  }

  Future<void> refresh() async {
    try {
      final activeLang = _activeLanguage();
      final collections =
          ref.read(collectionsControllerProvider).valueOrNull ??
              await ref.read(collectionRepositoryProvider).loadAll();
      final collectionLangById = <String, String>{
        for (final c in collections)
          c.id: c.effectiveTargetLanguage.trim().toLowerCase(),
      };
      final allReports =
          await ref.read(aiReportRepositoryProvider).loadReports();
      final allLogs =
          await ref.read(sessionLogRepositoryProvider).recentLogs(days: 14);
      final reports = allReports
          .where((r) => _matchesReportLanguage(r, activeLang, collectionLangById))
          .toList();
      final logs = allLogs
          .where((l) => _matchesLogLanguage(l, activeLang, collectionLangById))
          .toList();
      state = state.copyWith(
        reports: reports,
        recentLogs: logs,
        metrics: _computeMetrics(logs),
        isLoading: false,
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Nie udało się wczytać danych AI Coach: $e',
      );
    }
  }

  AiCoachMetrics14d _computeMetrics(List<CompletedSessionLog> logs) {
    var masteryLosses = 0;
    var promotedToFive = 0;
    var jawFatigue = 0;
    for (final log in logs) {
      masteryLosses += log.masteryLossesCount;
      promotedToFive += log.promotedToFiveCount;
      if (log.selfAssessment?.jawFatigue == true) {
        jawFatigue++;
      }
    }
    return AiCoachMetrics14d(
      sessionsCount: logs.length,
      masteryLossesCount: masteryLosses,
      promotedToFiveCount: promotedToFive,
      jawFatigueCount: jawFatigue,
    );
  }

  Future<Map<String, dynamic>> _buildContextPayload() async {
    final logs =
        await ref.read(sessionLogRepositoryProvider).recentLogs(days: 14);
    final collections =
        ref.read(collectionsControllerProvider).valueOrNull ??
            await ref.read(collectionRepositoryProvider).loadAll();
    final idols = ref.read(accentIdolsControllerProvider).valueOrNull ??
        const <AccentIdol>[];

    AccentIdol? activeIdol;
    final activeLang = _activeLanguage();
    for (final idol in idols) {
      if (idol.languageCode.trim().toLowerCase() == activeLang &&
          idol.isActiveForLanguage) {
        activeIdol = idol;
        break;
      }
    }
    activeIdol ??= idols
        .where((e) => e.languageCode.trim().toLowerCase() == activeLang)
        .firstOrNull;

    return AiCoachContextBuilder.buildContext(
      logs: logs,
      collections: collections,
      activeIdol: activeIdol,
      activeLanguageCode: activeLang,
    );
  }

  /// Buduje gotowy prompt + zanonimizowany JSON do skopiowania do schowka.
  Future<String> buildClipboardPromptText({
    String action = 'next_session_plan',
  }) async {
    final ctx = await _buildContextPayload();
    return AiCoachContextBuilder.buildClipboardPrompt(
      contextJson: ctx,
      action: action,
    );
  }

  /// Wysyła zapytanie analityczne do Oracle Cloud (`POST /api/coach/analyze`).
  Future<void> requestOracleReport({required String action}) async {
    if (state.isRequestingOracle) return;
    state = state.copyWith(
      isRequestingOracle: true,
      clearError: true,
      clearInfo: true,
    );
    try {
      final settings = ref.read(appSettingsProvider).valueOrNull ??
          await ref.read(appSettingsProvider.future);
      final keys = ref.read(localApiKeysProvider).valueOrNull ??
          await ref.read(localApiKeysProvider.future);

      final activeLang = _activeLanguage();
      final contextPayload = await _buildContextPayload();
      final report =
          (await ref.read(aiCoachServiceProvider).requestOracleAnalysis(
                    baseUrl: settings?.oracleServerUrl ?? '',
                    authToken: keys?.oracleAuthToken ?? '',
                    action: action,
                    contextPayload: contextPayload,
                  ))
              .copyWith(languageCode: activeLang);

      await ref.read(aiReportRepositoryProvider).saveReport(report);
      await refresh();
      state = state.copyWith(
        isRequestingOracle: false,
        infoMessage: 'Zapisano nowy raport AI Coach.',
      );
    } on AiCoachException catch (e) {
      state = state.copyWith(
        isRequestingOracle: false,
        errorMessage: e.message,
      );
    } catch (e) {
      state = state.copyWith(
        isRequestingOracle: false,
        errorMessage: 'Nieoczekiwany błąd AI Coach: $e',
      );
    }
  }

  /// Parsuje i zapisuje ręcznie wklejony plan JSON jako raport `manual_import`.
  Future<AiCoachReport> importManualPlanJson(String rawInput) async {
    final activeLang = _activeLanguage();
    final plan = ref.read(aiCoachServiceProvider).parseImportedPlanJson(rawInput);
    final report = AiCoachReport(
      id: 'rep_${DateTime.now().microsecondsSinceEpoch}',
      createdAt: DateTime.now().toUtc(),
      reportType: 'manual_import',
      source: 'manual_clipboard',
      summaryMarkdown: plan.coachRationale.isNotEmpty
          ? plan.coachRationale
          : 'Zaimportowany plan sesji (${plan.focusSentenceIds.length} zdań).',
      keyFindings: [
        if (plan.focusSentenceIds.isNotEmpty)
          'Wybrane zdania: ${plan.focusSentenceIds.length}',
        'Tempo: ${plan.recommendedSpeed.toStringAsFixed(1)}x · Reps: ${plan.recommendedReps}',
      ],
      nextSessionPlan: plan,
      regressionsAnalyzed: state.metrics.masteryLossesCount,
      sessionsAnalyzed: state.metrics.sessionsCount,
      languageCode: activeLang,
    );

    await ref.read(aiReportRepositoryProvider).saveReport(report);
    await refresh();
    state = state.copyWith(
      clearError: true,
      infoMessage: 'Zaimportowano plan sesji JSON.',
    );
    return report;
  }

  Future<void> deleteReport(String id) async {
    await ref.read(aiReportRepositoryProvider).deleteReport(id);
    await refresh();
  }

  /// Rozwiązuje `NextSessionPlan` do konkretnej kolekcji (lub syntetycznej
  /// kolekcji przekrojowej z mapą właścicieli `sentenceOwnerCollectionIds`).
  static CoachLaunchTarget resolveLaunchTarget(
    NextSessionPlan plan,
    List<SentenceCollection> collections,
  ) {
    final collectionById = {for (final c in collections) c.id: c};
    final preferredCol = plan.collectionId != null
        ? collectionById[plan.collectionId!]
        : null;

    final matchedSentences = <Sentence>[];
    final ownerMap = <String, String>{};
    final ownerIdsOrder = <String>{};
    final seenSentenceIds = <String>{};

    for (final rawId in plan.focusSentenceIds) {
      final id = rawId.trim();
      if (id.isEmpty || !seenSentenceIds.add(id)) continue;

      Sentence? found;
      String? ownerId;

      if (preferredCol != null) {
        for (final s in preferredCol.sentences) {
          if (s.id == id) {
            found = s;
            ownerId = preferredCol.id;
            break;
          }
        }
      }

      if (found == null) {
        for (final col in collections) {
          for (final s in col.sentences) {
            if (s.id == id) {
              found = s;
              ownerId = col.id;
              break;
            }
          }
          if (found != null) break;
        }
      }

      if (found != null && ownerId != null) {
        matchedSentences.add(found);
        ownerMap[found.id] = ownerId;
        ownerIdsOrder.add(ownerId);
      }
    }

    if (matchedSentences.isNotEmpty) {
      if (ownerIdsOrder.length == 1) {
        final singleOwner = collectionById[ownerIdsOrder.first]!;
        return CoachLaunchTarget(
          collection: singleOwner,
          focusSentenceIds: matchedSentences.map((s) => s.id).toList(),
          sentenceOwnerCollectionIds: ownerMap,
          preset: plan.toSessionPreset(),
        );
      }

      // Sesja przekrojowa z kilku wysp naraz — syntetyczna kolekcja robocza
      // z mapą `sentenceOwnerCollectionIds`, dzięki czemu każda ocena zapisze się
      // w pliku właściwej kolekcji.
      final firstOwner = collectionById[ownerIdsOrder.first]!;
      final synthetic = SentenceCollection(
        id: 'coach_cross_${DateTime.now().microsecondsSinceEpoch}',
        title: 'Sesja AI Coach (${ownerIdsOrder.length} wyspy)',
        cefrLevel: firstOwner.cefrLevel,
        tags: const ['ai-coach'],
        isCustomIsland: true,
        targetLanguage: firstOwner.targetLanguage,
        translationLanguage: firstOwner.translationLanguage,
        warmupAudioPath: plan.warmupClipRelativePath,
        sentences: matchedSentences,
      );
      return CoachLaunchTarget(
        collection: synthetic,
        focusSentenceIds: matchedSentences.map((s) => s.id).toList(),
        sentenceOwnerCollectionIds: ownerMap,
        preset: plan.toSessionPreset(),
      );
    }

    if (preferredCol != null && preferredCol.sentences.isNotEmpty) {
      return CoachLaunchTarget(
        collection: preferredCol,
        focusSentenceIds: const [],
        sentenceOwnerCollectionIds: const {},
        preset: plan.toSessionPreset(),
      );
    }

    throw StateError(
      'Żadne ze wskazanych zdań ani kolekcji w planie nie istnieje lokalnie.',
    );
  }
}
