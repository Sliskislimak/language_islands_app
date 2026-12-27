import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:language_islands_app/core/models/native_vault_models.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Atomowe repozytorium wielopoziomowego Skarbca Native
/// (`{Documents}/accent/native_vault.json`).
///
/// Plik jest ściśle lokalny (wykluczony z GitHub Gist Sync), izolowany
/// względem `languageCode` i zapisywany kolejkowo ze wzorcem
/// `.tmp` → `.bak` → `rename`, z automatycznym odczytem awaryjnym z `.bak`.
class NativeVaultRepository {
  NativeVaultRepository({Future<Directory> Function()? docsDirProvider})
      : _docsDirProvider = docsDirProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _docsDirProvider;
  Future<void> _queue = Future<void>.value();
  NativeVaultData? _cache;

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

  Future<File> _vaultFile() async {
    final docs = await _docsDirProvider();
    return File(p.join(docs.path, 'accent', 'native_vault.json'));
  }

  Future<NativeVaultData> loadVault() {
    return _enqueue(_loadUnlocked);
  }

  /// Dodaje lub aktualizuje zdania w skarbcu z deduplikacją po `vaultId`.
  ///
  /// Gdy [preserveActivatedState] jest `true`, ponowny import tego samego
  /// `vaultId` zachowuje status [VaultItemStatus.activated] oraz
  /// `activatedCollectionId`.
  Future<NativeVaultData> upsertSentences(
    List<VaultSentenceItem> incoming, {
    bool preserveActivatedState = true,
  }) {
    return _enqueue(() async {
      final current = await _loadUnlocked();
      final byId = <String, VaultSentenceItem>{
        for (final item in current.sentences) item.vaultId: item,
      };

      for (final raw in incoming) {
        final normalized = raw.normalized();
        if (normalized.vaultId.isEmpty) continue;

        final existing = byId[normalized.vaultId];
        if (existing != null &&
            preserveActivatedState &&
            existing.status == VaultItemStatus.activated) {
          byId[normalized.vaultId] = normalized.copyWith(
            status: VaultItemStatus.activated,
            activatedCollectionId: existing.activatedCollectionId ??
                normalized.activatedCollectionId,
          );
        } else {
          byId[normalized.vaultId] = normalized;
        }
      }

      final next = current.copyWith(
        sentences: List<VaultSentenceItem>.unmodifiable(byId.values),
        updatedAtUtc: DateTime.now().toUtc(),
      );
      await _writeUnlocked(next);
      _cache = next;
      return next;
    });
  }

  /// Dodaje lub aktualizuje pętle akcentowe z deduplikacją po `loopId`.
  Future<NativeVaultData> upsertAccentLoops(List<VaultAccentLoop> incoming) {
    return _enqueue(() async {
      final current = await _loadUnlocked();
      final byId = <String, VaultAccentLoop>{
        for (final loop in current.accentLoops) loop.loopId: loop,
      };

      for (final raw in incoming) {
        final normalized = raw.normalized();
        if (normalized.loopId.isEmpty) continue;
        byId[normalized.loopId] = normalized;
      }

      final next = current.copyWith(
        accentLoops: List<VaultAccentLoop>.unmodifiable(byId.values),
        updatedAtUtc: DateTime.now().toUtc(),
      );
      await _writeUnlocked(next);
      _cache = next;
      return next;
    });
  }

  Future<List<VaultSentenceItem>> getSentences({
    required String languageCode,
    String? cefrLevel,
    VaultItemStatus? status,
  }) {
    final normalizedLang = languageCode.trim().toLowerCase();
    final normalizedCefr = cefrLevel?.trim().toUpperCase();
    return _enqueue(() async {
      final current = await _loadUnlocked();
      return current.sentences.where((item) {
        if (item.languageCode.trim().toLowerCase() != normalizedLang) {
          return false;
        }
        if (normalizedCefr != null &&
            normalizedCefr.isNotEmpty &&
            item.cefrLevel.trim().toUpperCase() != normalizedCefr) {
          return false;
        }
        if (status != null && item.status != status) {
          return false;
        }
        return true;
      }).toList();
    });
  }

  Future<Map<String, int>> countByCefrLevel(
    String languageCode, {
    VaultItemStatus status = VaultItemStatus.vaulted,
  }) {
    final normalizedLang = languageCode.trim().toLowerCase();
    return _enqueue(() async {
      final current = await _loadUnlocked();
      final counts = <String, int>{};
      for (final item in current.sentences) {
        if (item.languageCode.trim().toLowerCase() != normalizedLang) continue;
        if (item.status != status) continue;
        final level = item.cefrLevel.trim().toUpperCase();
        counts[level] = (counts[level] ?? 0) + 1;
      }
      return counts;
    });
  }

  Future<NativeVaultData> markActivated(
    List<String> vaultIds,
    String collectionId,
  ) {
    final idSet = vaultIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    final trimmedColId = collectionId.trim();
    return _enqueue(() async {
      final current = await _loadUnlocked();
      if (idSet.isEmpty) return current;

      final updatedSentences = current.sentences.map((item) {
        if (!idSet.contains(item.vaultId)) return item;
        return item.copyWith(
          status: VaultItemStatus.activated,
          activatedCollectionId:
              trimmedColId.isNotEmpty ? trimmedColId : item.activatedCollectionId,
        );
      }).toList();

      final next = current.copyWith(
        sentences: List<VaultSentenceItem>.unmodifiable(updatedSentences),
        updatedAtUtc: DateTime.now().toUtc(),
      );
      await _writeUnlocked(next);
      _cache = next;
      return next;
    });
  }

  Future<NativeVaultData> archiveSentences(List<String> vaultIds) {
    final idSet = vaultIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    return _enqueue(() async {
      final current = await _loadUnlocked();
      if (idSet.isEmpty) return current;

      final updatedSentences = current.sentences.map((item) {
        if (!idSet.contains(item.vaultId)) return item;
        return item.copyWith(status: VaultItemStatus.archived);
      }).toList();

      final next = current.copyWith(
        sentences: List<VaultSentenceItem>.unmodifiable(updatedSentences),
        updatedAtUtc: DateTime.now().toUtc(),
      );
      await _writeUnlocked(next);
      _cache = next;
      return next;
    });
  }

  Future<NativeVaultData> deleteByTranscriptId(String transcriptId) {
    final trimmedId = transcriptId.trim();
    return _enqueue(() async {
      final current = await _loadUnlocked();
      if (trimmedId.isEmpty) return current;

      final remainingSentences = current.sentences
          .where((s) => s.transcriptId.trim() != trimmedId)
          .toList();
      final remainingLoops = current.accentLoops
          .where((l) => l.transcriptId.trim() != trimmedId)
          .toList();

      final next = current.copyWith(
        sentences: List<VaultSentenceItem>.unmodifiable(remainingSentences),
        accentLoops: List<VaultAccentLoop>.unmodifiable(remainingLoops),
        updatedAtUtc: DateTime.now().toUtc(),
      );
      await _writeUnlocked(next);
      _cache = next;
      return next;
    });
  }

  Future<NativeVaultData> dismissLevelUpPrompt({
    required String languageCode,
    required String targetCefrLevel,
  }) {
    final key = NativeVaultData.levelUpKey(languageCode, targetCefrLevel);
    return _enqueue(() async {
      final current = await _loadUnlocked();
      if (current.dismissedLevelUpKeys.contains(key)) return current;
      final nextKeys = Set<String>.from(current.dismissedLevelUpKeys)..add(key);
      final next = current.copyWith(
        dismissedLevelUpKeys: Set<String>.unmodifiable(nextKeys),
        updatedAtUtc: DateTime.now().toUtc(),
      );
      await _writeUnlocked(next);
      _cache = next;
      return next;
    });
  }

  Future<NativeVaultData> resetLevelUpDismissal({
    required String languageCode,
    required String targetCefrLevel,
  }) {
    final key = NativeVaultData.levelUpKey(languageCode, targetCefrLevel);
    return _enqueue(() async {
      final current = await _loadUnlocked();
      if (!current.dismissedLevelUpKeys.contains(key)) return current;
      final nextKeys = Set<String>.from(current.dismissedLevelUpKeys)
        ..remove(key);
      final next = current.copyWith(
        dismissedLevelUpKeys: Set<String>.unmodifiable(nextKeys),
        updatedAtUtc: DateTime.now().toUtc(),
      );
      await _writeUnlocked(next);
      _cache = next;
      return next;
    });
  }

  Future<NativeVaultData> _loadUnlocked() async {
    if (_cache != null) return _cache!;
    final file = await _vaultFile();
    final parsed = await _readAndParseWithBackupFallback(file);
    _cache = parsed ?? const NativeVaultData();
    return _cache!;
  }

  Future<NativeVaultData?> _readAndParseWithBackupFallback(File file) async {
    final primary = await _tryReadAndParse(file);
    if (primary != null) return primary;

    final backup = File('${file.path}.bak');
    return _tryReadAndParse(backup);
  }

  Future<NativeVaultData?> _tryReadAndParse(File file) async {
    if (!await file.exists()) return null;
    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      return NativeVaultData.fromJsonString(raw);
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeUnlocked(NativeVaultData data) async {
    final target = await _vaultFile();
    await target.parent.create(recursive: true);

    final payload = const JsonEncoder.withIndent('  ').convert(data.toMap());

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
  }
}
