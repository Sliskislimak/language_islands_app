import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:language_islands_app/core/models/ai_coach_models.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Atomowe repozytorium lokalnych raportów AI Coach (`{Documents}/logs/ai_reports.json`).
///
/// Plik jest ściśle lokalny (nigdy nie trafia do GitHub Gist).
class AiReportRepository {
  AiReportRepository({Future<Directory> Function()? docsDirProvider})
      : _docsDirProvider = docsDirProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _docsDirProvider;
  Future<void> _queue = Future<void>.value();
  List<AiCoachReport>? _cache;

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

  Future<File> _reportsFile() async {
    final docs = await _docsDirProvider();
    return File(p.join(docs.path, 'logs', 'ai_reports.json'));
  }

  Future<List<AiCoachReport>> loadReports() {
    return _enqueue(_loadUnlocked);
  }

  Future<List<AiCoachReport>> saveReport(AiCoachReport report) {
    return _enqueue(() async {
      final list = List<AiCoachReport>.from(await _loadUnlocked());
      final idx = list.indexWhere((r) => r.id == report.id);
      if (idx >= 0) {
        list[idx] = report;
      } else {
        list.add(report);
      }
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      await _writeUnlocked(list);
      _cache = list;
      return list;
    });
  }

  Future<List<AiCoachReport>> deleteReport(String id) {
    return _enqueue(() async {
      final list = (await _loadUnlocked()).where((r) => r.id != id).toList();
      await _writeUnlocked(list);
      _cache = list;
      return list;
    });
  }

  Future<List<AiCoachReport>> _loadUnlocked() async {
    if (_cache != null) return List<AiCoachReport>.from(_cache!);
    final file = await _reportsFile();
    final raw = await _readWithBackupFallback(file);
    if (raw == null || raw.trim().isEmpty) {
      _cache = const [];
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      final items = decoded is List
          ? decoded
          : (decoded is Map && decoded['reports'] is List
              ? decoded['reports'] as List
              : const <dynamic>[]);
      final parsed = <AiCoachReport>[];
      for (final item in items) {
        if (item is Map) {
          parsed.add(AiCoachReport.fromMap(Map<String, dynamic>.from(item)));
        }
      }
      parsed.sort((a, b) => b.createdAt.compareTo(a.createdAt));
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

  Future<void> _writeUnlocked(List<AiCoachReport> reports) async {
    final target = await _reportsFile();
    await target.parent.create(recursive: true);

    final payload = const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'reports': reports.map((e) => e.toMap()).toList(),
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
