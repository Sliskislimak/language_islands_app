import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/hvpt_voice_config.dart';
import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';

final appSettingsProvider =
    AsyncNotifierProvider<AppSettingsController, AppSettings>(
  AppSettingsController.new,
);

class AppSettingsController extends AsyncNotifier<AppSettings> {
  @override
  Future<AppSettings> build() async {
    final repo = ref.read(appSettingsRepositoryProvider);
    return repo.loadSettings();
  }

  Future<void> updateSettings(AppSettings updated) async {
    final repo = ref.read(appSettingsRepositoryProvider);
    await repo.saveSettings(updated);
    state = AsyncData(updated);
  }

  Future<void> setFeatureFlag({
    bool? enableAccentLab,
    bool? enableOracleSync,
    bool? enableAiCoach,
    bool? enableDailyPlan,
  }) async {
    final current = state.valueOrNull ?? await future;
    final updated = current.copyWith(
      enableAccentLab: enableAccentLab,
      enableOracleSync: enableOracleSync,
      enableAiCoach: enableAiCoach,
      enableDailyPlan: enableDailyPlan,
    );
    await updateSettings(updated);
  }

  Future<void> setLearningEngineMigrationVersion(int version) async {
    final current = state.valueOrNull ?? await future;
    await updateSettings(
      current.copyWith(learningEngineMigrationVersion: version),
    );
  }

  Future<void> setOracleServerUrl(String url) async {
    final current = state.valueOrNull ?? await future;
    await updateSettings(current.copyWith(oracleServerUrl: url.trim()));
  }

  Future<void> setTargetVoiceProfile(
    String languageCode,
    TtsVoiceProfile profile,
  ) async {
    final current = state.valueOrNull ?? await future;
    await updateSettings(
      current.withTargetVoiceProfile(languageCode, profile),
    );
  }

  Future<void> setHvptConfig(
    String languageCode,
    HvptVoiceConfig config,
  ) async {
    final current = state.valueOrNull ?? await future;
    await updateSettings(current.withHvptConfig(languageCode, config));
  }

  Future<void> setTranslationVoiceProfile(TtsVoiceProfile profile) async {
    final current = state.valueOrNull ?? await future;
    await updateSettings(current.copyWith(translationVoiceProfile: profile));
  }
}

final localApiKeysProvider =
    AsyncNotifierProvider<LocalApiKeysController, LocalApiKeys>(
  LocalApiKeysController.new,
);

class LocalApiKeysController extends AsyncNotifier<LocalApiKeys> {
  @override
  Future<LocalApiKeys> build() async {
    final repo = ref.read(appSettingsRepositoryProvider);
    return repo.loadApiKeys();
  }

  Future<void> saveKeys(LocalApiKeys updated) async {
    final repo = ref.read(appSettingsRepositoryProvider);
    await repo.saveApiKeys(updated);
    state = AsyncData(updated);
  }
}
