import 'package:language_islands_app/core/models/app_language.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';

/// Konfiguracja rotacji głosów HVPT (*High Variability Phonetic Training*)
/// dla trybu czystego osłuchu / percepcji w ramach pojedynczego języka.
///
/// Oddzielona od stałego głosu Idola w `Accent Lab` i nigdy nie uruchamiana
/// dla próbek `sentence.isNativeAudio == true`.
class HvptVoiceConfig {
  const HvptVoiceConfig({
    this.enabled = false,
    this.voiceProfiles = const [],
    this.offlineFallbackToPrimary = true,
  });

  static const int minPoolSize = 2;
  static const int maxPoolSize = 4;

  final bool enabled;
  final List<TtsVoiceProfile> voiceProfiles;
  final bool offlineFallbackToPrimary;

  /// Efektywna rotacja wymaga włączenia przełącznika oraz puli co najmniej 2 głosów.
  bool get isEffectivelyEnabled => enabled && voiceProfiles.length >= minPoolSize;

  /// Wybiera deterministycznie profil głosu z puli HVPT dla kolejnego odtworzenia.
  TtsVoiceProfile selectProfileForTurn(int turnIndex) {
    if (voiceProfiles.isEmpty) {
      throw StateError('Pula głosów HVPT jest pusta.');
    }
    final safeIndex = (turnIndex % voiceProfiles.length).abs();
    return voiceProfiles[safeIndex];
  }

  /// Tworzy domyślną pulę 2–4 darmowych głosów Edge Neural dla wskazanego języka.
  factory HvptVoiceConfig.defaultForLanguage(
    String languageCode, {
    bool enabled = false,
  }) {
    final lang = AppLanguage.fromCode(languageCode) ?? AppLanguage.japanese;
    final profiles = lang.allEdgeVoices
        .take(maxPoolSize)
        .map(
          (opt) => TtsVoiceProfile(
            providerType: TtsProviderType.edgeFree,
            voiceId: opt.voiceName,
            locale: lang.locale,
          ),
        )
        .toList();
    return HvptVoiceConfig(
      enabled: enabled,
      voiceProfiles: profiles,
      offlineFallbackToPrimary: true,
    );
  }

  HvptVoiceConfig copyWith({
    bool? enabled,
    List<TtsVoiceProfile>? voiceProfiles,
    bool? offlineFallbackToPrimary,
  }) {
    return HvptVoiceConfig(
      enabled: enabled ?? this.enabled,
      voiceProfiles: voiceProfiles ?? this.voiceProfiles,
      offlineFallbackToPrimary:
          offlineFallbackToPrimary ?? this.offlineFallbackToPrimary,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'enabled': enabled,
      'voiceProfiles': voiceProfiles.map((p) => p.toMap()).toList(),
      'offlineFallbackToPrimary': offlineFallbackToPrimary,
    };
  }

  factory HvptVoiceConfig.fromMap(Map<String, dynamic> map) {
    final rawProfiles = map['voiceProfiles'];
    final profiles = <TtsVoiceProfile>[];
    if (rawProfiles is List) {
      for (final item in rawProfiles) {
        if (item is Map) {
          profiles.add(
            TtsVoiceProfile.fromMap(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    return HvptVoiceConfig(
      enabled: map['enabled'] == true,
      voiceProfiles: profiles.take(maxPoolSize).toList(),
      offlineFallbackToPrimary: map['offlineFallbackToPrimary'] as bool? ?? true,
    );
  }
}
