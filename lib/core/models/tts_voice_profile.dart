import 'package:language_islands_app/core/models/app_language.dart';

enum TtsProviderType {
  edgeFree,
  azure,
  elevenLabs,
  openAiCompatible,
  disabled;

  String get storageKey => name;

  String get displayName => switch (this) {
        TtsProviderType.edgeFree => 'Edge (Darmowy)',
        TtsProviderType.azure => 'Azure Speech',
        TtsProviderType.elevenLabs => 'ElevenLabs (BYOK)',
        TtsProviderType.openAiCompatible => 'OpenAI-Compatible',
        TtsProviderType.disabled => 'Wyłączony',
      };

  bool get isPaidApi =>
      this == TtsProviderType.elevenLabs ||
      this == TtsProviderType.azure ||
      this == TtsProviderType.openAiCompatible;

  static TtsProviderType fromStorageKey(Object? raw) {
    if (raw is String) {
      final normalized = raw.trim();
      for (final value in TtsProviderType.values) {
        if (value.name == normalized) return value;
      }
    }
    return TtsProviderType.edgeFree;
  }
}

class TtsVoiceProfile {
  const TtsVoiceProfile({
    required this.providerType,
    required this.voiceId,
    required this.locale,
    this.modelId,
    this.baseUrl,
    this.stability = 0.5,
    this.similarityBoost = 0.75,
    this.instructions,
  });

  final TtsProviderType providerType;
  final String voiceId;
  final String locale;
  final String? modelId;
  final String? baseUrl;
  final double? stability;
  final double? similarityBoost;
  final String? instructions;

  static const String defaultElevenLabsModel = 'eleven_multilingual_v2';
  static const String flashElevenLabsModel = 'eleven_flash_v2_5';
  static const String defaultOpenAiModel = 'gpt-4o-mini-tts';
  static const String defaultOpenAiBaseUrl = 'https://api.openai.com/v1';

  static const TtsVoiceProfile defaultTranslation = TtsVoiceProfile(
    providerType: TtsProviderType.edgeFree,
    voiceId: 'pl-PL-MarekNeural',
    locale: 'pl-PL',
  );

  static TtsVoiceProfile defaultForLanguage(String languageCode) {
    final lang = AppLanguage.fromCode(languageCode) ?? AppLanguage.japanese;
    return TtsVoiceProfile(
      providerType: TtsProviderType.edgeFree,
      voiceId: lang.voiceName,
      locale: lang.locale,
    );
  }

  static TtsVoiceProfile defaultForProvider({
    required TtsProviderType providerType,
    required String languageCode,
  }) {
    final lang = AppLanguage.fromCode(languageCode) ?? AppLanguage.japanese;
    return switch (providerType) {
      TtsProviderType.edgeFree => TtsVoiceProfile(
          providerType: TtsProviderType.edgeFree,
          voiceId: lang.voiceName,
          locale: lang.locale,
        ),
      TtsProviderType.azure => TtsVoiceProfile(
          providerType: TtsProviderType.azure,
          voiceId: lang.voiceName,
          locale: lang.locale,
        ),
      TtsProviderType.elevenLabs => TtsVoiceProfile(
          providerType: TtsProviderType.elevenLabs,
          voiceId: '',
          locale: lang.locale,
          modelId: defaultElevenLabsModel,
          stability: 0.5,
          similarityBoost: 0.75,
        ),
      TtsProviderType.openAiCompatible => TtsVoiceProfile(
          providerType: TtsProviderType.openAiCompatible,
          voiceId: 'alloy',
          locale: lang.locale,
          modelId: defaultOpenAiModel,
          baseUrl: defaultOpenAiBaseUrl,
        ),
      TtsProviderType.disabled => TtsVoiceProfile(
          providerType: TtsProviderType.disabled,
          voiceId: '',
          locale: lang.locale,
        ),
    };
  }

  String get effectiveModelId {
    final trimmed = modelId?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return switch (providerType) {
      TtsProviderType.elevenLabs => defaultElevenLabsModel,
      TtsProviderType.openAiCompatible => defaultOpenAiModel,
      _ => '',
    };
  }

  String get effectiveBaseUrl {
    final trimmed = baseUrl?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return defaultOpenAiBaseUrl;
  }

  TtsVoiceProfile copyWith({
    TtsProviderType? providerType,
    String? voiceId,
    String? locale,
    String? modelId,
    bool clearModelId = false,
    String? baseUrl,
    bool clearBaseUrl = false,
    double? stability,
    double? similarityBoost,
    String? instructions,
    bool clearInstructions = false,
  }) {
    return TtsVoiceProfile(
      providerType: providerType ?? this.providerType,
      voiceId: voiceId ?? this.voiceId,
      locale: locale ?? this.locale,
      modelId: clearModelId ? null : (modelId ?? this.modelId),
      baseUrl: clearBaseUrl ? null : (baseUrl ?? this.baseUrl),
      stability: stability ?? this.stability,
      similarityBoost: similarityBoost ?? this.similarityBoost,
      instructions:
          clearInstructions ? null : (instructions ?? this.instructions),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'providerType': providerType.storageKey,
      'voiceId': voiceId,
      'locale': locale,
      if (modelId != null && modelId!.trim().isNotEmpty)
        'modelId': modelId!.trim(),
      if (baseUrl != null && baseUrl!.trim().isNotEmpty)
        'baseUrl': baseUrl!.trim(),
      if (stability != null) 'stability': stability,
      if (similarityBoost != null) 'similarityBoost': similarityBoost,
      if (instructions != null && instructions!.trim().isNotEmpty)
        'instructions': instructions!.trim(),
    };
  }

  factory TtsVoiceProfile.fromMap(Map<String, dynamic> map) {
    final provider = TtsProviderType.fromStorageKey(map['providerType']);
    final voiceId = (map['voiceId'] as String? ?? '').trim();
    final locale = (map['locale'] as String? ?? 'ja-JP').trim();
    final modelId = _optionalString(map['modelId']);
    final baseUrl = _optionalString(map['baseUrl']);
    final stability = _optionalDouble(map['stability'], fallback: 0.5);
    final similarityBoost =
        _optionalDouble(map['similarityBoost'], fallback: 0.75);
    final instructions = _optionalString(map['instructions']);

    return TtsVoiceProfile(
      providerType: provider,
      voiceId: voiceId,
      locale: locale.isNotEmpty ? locale : 'ja-JP',
      modelId: modelId,
      baseUrl: baseUrl,
      stability: stability,
      similarityBoost: similarityBoost,
      instructions: instructions,
    );
  }

  static String? _optionalString(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static double? _optionalDouble(Object? value, {required double fallback}) {
    if (value == null) return fallback;
    if (value is num) return value.toDouble().clamp(0.0, 1.0);
    final parsed = double.tryParse(value.toString());
    return parsed?.clamp(0.0, 1.0) ?? fallback;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TtsVoiceProfile &&
          runtimeType == other.runtimeType &&
          providerType == other.providerType &&
          voiceId == other.voiceId &&
          locale == other.locale &&
          modelId == other.modelId &&
          baseUrl == other.baseUrl &&
          stability == other.stability &&
          similarityBoost == other.similarityBoost &&
          instructions == other.instructions;

  @override
  int get hashCode => Object.hash(
        providerType,
        voiceId,
        locale,
        modelId,
        baseUrl,
        stability,
        similarityBoost,
        instructions,
      );
}
