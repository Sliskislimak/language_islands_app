import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:language_islands_app/core/models/oracle_island_models.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/services/audio_path_resolver.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class OracleIslandService {
  OracleIslandService({
    http.Client? client,
    this.docsDirProvider,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final Future<Directory> Function()? docsDirProvider;

  static const Duration _jsonTimeout = Duration(seconds: 15);
  static const Duration _transferTimeout = Duration(seconds: 60);
  static const Set<String> _allowedAudioExtensions = {'.mp3', '.m4a', '.wav'};

  /// Normalizes and validates [rawBaseUrl] (must be `https://` or `http://`).
  static String normalizeBaseUrl(String rawBaseUrl) {
    final trimmed = rawBaseUrl.trim();
    if (trimmed.isEmpty) {
      throw const OracleApiException(
        OracleApiErrorType.notConfigured,
        'Brak skonfigurowanego adresu URL serwera Oracle Cloud.',
      );
    }
    final normalized = trimmed.endsWith('/')
        ? trimmed.replaceFirst(RegExp(r'/+$'), '')
        : trimmed;
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      throw const OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Nieprawidłowy adres URL serwera (wymagany schemat https:// lub http://).',
      );
    }
    return normalized;
  }

  /// Strict filename / ID sanitizer blocking path traversal (`..`, `/`, `\`).
  static String sanitizeSegment(String raw, {required String label}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed.contains('..') ||
        trimmed.contains('/') ||
        trimmed.contains('\\')) {
      throw OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Niebezpieczny lub pusty parametr "$label".',
      );
    }
    final sanitized = trimmed.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    if (sanitized.isEmpty ||
        sanitized == '.' ||
        sanitized == '..' ||
        sanitized.contains('..')) {
      throw OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Nieprawidłowy znak w parametrze "$label".',
      );
    }
    return sanitized;
  }

  static String cleanLocalFilePath(String rawPath) {
    var cleaned = rawPath.trim();
    if ((cleaned.startsWith('"') && cleaned.endsWith('"')) ||
        (cleaned.startsWith("'") && cleaned.endsWith("'"))) {
      cleaned = cleaned.substring(1, cleaned.length - 1).trim();
    }
    return cleaned;
  }

  Future<OracleHealthStatus> checkConnection({
    required String baseUrl,
    required String authToken,
  }) async {
    final normalizedUrl = normalizeBaseUrl(baseUrl);
    final token = _requireToken(authToken);

    final healthUri = Uri.parse('$normalizedUrl/api/islands/health');
    final healthResp = await _sendRequest(
      () => _client.get(healthUri, headers: {'Accept': 'application/json'}),
      timeout: _jsonTimeout,
    );
    _throwIfHttpError(healthResp);
    final healthMap = _decodeJsonMap(healthResp.bodyBytes);
    final health = OracleHealthStatus.fromMap(healthMap);

    final readyUri = Uri.parse('$normalizedUrl/api/islands/ready');
    final readyResp = await _sendRequest(
      () => _client.get(readyUri, headers: _authHeaders(token)),
      timeout: _jsonTimeout,
    );
    _throwIfHttpError(readyResp);

    return health.copyWith(authVerified: true);
  }

  Future<List<OracleReadyIsland>> fetchReadyIslands({
    required String baseUrl,
    required String authToken,
  }) async {
    final normalizedUrl = normalizeBaseUrl(baseUrl);
    final token = _requireToken(authToken);
    final uri = Uri.parse('$normalizedUrl/api/islands/ready');

    final response = await _sendRequest(
      () => _client.get(uri, headers: _authHeaders(token)),
      timeout: _jsonTimeout,
    );
    _throwIfHttpError(response);

    final dynamic decoded = _decodeJson(response.bodyBytes);
    List<dynamic> rawList;
    if (decoded is List) {
      rawList = decoded;
    } else if (decoded is Map && decoded['islands'] is List) {
      rawList = decoded['islands'] as List;
    } else if (decoded is Map && decoded['items'] is List) {
      rawList = decoded['items'] as List;
    } else {
      throw const OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Nieoczekiwany format odpowiedzi /api/islands/ready.',
      );
    }

    final islands = <OracleReadyIsland>[];
    for (final item in rawList) {
      if (item is Map<String, dynamic>) {
        islands.add(OracleReadyIsland.fromMap(item));
      } else if (item is Map) {
        islands.add(OracleReadyIsland.fromMap(Map<String, dynamic>.from(item)));
      }
    }
    return islands;
  }

  Future<OracleIslandManifest> fetchManifest({
    required String baseUrl,
    required String authToken,
    required String islandId,
  }) async {
    final normalizedUrl = normalizeBaseUrl(baseUrl);
    final token = _requireToken(authToken);
    sanitizeSegment(islandId, label: 'islandId');

    final uri = Uri.parse(
      '$normalizedUrl/api/islands/${Uri.encodeComponent(islandId.trim())}/manifest',
    );
    final response = await _sendRequest(
      () => _client.get(uri, headers: _authHeaders(token)),
      timeout: _jsonTimeout,
    );
    _throwIfHttpError(response);

    final map = _decodeJsonMap(response.bodyBytes);
    return OracleIslandManifest.fromMap(map);
  }

  Future<String> submitUrlJob({
    required String baseUrl,
    required String authToken,
    required String audioUrl,
    required String targetLanguage,
    required String translationLanguage,
    required String cefrLevel,
    required int maxSentences,
    String? islandTitle,
    bool extractWarmupClip = true,
  }) async {
    final normalizedUrl = normalizeBaseUrl(baseUrl);
    final token = _requireToken(authToken);
    final trimmedAudioUrl = audioUrl.trim();
    if (trimmedAudioUrl.isEmpty) {
      throw const OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Podaj adres URL pliku audio.',
      );
    }

    final uri = Uri.parse('$normalizedUrl/api/islands/jobs');
    final body = jsonEncode({
      'audioUrl': trimmedAudioUrl,
      'targetLanguage': targetLanguage.trim().toLowerCase(),
      'translationLanguage': translationLanguage.trim().toLowerCase(),
      'cefrLevel': cefrLevel.trim().toUpperCase(),
      'maxSentences': maxSentences.clamp(1, 30),
      if (islandTitle != null && islandTitle.trim().isNotEmpty)
        'islandTitle': islandTitle.trim(),
      'extractWarmupClip': extractWarmupClip,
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
    _throwIfHttpError(response, acceptedCodes: const {200, 202});

    final map = _decodeJsonMap(response.bodyBytes);
    final jobId = (map['jobId'] ?? map['job_id'] ?? '').toString().trim();
    if (jobId.isEmpty) {
      throw const OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Serwer nie zwrócił identyfikatora zadania (jobId).',
      );
    }
    return jobId;
  }

  Future<String> submitLocalFileJob({
    required String baseUrl,
    required String authToken,
    required String filePath,
    required String targetLanguage,
    required String translationLanguage,
    required String cefrLevel,
    required int maxSentences,
    String? islandTitle,
    bool extractWarmupClip = true,
  }) async {
    final normalizedUrl = normalizeBaseUrl(baseUrl);
    final token = _requireToken(authToken);
    final cleanedPath = cleanLocalFilePath(filePath);
    if (cleanedPath.isEmpty) {
      throw const OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Podaj ścieżkę do lokalnego pliku audio.',
      );
    }

    final file = File(cleanedPath);
    if (!await file.exists()) {
      throw OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Plik nie istnieje: $cleanedPath',
      );
    }

    final ext = p.extension(cleanedPath).toLowerCase();
    if (!_allowedAudioExtensions.contains(ext)) {
      throw OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Nieobsługiwany format pliku "$ext". Dozwolone: .mp3, .m4a, .wav.',
      );
    }

    final uri = Uri.parse('$normalizedUrl/api/islands/jobs');
    final request = http.MultipartRequest('POST', uri)
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json'
      ..fields['targetLanguage'] = targetLanguage.trim().toLowerCase()
      ..fields['translationLanguage'] = translationLanguage.trim().toLowerCase()
      ..fields['cefrLevel'] = cefrLevel.trim().toUpperCase()
      ..fields['maxSentences'] = maxSentences.clamp(1, 30).toString()
      ..fields['extractWarmupClip'] = extractWarmupClip ? 'true' : 'false';

    if (islandTitle != null && islandTitle.trim().isNotEmpty) {
      request.fields['islandTitle'] = islandTitle.trim();
    }

    request.files.add(
      await http.MultipartFile.fromPath('file', file.path),
    );

    final streamed = await _sendStreamedRequest(
      () => _client.send(request),
      timeout: _transferTimeout,
    );
    final response = await http.Response.fromStream(streamed);
    _throwIfHttpError(response, acceptedCodes: const {200, 202});

    final map = _decodeJsonMap(response.bodyBytes);
    final jobId = (map['jobId'] ?? map['job_id'] ?? '').toString().trim();
    if (jobId.isEmpty) {
      throw const OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Serwer nie zwrócił identyfikatora zadania (jobId).',
      );
    }
    return jobId;
  }

  Future<OracleJobStatus> fetchJobStatus({
    required String baseUrl,
    required String authToken,
    required String jobId,
  }) async {
    final normalizedUrl = normalizeBaseUrl(baseUrl);
    final token = _requireToken(authToken);
    sanitizeSegment(jobId, label: 'jobId');

    final uri = Uri.parse(
      '$normalizedUrl/api/islands/jobs/${Uri.encodeComponent(jobId.trim())}',
    );
    final response = await _sendRequest(
      () => _client.get(uri, headers: _authHeaders(token)),
      timeout: _jsonTimeout,
    );
    _throwIfHttpError(response);

    return OracleJobStatus.fromMap(_decodeJsonMap(response.bodyBytes));
  }

  Future<SentenceCollection> downloadIslandOffline({
    required String baseUrl,
    required String authToken,
    required String islandId,
    SentenceCollection? existingCollection,
    void Function(int completed, int total, String currentStep)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final normalizedUrl = normalizeBaseUrl(baseUrl);
    final token = _requireToken(authToken);
    final safeIslandId = sanitizeSegment(islandId, label: 'islandId');

    _checkCancelled(isCancelled);
    onProgress?.call(0, 1, 'Pobieranie manifestu wyspy...');

    final manifest = await fetchManifest(
      baseUrl: normalizedUrl,
      authToken: token,
      islandId: islandId,
    );

    _checkCancelled(isCancelled);

    final docsDir = await _getDocsDir();
    final audioCacheDir = Directory(p.join(docsDir.path, 'audio_cache'));
    final accentClipsDir = Directory(p.join(docsDir.path, 'accent_clips'));

    final sentencesWithAudio = manifest.sentences
        .where((s) =>
            s.nativeAudioFilename != null &&
            s.nativeAudioFilename!.trim().isNotEmpty)
        .length;
    final hasWarmup = manifest.warmupAudioFilename != null &&
        manifest.warmupAudioFilename!.trim().isNotEmpty;
    final totalFiles = sentencesWithAudio + (hasWarmup ? 1 : 0);
    var completedFiles = 0;

    onProgress?.call(0, totalFiles, 'Przygotowywanie plików audio...');

    final existingById = <String, Sentence>{
      if (existingCollection != null && existingCollection.id == manifest.id)
        for (final s in existingCollection.sentences) s.id: s,
    };

    final builtSentences = <Sentence>[];
    for (final item in manifest.sentences) {
      _checkCancelled(isCancelled);

      String? relativeTargetPath;
      final rawFilename = item.nativeAudioFilename?.trim();
      if (rawFilename != null && rawFilename.isNotEmpty) {
        final safeFilename =
            sanitizeSegment(rawFilename, label: 'nativeAudioFilename');
        final destFile = File(
          p.join(
            audioCacheDir.path,
            'native_${safeIslandId}_$safeFilename',
          ),
        );

        onProgress?.call(
          completedFiles,
          totalFiles,
          'Pobieranie audio (${completedFiles + 1}/$totalFiles)...',
        );

        await _downloadAudioFileAtomic(
          baseUrl: normalizedUrl,
          token: token,
          islandId: islandId.trim(),
          rawFilename: rawFilename,
          destFile: destFile,
          isCancelled: isCancelled,
        );

        relativeTargetPath =
            AudioPathResolver.toRelativePath(destFile.path, docsDir.path);
        completedFiles++;
        onProgress?.call(
          completedFiles,
          totalFiles,
          'Pobrano $completedFiles z $totalFiles plików',
        );
      }

      final existing = existingById[item.id];
      final preserveUserTarget = existing != null &&
          !existing.isNativeAudio &&
          existing.hasCustomTargetAudio;

      final mergedNotes =
          (existing?.notes != null && existing!.notes!.trim().isNotEmpty)
              ? existing.notes
              : item.notes;

      builtSentences.add(
        Sentence(
          id: item.id,
          targetText: item.targetText,
          katakana: item.katakana,
          phoneticReading: item.phoneticReading,
          sourceText: item.sourceText,
          targetAudioPath:
              preserveUserTarget ? existing.targetAudioPath : relativeTargetPath,
          translationAudioPath: existing?.translationAudioPath,
          targetAudioBase64:
              preserveUserTarget ? existing.targetAudioBase64 : null,
          translationAudioBase64: existing?.translationAudioBase64,
          comprehensionScore: existing?.comprehensionScore ?? 0,
          speakingScore: existing?.speakingScore ?? 0,
          totalReps: existing?.totalReps ?? 0,
          notes: mergedNotes,
          emojis: item.emojis,
          isNativeAudio: preserveUserTarget ? false : item.isNativeAudio,
          audioSourceLabel: item.audioSourceLabel ?? manifest.title,
        ),
      );
    }

    String? relativeWarmupPath = existingCollection?.warmupAudioPath;
    if (hasWarmup) {
      _checkCancelled(isCancelled);
      final rawWarmup = manifest.warmupAudioFilename!.trim();
      final safeWarmup =
          sanitizeSegment(rawWarmup, label: 'warmupAudioFilename');
      final destWarmup = File(
        p.join(accentClipsDir.path, 'warmup_${safeIslandId}_$safeWarmup'),
      );

      onProgress?.call(
        completedFiles,
        totalFiles,
        'Pobieranie klipu rozgrzewkowego (Warmup)...',
      );

      await _downloadAudioFileAtomic(
        baseUrl: normalizedUrl,
        token: token,
        islandId: islandId.trim(),
        rawFilename: rawWarmup,
        destFile: destWarmup,
        isCancelled: isCancelled,
      );

      relativeWarmupPath =
          AudioPathResolver.toRelativePath(destWarmup.path, docsDir.path);
      completedFiles++;
      onProgress?.call(
        completedFiles,
        totalFiles,
        'Pobrano $completedFiles z $totalFiles plików',
      );
    }

    return SentenceCollection(
      id: manifest.id,
      title: manifest.title,
      cefrLevel: manifest.cefrLevel,
      tags: manifest.tags,
      isCustomIsland: manifest.isCustomIsland,
      sentences: builtSentences,
      targetLanguage: manifest.targetLanguage,
      translationLanguage: manifest.translationLanguage,
      remoteSourceUrl: existingCollection?.remoteSourceUrl,
      lastSyncedAt: DateTime.now(),
      warmupAudioPath: relativeWarmupPath,
    );
  }

  Future<void> _downloadAudioFileAtomic({
    required String baseUrl,
    required String token,
    required String islandId,
    required String rawFilename,
    required File destFile,
    bool Function()? isCancelled,
  }) async {
    _checkCancelled(isCancelled);

    if (await destFile.exists()) {
      final length = await destFile.length();
      if (length > 0) return;
    }

    final uri = Uri.parse(
      '$baseUrl/api/islands/${Uri.encodeComponent(islandId)}/audio/${Uri.encodeComponent(rawFilename)}',
    );
    await destFile.parent.create(recursive: true);
    final tmpFile = File('${destFile.path}.tmp');

    try {
      final response = await _sendRequest(
        () => _client.get(
          uri,
          headers: {
            'Authorization': 'Bearer $token',
            'Accept': 'audio/mpeg',
          },
        ),
        timeout: _transferTimeout,
      );
      _throwIfHttpError(response);

      if (response.bodyBytes.isEmpty) {
        throw OracleApiException(
          OracleApiErrorType.invalidPayload,
          'Pobrany plik audio "$rawFilename" jest pusty.',
        );
      }

      _checkCancelled(isCancelled);
      await tmpFile.writeAsBytes(response.bodyBytes, flush: true);

      _checkCancelled(isCancelled);
      if (await destFile.exists()) {
        await destFile.delete();
      }
      await tmpFile.rename(destFile.path);
    } catch (_) {
      if (await tmpFile.exists()) {
        try {
          await tmpFile.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  void _checkCancelled(bool Function()? isCancelled) {
    if (isCancelled?.call() == true) {
      throw const OracleApiException(
        OracleApiErrorType.cancelled,
        'Pobieranie zostało anulowane przez użytkownika.',
      );
    }
  }

  String _requireToken(String rawToken) {
    final token = rawToken.trim();
    if (token.isEmpty) {
      throw const OracleApiException(
        OracleApiErrorType.notConfigured,
        'Brak Auth Token serwera Oracle Cloud. Uzupełnij go w Ustawieniach.',
      );
    }
    return token;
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
      throw const OracleApiException(
        OracleApiErrorType.networkUnreachable,
        'Przekroczono limit czasu połączenia. Sprawdź czy Tailscale jest włączony oraz poprawność adresu URL.',
      );
    } on SocketException {
      throw const OracleApiException(
        OracleApiErrorType.networkUnreachable,
        'Nie można połączyć z serwerem Oracle Cloud. Sprawdź połączenie Tailscale i adres URL.',
      );
    } on http.ClientException catch (e) {
      throw OracleApiException(
        OracleApiErrorType.networkUnreachable,
        'Błąd sieci podczas połączenia z serwerem: ${e.message}',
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
      throw const OracleApiException(
        OracleApiErrorType.networkUnreachable,
        'Przekroczono limit czasu wysyłania pliku. Sprawdź połączenie Tailscale.',
      );
    } on SocketException {
      throw const OracleApiException(
        OracleApiErrorType.networkUnreachable,
        'Nie można połączyć z serwerem Oracle Cloud. Sprawdź połączenie Tailscale.',
      );
    } on http.ClientException catch (e) {
      throw OracleApiException(
        OracleApiErrorType.networkUnreachable,
        'Błąd sieci podczas wysyłania pliku: ${e.message}',
      );
    }
  }

  void _throwIfHttpError(
    http.Response response, {
    Set<int> acceptedCodes = const {200},
  }) {
    if (acceptedCodes.contains(response.statusCode)) return;
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw OracleApiException(
        OracleApiErrorType.unauthorized,
        'Błąd autoryzacji (HTTP ${response.statusCode}). Sprawdź Auth Token w Ustawieniach.',
        statusCode: response.statusCode,
      );
    }
    var detail = '';
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map && decoded['detail'] != null) {
        detail = ': ${decoded['detail']}';
      }
    } catch (_) {}
    throw OracleApiException(
      OracleApiErrorType.serverError,
      'Błąd serwera Oracle Cloud (HTTP ${response.statusCode})$detail',
      statusCode: response.statusCode,
    );
  }

  dynamic _decodeJson(List<int> bodyBytes) {
    try {
      return jsonDecode(utf8.decode(bodyBytes));
    } catch (_) {
      throw const OracleApiException(
        OracleApiErrorType.invalidPayload,
        'Serwer zwrócił niepoprawny JSON.',
      );
    }
  }

  Map<String, dynamic> _decodeJsonMap(List<int> bodyBytes) {
    final decoded = _decodeJson(bodyBytes);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw const OracleApiException(
      OracleApiErrorType.invalidPayload,
      'Oczekiwano obiektu JSON z serwera Oracle Cloud.',
    );
  }

  Future<Directory> _getDocsDir() async {
    if (docsDirProvider != null) {
      return docsDirProvider!();
    }
    return getApplicationDocumentsDirectory();
  }

  void dispose() {
    _client.close();
  }
}
