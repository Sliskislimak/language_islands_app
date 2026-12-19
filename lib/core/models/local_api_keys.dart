import 'dart:convert';

/// Strictly local BYOK API keys and server auth tokens.
/// Persisted ONLY in `{Documents}/settings/api_keys.local.json`.
/// Never serialized into `app_settings.json`, collections, metrics, or Gist sync.
class LocalApiKeys {
  const LocalApiKeys({
    this.azureKey = '',
    this.azureRegion = 'westeurope',
    this.elevenLabsApiKey = '',
    this.openAiCompatibleApiKey = '',
    this.oracleAuthToken = '',
  });

  final String azureKey;
  final String azureRegion;
  final String elevenLabsApiKey;
  final String openAiCompatibleApiKey;
  final String oracleAuthToken;

  bool get hasAzureKey => azureKey.trim().isNotEmpty;
  bool get hasElevenLabsKey => elevenLabsApiKey.trim().isNotEmpty;
  bool get hasOpenAiKey => openAiCompatibleApiKey.trim().isNotEmpty;
  bool get hasOracleToken => oracleAuthToken.trim().isNotEmpty;

  LocalApiKeys copyWith({
    String? azureKey,
    String? azureRegion,
    String? elevenLabsApiKey,
    String? openAiCompatibleApiKey,
    String? oracleAuthToken,
  }) {
    return LocalApiKeys(
      azureKey: azureKey ?? this.azureKey,
      azureRegion: azureRegion ?? this.azureRegion,
      elevenLabsApiKey: elevenLabsApiKey ?? this.elevenLabsApiKey,
      openAiCompatibleApiKey:
          openAiCompatibleApiKey ?? this.openAiCompatibleApiKey,
      oracleAuthToken: oracleAuthToken ?? this.oracleAuthToken,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'azureKey': azureKey.trim(),
      'azureRegion':
          azureRegion.trim().isEmpty ? 'westeurope' : azureRegion.trim(),
      'elevenLabsApiKey': elevenLabsApiKey.trim(),
      'openAiCompatibleApiKey': openAiCompatibleApiKey.trim(),
      'oracleAuthToken': oracleAuthToken.trim(),
    };
  }

  factory LocalApiKeys.fromMap(Map<String, dynamic> map) {
    final region = (map['azureRegion'] as String? ?? 'westeurope').trim();
    return LocalApiKeys(
      azureKey: (map['azureKey'] as String? ?? '').trim(),
      azureRegion: region.isEmpty ? 'westeurope' : region,
      elevenLabsApiKey: (map['elevenLabsApiKey'] as String? ?? '').trim(),
      openAiCompatibleApiKey:
          (map['openAiCompatibleApiKey'] as String? ?? '').trim(),
      oracleAuthToken: (map['oracleAuthToken'] as String? ?? '').trim(),
    );
  }

  String toJsonString({bool pretty = true}) {
    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(toMap());
    }
    return jsonEncode(toMap());
  }

  factory LocalApiKeys.fromJsonString(String jsonStr) {
    final decoded = jsonDecode(jsonStr);
    if (decoded is Map<String, dynamic>) {
      return LocalApiKeys.fromMap(decoded);
    }
    if (decoded is Map) {
      return LocalApiKeys.fromMap(Map<String, dynamic>.from(decoded));
    }
    throw const FormatException('LocalApiKeys JSON must be an object.');
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LocalApiKeys &&
          runtimeType == other.runtimeType &&
          azureKey == other.azureKey &&
          azureRegion == other.azureRegion &&
          elevenLabsApiKey == other.elevenLabsApiKey &&
          openAiCompatibleApiKey == other.openAiCompatibleApiKey &&
          oracleAuthToken == other.oracleAuthToken;

  @override
  int get hashCode => Object.hash(
        azureKey,
        azureRegion,
        elevenLabsApiKey,
        openAiCompatibleApiKey,
        oracleAuthToken,
      );
}
