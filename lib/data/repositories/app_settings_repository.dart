import 'dart:async';
import 'dart:io';

import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Persists [AppSettings] in `{Documents}/settings/app_settings.json` and
/// [LocalApiKeys] strictly locally in `{Documents}/settings/api_keys.local.json`.
///
/// Uses an async write queue + atomic `.tmp` / `.bak` rename pattern so
/// concurrent writes or crashes never corrupt either file.
class AppSettingsRepository {
  AppSettingsRepository({
    this.settingsFileOverride,
    this.apiKeysFileOverride,
  });

  final File? settingsFileOverride;
  final File? apiKeysFileOverride;

  AppSettings? _settingsCache;
  LocalApiKeys? _apiKeysCache;

  Future<void> _settingsQueue = Future.value();
  Future<void> _apiKeysQueue = Future.value();

  AppSettings get currentSettings => _settingsCache ?? const AppSettings();
  LocalApiKeys get currentApiKeys => _apiKeysCache ?? const LocalApiKeys();

  Future<AppSettings> loadSettings() {
    return _enqueueSettings(() async {
      _settingsCache ??= await _readSettingsFromDisk();
      return _settingsCache!;
    });
  }

  Future<void> saveSettings(AppSettings settings) {
    return _enqueueSettings(() async {
      final file = await _settingsFile();
      await file.parent.create(recursive: true);
      await _atomicWrite(file, settings.toJsonString());
      _settingsCache = settings;
    });
  }

  Future<LocalApiKeys> loadApiKeys() {
    return _enqueueApiKeys(() async {
      _apiKeysCache ??= await _readApiKeysFromDisk();
      return _apiKeysCache!;
    });
  }

  Future<void> saveApiKeys(LocalApiKeys keys) {
    return _enqueueApiKeys(() async {
      final file = await _apiKeysFile();
      await file.parent.create(recursive: true);
      await _atomicWrite(file, keys.toJsonString());
      _apiKeysCache = keys;
    });
  }

  Future<T> _enqueueSettings<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _settingsQueue = _settingsQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<T> _enqueueApiKeys<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _apiKeysQueue = _apiKeysQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<AppSettings> _readSettingsFromDisk() async {
    final file = await _settingsFile();
    final raw = await _readWithBackup(file);
    if (raw == null || raw.trim().isEmpty) {
      return const AppSettings();
    }
    try {
      return AppSettings.fromJsonString(raw);
    } on FormatException {
      return const AppSettings();
    }
  }

  Future<LocalApiKeys> _readApiKeysFromDisk() async {
    final file = await _apiKeysFile();
    final raw = await _readWithBackup(file);
    if (raw == null || raw.trim().isEmpty) {
      return const LocalApiKeys();
    }
    try {
      return LocalApiKeys.fromJsonString(raw);
    } on FormatException {
      return const LocalApiKeys();
    }
  }

  Future<String?> _readWithBackup(File file) async {
    if (await file.exists()) {
      try {
        return await file.readAsString();
      } on FileSystemException {
        // Fall through to backup copy.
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

  Future<File> _settingsFile() async {
    if (settingsFileOverride != null) return settingsFileOverride!;
    final docs = await getApplicationDocumentsDirectory();
    return File(p.join(docs.path, 'settings', 'app_settings.json'));
  }

  Future<File> _apiKeysFile() async {
    if (apiKeysFileOverride != null) return apiKeysFileOverride!;
    final docs = await getApplicationDocumentsDirectory();
    return File(p.join(docs.path, 'settings', 'api_keys.local.json'));
  }
}
