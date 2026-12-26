import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:language_islands_app/core/models/daily_plan_override.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Atomowe repozytorium jednorazowego nadpisania planu dnia
/// (`{Documents}/logs/daily_plan_override.json`), izolowane per `languageCode`.
///
/// Plik jest ściśle lokalny (wykluczony z GitHub Gist Sync), zapisywany
/// kolejkowo ze wzorcem `.tmp` → `.bak` → `rename`, i automatycznie usuwa
/// wygasłe nadpisania po minięciu `targetDateKey` w czasie lokalnym.
class DailyPlanOverrideRepository {
  DailyPlanOverrideRepository({Future<Directory> Function()? docsDirProvider})
      : _docsDirProvider = docsDirProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _docsDirProvider;
  Future<void> _queue = Future<void>.value();
  Map<String, DailyPlanOverride>? _cache;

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

  Future<File> _overrideFile() async {
    final docs = await _docsDirProvider();
    return File(p.join(docs.path, 'logs', 'daily_plan_override.json'));
  }

  /// Zwraca nadpisanie aktywne DOKŁADNIE na dzień [nowLocal] dla [languageCode],
  /// automatycznie czyszcząc wygasłe wpisy.
  Future<DailyPlanOverride?> getActiveOverrideForDate({
    required String languageCode,
    DateTime? nowLocal,
  }) {
    final lang = _normLang(languageCode);
    final localRef = nowLocal ?? DateTime.now();
    return _enqueue(() async {
      final all = await _loadAndPruneExpiredUnlocked(localRef);
      final candidate = all[lang];
      if (candidate == null) return null;
      return candidate.isActiveForLocalDate(localRef) ? candidate : null;
    });
  }

  /// Zwraca dowolne nieprzeterminowane (dzisiejsze lub przyszłe — np. na jutro)
  /// nadpisanie dla [languageCode] (do podglądu w AI Coach Screen).
  Future<DailyPlanOverride?> getOverrideForLanguage({
    required String languageCode,
    DateTime? nowLocal,
  }) {
    final lang = _normLang(languageCode);
    final localRef = nowLocal ?? DateTime.now();
    return _enqueue(() async {
      final all = await _loadAndPruneExpiredUnlocked(localRef);
      return all[lang];
    });
  }

  Future<void> saveOverride(
    DailyPlanOverride override, {
    DateTime? nowLocal,
  }) {
    final lang = _normLang(override.languageCode);
    final localRef = nowLocal ?? DateTime.now();
    return _enqueue(() async {
      final all = Map<String, DailyPlanOverride>.from(
        await _loadAndPruneExpiredUnlocked(localRef),
      );
      all[lang] = override;
      await _writeUnlocked(all);
      _cache = all;
    });
  }

  Future<void> clearOverride(String languageCode) {
    final lang = _normLang(languageCode);
    return _enqueue(() async {
      final all = Map<String, DailyPlanOverride>.from(await _loadUnlocked());
      if (all.remove(lang) != null) {
        await _writeUnlocked(all);
        _cache = all;
      }
    });
  }

  Future<Map<String, DailyPlanOverride>> _loadAndPruneExpiredUnlocked(
    DateTime nowLocal,
  ) async {
    final current = await _loadUnlocked();
    if (current.isEmpty) return current;

    final pruned = <String, DailyPlanOverride>{};
    var removedAny = false;
    current.forEach((lang, item) {
      if (item.isExpiredForLocalDate(nowLocal)) {
        removedAny = true;
      } else {
        pruned[lang] = item;
      }
    });

    if (removedAny) {
      await _writeUnlocked(pruned);
      _cache = pruned;
    }
    return pruned;
  }

  Future<Map<String, DailyPlanOverride>> _loadUnlocked() async {
    if (_cache != null) return _cache!;
    final file = await _overrideFile();
    final raw = await _readWithBackupFallback(file);
    if (raw == null || raw.trim().isEmpty) {
      _cache = const {};
      return _cache!;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['byLanguage'] is Map) {
        final byLang = Map<String, dynamic>.from(decoded['byLanguage'] as Map);
        final parsed = <String, DailyPlanOverride>{};
        byLang.forEach((key, value) {
          if (value is Map) {
            final item = DailyPlanOverride.fromMap(
              Map<String, dynamic>.from(value),
            );
            if (DailyPlanOverride.isValidDateKey(item.targetDateKey)) {
              parsed[_normLang(key)] = item;
            }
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

  Future<void> _writeUnlocked(Map<String, DailyPlanOverride> byLang) async {
    final target = await _overrideFile();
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
