import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:language_islands_app/core/models/media_backend_models.dart';
import 'package:language_islands_app/core/models/oracle_island_models.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/services/media/media_processing_backend.dart';
import 'package:language_islands_app/core/services/oracle/oracle_island_service.dart';
import 'package:path/path.dart' as p;

/// Adapter implementing [MediaProcessingBackend] against a self-hosted media
/// server exposing `/api/islands/*` and `/api/transcripts/*`.
///
/// Delegates island listing and collision-free offline download to
/// [OracleIslandService] to avoid duplicating audio caching logic.
class SelfHostedMediaBackend implements MediaProcessingBackend {
  SelfHostedMediaBackend({
    required String baseUrl,
    required String authToken,
    http.Client? client,
    OracleIslandService? islandService,
  })  : _rawBaseUrl = baseUrl,
        _rawAuthToken = authToken,
        _client = client ?? http.Client(),
        _ownsClient = client == null,
        _islandService = islandService ?? OracleIslandService(client: client);

  final String _rawBaseUrl;
  final String _rawAuthToken;
  final http.Client _client;
  final bool _ownsClient;
  final OracleIslandService _islandService;

  static const Duration _jsonTimeout = Duration(seconds: 15);
  static const Duration _transferTimeout = Duration(seconds: 60);
  static const Set<String> _allowedAudioExtensions = {
    '.mp3',
    '.m4a',
    '.wav',
    '.ogg',
    '.flac',
    '.mp4',
  };

  @override
  String get backendId => 'self_hosted';

  @override
  Future<MediaBackendCapabilities> checkCapabilities() async {
    final normalizedUrl = _requireNormalizedBaseUrl();
    final token = _requireToken();

    final healthUri = Uri.parse('$normalizedUrl/api/islands/health');
    final healthResp = await _sendRequest(
      () => _client.get(healthUri, headers: const {'Accept': 'application/json'}),
      timeout: _jsonTimeout,
    );
    _throwIfHttpError(healthResp);
    final healthMap = _decodeJsonMap(healthResp.bodyBytes);
    final capabilities = MediaBackendCapabilities.fromMap(healthMap);

    final readyUri = Uri.parse('$normalizedUrl/api/islands/ready');
    final readyResp = await _sendRequest(
      () => _client.get(readyUri, headers: _authHeaders(token)),
      timeout: _jsonTimeout,
    );
    _throwIfHttpError(readyResp);

    return capabilities.copyWith(authVerified: true);
  }

  @override
  Future<String> submitTranscriptUrlJob({
    required String audioUrl,
    required String language,
    String? title,
    String sourceType = 'app_upload',
  }) async {
    final normalizedUrl = _requireNormalizedBaseUrl();
    final token = _requireToken();
    final trimmedUrl = audioUrl.trim();
    if (trimmedUrl.isEmpty) {
      throw const MediaBackendException(
        MediaBackendErrorType.invalidPayload,
        'Podaj adres URL pliku audio do transkrypcji.',
      );
    }

    final uri = Uri.parse('$normalizedUrl/api/transcripts/jobs');
    final body = jsonEncode({
      'audioUrl': trimmedUrl,
      'language': language.trim().toLowerCase(),
      if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      'sourceType': sourceType.trim().isEmpty ? 'app_upload' : sourceType.trim(),
    });

    final response = await _sendRequest(
      () => _client.post(
        uri,
        headers: {
          ..._authHeaders(token),
          'Content-Type': 'application/json',
        },
        body: body,
      ),
      timeout: _jsonTimeout,
    );
    _throwIfHttpError(
      response,
      acceptedCodes: const {200, 201, 202},
      map404ToUnsupported: true,
    );

    final map = _decodeJsonMap(response.bodyBytes);
    final jobId = (map['jobId'] ?? map['job_id'] ?? '').toString().trim();
    if (jobId.isEmpty) {
      throw const MediaBackendException(
        MediaBackendErrorType.invalidPayload,
        'Serwer nie zwrócił identyfikatora zadania transkrypcji (jobId).',
      );
    }
    return jobId;
  }

  @override
  Future<String> submitTranscriptLocalFileJob({
    required String filePath,
    required String language,
    String? title,
    String sourceType = 'app_upload',
  }) async {
    final normalizedUrl = _requireNormalizedBaseUrl();
    final token = _requireToken();
    final cleanedPath = OracleIslandService.cleanLocalFilePath(filePath);
    if (cleanedPath.isEmpty) {
      throw const MediaBackendException(
        MediaBackendErrorType.invalidPayload,
        'Podaj ścieżkę do lokalnego pliku audio.',
      );
    }

    final file = File(cleanedPath);
    if (!await file.exists()) {
      throw const MediaBackendException(
        MediaBackendErrorType.invalidPayload,
        'Wskazany plik audio nie istnieje.',
      );
    }

    final ext = p.extension(cleanedPath).toLowerCase();
    if (ext.isNotEmpty && !_allowedAudioExtensions.contains(ext)) {
      throw MediaBackendException(
        MediaBackendErrorType.invalidPayload,
        'Nieobsługiwany format pliku "$ext".',
      );
    }

    final uri = Uri.parse('$normalizedUrl/api/transcripts/jobs');
    final request = http.MultipartRequest('POST', uri)
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json'
      ..fields['language'] = language.trim().toLowerCase()
      ..fields['sourceType'] =
          sourceType.trim().isEmpty ? 'app_upload' : sourceType.trim();

    if (title != null && title.trim().isNotEmpty) {
      request.fields['title'] = title.trim();
    }

    request.files.add(await http.MultipartFile.fromPath('file', file.path));

    final streamed = await _sendStreamedRequest(
      () => _client.send(request),
      timeout: _transferTimeout,
    );
    final response = await http.Response.fromStream(streamed);
    _throwIfHttpError(
      response,
      acceptedCodes: const {200, 201, 202},
      map404ToUnsupported: true,
    );

    final map = _decodeJsonMap(response.bodyBytes);
    final jobId = (map['jobId'] ?? map['job_id'] ?? '').toString().trim();
    if (jobId.isEmpty) {
      throw const MediaBackendException(
        MediaBackendErrorType.invalidPayload,
        'Serwer nie zwrócił identyfikatora zadania transkrypcji (jobId).',
      );
    }
    return jobId;
  }

  @override
  Future<TranscriptJobStatus> fetchTranscriptJobStatus(String jobId) async {
    final normalizedUrl = _requireNormalizedBaseUrl();
    final token = _requireToken();
    final safeId = _requirePathSegment(jobId, label: 'jobId');

    final uri = Uri.parse(
      '$normalizedUrl/api/transcripts/jobs/${Uri.encodeComponent(safeId)}',
    );
    final response = await _sendRequest(
      () => _client.get(uri, headers: _authHeaders(token)),
      timeout: _jsonTimeout,
    );
    _throwIfHttpError(response, map404ToUnsupported: true);

    return TranscriptJobStatus.fromMap(_decodeJsonMap(response.bodyBytes));
  }

  @override
  Future<List<RemoteTranscriptSummary>> listTranscripts() async {
    final normalizedUrl = _requireNormalizedBaseUrl();
    final token = _requireToken();

    final uri = Uri.parse('$normalizedUrl/api/transcripts');
    final response = await _sendRequest(
      () => _client.get(uri, headers: _authHeaders(token)),
      timeout: _jsonTimeout,
    );
    _throwIfHttpError(response, map404ToUnsupported: true);

    final dynamic decoded = _decodeJson(response.bodyBytes);
    final List<dynamic> rawList;
    if (decoded is List) {
      rawList = decoded;
    } else if (decoded is Map && decoded['transcripts'] is List) {
      rawList = decoded['transcripts'] as List;
    } else if (decoded is Map && decoded['items'] is List) {
      rawList = decoded['items'] as List;
    } else {
      throw const MediaBackendException(
        MediaBackendErrorType.invalidPayload,
        'Nieoczekiwany format odpowiedzi /api/transcripts.',
      );
    }

    final summaries = <RemoteTranscriptSummary>[];
    for (final item in rawList) {
      if (item is Map<String, dynamic>) {
        summaries.add(RemoteTranscriptSummary.fromMap(item));
      } else if (item is Map) {
        summaries.add(
          RemoteTranscriptSummary.fromMap(Map<String, dynamic>.from(item)),
        );
      }
    }
    return summaries;
  }

  @override
  Future<RemoteTranscript> fetchTranscript(String transcriptId) async {
    final normalizedUrl = _requireNormalizedBaseUrl();
    final token = _requireToken();
    final safeId = _requirePathSegment(transcriptId, label: 'transcriptId');

    final uri = Uri.parse(
      '$normalizedUrl/api/transcripts/${Uri.encodeComponent(safeId)}',
    );
    final response = await _sendRequest(
      () => _client.get(uri, headers: _authHeaders(token)),
      timeout: _jsonTimeout,
    );
    _throwIfHttpError(response, map404ToUnsupported: true);

    return RemoteTranscript.fromMap(_decodeJsonMap(response.bodyBytes));
  }

  @override
  Future<void> deleteTranscript(String transcriptId) async {
    final normalizedUrl = _requireNormalizedBaseUrl();
    final token = _requireToken();
    final safeId = _requirePathSegment(transcriptId, label: 'transcriptId');

    final uri = Uri.parse(
      '$normalizedUrl/api/transcripts/${Uri.encodeComponent(safeId)}',
    );
    final response = await _sendRequest(
      () => _client.delete(uri, headers: _authHeaders(token)),
      timeout: _jsonTimeout,
    );
    _throwIfHttpError(
      response,
      acceptedCodes: const {200, 202, 204},
      map404ToUnsupported: true,
    );
  }

  @override
  Future<TranscriptSliceResult> requestSlice(
    String transcriptId,
    TranscriptSliceRequest request,
  ) async {
    final normalizedUrl = _requireNormalizedBaseUrl();
    final token = _requireToken();
    final safeId = _requirePathSegment(transcriptId, label: 'transcriptId');

    final uri = Uri.parse(
      '$normalizedUrl/api/transcripts/${Uri.encodeComponent(safeId)}/slice',
    );
    final response = await _sendRequest(
      () => _client.post(
        uri,
        headers: {
          ..._authHeaders(token),
          'Content-Type': 'application/json',
        },
        body: jsonEncode(request.toMap()),
      ),
      timeout: _transferTimeout,
    );
    _throwIfHttpError(
      response,
      acceptedCodes: const {200, 201},
      map404ToUnsupported: true,
    );

    return TranscriptSliceResult.fromMap(_decodeJsonMap(response.bodyBytes));
  }

  @override
  Future<List<OracleReadyIsland>> listReadyIslands() async {
    try {
      return await _islandService.fetchReadyIslands(
        baseUrl: _rawBaseUrl,
        authToken: _rawAuthToken,
      );
    } on OracleApiException catch (e) {
      throw _mapOracleException(e);
    }
  }

  @override
  Future<SentenceCollection> downloadIslandOffline({
    required String islandId,
    SentenceCollection? existingCollection,
    void Function(int completed, int total, String currentStep)? onProgress,
    bool Function()? isCancelled,
  }) async {
    try {
      return await _islandService.downloadIslandOffline(
        baseUrl: _rawBaseUrl,
        authToken: _rawAuthToken,
        islandId: islandId,
        existingCollection: existingCollection,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
    } on OracleApiException catch (e) {
      throw _mapOracleException(e);
    }
  }

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  String _requireNormalizedBaseUrl() {
    final trimmed = _rawBaseUrl.trim();
    if (trimmed.isEmpty) {
      throw const MediaBackendException(
        MediaBackendErrorType.notConfigured,
        'Brak skonfigurowanego adresu URL serwera mediów.',
      );
    }
    final normalized = trimmed.replaceFirst(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      throw const MediaBackendException(
        MediaBackendErrorType.invalidPayload,
        'Nieprawidłowy adres URL serwera mediów (wymagany schemat https:// lub http://).',
      );
    }
    return normalized;
  }

  String _requireToken() {
    final token = _rawAuthToken.trim();
    if (token.isEmpty) {
      throw const MediaBackendException(
        MediaBackendErrorType.notConfigured,
        'Brak tokena autoryzacji serwera mediów.',
      );
    }
    return token;
  }

  String _requirePathSegment(String raw, {required String label}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed.contains('..') ||
        trimmed.contains('/') ||
        trimmed.contains('\\')) {
      throw MediaBackendException(
        MediaBackendErrorType.invalidPayload,
        'Nieprawidłowy parametr "$label".',
      );
    }
    return trimmed;
  }

  Map<String, String> _authHeaders(String token) => {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      };

  Future<http.Response> _sendRequest(
    Future<http.Response> Function() call, {
    required Duration timeout,
  }) async {
    try {
      return await call().timeout(timeout);
    } on TimeoutException {
      throw const MediaBackendException(
        MediaBackendErrorType.networkUnreachable,
        'Przekroczono limit czasu połączenia z serwerem mediów.',
      );
    } on SocketException {
      throw const MediaBackendException(
        MediaBackendErrorType.networkUnreachable,
        'Nie można połączyć z serwerem mediów. Sprawdź połączenie sieciowe i adres URL.',
      );
    } on http.ClientException catch (e) {
      throw MediaBackendException(
        MediaBackendErrorType.networkUnreachable,
        'Błąd sieci podczas połączenia z serwerem mediów: ${_redactToken(e.message)}',
      );
    }
  }

  Future<http.StreamedResponse> _sendStreamedRequest(
    Future<http.StreamedResponse> Function() call, {
    required Duration timeout,
  }) async {
    try {
      return await call().timeout(timeout);
    } on TimeoutException {
      throw const MediaBackendException(
        MediaBackendErrorType.networkUnreachable,
        'Przekroczono limit czasu wysyłania pliku audio.',
      );
    } on SocketException {
      throw const MediaBackendException(
        MediaBackendErrorType.networkUnreachable,
        'Nie można połączyć z serwerem mediów podczas wysyłania pliku.',
      );
    } on http.ClientException catch (e) {
      throw MediaBackendException(
        MediaBackendErrorType.networkUnreachable,
        'Błąd sieci podczas wysyłania pliku: ${_redactToken(e.message)}',
      );
    }
  }

  void _throwIfHttpError(
    http.Response response, {
    Set<int> acceptedCodes = const {200},
    bool map404ToUnsupported = false,
  }) {
    if (acceptedCodes.contains(response.statusCode)) return;

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw MediaBackendException(
        MediaBackendErrorType.unauthorized,
        'Błąd autoryzacji serwera mediów (HTTP ${response.statusCode}). Sprawdź token dostępu w Ustawieniach.',
        statusCode: response.statusCode,
      );
    }

    if (map404ToUnsupported && response.statusCode == 404) {
      throw MediaBackendException(
        MediaBackendErrorType.unsupportedCapability,
        'Serwer mediów nie obsługuje jeszcze tej funkcji (HTTP 404). Zaktualizuj backend.',
        statusCode: 404,
      );
    }

    var detail = '';
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map && decoded['detail'] != null) {
        final safeDetail = _redactToken(decoded['detail'].toString());
        if (safeDetail.isNotEmpty) {
          detail = ': $safeDetail';
        }
      }
    } catch (_) {}

    throw MediaBackendException(
      MediaBackendErrorType.serverError,
      'Błąd serwera mediów (HTTP ${response.statusCode})$detail',
      statusCode: response.statusCode,
    );
  }

  dynamic _decodeJson(List<int> bodyBytes) {
    try {
      return jsonDecode(utf8.decode(bodyBytes));
    } catch (_) {
      throw const MediaBackendException(
        MediaBackendErrorType.invalidPayload,
        'Serwer mediów zwrócił niepoprawny JSON.',
      );
    }
  }

  Map<String, dynamic> _decodeJsonMap(List<int> bodyBytes) {
    final decoded = _decodeJson(bodyBytes);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw const MediaBackendException(
      MediaBackendErrorType.invalidPayload,
      'Oczekiwano obiektu JSON z serwera mediów.',
    );
  }

  MediaBackendException _mapOracleException(OracleApiException e) {
    final mappedType = switch (e.type) {
      OracleApiErrorType.notConfigured => MediaBackendErrorType.notConfigured,
      OracleApiErrorType.unauthorized => MediaBackendErrorType.unauthorized,
      OracleApiErrorType.networkUnreachable =>
        MediaBackendErrorType.networkUnreachable,
      OracleApiErrorType.serverError => MediaBackendErrorType.serverError,
      OracleApiErrorType.invalidPayload => MediaBackendErrorType.invalidPayload,
      OracleApiErrorType.cancelled => MediaBackendErrorType.cancelled,
    };
    return MediaBackendException(
      mappedType,
      _redactToken(e.message),
      statusCode: e.statusCode,
    );
  }

  String _redactToken(String input) {
    final token = _rawAuthToken.trim();
    if (token.isEmpty || !input.contains(token)) return input;
    return input.replaceAll(token, '[REDACTED]');
  }
}
