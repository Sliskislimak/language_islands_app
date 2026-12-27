import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/media_backend_models.dart';
import 'package:language_islands_app/core/models/native_vault_models.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/accent/native_vault_importer.dart';
import 'package:language_islands_app/core/services/accent/transcript_prompt_builder.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';

class NativeVaultState {
  const NativeVaultState({
    this.vaultData = const NativeVaultData(),
    this.remoteTranscripts = const [],
    this.capabilities,
    this.activeJob,
    this.isLoadingRemote = false,
    this.isSlicing = false,
    this.sliceProgressStep,
    this.sliceCompleted = 0,
    this.sliceTotal = 0,
    this.selectedCefrLevel = 'A1',
    this.errorMessage,
    this.statusMessage,
  });

  final NativeVaultData vaultData;
  final List<RemoteTranscriptSummary> remoteTranscripts;
  final MediaBackendCapabilities? capabilities;
  final TranscriptJobStatus? activeJob;
  final bool isLoadingRemote;
  final bool isSlicing;
  final String? sliceProgressStep;
  final int sliceCompleted;
  final int sliceTotal;
  final String selectedCefrLevel;
  final String? errorMessage;
  final String? statusMessage;

  NativeVaultState copyWith({
    NativeVaultData? vaultData,
    List<RemoteTranscriptSummary>? remoteTranscripts,
    MediaBackendCapabilities? capabilities,
    bool clearCapabilities = false,
    TranscriptJobStatus? activeJob,
    bool clearActiveJob = false,
    bool? isLoadingRemote,
    bool? isSlicing,
    String? sliceProgressStep,
    bool clearSliceProgressStep = false,
    int? sliceCompleted,
    int? sliceTotal,
    String? selectedCefrLevel,
    String? errorMessage,
    bool clearErrorMessage = false,
    String? statusMessage,
    bool clearStatusMessage = false,
  }) {
    return NativeVaultState(
      vaultData: vaultData ?? this.vaultData,
      remoteTranscripts: remoteTranscripts ?? this.remoteTranscripts,
      capabilities:
          clearCapabilities ? null : (capabilities ?? this.capabilities),
      activeJob: clearActiveJob ? null : (activeJob ?? this.activeJob),
      isLoadingRemote: isLoadingRemote ?? this.isLoadingRemote,
      isSlicing: isSlicing ?? this.isSlicing,
      sliceProgressStep: clearSliceProgressStep
          ? null
          : (sliceProgressStep ?? this.sliceProgressStep),
      sliceCompleted: sliceCompleted ?? this.sliceCompleted,
      sliceTotal: sliceTotal ?? this.sliceTotal,
      selectedCefrLevel: selectedCefrLevel ?? this.selectedCefrLevel,
      errorMessage:
          clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      statusMessage:
          clearStatusMessage ? null : (statusMessage ?? this.statusMessage),
    );
  }
}

final nativeVaultControllerProvider =
    NotifierProvider<NativeVaultController, NativeVaultState>(
  NativeVaultController.new,
);

class NativeVaultController extends Notifier<NativeVaultState> {
  static const TranscriptPromptBuilder _promptBuilder =
      TranscriptPromptBuilder();
  static const NativeVaultImporter _importer = NativeVaultImporter();

  Timer? _pollTimer;
  bool _disposed = false;

  @override
  NativeVaultState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _stopPolling();
    });
    Future.microtask(refreshVault);
    return const NativeVaultState();
  }

  void setSelectedCefrLevel(String level) {
    final normalized = level.trim().toUpperCase();
    if (normalized.isEmpty) return;
    state = state.copyWith(selectedCefrLevel: normalized);
  }

  void clearMessages() {
    state = state.copyWith(
      clearErrorMessage: true,
      clearStatusMessage: true,
    );
  }

  Future<void> refreshVault() async {
    final repo = ref.read(nativeVaultRepositoryProvider);
    final data = await repo.loadVault();
    if (_disposed) return;
    state = state.copyWith(vaultData: data);
  }

  Future<void> refreshRemoteTranscripts() async {
    final policy = ref.read(featureAccessPolicyProvider);
    final decision = policy.cloudTranscriptionAccess;
    if (!decision.isAllowed) {
      state = state.copyWith(
        isLoadingRemote: false,
        remoteTranscripts: const [],
        statusMessage: decision.reason,
        clearErrorMessage: true,
      );
      return;
    }

    state = state.copyWith(
      isLoadingRemote: true,
      clearErrorMessage: true,
    );

    final backend = ref.read(mediaProcessingBackendProvider);
    try {
      final caps = await backend.checkCapabilities();
      if (_disposed) return;

      if (!caps.supportsTranscripts) {
        state = state.copyWith(
          isLoadingRemote: false,
          capabilities: caps,
          remoteTranscripts: const [],
          errorMessage:
              'Serwer przetwarzania audio nie obsługuje jeszcze endpointu transkrypcji.',
        );
        return;
      }

      final transcripts = await backend.listTranscripts();
      if (_disposed) return;

      state = state.copyWith(
        isLoadingRemote: false,
        capabilities: caps,
        remoteTranscripts: List<RemoteTranscriptSummary>.unmodifiable(
          transcripts,
        ),
        clearErrorMessage: true,
      );
    } on MediaBackendException catch (e) {
      if (_disposed) return;
      state = state.copyWith(
        isLoadingRemote: false,
        errorMessage: e.message,
      );
    } catch (e) {
      if (_disposed) return;
      state = state.copyWith(
        isLoadingRemote: false,
        errorMessage: 'Nie udało się pobrać listy transkrypcji: $e',
      );
    }
  }

  Future<void> submitUrlTranscriptJob({
    required String audioUrl,
    required String language,
    String? title,
  }) async {
    final policy = ref.read(featureAccessPolicyProvider);
    final decision = policy.cloudTranscriptionAccess;
    if (!decision.isAllowed) {
      state = state.copyWith(errorMessage: decision.reason);
      return;
    }

    state = state.copyWith(
      isLoadingRemote: true,
      clearErrorMessage: true,
      clearStatusMessage: true,
    );

    final backend = ref.read(mediaProcessingBackendProvider);
    try {
      final jobId = await backend.submitTranscriptUrlJob(
        audioUrl: audioUrl,
        language: language,
        title: title,
      );
      if (_disposed) return;
      state = state.copyWith(
        isLoadingRemote: false,
        activeJob: TranscriptJobStatus(
          jobId: jobId,
          status: 'queued',
          progress: 5,
        ),
        statusMessage: 'Zlecono transkrypcję audio (zadanie $jobId).',
      );
      _startPolling(jobId);
    } on MediaBackendException catch (e) {
      if (_disposed) return;
      state = state.copyWith(
        isLoadingRemote: false,
        errorMessage: e.message,
      );
    } catch (e) {
      if (_disposed) return;
      state = state.copyWith(
        isLoadingRemote: false,
        errorMessage: 'Nie udało się wysłać zadania transkrypcji: $e',
      );
    }
  }

  Future<void> submitLocalFileTranscriptJob({
    required String filePath,
    required String language,
    String? title,
  }) async {
    final policy = ref.read(featureAccessPolicyProvider);
    final decision = policy.cloudTranscriptionAccess;
    if (!decision.isAllowed) {
      state = state.copyWith(errorMessage: decision.reason);
      return;
    }

    state = state.copyWith(
      isLoadingRemote: true,
      clearErrorMessage: true,
      clearStatusMessage: true,
    );

    final backend = ref.read(mediaProcessingBackendProvider);
    try {
      final jobId = await backend.submitTranscriptLocalFileJob(
        filePath: filePath,
        language: language,
        title: title,
      );
      if (_disposed) return;
      state = state.copyWith(
        isLoadingRemote: false,
        activeJob: TranscriptJobStatus(
          jobId: jobId,
          status: 'queued',
          progress: 5,
        ),
        statusMessage: 'Wysłano plik do transkrypcji (zadanie $jobId).',
      );
      _startPolling(jobId);
    } on MediaBackendException catch (e) {
      if (_disposed) return;
      state = state.copyWith(
        isLoadingRemote: false,
        errorMessage: e.message,
      );
    } catch (e) {
      if (_disposed) return;
      state = state.copyWith(
        isLoadingRemote: false,
        errorMessage: 'Nie udało się wysłać pliku audio: $e',
      );
    }
  }

  Future<String> buildPromptForRemoteTranscript(
    String transcriptId, {
    required String activeCefrLevel,
    String translationLanguage = 'pl',
    List<String> userBlindSpots = const [],
  }) async {
    final policy = ref.read(featureAccessPolicyProvider);
    final decision = policy.cloudTranscriptionAccess;
    if (!decision.isAllowed) {
      throw MediaBackendException(
        MediaBackendErrorType.offlineMode,
        decision.reason,
      );
    }

    final backend = ref.read(mediaProcessingBackendProvider);
    final transcript = await backend.fetchTranscript(transcriptId);
    return _promptBuilder.buildMultiLevelExtractionPrompt(
      transcript: transcript,
      activeCefrLevel: activeCefrLevel,
      translationLanguage: translationLanguage,
      userBlindSpots: userBlindSpots,
    );
  }

  Future<NativeVaultImportResult> importMultiLevelJson(
    String rawJson, {
    String? fallbackTranscriptId,
    String? fallbackLanguageCode,
    int? maxDurationMs,
  }) async {
    final activeLang = fallbackLanguageCode?.trim().toLowerCase() ??
        ref.read(defaultTargetLanguageProvider).valueOrNull?.trim().toLowerCase() ??
        ref
            .read(languageSettingsRepositoryProvider)
            .currentDefaultTargetLanguage
            .trim()
            .toLowerCase();

    final parsed = _importer.parseJson(
      rawJson,
      fallbackLanguageCode: activeLang.isEmpty ? 'ru' : activeLang,
      fallbackTranscriptId: fallbackTranscriptId,
      maxDurationMs: maxDurationMs,
    );

    final repo = ref.read(nativeVaultRepositoryProvider);
    var updated = await repo.upsertSentences(
      parsed.sentences,
      preserveActivatedState: true,
    );
    if (parsed.accentLoops.isNotEmpty) {
      updated = await repo.upsertAccentLoops(parsed.accentLoops);
    }

    if (!_disposed) {
      final levelSummary = ['A1', 'A2', 'B1', 'B2']
          .where((lvl) => (parsed.countsByLevel[lvl] ?? 0) > 0)
          .map((lvl) => '$lvl (${parsed.countsByLevel[lvl]})')
          .join(', ');
      final parts = <String>[
        if (levelSummary.isNotEmpty) levelSummary,
        if (parsed.accentLoops.isNotEmpty)
          'Pętle (${parsed.accentLoops.length})',
      ];
      state = state.copyWith(
        vaultData: updated,
        clearErrorMessage: true,
        statusMessage: 'Zaimportowano: ${parts.join(', ')}.',
      );
    }

    return parsed;
  }

  Future<SentenceCollection?> sliceAndDownloadSelected({
    required String transcriptId,
    required List<VaultSentenceItem> selectedItems,
    required String islandTitle,
    required String cefrLevel,
    String translationLanguage = 'pl',
    bool extractWarmupClip = false,
    VaultAccentLoop? warmupLoop,
  }) async {
    final policy = ref.read(featureAccessPolicyProvider);
    final decision = policy.cloudAudioSlicingAccess;
    if (!decision.isAllowed) {
      state = state.copyWith(errorMessage: decision.reason);
      return null;
    }

    if (selectedItems.isEmpty && !(extractWarmupClip && warmupLoop != null)) {
      state = state.copyWith(
        errorMessage: 'Wybierz co najmniej jedno zdanie lub pętlę do wycięcia.',
      );
      return null;
    }

    final targetLang = selectedItems.isNotEmpty
        ? selectedItems.first.languageCode
        : (warmupLoop?.languageCode ??
            ref
                .read(defaultTargetLanguageProvider)
                .valueOrNull
                ?.trim()
                .toLowerCase() ??
            'ru');

    final sourceLabel = selectedItems.isNotEmpty
        ? selectedItems.first.audioSourceLabel
        : warmupLoop?.title;

    state = state.copyWith(
      isSlicing: true,
      sliceProgressStep: 'Cięcie audio na serwerze...',
      sliceCompleted: 0,
      sliceTotal: selectedItems.length + (extractWarmupClip ? 1 : 0),
      clearErrorMessage: true,
      clearStatusMessage: true,
    );

    final backend = ref.read(mediaProcessingBackendProvider);
    final repo = ref.read(nativeVaultRepositoryProvider);

    try {
      final sliceRequest = TranscriptSliceRequest(
        islandTitle: islandTitle.trim().isEmpty
            ? 'Wyspa Native ($cefrLevel)'
            : islandTitle.trim(),
        targetLanguage: targetLang,
        translationLanguage: translationLanguage.trim().toLowerCase(),
        cefrLevel: cefrLevel.trim().toUpperCase(),
        audioSourceLabel: sourceLabel,
        extractWarmupClip: extractWarmupClip && warmupLoop != null,
        warmupStartMs: extractWarmupClip ? warmupLoop?.startMs : null,
        warmupEndMs: extractWarmupClip ? warmupLoop?.endMs : null,
        items: selectedItems
            .map(
              (item) => TranscriptSliceItemRequest(
                vaultId: item.vaultId,
                startMs: item.startMs,
                endMs: item.endMs,
                targetText: item.targetText,
                phoneticReading: item.phoneticReading,
                sourceText: item.sourceText,
                notes: item.notes,
                emojis: item.emojis,
              ),
            )
            .toList(),
      );

      final sliceResult = await backend.requestSlice(
        transcriptId,
        sliceRequest,
      );
      if (_disposed) return null;

      final downloaded = await backend.downloadIslandOffline(
        islandId: sliceResult.islandId,
        onProgress: (completed, total, step) {
          if (_disposed) return;
          state = state.copyWith(
            sliceCompleted: completed,
            sliceTotal: total,
            sliceProgressStep: step,
          );
        },
      );
      if (_disposed) return null;

      await ref
          .read(collectionsControllerProvider.notifier)
          .saveCollection(downloaded);

      final activatedIds = selectedItems.map((e) => e.vaultId).toList();
      final updatedVault = activatedIds.isNotEmpty
          ? await repo.markActivated(activatedIds, downloaded.id)
          : await repo.loadVault();

      if (_disposed) return downloaded;
      state = state.copyWith(
        vaultData: updatedVault,
        isSlicing: false,
        clearSliceProgressStep: true,
        sliceCompleted: 0,
        sliceTotal: 0,
        clearErrorMessage: true,
        statusMessage:
            'Pobrano wyspę „${downloaded.title}” (${downloaded.sentences.length} zdań).',
      );
      return downloaded;
    } on MediaBackendException catch (e) {
      if (_disposed) return null;
      state = state.copyWith(
        isSlicing: false,
        clearSliceProgressStep: true,
        errorMessage: e.message,
      );
      return null;
    } catch (e) {
      if (_disposed) return null;
      state = state.copyWith(
        isSlicing: false,
        clearSliceProgressStep: true,
        errorMessage: 'Błąd podczas cięcia i pobierania wyspy: $e',
      );
      return null;
    }
  }

  Future<void> archiveItems(List<String> vaultIds) async {
    final repo = ref.read(nativeVaultRepositoryProvider);
    final updated = await repo.archiveSentences(vaultIds);
    if (_disposed) return;
    state = state.copyWith(
      vaultData: updated,
      statusMessage: 'Zarchiwizowano ${vaultIds.length} wpisów.',
    );
  }

  Future<void> deleteRemoteTranscript(
    String transcriptId, {
    bool deleteVaultItems = false,
  }) async {
    final policy = ref.read(featureAccessPolicyProvider);
    if (!policy.cloudTranscriptionAccess.isAllowed) {
      state = state.copyWith(
        errorMessage: policy.cloudTranscriptionAccess.reason,
      );
      return;
    }

    final backend = ref.read(mediaProcessingBackendProvider);
    try {
      await backend.deleteTranscript(transcriptId);
      if (deleteVaultItems) {
        final updated = await ref
            .read(nativeVaultRepositoryProvider)
            .deleteByTranscriptId(transcriptId);
        if (!_disposed) {
          state = state.copyWith(vaultData: updated);
        }
      }
      if (_disposed) return;
      final remaining = state.remoteTranscripts
          .where((t) => t.transcriptId != transcriptId)
          .toList();
      state = state.copyWith(
        remoteTranscripts: List<RemoteTranscriptSummary>.unmodifiable(remaining),
        statusMessage: 'Usunięto transkrypcję z serwera.',
        clearErrorMessage: true,
      );
    } on MediaBackendException catch (e) {
      if (_disposed) return;
      state = state.copyWith(errorMessage: e.message);
    }
  }

  void _startPolling(String jobId) {
    _stopPolling();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (_disposed) {
        _stopPolling();
        return;
      }
      final backend = ref.read(mediaProcessingBackendProvider);
      try {
        final status = await backend.fetchTranscriptJobStatus(jobId);
        if (_disposed) return;
        state = state.copyWith(activeJob: status);
        if (status.isTerminal) {
          _stopPolling();
          if (status.isReady) {
            state = state.copyWith(
              statusMessage: 'Transkrypcja gotowa do skopiowania.',
            );
            await refreshRemoteTranscripts();
          } else if (status.isFailed) {
            state = state.copyWith(
              errorMessage: status.error ?? 'Zadanie transkrypcji nie powiodło się.',
            );
          }
        }
      } on MediaBackendException catch (e) {
        _stopPolling();
        if (!_disposed) {
          state = state.copyWith(errorMessage: e.message);
        }
      }
    });
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }
}
