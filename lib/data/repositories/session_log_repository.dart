import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:language_islands_app/core/models/session_telemetry.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Atomowe repozytorium lokalnych logów sesji (`{Documents}/logs/session_logs.json`).
///
/// Plik jest ściśle lokalny (nigdy nie trafia do GitHub Gist).
class SessionLogRepository {
  SessionLogRepository({Future<Directory> Function()? docsDirProvider})
      : _docsDirProvider = docsDirProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _docsDirProvider;
  Future<void> _queue = Future<void>.value();
  List<CompletedSessionLog>? _cache;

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

  Future<File> _logsFile() async {
    final docs = await _docsDirProvider();
    return File(p.join(docs.path, 'logs', 'session_logs.json'));
  }

  Future<List<CompletedSessionLog>> loadLogs() {
    return _enqueue(_loadUnlocked);
  }

  Future<List<CompletedSessionLog>> appendLog(CompletedSessionLog log) {
    return _enqueue(() async {
      final list = List<CompletedSessionLog>.from(await _loadUnlocked());
      final existingIdx = list.indexWhere((e) => e.sessionId == log.sessionId);
      if (existingIdx >= 0) {
        list[existingIdx] = log;
      } else {
        list.add(log);
      }
      list.sort((a, b) => b.startedAt.compareTo(a.startedAt));
      await _writeUnlocked(list);
      _cache = list;
      return list;
    });
  }

  Future<List<CompletedSessionLog>> updateSelfAssessment(
    String sessionId,
    SessionSelfAssessment assessment,
  ) {
    return _enqueue(() async {
      final list = List<CompletedSessionLog>.from(await _loadUnlocked());
      final idx = list.indexWhere((e) => e.sessionId == sessionId);
      if (idx < 0) return list;
      list[idx] = list[idx].copyWith(selfAssessment: assessment);
      await _writeUnlocked(list);
      _cache = list;
      return list;
    });
  }

  Future<List<CompletedSessionLog>> recentLogs({
    int days = 14,
    DateTime? now,
  }) async {
    final all = await loadLogs();
    final cutoff = (now ?? DateTime.now().toUtc())
        .toUtc()
        .subtract(Duration(days: days));
    return all
        .where((log) => !log.startedAt.toUtc().isBefore(cutoff))
        .toList();
  }

  Future<void> deleteAllLogs() {
    return _enqueue(() async {
      await _writeUnlocked(const []);
      _cache = const [];
    });
  }

  Future<List<CompletedSessionLog>> _loadUnlocked() async {
    if (_cache != null) return List<CompletedSessionLog>.from(_cache!);
    final file = await _logsFile();
    final raw = await _readWithBackupFallback(file);
    if (raw == null || raw.trim().isEmpty) {
      _cache = const [];
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      final items = decoded is List
          ? decoded
          : (decoded is Map && decoded['logs'] is List
              ? decoded['logs'] as List
              : const <dynamic>[]);
      final parsed = <CompletedSessionLog>[];
      for (final item in items) {
        if (item is Map) {
          parsed.add(
            CompletedSessionLog.fromMap(Map<String, dynamic>.from(item)),
          );
        }
      }
      parsed.sort((a, b) => b.startedAt.compareTo(a.startedAt));
      _cache = parsed;
      return parsed;
    } catch (_) {
      _cache = const [];
      return const [];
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

  Future<void> _writeUnlocked(List<CompletedSessionLog> logs) async {
    final target = await _logsFile();
    await target.parent.create(recursive: true);

    final payload = const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'logs': logs.map((e) => e.toMap()).toList(),
    });

    final tmp = File('${target.path}.tmp');
    final backup = File('${target.path}.bak');

    await tmp.writeAsString(payload, flush: true);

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
}
