import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Resolves stored audio paths (relative or legacy iOS/desktop absolute paths)
/// against the current application documents directory, and converts absolute
/// paths into portable relative paths for JSON persistence.
class AudioPathResolver {
  AudioPathResolver._();

  static const List<String> _knownBuckets = [
    'audio_cache',
    'user_recordings',
    'accent_clips',
  ];

  /// Resolves [storedPath] to an absolute path on the current device.
  ///
  /// - Relative paths (e.g. `audio_cache/target_1.mp3`) are joined with [docsDirPath].
  /// - Absolute paths that exist on disk are returned as-is.
  /// - Stale absolute paths (e.g. after an iOS container UUID change like
  ///   `/var/mobile/Containers/Data/Application/<OLD_UUID>/Documents/audio_cache/...`)
  ///   are recovered by extracting the suffix starting at `audio_cache/`,
  ///   `user_recordings/`, or `accent_clips/` and joining with [docsDirPath].
  static Future<String?> resolvePath(
    String? storedPath, {
    String? docsDirPath,
  }) async {
    if (storedPath == null || storedPath.trim().isEmpty) return null;
    final trimmed = storedPath.trim();

    if (_looksAbsolute(trimmed)) {
      if (await File(trimmed).exists()) {
        return trimmed;
      }
      final recoveredRel = _extractKnownRelativeTail(trimmed);
      if (recoveredRel != null) {
        final docs = docsDirPath ?? (await getApplicationDocumentsDirectory()).path;
        return _joinPosixRelative(docs, recoveredRel);
      }
      return trimmed;
    }

    final docs = docsDirPath ?? (await getApplicationDocumentsDirectory()).path;
    return _joinPosixRelative(docs, trimmed);
  }

  /// Synchronous variant when [docsDirPath] is already known.
  static String? resolvePathSync(
    String? storedPath, {
    required String docsDirPath,
  }) {
    if (storedPath == null || storedPath.trim().isEmpty) return null;
    final trimmed = storedPath.trim();

    if (_looksAbsolute(trimmed)) {
      if (File(trimmed).existsSync()) {
        return trimmed;
      }
      final recoveredRel = _extractKnownRelativeTail(trimmed);
      if (recoveredRel != null) {
        return _joinPosixRelative(docsDirPath, recoveredRel);
      }
      return trimmed;
    }

    return _joinPosixRelative(docsDirPath, trimmed);
  }

  /// Converts [absolutePath] into a portable POSIX-style relative path
  /// (e.g. `audio_cache/target_1.mp3`) when it resides inside [docsDirPath] or
  /// under a known audio bucket folder.
  static String toRelativePath(String absolutePath, String docsDirPath) {
    final trimmed = absolutePath.trim();
    if (trimmed.isEmpty) return trimmed;

    final normalizedPath = trimmed.replaceAll('\\', '/');
    final normalizedDocs = docsDirPath.trim().replaceAll('\\', '/');
    final docsPrefix =
        normalizedDocs.endsWith('/') ? normalizedDocs : '$normalizedDocs/';

    if (normalizedPath.startsWith(docsPrefix)) {
      return normalizedPath.substring(docsPrefix.length);
    }

    // Case-insensitive match for Windows drive letters
    if (normalizedPath.toLowerCase().startsWith(docsPrefix.toLowerCase())) {
      return normalizedPath.substring(docsPrefix.length);
    }

    final bucketTail = _extractKnownRelativeTail(trimmed);
    if (bucketTail != null) {
      return bucketTail;
    }

    return trimmed;
  }

  static bool _looksAbsolute(String path) {
    if (path.startsWith('/') || path.startsWith('\\')) return true;
    // Windows drive letter like C:\ or D:/
    if (path.length >= 3 &&
        path[1] == ':' &&
        (path[2] == '\\' || path[2] == '/')) {
      return true;
    }
    return p.isAbsolute(path);
  }

  static String? _extractKnownRelativeTail(String rawPath) {
    final normalized = rawPath.replaceAll('\\', '/');
    for (final bucket in _knownBuckets) {
      final marker = '/$bucket/';
      final idx = normalized.lastIndexOf(marker);
      if (idx >= 0) {
        return normalized.substring(idx + 1);
      }
      if (normalized.startsWith('$bucket/')) {
        return normalized;
      }
    }
    return null;
  }

  static String _joinPosixRelative(String docsDirPath, String relativePosix) {
    final segments = relativePosix
        .replaceAll('\\', '/')
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList();
    return p.joinAll([docsDirPath, ...segments]);
  }
}
