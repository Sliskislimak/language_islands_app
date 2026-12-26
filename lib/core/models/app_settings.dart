import 'dart:convert';

import 'package:language_islands_app/core/models/tts_voice_profile.dart';

class AppSettings {
  const AppSettings({
    this.enableAccentLab = true,
    this.enableOracleSync = true,
    this.enableAiCoach = false,
    this.enableDailyPlan = false,
    this.learningEngineMigrationVersion = 0,
    this.oracleServerUrl = '',
    this.targetVoiceProfilesByLanguage = const {},
    this.translationVoiceProfile = TtsVoiceProfile.defaultTranslation,
  });

  final bool enableAccentLab;
  final bool enableOracleSync;
  final bool enableAiCoach;
  final bool enableDailyPlan;
  final int learningEngineMigrationVersion;
  final String oracleServerUrl;
  final Map<String, TtsVoiceProfile> targetVoiceProfilesByLanguage;
  final TtsVoiceProfile translationVoiceProfile;

  TtsVoiceProfile targetVoiceProfileFor(String languageCode) {
    final normalized = languageCode.trim().toLowerCase();
    final configured = targetVoiceProfilesByLanguage[normalized];
    if (configured != null) return configured;
    return TtsVoiceProfile.defaultForLanguage(
      normalized.isEmpty ? 'ja' : normalized,
    );
  }

  AppSettings copyWith({
    bool? enableAccentLab,
    bool? enableOracleSync,
    bool? enableAiCoach,
    bool? enableDailyPlan,
    int? learningEngineMigrationVersion,
    String? oracleServerUrl,
    Map<String, TtsVoiceProfile>? targetVoiceProfilesByLanguage,
    TtsVoiceProfile? translationVoiceProfile,
  }) {
    return AppSettings(
      enableAccentLab: enableAccentLab ?? this.enableAccentLab,
      enableOracleSync: enableOracleSync ?? this.enableOracleSync,
      enableAiCoach: enableAiCoach ?? this.enableAiCoach,
      enableDailyPlan: enableDailyPlan ?? this.enableDailyPlan,
      learningEngineMigrationVersion:
          learningEngineMigrationVersion ?? this.learningEngineMigrationVersion,
      oracleServerUrl: oracleServerUrl ?? this.oracleServerUrl,
      targetVoiceProfilesByLanguage:
          targetVoiceProfilesByLanguage ?? this.targetVoiceProfilesByLanguage,
      translationVoiceProfile:
          translationVoiceProfile ?? this.translationVoiceProfile,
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

  Map<String, dynamic> toMap() {
    return {
      'enableAccentLab': enableAccentLab,
      'enableOracleSync': enableOracleSync,
      'enableAiCoach': enableAiCoach,
      'enableDailyPlan': enableDailyPlan,
      'learningEngineMigrationVersion': learningEngineMigrationVersion,
      'oracleServerUrl': oracleServerUrl.trim(),
      'targetVoiceProfilesByLanguage': {
        for (final entry in targetVoiceProfilesByLanguage.entries)
          entry.key: entry.value.toMap(),
      },
      'translationVoiceProfile': translationVoiceProfile.toMap(),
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
      targetVoiceProfilesByLanguage: profiles,
      translationVoiceProfile: translationProfile,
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
