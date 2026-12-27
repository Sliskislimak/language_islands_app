import 'package:language_islands_app/core/models/media_backend_models.dart';
import 'package:language_islands_app/core/models/oracle_island_models.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';

/// Port (Hexagonal Architecture) abstracting remote media processing:
/// server capability discovery, STT transcription jobs, transcript inspection,
/// on-demand FFmpeg audio slicing, and offline island package downloads.
abstract class MediaProcessingBackend {
  String get backendId;

  Future<MediaBackendCapabilities> checkCapabilities();

  Future<String> submitTranscriptUrlJob({
    required String audioUrl,
    required String language,
    String? title,
    String sourceType = 'app_upload',
  });

  Future<String> submitTranscriptLocalFileJob({
    required String filePath,
    required String language,
    String? title,
    String sourceType = 'app_upload',
  });

  Future<TranscriptJobStatus> fetchTranscriptJobStatus(String jobId);

  Future<List<RemoteTranscriptSummary>> listTranscripts();

  Future<RemoteTranscript> fetchTranscript(String transcriptId);

  Future<void> deleteTranscript(String transcriptId);

  Future<TranscriptSliceResult> requestSlice(
    String transcriptId,
    TranscriptSliceRequest request,
  );

  Future<List<OracleReadyIsland>> listReadyIslands();

  Future<SentenceCollection> downloadIslandOffline({
    required String islandId,
    SentenceCollection? existingCollection,
    void Function(int completed, int total, String currentStep)? onProgress,
    bool Function()? isCancelled,
  });
}
