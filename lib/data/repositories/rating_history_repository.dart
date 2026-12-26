import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:language_islands_app/core/models/session_telemetry.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Atomowe repozytorium natychmiastowej historii zmian ocen gwiazdkowych
/// (`{Documents}/logs/rating_history.json`).
///
/// Plik jest ściśle lokalny (wykluczony z GitHub Gist Sync).
class RatingHistoryRepository {
  RatingHistoryRepository({Future<Directory> Function()? docsDirProvider})
      : _docsDirProvider = docsDirProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _docsDirProvider;
  Future<void> _queue = Future<void>.value();
  List<RatingChangeEvent>? _cache;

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

  Future<File> _historyFile() async {
    final docs = await _docsDirProvider();
    return File(p.join(docs.path, 'logs', 'rating_history.json'));
  }

  Future<void> recordEvent(RatingChangeEvent event) {
    return _enqueue(() async {
      final list = List<RatingChangeEvent>.from(await _loadUnlocked());
      list.add(event);
      list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      await _writeUnlocked(list);
      _cache = list;
    });
  }

  /// Zastępuje poprzednie zdarzenie z tej samej prezentacji karty (np. korekta
  /// pomyłkowego kliknięcia gwiazdki przed przejściem dalej) lub dopisuje nowe,
  /// jeśli poprzednie nie zostało znalezione.
  Future<void> replaceOrRecordEvent({
    required RatingChangeEvent event,
    DateTime? previousEventTimestamp,
  }) {
    if (previousEventTimestamp == null) {
      return recordEvent(event);
    }
    final targetTs = previousEventTimestamp.toUtc();
    return _enqueue(() async {
      final list = List<RatingChangeEvent>.from(await _loadUnlocked());
      final idx = list.indexWhere(
        (e) =>
            e.sentenceId == event.sentenceId &&
            e.collectionId == event.collectionId &&
            e.mode == event.mode &&
            e.timestamp.toUtc().isAtSameMomentAs(targetTs),
      );
      if (idx >= 0) {
        list[idx] = event;
      } else {
        list.add(event);
      }
      list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      await _writeUnlocked(list);
      _cache = list;
    });
  }

  Future<List<RatingChangeEvent>> getEventsForSentence(
    String sentenceId, {
    String? collectionId,
  }) {
    final targetId = sentenceId.trim();
    final targetCol = collectionId?.trim();
    return _enqueue(() async {
      final all = await _loadUnlocked();
      final filtered = all.where((e) {
        if (e.sentenceId.trim() != targetId) return false;
        if (targetCol != null &&
            targetCol.isNotEmpty &&
            e.collectionId.trim().isNotEmpty &&
            e.collectionId.trim() != targetCol) {
          return false;
        }
        return true;
      }).toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return filtered;
    });
  }

  Future<List<RatingChangeEvent>> getRecentEvents({
    String? languageCode,
    int days = 30,
    DateTime? now,
  }) {
    final normalizedLang = languageCode?.trim().toLowerCase();
    return _enqueue(() async {
      final all = await _loadUnlocked();
      final cutoff = (now ?? DateTime.now().toUtc())
          .toUtc()
          .subtract(Duration(days: days));
      final filtered = all.where((e) {
        if (e.timestamp.toUtc().isBefore(cutoff)) return false;
        if (normalizedLang != null && normalizedLang.isNotEmpty) {
          final eventLang = e.languageCode?.trim().toLowerCase();
          if (eventLang != normalizedLang) return false;
        }
        return true;
      }).toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return filtered;
    });
  }

  Future<List<RatingChangeEvent>> _loadUnlocked() async {
    if (_cache != null) return List<RatingChangeEvent>.from(_cache!);
    final file = await _historyFile();
    final raw = await _readWithBackupFallback(file);
    if (raw == null || raw.trim().isEmpty) {
      _cache = const [];
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      final items = decoded is List
          ? decoded
          : (decoded is Map && decoded['events'] is List
              ? decoded['events'] as List
              : const <dynamic>[]);
      final parsed = <RatingChangeEvent>[];
      for (final item in items) {
        if (item is Map) {
          parsed.add(
            RatingChangeEvent.fromMap(Map<String, dynamic>.from(item)),
          );
        }
      }
      parsed.sort((a, b) => b.timestamp.compareTo(a.timestamp));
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

  Future<void> _writeUnlocked(List<RatingChangeEvent> events) async {
    final target = await _historyFile();
    await target.parent.create(recursive: true);

    final payload = const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'events': events.map((e) => e.toMap()).toList(),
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
