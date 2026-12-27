import 'dart:convert';

import 'package:language_islands_app/core/models/hvpt_voice_config.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';
import 'package:language_islands_app/core/services/entitlements/feature_access_policy.dart';

class AppSettings {
  const AppSettings({
    this.enableAccentLab = true,
    this.enableOracleSync = true,
    this.enableAiCoach = false,
    this.enableDailyPlan = false,
    this.learningEngineMigrationVersion = 0,
    this.oracleServerUrl = '',
    this.backendMode,
    this.targetVoiceProfilesByLanguage = const {},
    this.translationVoiceProfile = TtsVoiceProfile.defaultTranslation,
    this.hvptConfigByLanguage = const {},
  });

  final bool enableAccentLab;
  final bool enableOracleSync;
  final bool enableAiCoach;
  final bool enableDailyPlan;
  final int learningEngineMigrationVersion;
  final String oracleServerUrl;
  final BackendMode? backendMode;
  final Map<String, TtsVoiceProfile> targetVoiceProfilesByLanguage;
  final TtsVoiceProfile translationVoiceProfile;
  final Map<String, HvptVoiceConfig> hvptConfigByLanguage;

  BackendMode get effectiveBackendMode =>
      backendMode ??
      (enableOracleSync ? BackendMode.selfHosted : BackendMode.offlineOnly);

  TtsVoiceProfile targetVoiceProfileFor(String languageCode) {
    final normalized = languageCode.trim().toLowerCase();
    final configured = targetVoiceProfilesByLanguage[normalized];
    if (configured != null) return configured;
    return TtsVoiceProfile.defaultForLanguage(
      normalized.isEmpty ? 'ja' : normalized,
    );
  }

  HvptVoiceConfig hvptConfigFor(String languageCode) {
    final normalized = languageCode.trim().toLowerCase();
    final configured = hvptConfigByLanguage[normalized];
    if (configured != null) return configured;
    return HvptVoiceConfig.defaultForLanguage(
      normalized.isEmpty ? 'ja' : normalized,
      enabled: false,
    );
  }

  AppSettings copyWith({
    bool? enableAccentLab,
    bool? enableOracleSync,
    bool? enableAiCoach,
    bool? enableDailyPlan,
    int? learningEngineMigrationVersion,
    String? oracleServerUrl,
    BackendMode? backendMode,
    bool clearBackendMode = false,
    Map<String, TtsVoiceProfile>? targetVoiceProfilesByLanguage,
    TtsVoiceProfile? translationVoiceProfile,
    Map<String, HvptVoiceConfig>? hvptConfigByLanguage,
  }) {
    return AppSettings(
      enableAccentLab: enableAccentLab ?? this.enableAccentLab,
      enableOracleSync: enableOracleSync ?? this.enableOracleSync,
      enableAiCoach: enableAiCoach ?? this.enableAiCoach,
      enableDailyPlan: enableDailyPlan ?? this.enableDailyPlan,
      learningEngineMigrationVersion:
          learningEngineMigrationVersion ?? this.learningEngineMigrationVersion,
      oracleServerUrl: oracleServerUrl ?? this.oracleServerUrl,
      backendMode: clearBackendMode ? null : (backendMode ?? this.backendMode),
      targetVoiceProfilesByLanguage:
          targetVoiceProfilesByLanguage ?? this.targetVoiceProfilesByLanguage,
      translationVoiceProfile:
          translationVoiceProfile ?? this.translationVoiceProfile,
      hvptConfigByLanguage: hvptConfigByLanguage ?? this.hvptConfigByLanguage,
    );
  }

  AppSettings withTargetVoiceProfile(
    String languageCode,
    TtsVoiceProfile profile,
  ) {
    final normalized = languageCode.trim().toLowerCase();
    final updated = Map<String, TtsVoiceProfile>.from(
      targetVoiceProfilesByLanguage,
    );
    updated[normalized] = profile;
    return copyWith(targetVoiceProfilesByLanguage: updated);
  }

  AppSettings withHvptConfig(
    String languageCode,
    HvptVoiceConfig config,
  ) {
    final normalized = languageCode.trim().toLowerCase();
    final updated = Map<String, HvptVoiceConfig>.from(hvptConfigByLanguage);
    updated[normalized] = config;
    return copyWith(hvptConfigByLanguage: updated);
  }

  Map<String, dynamic> toMap() {
    return {
      'enableAccentLab': enableAccentLab,
      'enableOracleSync': enableOracleSync,
      'enableAiCoach': enableAiCoach,
      'enableDailyPlan': enableDailyPlan,
      'learningEngineMigrationVersion': learningEngineMigrationVersion,
      'oracleServerUrl': oracleServerUrl.trim(),
      if (backendMode != null) 'backendMode': backendMode!.toValue(),
      'targetVoiceProfilesByLanguage': {
        for (final entry in targetVoiceProfilesByLanguage.entries)
          entry.key: entry.value.toMap(),
      },
      'translationVoiceProfile': translationVoiceProfile.toMap(),
      'hvptConfigByLanguage': {
        for (final entry in hvptConfigByLanguage.entries)
          entry.key: entry.value.toMap(),
      },
    };
  }

  factory AppSettings.fromMap(Map<String, dynamic> map) {
    final profiles = <String, TtsVoiceProfile>{};
    final rawProfiles = map['targetVoiceProfilesByLanguage'];
    if (rawProfiles is Map) {
      rawProfiles.forEach((key, value) {
        if (key is! String || key.trim().isEmpty) return;
        if (value is Map<String, dynamic>) {
          profiles[key.trim().toLowerCase()] = TtsVoiceProfile.fromMap(value);
        } else if (value is Map) {
          profiles[key.trim().toLowerCase()] =
              TtsVoiceProfile.fromMap(Map<String, dynamic>.from(value));
        }
      });
    }

    final hvptConfigs = <String, HvptVoiceConfig>{};
    final rawHvpt = map['hvptConfigByLanguage'];
    if (rawHvpt is Map) {
      rawHvpt.forEach((key, value) {
        if (key is! String || key.trim().isEmpty) return;
        if (value is Map<String, dynamic>) {
          hvptConfigs[key.trim().toLowerCase()] =
              HvptVoiceConfig.fromMap(value);
        } else if (value is Map) {
          hvptConfigs[key.trim().toLowerCase()] =
              HvptVoiceConfig.fromMap(Map<String, dynamic>.from(value));
        }
      });
    }

    TtsVoiceProfile translationProfile = TtsVoiceProfile.defaultTranslation;
    final rawTrans = map['translationVoiceProfile'];
    if (rawTrans is Map<String, dynamic>) {
      translationProfile = TtsVoiceProfile.fromMap(rawTrans);
    } else if (rawTrans is Map) {
      translationProfile =
          TtsVoiceProfile.fromMap(Map<String, dynamic>.from(rawTrans));
    }

    final rawMigrationVer = map['learningEngineMigrationVersion'];
    final migrationVer = rawMigrationVer is int
        ? rawMigrationVer
        : (rawMigrationVer is num ? rawMigrationVer.toInt() : 0);

    return AppSettings(
      enableAccentLab:
          map['enableAccentLab'] is bool ? map['enableAccentLab'] as bool : true,
      enableOracleSync: map['enableOracleSync'] is bool
          ? map['enableOracleSync'] as bool
          : true,
      enableAiCoach:
          map['enableAiCoach'] is bool ? map['enableAiCoach'] as bool : false,
      enableDailyPlan: map['enableDailyPlan'] is bool
          ? map['enableDailyPlan'] as bool
          : false,
      learningEngineMigrationVersion: migrationVer < 0 ? 0 : migrationVer,
      oracleServerUrl: (map['oracleServerUrl'] as String? ?? '').trim(),
      backendMode: BackendMode.fromString(map['backendMode']?.toString()),
      targetVoiceProfilesByLanguage: profiles,
      translationVoiceProfile: translationProfile,
      hvptConfigByLanguage: hvptConfigs,
    );
  }

  String toJsonString({bool pretty = true}) {
    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(toMap());
    }
    return jsonEncode(toMap());
  }

  factory AppSettings.fromJsonString(String jsonStr) {
    final decoded = jsonDecode(jsonStr);
    if (decoded is Map<String, dynamic>) {
      return AppSettings.fromMap(decoded);
    }
    if (decoded is Map) {
      return AppSettings.fromMap(Map<String, dynamic>.from(decoded));
    }
    throw const FormatException('AppSettings JSON must be an object.');
  }
}
