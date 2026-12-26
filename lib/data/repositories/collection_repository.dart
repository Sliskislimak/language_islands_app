import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/services/audio_path_resolver.dart';
import 'package:language_islands_app/core/services/language_detector.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Persists user-imported [SentenceCollection] JSON on disk.
/// No bundled or mock sentence data is ever injected here.
///
/// Writes are serialized via an async queue and written atomically
/// (`.tmp` → `.bak` backup → rename) to eliminate race conditions and corruption.
class CollectionRepository {
  CollectionRepository({this.collectionsDirectoryOverride});

  final Directory? collectionsDirectoryOverride;
  List<SentenceCollection>? _cache;
  Future<void> _queue = Future.value();

  Future<List<SentenceCollection>> loadAll() {
    return _enqueue(_loadAllUnlocked);
  }

  Future<SentenceCollection?> getById(String id) {
    return _enqueue(() => _getByIdUnlocked(id));
  }

  Future<SentenceCollection> importFromJsonString(
    String jsonStr, {
    String? title,
  }) {
    return _enqueue(() async {
      final decoded = jsonDecode(jsonStr);
      final hasExplicitTarget = decoded is Map &&
          _hasExplicitTargetLanguage(decoded);
      var imported = SentenceCollection.fromJsonString(jsonStr);
      final trimmedTitle = title?.trim();
      if (trimmedTitle != null && trimmedTitle.isNotEmpty) {
        imported = imported.copyWith(title: trimmedTitle);
      }

      final repairedLang = LanguageDetector.suggestedRepairLanguage(
        imported,
        hadExplicitTargetLanguage: hasExplicitTarget,
      );
      if (repairedLang != null) {
        imported = imported.copyWith(targetLanguage: repairedLang);
      } else if (imported.targetLanguage == null ||
          imported.targetLanguage!.trim().isEmpty) {
        imported = imported.copyWith(
          targetLanguage: LanguageDetector.detectForCollection(
            imported,
            fallbackLanguage: 'ja',
          ),
        );
      }

      final all = await _loadAllUnlocked();
      final existingIds = {
        for (final collection in all) collection.id,
      };
      final id = independentCollectionId(
        baseId: imported.id,
        idExists: existingIds.contains,
      );
      if (id != imported.id) {
        imported = imported.copyWith(id: id);
      }

      await _writeCollection(imported);
      _cache = null;
      return imported;
    });
  }

  Future<void> addSentence(String collectionId, Sentence sentence) {
    return _enqueue(() async {
      final all = await _loadAllUnlocked();
      final index = all.indexWhere((c) => c.id == collectionId);
      if (index < 0) {
        throw StateError('Collection "$collectionId" not found.');
      }

      final collection = all[index];
      final updatedSentences = List<Sentence>.from(collection.sentences)
        ..add(sentence);
      final updatedCollection = collection.copyWith(sentences: updatedSentences);
      await _writeCollection(updatedCollection);

      final next = List<SentenceCollection>.from(all);
      next[index] = updatedCollection;
      _cache = next;
    });
  }

  Future<void> deleteSentence(String collectionId, String sentenceId) {
    return _enqueue(() async {
      final all = await _loadAllUnlocked();
      final index = all.indexWhere((c) => c.id == collectionId);
      if (index < 0) {
        throw StateError('Collection "$collectionId" not found.');
      }

      final collection = all[index];
      final updatedSentences =
          collection.sentences.where((s) => s.id != sentenceId).toList();
      final updatedCollection = collection.copyWith(sentences: updatedSentences);
      await _writeCollection(updatedCollection);

      final next = List<SentenceCollection>.from(all);
      next[index] = updatedCollection;
      _cache = next;
    });
  }

  Future<void> reorderSentences(
    String collectionId,
    int oldIndex,
    int newIndex,
  ) {
    return _enqueue(() async {
      final all = await _loadAllUnlocked();
      final index = all.indexWhere((c) => c.id == collectionId);
      if (index < 0) return;

      final collection = all[index];
      final list = List<Sentence>.from(collection.sentences);
      if (oldIndex < 0 || oldIndex >= list.length) return;
      if (newIndex < 0 || newIndex > list.length) return;

      var targetIndex = newIndex;
      if (oldIndex < targetIndex) {
        targetIndex -= 1;
      }
      final item = list.removeAt(oldIndex);
      list.insert(targetIndex, item);

      final updatedCollection = collection.copyWith(sentences: list);
      await _writeCollection(updatedCollection);

      final next = List<SentenceCollection>.from(all);
      next[index] = updatedCollection;
      _cache = next;
    });
  }

  Future<void> updateSentence(String collectionId, Sentence sentence) {
    return _enqueue(() async {
      final all = await _loadAllUnlocked();
      final index = all.indexWhere((c) => c.id == collectionId);
      if (index < 0) {
        throw StateError('Collection "$collectionId" not found.');
      }

      final collection = all[index];
      final sentenceIndex = collection.sentences.indexWhere(
        (s) => s.id == sentence.id,
      );
      if (sentenceIndex < 0) {
        throw StateError(
          'Sentence "${sentence.id}" not found in "$collectionId".',
        );
      }

      final updatedSentences = List<Sentence>.from(collection.sentences);
      updatedSentences[sentenceIndex] = sentence;
      final updatedCollection = collection.copyWith(sentences: updatedSentences);
      await _writeCollection(updatedCollection);

      final next = List<SentenceCollection>.from(all);
      next[index] = updatedCollection;
      _cache = next;
    });
  }

  Future<void> updateCollection(SentenceCollection collection) {
    return _enqueue(() async {
      final all = await _loadAllUnlocked();
      final index = all.indexWhere((c) => c.id == collection.id);
      if (index >= 0) {
        final next = List<SentenceCollection>.from(all);
        next[index] = collection;
        _cache = next;
      } else {
        final next = List<SentenceCollection>.from(all)..add(collection);
        next.sort((a, b) => a.title.compareTo(b.title));
        _cache = next;
      }
      await _writeCollection(collection);
    });
  }

  Future<SentenceCollection> updateCollectionFromJson(
    String collectionId,
    String jsonStr,
  ) {
    return _enqueue(() async {
      final decoded = jsonDecode(jsonStr);
      if (decoded is! Map) {
        throw const FormatException(
          'JSON kolekcji musi być obiektem zawierającym co najmniej title i sentences.',
        );
      }
      final map = Map<String, dynamic>.from(decoded);
      final rawId = map['id'];
      if (rawId == null || (rawId is String && rawId.trim().isEmpty)) {
        map['id'] = collectionId;
      }

      final updated = SentenceCollection.fromMap(map);

      // If ID changed in JSON, delete old file to prevent orphaned duplication
      if (updated.id != collectionId) {
        await _deleteCollectionUnlocked(collectionId);
      }

      await _writeCollection(updated);
      _cache = null;
      return updated;
    });
  }

  /// Clears all recorded and cached audio for the collection with [collectionId],
  /// deleting files from disk (in both audio_cache/ and user_recordings/), and resetting
  /// audio paths and Base64 fields in the collection sentences.
  Future<SentenceCollection?> clearCollectionAudio(String collectionId) {
    return _enqueue(() async {
      final collection = await _getByIdUnlocked(collectionId);
      if (collection == null) return null;

      await _deleteAudioFilesForCollection(collection);

      final cleanedSentences = collection.sentences.map((s) {
        return s.copyWith(
          clearTargetAudioPath: true,
          clearTranslationAudioPath: true,
          clearTargetAudioBase64: true,
          clearTranslationAudioBase64: true,
          isNativeAudio: false,
          clearAudioSourceLabel: true,
        );
      }).toList();

      final updated = collection.copyWith(sentences: cleanedSentences);
      final all = await _loadAllUnlocked();
      final index = all.indexWhere((c) => c.id == updated.id);
      if (index >= 0) {
        final next = List<SentenceCollection>.from(all);
        next[index] = updated;
        _cache = next;
      }
      await _writeCollection(updated);
      return updated;
    });
  }

  /// Atomowo zeruje `comprehensionScore = 0` oraz `speakingScore = 0` we wszystkich
  /// kolekcjach, zachowując w 100% `totalReps`, ścieżki audio, Base64, notatki i emoji.
  /// Zwraca liczbę zdań, które miały niezerowe oceny przed resetem.
  Future<int> resetAllRatingsPreservingReps() {
    return _enqueue(() async {
      final all = await _loadAllUnlocked();
      if (all.isEmpty) return 0;

      var resetCount = 0;
      final updatedAll = <SentenceCollection>[];

      for (final collection in all) {
        var collectionChanged = false;
        final nextSentences = <Sentence>[];
        for (final s in collection.sentences) {
          if (s.comprehensionScore != 0 || s.speakingScore != 0) {
            resetCount++;
            collectionChanged = true;
            nextSentences.add(
              s.copyWith(
                comprehensionScore: 0,
                speakingScore: 0,
              ),
            );
          } else {
            nextSentences.add(s);
          }
        }

        if (collectionChanged) {
          final updatedCol = collection.copyWith(sentences: nextSentences);
          await _writeCollection(updatedCol);
          updatedAll.add(updatedCol);
        } else {
          updatedAll.add(collection);
        }
      }

      _cache = updatedAll;
      return resetCount;
    });
  }

  Future<void> deleteCollection(String id) {
    return _enqueue(() => _deleteCollectionUnlocked(id));
  }

  Future<void> _deleteCollectionUnlocked(String id) async {
    final collection = await _getByIdUnlocked(id);
    if (collection != null) {
      await _deleteAudioFilesForCollection(collection);
    }
    final file = await _collectionFile(id);
    if (await file.exists()) {
      await file.delete();
    }
    final backup = File('${file.path}.bak');
    if (await backup.exists()) {
      await backup.delete();
    }
    _cache = null;
  }

  Future<List<SentenceCollection>> _loadAllUnlocked() async {
    _cache ??= await _readAllFromDisk();
    return List.unmodifiable(_cache!);
  }

  Future<SentenceCollection?> _getByIdUnlocked(String id) async {
    final all = await _loadAllUnlocked();
    for (final collection in all) {
      if (collection.id == id) return collection;
    }
    return null;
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

  Future<void> _deleteAudioFilesForCollection(
    SentenceCollection collection,
  ) async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final audioCacheDir = Directory(p.join(docs.path, 'audio_cache'));
      final recordingsDir = Directory(p.join(docs.path, 'user_recordings'));

      final safeSentenceIds = <String>{};
      for (final s in collection.sentences) {
        safeSentenceIds.add(s.id.replaceAll(RegExp(r'[^\w\-.]'), '_'));
        safeSentenceIds.add(s.id.replaceAll(RegExp(r'[^\w\-]'), '_'));

        if (s.targetAudioPath != null && s.targetAudioPath!.isNotEmpty) {
          try {
            final resolved = await AudioPathResolver.resolvePath(
              s.targetAudioPath,
              docsDirPath: docs.path,
            );
            if (resolved != null) {
              final f = File(resolved);
              if (await f.exists()) await f.delete();
            }
          } catch (_) {}
        }
        if (s.translationAudioPath != null &&
            s.translationAudioPath!.isNotEmpty) {
          try {
            final resolved = await AudioPathResolver.resolvePath(
              s.translationAudioPath,
              docsDirPath: docs.path,
            );
            if (resolved != null) {
              final f = File(resolved);
              if (await f.exists()) await f.delete();
            }
          } catch (_) {}
        }
      }

      if (await audioCacheDir.exists()) {
        try {
          await for (final entity in audioCacheDir.list()) {
            if (entity is File) {
              final filename = p.basename(entity.path);
              for (final safeId in safeSentenceIds) {
                if (filename.contains(safeId)) {
                  try {
                    await entity.delete();
                  } catch (_) {}
                  break;
                }
              }
            }
          }
        } catch (_) {}
      }

      if (await recordingsDir.exists()) {
        try {
          await for (final entity in recordingsDir.list()) {
            if (entity is File) {
              final filename = p.basename(entity.path);
              for (final safeId in safeSentenceIds) {
                if (filename.contains(safeId)) {
                  try {
                    await entity.delete();
                  } catch (_) {}
                  break;
                }
              }
            }
          }
        } catch (_) {}
      }
    } catch (_) {
      // In testing environments where path_provider is not mocked or directories don't exist, ignore gracefully.
    }
  }

  Future<List<SentenceCollection>> _readAllFromDisk() async {
    final dir = await _collectionsDirectory();
    if (!await dir.exists()) {
      return [];
    }

    final collectionsById = <String, SentenceCollection>{};
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      if (entity.path.endsWith('.json')) {
        final col = await _readCollectionFileWithBackup(entity);
        if (col != null) {
          collectionsById[col.id] = col;
        }
      }
    }

    // Recover orphaned `.json.bak` files whose primary `.json` is missing
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith('.json.bak')) continue;
      final primaryPath =
          entity.path.substring(0, entity.path.length - '.bak'.length);
      if (await File(primaryPath).exists()) continue;
      try {
        final jsonStr = await entity.readAsString();
        final col = SentenceCollection.fromJsonString(jsonStr);
        collectionsById.putIfAbsent(col.id, () => col);
      } on Object {
        // Ignore corrupted backup.
      }
    }

    final collections = collectionsById.values.toList()
      ..sort((a, b) => a.title.compareTo(b.title));
    return collections;
  }

  Future<SentenceCollection?> _readCollectionFileWithBackup(File file) async {
    Future<SentenceCollection?> parseAndRepair(String raw) async {
      final decoded = jsonDecode(raw);
      final hadExplicitTarget =
          decoded is Map && _hasExplicitTargetLanguage(decoded);
      var col = SentenceCollection.fromJsonString(raw);
      final repairLang = LanguageDetector.suggestedRepairLanguage(
        col,
        hadExplicitTargetLanguage: hadExplicitTarget,
      );
      if (repairLang != null &&
          repairLang != (col.targetLanguage?.trim().toLowerCase() ?? '')) {
        col = col.copyWith(targetLanguage: repairLang);
        try {
          await _writeCollection(col);
        } catch (_) {
          // Best-effort persistence on read-only storage
        }
      } else if (!hadExplicitTarget &&
          col.targetLanguage != null &&
          col.targetLanguage!.trim().isNotEmpty) {
        try {
          await _writeCollection(col);
        } catch (_) {}
      }
      return col;
    }

    try {
      final jsonStr = await file.readAsString();
      return await parseAndRepair(jsonStr);
    } on Object {
      final backup = File('${file.path}.bak');
      if (await backup.exists()) {
        try {
          final raw = await backup.readAsString();
          return await parseAndRepair(raw);
        } on Object {
          return null;
        }
      }
      return null;
    }
  }

  static bool _hasExplicitTargetLanguage(Map<dynamic, dynamic> map) {
    final raw = map['targetLanguage'] ??
        map['targetLang'] ??
        map['learningLanguage'] ??
        map['learningLang'];
    return raw is String && raw.trim().isNotEmpty;
  }

  Future<void> _writeCollection(SentenceCollection collection) async {
    final dir = await _collectionsDirectory();
    await dir.create(recursive: true);
    final file = await _collectionFile(collection.id);
    final encoded = jsonEncode(collection.toMap());
    await _atomicWrite(file, encoded);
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

  Future<Directory> _collectionsDirectory() async {
    if (collectionsDirectoryOverride != null) {
      return collectionsDirectoryOverride!;
    }
    final docs = await getApplicationDocumentsDirectory();
    return Directory(p.join(docs.path, 'collections'));
  }

  Future<File> _collectionFile(String collectionId) async {
    final dir = await _collectionsDirectory();
    final safeId = collectionId.replaceAll(RegExp(r'[^\w\-.]'), '_');
    return File(p.join(dir.path, '$safeId.json'));
  }
}

/// Returns [baseId] when it is free, otherwise the first `baseId_N` that is not.
String independentCollectionId({
  required String baseId,
  required bool Function(String id) idExists,
}) {
  if (!idExists(baseId)) return baseId;
  for (var n = 2; n < 10000; n++) {
    final candidate = '${baseId}_$n';
    if (!idExists(candidate)) return candidate;
  }
  return '${baseId}_${DateTime.now().microsecondsSinceEpoch}';
}
