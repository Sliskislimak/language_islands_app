import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:language_islands_app/core/models/fsrs_card_record.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Atomowe repozytorium lokalnego stanu FSRS (`{Documents}/logs/fsrs_state.json`).
///
/// Plik jest ściśle lokalny (wykluczony z GitHub Gist Sync) i zapisywany
/// kolejkowo ze wzorcem `.tmp` → `.bak` → `rename`.
class FsrsStateRepository {
  FsrsStateRepository({Future<Directory> Function()? docsDirProvider})
      : _docsDirProvider = docsDirProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _docsDirProvider;
  Future<void> _queue = Future<void>.value();
  FsrsStateSnapshot? _cache;

  /// Wylicza deterministyczny, dodatni, niezerowy 31-bitowy identyfikator FNV-1a.
  static int computeFnv1a31(String input) {
    var hash = 0x811c9dc5;
    final units = utf8.encode(input);
    for (final byte in units) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    final positive31 = hash & 0x7FFFFFFF;
    return positive31 == 0 ? 1 : positive31;
  }

  /// Przydziela stabilny, wolny od kolizji `cardId` (31-bit dodatni `int` > 0)
  /// dla pary `(collectionId, sentenceId)`.
  static int resolveCollisionFreeCardId({
    required String compositeKey,
    required Map<String, FsrsCardRecord> existingCards,
  }) {
    final existing = existingCards[compositeKey];
    if (existing != null && existing.cardId > 0) {
      return existing.cardId;
    }

    final usedByOthers = <int>{
      for (final entry in existingCards.entries)
        if (entry.key != compositeKey) entry.value.cardId,
    };

    var candidate = computeFnv1a31(compositeKey);
    while (usedByOthers.contains(candidate)) {
      candidate = ((candidate + 1) & 0x7FFFFFFF);
      if (candidate == 0) candidate = 1;
    }
    return candidate;
  }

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
    return File(p.join(docs.path, 'logs', 'fsrs_state.json'));
  }

  Future<FsrsStateSnapshot> loadSnapshot() {
    return _enqueue(_loadUnlocked);
  }

  Future<DateTime?> getMigratedAtUtc() async {
    final snap = await loadSnapshot();
    return snap.migratedAtUtc;
  }

  /// Alokuje stabilny `cardId` dla `(collectionId, sentenceId)` z uwzględnieniem
  /// rozstrzygania ewentualnych kolizji w obecnym stanie repozytorium.
  Future<int> allocateCardId({
    required String collectionId,
    required String sentenceId,
  }) {
    final key = FsrsCardRecord.buildCompositeKey(collectionId, sentenceId);
    return _enqueue(() async {
      final snap = await _loadUnlocked();
      return resolveCollisionFreeCardId(
        compositeKey: key,
        existingCards: snap.cards,
      );
    });
  }

  /// Pobiera zapisany rekord FSRS dla zdania. Jeśli `collectionId` jest puste
  /// lub nie podano go (np. wywołanie z karty bez kontekstu kolekcji),
  /// wyszukuje najnowszy rekord pasujący po `sentenceId`.
  Future<FsrsCardRecord?> getRecord({
    required String sentenceId,
    String? collectionId,
  }) {
    final trimmedSentenceId = sentenceId.trim();
    final trimmedColId = collectionId?.trim();
    return _enqueue(() async {
      final snap = await _loadUnlocked();
      if (trimmedColId != null && trimmedColId.isNotEmpty) {
        final key = FsrsCardRecord.buildCompositeKey(
          trimmedColId,
          trimmedSentenceId,
        );
        final exact = snap.cards[key];
        if (exact != null) return exact;
      }

      FsrsCardRecord? fallbackMatch;
      for (final record in snap.cards.values) {
        if (record.sentenceId == trimmedSentenceId) {
          if (fallbackMatch == null) {
            fallbackMatch = record;
          } else {
            final aTime = fallbackMatch.lastRecallAtUtc ??
                DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
            final bTime = record.lastRecallAtUtc ??
                DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
            if (bTime.isAfter(aTime)) {
              fallbackMatch = record;
            }
          }
        }
      }
      return fallbackMatch;
    });
  }

  /// Zwraca wszystkie rekordy kart FSRS dla wskazanego języka docelowego.
  Future<List<FsrsCardRecord>> recordsForLanguage(String languageCode) {
    final normalized = languageCode.trim().toLowerCase();
    return _enqueue(() async {
      final snap = await _loadUnlocked();
      return snap.cards.values
          .where((r) => r.languageCode.trim().toLowerCase() == normalized)
          .toList();
    });
  }

  /// Zapisuje lub aktualizuje pojedynczy rekord karty FSRS (z gwarancją
  /// bezkolizyjnego `cardId`).
  Future<FsrsCardRecord> upsertRecord(FsrsCardRecord record) {
    return _enqueue(() async {
      final snap = await _loadUnlocked();
      final key = record.compositeKey;
      final resolvedId = resolveCollisionFreeCardId(
        compositeKey: key,
        existingCards: snap.cards,
      );
      final normalizedRecord = resolvedId == record.cardId
          ? record
          : record.copyWith(
              cardId: resolvedId,
              card: record.card.copyWith(cardId: resolvedId),
            );

      final nextCards = Map<String, FsrsCardRecord>.from(snap.cards);
      nextCards[key] = normalizedRecord;
      final nextSnap = snap.copyWith(cards: nextCards);
      await _writeUnlocked(nextSnap);
      _cache = nextSnap;
      return normalizedRecord;
    });
  }

  /// Resetuje stan wszystkich kart FSRS i ustawia znacznik czasu `migratedAtUtc`
  /// (używane podczas czystej migracji startowej lub ręcznego resetu z Ustawień).
  Future<FsrsStateSnapshot> resetAndMarkMigrated({
    DateTime? migratedAtUtc,
    Map<String, FsrsCardRecord> initialCards = const {},
  }) {
    final timestamp = (migratedAtUtc ?? DateTime.now().toUtc()).toUtc();
    return _enqueue(() async {
      final nextSnap = FsrsStateSnapshot(
        version: 1,
        migratedAtUtc: timestamp,
        cards: Map<String, FsrsCardRecord>.unmodifiable(initialCards),
      );
      await _writeUnlocked(nextSnap);
      _cache = nextSnap;
      return nextSnap;
    });
  }

  Future<FsrsStateSnapshot> _loadUnlocked() async {
    if (_cache != null) return _cache!;
    final file = await _stateFile();
    final raw = await _readWithBackupFallback(file);
    if (raw == null || raw.trim().isEmpty) {
      _cache = const FsrsStateSnapshot();
      return _cache!;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _cache = FsrsStateSnapshot.fromMap(Map<String, dynamic>.from(decoded));
        return _cache!;
      }
      _cache = const FsrsStateSnapshot();
      return _cache!;
    } catch (_) {
      _cache = const FsrsStateSnapshot();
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

  Future<void> _writeUnlocked(FsrsStateSnapshot snapshot) async {
    final target = await _stateFile();
    await target.parent.create(recursive: true);

    final payload =
        const JsonEncoder.withIndent('  ').convert(snapshot.toMap());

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
