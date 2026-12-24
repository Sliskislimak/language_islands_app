import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:language_islands_app/core/services/audio_path_resolver.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Cross-platform bridge for importing custom `.mp3` / `.m4a` / `.wav` clips
/// into `{Documents}/accent_clips/`.
///
/// - On iOS: invokes the native `UIDocumentPickerViewController` registered in
///   `ios/Runner/AppDelegate.swift` via `MethodChannel("language_islands/audio_picker")`.
/// - On all platforms: supports safe Unicode/Cyrillic filename transliteration
///   and direct HTTP/HTTPS audio download (60s timeout, 50 MB limit, atomic write).
class NativeAudioPickerService {
  NativeAudioPickerService({
    MethodChannel? channel,
    http.Client? httpClient,
    this.docsDirProvider,
  })  : _channel = channel ?? defaultChannel,
        _httpClient = httpClient;

  static const MethodChannel defaultChannel =
      MethodChannel('language_islands/audio_picker');

  static const Set<String> allowedExtensions = {'.mp3', '.m4a', '.wav'};
  static const int maxDownloadBytes = 50 * 1024 * 1024;
  static const Duration downloadTimeout = Duration(seconds: 60);

  final MethodChannel _channel;
  final http.Client? _httpClient;
  final Future<Directory> Function()? docsDirProvider;

  bool get isIosPlatform => !kIsWeb && Platform.isIOS;

  static const Map<String, String> _transliterationMap = {
    // Cyrillic (Russian & Ukrainian)
    'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'yo',
    'ж': 'zh', 'з': 'z', 'и': 'i', 'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm',
    'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u',
    'ф': 'f', 'х': 'kh', 'ц': 'ts', 'ч': 'ch', 'ш': 'sh', 'щ': 'shch',
    'ъ': '', 'ы': 'y', 'ь': '', 'э': 'e', 'ю': 'yu', 'я': 'ya',
    'є': 'ye', 'і': 'i', 'ї': 'yi', 'ґ': 'g',
    // Polish diacritics
    'ą': 'a', 'ć': 'c', 'ę': 'e', 'ł': 'l', 'ń': 'n', 'ó': 'o', 'ś': 's',
    'ź': 'z', 'ż': 'z',
  };

  /// Transliterates Cyrillic/Polish characters and builds a collision-free
  /// ASCII filename of the form `custom_<ascii_slug>_<unix_ms>.<ext>`.
  ///
  /// Throws [FormatException] on path traversal attempts (`..`, `/`, `\`).
  static String buildSafeClipFilename(
    String rawName, {
    String fallbackExt = '.mp3',
    int? timestampMs,
  }) {
    final trimmed = rawName.trim();
    if (trimmed.isEmpty ||
        trimmed.contains('..') ||
        trimmed.contains('/') ||
        trimmed.contains('\\')) {
      throw const FormatException(
        'Niebezpieczna nazwa pliku klipu (niedozwolone znaki ścieżki).',
      );
    }

    final rawExt = p.extension(trimmed).toLowerCase();
    final ext = allowedExtensions.contains(rawExt)
        ? rawExt
        : (allowedExtensions.contains(fallbackExt.toLowerCase())
            ? fallbackExt.toLowerCase()
            : '.mp3');

    final stem = rawExt.isNotEmpty
        ? trimmed.substring(0, trimmed.length - rawExt.length)
        : trimmed;

    final slug = sanitizeAsciiSlug(stem);
    final ts = timestampMs ?? DateTime.now().millisecondsSinceEpoch;
    return 'custom_${slug}_$ts$ext';
  }

  /// Transliterates and sanitizes [rawStem] to a safe ASCII slug (max 48 chars),
  /// falling back to `'clip'` if no alphanumeric characters remain.
  static String sanitizeAsciiSlug(String rawStem) {
    final lower = rawStem.trim().toLowerCase();
    final buffer = StringBuffer();
    for (final rune in lower.runes) {
      final ch = String.fromCharCode(rune);
      if (_transliterationMap.containsKey(ch)) {
        buffer.write(_transliterationMap[ch]);
      } else {
        buffer.write(ch);
      }
    }

    var slug = buffer
        .toString()
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^[._-]+|[._-]+$'), '');

    if (slug.isEmpty || !RegExp(r'[a-zA-Z0-9]').hasMatch(slug)) {
      slug = 'clip';
    }
    if (slug.length > 48) {
      slug = slug.substring(0, 48).replaceAll(RegExp(r'[._-]+$'), '');
      if (slug.isEmpty) slug = 'clip';
    }
    return slug;
  }

  /// Opens the native iOS Files / iCloud Drive document picker and returns the
  /// portable relative path (e.g. `accent_clips/custom_bergen_1700000000000.mp3`),
  /// or `null` when the user cancels.
  Future<String?> pickAudioFileOnIos() async {
    final pickedPath = await _channel.invokeMethod<String>('pickAudioFile');
    if (pickedPath == null || pickedPath.trim().isEmpty) {
      return null;
    }
    final docs = await _getDocsDir();
    return AudioPathResolver.toRelativePath(pickedPath, docs.path);
  }

  /// Downloads a direct `.mp3` / `.m4a` / `.wav` file from an `http`/`https`
  /// URL into `{Documents}/accent_clips/` using atomic `.tmp` -> rename write,
  /// with a 60s timeout and a 50 MB size cap.
  Future<String> downloadAudioFromUrl(
    String rawUrl, {
    int? timestampMs,
  }) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Adres URL pliku audio jest pusty.');
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme.toLowerCase() != 'http' &&
            uri.scheme.toLowerCase() != 'https') ||
        uri.host.isEmpty) {
      throw const FormatException(
        'Podaj poprawny adres URL zaczynający się od http:// lub https://.',
      );
    }

    final client = _httpClient ?? http.Client();
    final ownsClient = _httpClient == null;
    try {
      final request = http.Request('GET', uri);
      final response = await client.send(request).timeout(
        downloadTimeout,
        onTimeout: () => throw TimeoutException(
          'Przekroczono limit czasu pobierania (60s).',
          downloadTimeout,
        ),
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Błąd pobierania pliku audio (HTTP ${response.statusCode}).',
          uri: uri,
        );
      }

      final contentLength = response.contentLength;
      if (contentLength != null && contentLength > maxDownloadBytes) {
        throw const FormatException(
          'Plik przekracza maksymalny dozwolony rozmiar 50 MB.',
        );
      }

      final contentType =
          (response.headers['content-type'] ?? '').toLowerCase();
      final urlBase = uri.pathSegments.isNotEmpty
          ? Uri.decodeComponent(uri.pathSegments.last)
          : '';
      final ext = _resolveExtension(urlBase, contentType);
      if (ext == null) {
        throw const FormatException(
          'Nieobsługiwany format audio. Link musi prowadzić bezpośrednio do pliku .mp3, .m4a lub .wav.',
        );
      }

      final safeFileName = buildSafeClipFilename(
        urlBase.isNotEmpty ? urlBase : 'url_clip$ext',
        fallbackExt: ext,
        timestampMs: timestampMs,
      );

      final docs = await _getDocsDir();
      final clipsDir = Directory(p.join(docs.path, 'accent_clips'));
      await clipsDir.create(recursive: true);

      final destFile = File(p.join(clipsDir.path, safeFileName));
      final tmpFile = File('${destFile.path}.tmp');
      final sink = tmpFile.openWrite();
      var totalBytes = 0;

      try {
        await for (final chunk in response.stream.timeout(downloadTimeout)) {
          totalBytes += chunk.length;
          if (totalBytes > maxDownloadBytes) {
            throw const FormatException(
              'Plik przekracza maksymalny dozwolony rozmiar 50 MB.',
            );
          }
          sink.add(chunk);
        }
        await sink.flush();
        await sink.close();

        if (totalBytes == 0) {
          throw const FormatException('Pobrany plik audio jest pusty (0 B).');
        }

        if (await destFile.exists()) {
          await destFile.delete();
        }
        await tmpFile.rename(destFile.path);
      } catch (_) {
        try {
          await sink.close();
        } catch (_) {}
        if (await tmpFile.exists()) {
          try {
            await tmpFile.delete();
          } catch (_) {}
        }
        rethrow;
      }

      return AudioPathResolver.toRelativePath(destFile.path, docs.path);
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  static String? _resolveExtension(String urlBase, String contentType) {
    final extFromPath = p.extension(urlBase).toLowerCase();
    if (allowedExtensions.contains(extFromPath)) {
      return extFromPath;
    }
    if (contentType.contains('audio/mpeg') || contentType.contains('audio/mp3')) {
      return '.mp3';
    }
    if (contentType.contains('audio/mp4') ||
        contentType.contains('audio/x-m4a') ||
        contentType.contains('audio/m4a') ||
        contentType.contains('audio/aac')) {
      return '.m4a';
    }
    if (contentType.contains('audio/wav') ||
        contentType.contains('audio/x-wav') ||
        contentType.contains('audio/wave')) {
      return '.wav';
    }
    return null;
  }

  Future<Directory> _getDocsDir() async {
    if (docsDirProvider != null) {
      return docsDirProvider!();
    }
    return getApplicationDocumentsDirectory();
  }
}
