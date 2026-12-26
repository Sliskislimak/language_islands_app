import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Atomowe repozytorium logu decyzji użytkownika na karcie „Na teraz”
/// (`{Documents}/logs/plan_feedback.json`).
///
/// Plik jest ściśle lokalny (wykluczony z GitHub Gist Sync) i zapisywany
/// kolejkowo ze wzorcem `.tmp` → `.bak` → `rename`.
class PlanFeedbackRepository {
  PlanFeedbackRepository({Future<Directory> Function()? docsDirProvider})
      : _docsDirProvider = docsDirProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _docsDirProvider;
  Future<void> _queue = Future<void>.value();
  List<PlanFeedbackEvent>? _cache;

  static const int maxRetainedEvents = 1000;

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

  Future<File> _feedbackFile() async {
    final docs = await _docsDirProvider();
    return File(p.join(docs.path, 'logs', 'plan_feedback.json'));
  }

  Future<List<PlanFeedbackEvent>> loadAll() {
    return _enqueue(() async => List<PlanFeedbackEvent>.from(await _loadUnlocked()));
  }

  Future<List<PlanFeedbackEvent>> eventsForLanguage(String languageCode) {
    final normalized = languageCode.trim().toLowerCase();
    return _enqueue(() async {
      final all = await _loadUnlocked();
      return all
          .where((e) => e.languageCode.trim().toLowerCase() == normalized)
          .toList();
    });
  }

  Future<void> recordEvent(PlanFeedbackEvent event) {
    return _enqueue(() async {
      final current = List<PlanFeedbackEvent>.from(await _loadUnlocked());
      current.add(event);
      current.sort((a, b) => b.timestampUtc.compareTo(a.timestampUtc));
      final trimmed = current.length > maxRetainedEvents
          ? current.sublist(0, maxRetainedEvents)
          : current;
      await _writeUnlocked(trimmed);
      _cache = trimmed;
    });
  }

  Future<List<PlanFeedbackEvent>> _loadUnlocked() async {
    if (_cache != null) return _cache!;
    final file = await _feedbackFile();
    final raw = await _readWithBackupFallback(file);
    if (raw == null || raw.trim().isEmpty) {
      _cache = const [];
      return _cache!;
    }
    try {
      final decoded = jsonDecode(raw);
      final rawEvents = decoded is Map ? decoded['events'] : decoded;
      if (rawEvents is List) {
        final list = rawEvents
            .whereType<Map>()
            .map((m) => PlanFeedbackEvent.fromMap(Map<String, dynamic>.from(m)))
            .toList();
        list.sort((a, b) => b.timestampUtc.compareTo(a.timestampUtc));
        _cache = list;
        return _cache!;
      }
      _cache = const [];
      return _cache!;
    } catch (_) {
      _cache = const [];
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

  Future<void> _writeUnlocked(List<PlanFeedbackEvent> events) async {
    final target = await _feedbackFile();
    await target.parent.create(recursive: true);

    final payload = const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
      'version': 1,
      'events': events.map((e) => e.toMap()).toList(),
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
}
