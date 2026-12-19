import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/oracle_island_models.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/settings/providers/app_settings_controller.dart';

class OracleSyncState {
  const OracleSyncState({
    this.readyIslands = const [],
    this.isLoadingReady = false,
    this.readyError,
    this.downloadingIslandId,
    this.downloadCompleted = 0,
    this.downloadTotal = 0,
    this.downloadStep = '',
    this.downloadMessage,
    this.downloadError,
    this.lastDownloadedCollection,
    this.isSubmittingJob = false,
    this.submitError,
    this.activeJob,
  });

  final List<OracleReadyIsland> readyIslands;
  final bool isLoadingReady;
  final String? readyError;

  final String? downloadingIslandId;
  final int downloadCompleted;
  final int downloadTotal;
  final String downloadStep;
  final String? downloadMessage;
  final String? downloadError;
  final SentenceCollection? lastDownloadedCollection;

  final bool isSubmittingJob;
  final String? submitError;
  final OracleJobStatus? activeJob;

  bool get isDownloading => downloadingIslandId != null;

  OracleSyncState copyWith({
    List<OracleReadyIsland>? readyIslands,
    bool? isLoadingReady,
    String? readyError,
    bool clearReadyError = false,
    String? downloadingIslandId,
    bool clearDownloadingIslandId = false,
    int? downloadCompleted,
    int? downloadTotal,
    String? downloadStep,
    String? downloadMessage,
    bool clearDownloadMessage = false,
    String? downloadError,
    bool clearDownloadError = false,
    SentenceCollection? lastDownloadedCollection,
    bool clearLastDownloadedCollection = false,
    bool? isSubmittingJob,
    String? submitError,
    bool clearSubmitError = false,
    OracleJobStatus? activeJob,
    bool clearActiveJob = false,
  }) {
    return OracleSyncState(
      readyIslands: readyIslands ?? this.readyIslands,
      isLoadingReady: isLoadingReady ?? this.isLoadingReady,
      readyError: clearReadyError ? null : (readyError ?? this.readyError),
      downloadingIslandId: clearDownloadingIslandId
          ? null
          : (downloadingIslandId ?? this.downloadingIslandId),
      downloadCompleted: downloadCompleted ?? this.downloadCompleted,
      downloadTotal: downloadTotal ?? this.downloadTotal,
      downloadStep: downloadStep ?? this.downloadStep,
      downloadMessage: clearDownloadMessage
          ? null
          : (downloadMessage ?? this.downloadMessage),
      downloadError:
          clearDownloadError ? null : (downloadError ?? this.downloadError),
      lastDownloadedCollection: clearLastDownloadedCollection
          ? null
          : (lastDownloadedCollection ?? this.lastDownloadedCollection),
      isSubmittingJob: isSubmittingJob ?? this.isSubmittingJob,
      submitError: clearSubmitError ? null : (submitError ?? this.submitError),
      activeJob: clearActiveJob ? null : (activeJob ?? this.activeJob),
    );
  }
}

final oracleSyncControllerProvider =
    NotifierProvider<OracleSyncController, OracleSyncState>(
  OracleSyncController.new,
);

class OracleSyncController extends Notifier<OracleSyncState> {
  Timer? _pollTimer;
  bool _cancelRequested = false;

  @override
  OracleSyncState build() {
    ref.onDispose(() {
      _stopPolling();
      _cancelRequested = true;
    });
    return const OracleSyncState();
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<(String baseUrl, String token)> _readCredentials() async {
    final settings = await ref.read(appSettingsProvider.future);
    final keys = await ref.read(localApiKeysProvider.future);
    return (settings.oracleServerUrl.trim(), keys.oracleAuthToken.trim());
  }

  Future<void> refreshReadyIslands() async {
    state = state.copyWith(isLoadingReady: true, clearReadyError: true);
    try {
      final (baseUrl, token) = await _readCredentials();
      final islands = await ref
          .read(oracleIslandServiceProvider)
          .fetchReadyIslands(baseUrl: baseUrl, authToken: token);
      state = state.copyWith(
        readyIslands: islands,
        isLoadingReady: false,
        clearReadyError: true,
      );
    } catch (e) {
      state = state.copyWith(
        isLoadingReady: false,
        readyError: e.toString(),
      );
    }
  }

  void cancelDownload() {
    if (!state.isDownloading) return;
    _cancelRequested = true;
    state = state.copyWith(downloadStep: 'Anulowanie pobierania...');
  }

  Future<SentenceCollection?> downloadIsland(String islandId) async {
    if (state.isDownloading) return null;
    _cancelRequested = false;
    state = state.copyWith(
      downloadingIslandId: islandId,
      downloadCompleted: 0,
      downloadTotal: 1,
      downloadStep: 'Łączenie z serwerem...',
      clearDownloadError: true,
      clearDownloadMessage: true,
      clearLastDownloadedCollection: true,
    );

    try {
      final (baseUrl, token) = await _readCredentials();
      final existing =
          await ref.read(collectionRepositoryProvider).getById(islandId);

      final collection = await ref
          .read(oracleIslandServiceProvider)
          .downloadIslandOffline(
            baseUrl: baseUrl,
            authToken: token,
            islandId: islandId,
            existingCollection: existing,
            isCancelled: () => _cancelRequested,
            onProgress: (completed, total, step) {
              state = state.copyWith(
                downloadCompleted: completed,
                downloadTotal: total,
                downloadStep: step,
              );
            },
          );

      await ref
          .read(collectionsControllerProvider.notifier)
          .saveCollection(collection);

      state = state.copyWith(
        clearDownloadingIslandId: true,
        downloadMessage: 'Pobrano wyspę „${collection.title}” offline.',
        lastDownloadedCollection: collection,
      );
      return collection;
    } on OracleApiException catch (e) {
      if (e.isCancelled) {
        state = state.copyWith(
          clearDownloadingIslandId: true,
          downloadMessage: 'Pobieranie anulowane.',
          clearDownloadError: true,
        );
      } else {
        state = state.copyWith(
          clearDownloadingIslandId: true,
          downloadError: e.message,
        );
      }
      return null;
    } catch (e) {
      state = state.copyWith(
        clearDownloadingIslandId: true,
        downloadError: e.toString(),
      );
      return null;
    }
  }

  Future<void> submitUrlJob({
    required String audioUrl,
    required String targetLanguage,
    required String translationLanguage,
    required String cefrLevel,
    required int maxSentences,
    String? islandTitle,
    bool extractWarmupClip = true,
  }) async {
    _stopPolling();
    state = state.copyWith(isSubmittingJob: true, clearSubmitError: true);
    try {
      final (baseUrl, token) = await _readCredentials();
      final jobId = await ref.read(oracleIslandServiceProvider).submitUrlJob(
            baseUrl: baseUrl,
            authToken: token,
            audioUrl: audioUrl,
            targetLanguage: targetLanguage,
            translationLanguage: translationLanguage,
            cefrLevel: cefrLevel,
            maxSentences: maxSentences,
            islandTitle: islandTitle,
            extractWarmupClip: extractWarmupClip,
          );
      state = state.copyWith(
        isSubmittingJob: false,
        activeJob: OracleJobStatus(jobId: jobId, status: 'queued', progress: 0),
      );
      _startPolling(jobId);
    } catch (e) {
      state = state.copyWith(
        isSubmittingJob: false,
        submitError: e.toString(),
      );
    }
  }

  Future<void> submitLocalFileJob({
    required String filePath,
    required String targetLanguage,
    required String translationLanguage,
    required String cefrLevel,
    required int maxSentences,
    String? islandTitle,
    bool extractWarmupClip = true,
  }) async {
    _stopPolling();
    state = state.copyWith(isSubmittingJob: true, clearSubmitError: true);
    try {
      final (baseUrl, token) = await _readCredentials();
      final jobId =
          await ref.read(oracleIslandServiceProvider).submitLocalFileJob(
                baseUrl: baseUrl,
                authToken: token,
                filePath: filePath,
                targetLanguage: targetLanguage,
                translationLanguage: translationLanguage,
                cefrLevel: cefrLevel,
                maxSentences: maxSentences,
                islandTitle: islandTitle,
                extractWarmupClip: extractWarmupClip,
              );
      state = state.copyWith(
        isSubmittingJob: false,
        activeJob: OracleJobStatus(jobId: jobId, status: 'queued', progress: 0),
      );
      _startPolling(jobId);
    } catch (e) {
      state = state.copyWith(
        isSubmittingJob: false,
        submitError: e.toString(),
      );
    }
  }

  void _startPolling(String jobId) {
    _stopPolling();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      pollActiveJobNow();
    });
    unawaited(pollActiveJobNow());
  }

  Future<void> pollActiveJobNow() async {
    final currentJob = state.activeJob;
    if (currentJob == null) {
      _stopPolling();
      return;
    }
    try {
      final (baseUrl, token) = await _readCredentials();
      final status = await ref.read(oracleIslandServiceProvider).fetchJobStatus(
            baseUrl: baseUrl,
            authToken: token,
            jobId: currentJob.jobId,
          );
      state = state.copyWith(activeJob: status, clearSubmitError: true);
      if (status.isTerminal) {
        _stopPolling();
        if (status.isReady) {
          unawaited(refreshReadyIslands());
        }
      }
    } catch (e) {
      state = state.copyWith(submitError: e.toString());
    }
  }
}
