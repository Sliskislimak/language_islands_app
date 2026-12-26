import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Atomowe repozytorium stanu 12-etapowego rozciągalnego planu 90 dni
/// (`{Documents}/logs/roadmap_state.json`), izolowane per `languageCode`.
///
/// Plik jest ściśle lokalny (wykluczony z GitHub Gist Sync) i zapisywany
/// kolejkowo ze wzorcem `.tmp` → `.bak` → `rename`.
class RoadmapStateRepository {
  RoadmapStateRepository({Future<Directory> Function()? docsDirProvider})
      : _docsDirProvider = docsDirProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _docsDirProvider;
  Future<void> _queue = Future<void>.value();
  Map<String, LanguageRoadmapState>? _cache;

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.catchError((_) {}).then((_) async {
      try {
        final result = await action();
        if (!completer.isCompleted) {
          completer.complete(result);
        }
      } catch (e, st) {
        if (!completer.isCompleted) {
          completer.completeError(e, st);
        }
      }
    });
    return completer.future;
  }

  Future<File> _stateFile() async {
    final docs = await _docsDirProvider();
    return File(p.join(docs.path, 'logs', 'roadmap_state.json'));
  }

  Future<LanguageRoadmapState> loadForLanguage(
    String languageCode, {
    DateTime? nowUtc,
  }) {
    final lang = _normLang(languageCode);
    return _enqueue(() async {
      final all = await _loadUnlocked();
      return all[lang] ?? LanguageRoadmapState.initial(lang, nowUtc: nowUtc);
    });
  }

  Future<LanguageRoadmapState> saveForLanguage(LanguageRoadmapState state) {
    final lang = _normLang(state.languageCode);
    final normalized = state.copyWith(languageCode: lang);
    return _enqueue(() async {
      final all = Map<String, LanguageRoadmapState>.from(await _loadUnlocked());
      all[lang] = normalized;
      await _writeUnlocked(all);
      _cache = all;
      return normalized;
    });
  }

  Future<LanguageRoadmapState> toggleChecklistItem({
    required String languageCode,
    required String itemId,
    DateTime? nowUtc,
  }) {
    final lang = _normLang(languageCode);
    return _enqueue(() async {
      final all = Map<String, LanguageRoadmapState>.from(await _loadUnlocked());
      final current =
          all[lang] ?? LanguageRoadmapState.initial(lang, nowUtc: nowUtc);
      final nextSet = Set<String>.from(current.completedChecklistItemIds);
      if (nextSet.contains(itemId)) {
        nextSet.remove(itemId);
      } else {
        nextSet.add(itemId);
      }
      final updated = current.copyWith(completedChecklistItemIds: nextSet);
      all[lang] = updated;
      await _writeUnlocked(all);
      _cache = all;
      return updated;
    });
  }

  Future<LanguageRoadmapState> advanceStage({
    required String languageCode,
    DateTime? nowUtc,
  }) {
    final lang = _normLang(languageCode);
    final utcNow = (nowUtc ?? DateTime.now().toUtc()).toUtc();
    return _enqueue(() async {
      final all = Map<String, LanguageRoadmapState>.from(await _loadUnlocked());
      final current =
          all[lang] ?? LanguageRoadmapState.initial(lang, nowUtc: utcNow);
      if (!current.canAdvanceStage) return current;
      final updated = current.copyWith(
        currentStage: current.currentStage + 1,
        stageStartedAtUtc: utcNow,
      );
      all[lang] = updated;
      await _writeUnlocked(all);
      _cache = all;
      return updated;
    });
  }

  Future<LanguageRoadmapState> recordActiveDates({
    required String languageCode,
    required Iterable<String> dateKeys,
    DateTime? nowUtc,
  }) {
    final lang = _normLang(languageCode);
    return _enqueue(() async {
      final all = Map<String, LanguageRoadmapState>.from(await _loadUnlocked());
      final current =
          all[lang] ?? LanguageRoadmapState.initial(lang, nowUtc: nowUtc);
      final merged = <String>{
        ...current.activeDates,
        for (final k in dateKeys)
          if (k.trim().isNotEmpty) k.trim(),
      }.toList()
        ..sort();
      if (merged.length == current.activeDates.length &&
          all.containsKey(lang)) {
        return current;
      }
      final updated = current.copyWith(activeDates: merged);
      all[lang] = updated;
      await _writeUnlocked(all);
      _cache = all;
      return updated;
    });
  }

  Future<Map<String, LanguageRoadmapState>> _loadUnlocked() async {
    if (_cache != null) return _cache!;
    final file = await _stateFile();
    final raw = await _readWithBackupFallback(file);
    if (raw == null || raw.trim().isEmpty) {
      _cache = const {};
      return _cache!;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['byLanguage'] is Map) {
        final byLang = Map<String, dynamic>.from(decoded['byLanguage'] as Map);
        final parsed = <String, LanguageRoadmapState>{};
        byLang.forEach((key, value) {
          if (value is Map) {
            final state = LanguageRoadmapState.fromMap(
              Map<String, dynamic>.from(value),
            );
            parsed[_normLang(key)] = state;
          }
        });
        _cache = parsed;
        return _cache!;
      }
      _cache = const {};
      return _cache!;
    } catch (_) {
      _cache = const {};
      return _cache!;
    }
  }

  Future<String?> _readWithBackupFallback(File file) async {
    if (await file.exists()) {
      try {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) return content;
      } on FileSystemException {
        // Fallback do .bak poniżej.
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

  Future<void> _writeUnlocked(Map<String, LanguageRoadmapState> byLang) async {
    final target = await _stateFile();
    await target.parent.create(recursive: true);

    final serialized = <String, dynamic>{};
    byLang.forEach((k, v) {
      serialized[_normLang(k)] = v.toMap();
    });

    final payload = const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
      'version': 1,
      'byLanguage': serialized,
    });

    final tmp = File('${target.path}.tmp');
    final backup = File('${target.path}.bak');

    await tmp.writeAsString(payload, flush: true);
    if (await target.exists()) {
      try {
        await target.copy(backup.path);
      } on FileSystemException {
        // Najlepszy wysiłek dla kopii zapasowej.
      }
    }
    await tmp.rename(target.path);
  }

  static String _normLang(String code) {
    final trimmed = code.trim().toLowerCase();
    return trimmed.isEmpty ? 'ja' : trimmed;
  }
}
