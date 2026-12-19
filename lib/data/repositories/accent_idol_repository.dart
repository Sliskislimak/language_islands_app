import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:language_islands_app/core/models/accent_idol.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/services/audio_path_resolver.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Persists [AccentIdol] profiles in `{Documents}/accent/accent_idols.json`
/// with serialized async writes and atomic `.tmp` -> `.bak` -> rename persistence.
class AccentIdolRepository {
  AccentIdolRepository({this.docsDirProvider});

  final Future<Directory> Function()? docsDirProvider;

  List<AccentIdol>? _cache;
  Future<void> _queue = Future.value();

  static const Set<String> _allowedClipExtensions = {'.mp3', '.m4a', '.wav'};

  Future<List<AccentIdol>> loadAll() {
    return _enqueue(_loadAllUnlocked);
  }

  Future<List<AccentIdol>> saveIdol(AccentIdol idol) {
    return _enqueue(() async {
      final current = List<AccentIdol>.from(await _loadAllUnlocked());
      final idx = current.indexWhere((e) => e.id == idol.id);
      if (idx >= 0) {
        current[idx] = idol;
      } else {
        current.add(idol);
      }
      final normalized = _enforceSingleActivePerLanguage(
        current,
        preferredActiveId: idol.isActiveForLanguage ? idol.id : null,
      );
      await _writeToDisk(normalized);
      _cache = normalized;
      return List.unmodifiable(normalized);
    });
  }

  Future<List<AccentIdol>> setActiveForLanguage(String idolId) {
    return _enqueue(() async {
      final current = List<AccentIdol>.from(await _loadAllUnlocked());
      final idx = current.indexWhere((e) => e.id == idolId);
      if (idx < 0) return List.unmodifiable(current);
      final targetLang = current[idx].languageCode.trim().toLowerCase();
      final updated = [
        for (final item in current)
          if (item.languageCode.trim().toLowerCase() == targetLang)
            item.copyWith(isActiveForLanguage: item.id == idolId)
          else
            item,
      ];
      await _writeToDisk(updated);
      _cache = updated;
      return List.unmodifiable(updated);
    });
  }

  Future<List<AccentIdol>> deleteIdol(String idolId) {
    return _enqueue(() async {
      final current = List<AccentIdol>.from(await _loadAllUnlocked())
        ..removeWhere((e) => e.id == idolId);
      await _writeToDisk(current);
      _cache = current;
      return List.unmodifiable(current);
    });
  }

  /// Imports a local `.mp3`/`.m4a`/`.wav` file into `{Documents}/accent_clips/custom_{name}`
  /// atomically and returns its portable relative path.
  Future<String> importLocalClipFile(
    String sourceFilePath, {
    String? preferredName,
  }) async {
    var cleaned = sourceFilePath.trim();
    if ((cleaned.startsWith('"') && cleaned.endsWith('"')) ||
        (cleaned.startsWith("'") && cleaned.endsWith("'"))) {
      cleaned = cleaned.substring(1, cleaned.length - 1).trim();
    }
    if (cleaned.isEmpty) {
      throw const FormatException('Ścieżka do pliku audio jest pusta.');
    }

    final srcFile = File(cleaned);
    if (!await srcFile.exists()) {
      throw FileSystemException('Plik nie istnieje.', cleaned);
    }

    final ext = p.extension(cleaned).toLowerCase();
    if (!_allowedClipExtensions.contains(ext)) {
      throw FormatException(
        'Nieobsługiwany format pliku "$ext". Dozwolone: .mp3, .m4a, .wav.',
      );
    }

    final rawBase = (preferredName != null && preferredName.trim().isNotEmpty)
        ? preferredName.trim()
        : p.basename(cleaned);
    final sanitizedName = _sanitizeClipFilename(rawBase, fallbackExt: ext);

    final docs = await _getDocsDir();
    final clipsDir = Directory(p.join(docs.path, 'accent_clips'));
    await clipsDir.create(recursive: true);

    final destFile = File(p.join(clipsDir.path, 'custom_$sanitizedName'));
    final tmpFile = File('${destFile.path}.tmp');

    try {
      final bytes = await srcFile.readAsBytes();
      await tmpFile.writeAsBytes(bytes, flush: true);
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

    return AudioPathResolver.toRelativePath(destFile.path, docs.path);
  }

  /// Scans `{Documents}/accent_clips/` and collection `warmupAudioPath` entries,
  /// returning deduplicated, existing portable relative paths.
  Future<List<String>> listAvailableAccentClips(
    List<SentenceCollection> collections,
  ) async {
    final docs = await _getDocsDir();
    final result = <String>{};

    final clipsDir = Directory(p.join(docs.path, 'accent_clips'));
    if (await clipsDir.exists()) {
      await for (final entity in clipsDir.list()) {
        if (entity is! File) continue;
        final ext = p.extension(entity.path).toLowerCase();
        if (!_allowedClipExtensions.contains(ext)) continue;
        result.add(AudioPathResolver.toRelativePath(entity.path, docs.path));
      }
    }

    for (final col in collections) {
      final rawWarmup = col.warmupAudioPath?.trim();
      if (rawWarmup == null || rawWarmup.isEmpty) continue;
      final resolved = await AudioPathResolver.resolvePath(
        rawWarmup,
        docsDirPath: docs.path,
      );
      if (resolved != null && await File(resolved).exists()) {
        result.add(AudioPathResolver.toRelativePath(resolved, docs.path));
      }
    }

    final sorted = result.toList()..sort();
    return sorted;
  }

  static String _sanitizeClipFilename(
    String rawName, {
    required String fallbackExt,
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
    var sanitized = trimmed.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    if (sanitized.contains('..') || sanitized == '.' || sanitized == '..') {
      throw const FormatException('Nieprawidłowa nazwa pliku klipu.');
    }
    if (!_allowedClipExtensions.contains(p.extension(sanitized).toLowerCase())) {
      sanitized = '$sanitized$fallbackExt';
    }
    return sanitized;
  }

  List<AccentIdol> _enforceSingleActivePerLanguage(
    List<AccentIdol> idols, {
    String? preferredActiveId,
  }) {
    final activeByLang = <String, String>{};
    if (preferredActiveId != null) {
      for (final idol in idols) {
        if (idol.id == preferredActiveId && idol.isActiveForLanguage) {
          activeByLang[idol.languageCode.trim().toLowerCase()] = idol.id;
        }
      }
    }
    for (final idol in idols) {
      final lang = idol.languageCode.trim().toLowerCase();
      if (idol.isActiveForLanguage && !activeByLang.containsKey(lang)) {
        activeByLang[lang] = idol.id;
      }
    }
    return [
      for (final idol in idols)
        idol.copyWith(
          isActiveForLanguage:
              activeByLang[idol.languageCode.trim().toLowerCase()] == idol.id,
        ),
    ];
  }

  Future<List<AccentIdol>> _loadAllUnlocked() async {
    _cache ??= await _readFromDisk();
    return List.unmodifiable(_cache!);
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<List<AccentIdol>> _readFromDisk() async {
    final file = await _idolsFile();
    final raw = await _readWithBackup(file);
    if (raw == null || raw.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      final rawList = decoded is List
          ? decoded
          : (decoded is Map && decoded['idols'] is List
              ? decoded['idols'] as List
              : const []);
      final idols = <AccentIdol>[];
      for (final item in rawList) {
        if (item is Map<String, dynamic>) {
          final parsed = AccentIdol.fromMap(item);
          if (parsed.id.isNotEmpty && parsed.name.isNotEmpty) idols.add(parsed);
        } else if (item is Map) {
          final parsed = AccentIdol.fromMap(Map<String, dynamic>.from(item));
          if (parsed.id.isNotEmpty && parsed.name.isNotEmpty) idols.add(parsed);
        }
      }
      return _enforceSingleActivePerLanguage(idols);
    } on FormatException {
      return [];
    }
  }

  Future<void> _writeToDisk(List<AccentIdol> idols) async {
    final file = await _idolsFile();
    await file.parent.create(recursive: true);
    final encoded = const JsonEncoder.withIndent('  ').convert({
      'idols': idols.map((e) => e.toMap()).toList(),
    });
    await _atomicWrite(file, encoded);
  }

  Future<String?> _readWithBackup(File file) async {
    if (await file.exists()) {
      try {
        return await file.readAsString();
      } on FileSystemException {
        // Fall through to backup.
      }
    }
    final backup = File('${file.path}.bak');
    if (await backup.exists()) {
      try {
        return await backup.readAsString();
      } on FileSystemException {
        return null;
      }
    }
    return null;
  }

  Future<void> _atomicWrite(File target, String contents) async {
    final tmp = File('${target.path}.tmp');
    final backup = File('${target.path}.bak');

    await tmp.writeAsString(contents, flush: true);

    if (await target.exists()) {
      if (await backup.exists()) {
        await backup.delete();
      }
      await target.rename(backup.path);
    }

    await tmp.rename(target.path);

    if (await backup.exists()) {
      await backup.delete();
    }
  }

  Future<Directory> _getDocsDir() async {
    if (docsDirProvider != null) {
      return docsDirProvider!();
    }
    return getApplicationDocumentsDirectory();
  }

  Future<File> _idolsFile() async {
    final docs = await _getDocsDir();
    return File(p.join(docs.path, 'accent', 'accent_idols.json'));
  }
}
