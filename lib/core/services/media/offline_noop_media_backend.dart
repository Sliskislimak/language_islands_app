import 'package:language_islands_app/core/models/media_backend_models.dart';
import 'package:language_islands_app/core/models/oracle_island_models.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/services/media/media_processing_backend.dart';

/// Safe no-op adapter for `BackendMode.offlineOnly`.
///
/// Allows the application to remain 100% functional offline without nullable
/// backend checks while returning explicit [MediaBackendErrorType.offlineMode]
/// errors for any remote operation.
class OfflineNoopMediaBackend implements MediaProcessingBackend {
  const OfflineNoopMediaBackend();

  static const MediaBackendException _offlineException = MediaBackendException(
    MediaBackendErrorType.offlineMode,
    'Aplikacja działa w trybie Offline-Only. Włącz serwer mediów w Ustawieniach, aby korzystać z funkcji chmurowych.',
  );

  @override
  String get backendId => 'offline_noop';

  @override
  Future<MediaBackendCapabilities> checkCapabilities() async {
    return MediaBackendCapabilities.offline();
  }

  @override
  Future<String> submitTranscriptUrlJob({
    required String audioUrl,
    required String language,
    String? title,
    String sourceType = 'app_upload',
  }) async {
    throw _offlineException;
  }

  @override
  Future<String> submitTranscriptLocalFileJob({
    required String filePath,
    required String language,
    String? title,
    String sourceType = 'app_upload',
  }) async {
    throw _offlineException;
  }

  @override
  Future<TranscriptJobStatus> fetchTranscriptJobStatus(String jobId) async {
    throw _offlineException;
  }

  @override
  Future<List<RemoteTranscriptSummary>> listTranscripts() async {
    throw _offlineException;
  }

  @override
  Future<RemoteTranscript> fetchTranscript(String transcriptId) async {
    throw _offlineException;
  }

  @override
  Future<void> deleteTranscript(String transcriptId) async {
    throw _offlineException;
  }

  @override
  Future<TranscriptSliceResult> requestSlice(
    String transcriptId,
    TranscriptSliceRequest request,
  ) async {
    throw _offlineException;
  }

  @override
  Future<List<OracleReadyIsland>> listReadyIslands() async {
    throw _offlineException;
  }

  @override
  Future<SentenceCollection> downloadIslandOffline({
    required String islandId,
    SentenceCollection? existingCollection,
    void Function(int completed, int total, String currentStep)? onProgress,
    bool Function()? isCancelled,
  }) async {
    throw _offlineException;
  }
}
