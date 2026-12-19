import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';
import 'package:language_islands_app/core/services/tts/tts_provider.dart';

class OpenAiCompatibleTtsProvider implements TtsProvider {
  OpenAiCompatibleTtsProvider({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  @override
  Future<Uint8List> synthesize({
    required String text,
    required String languageCode,
    required TtsVoiceProfile profile,
    required LocalApiKeys keys,
  }) async {
    final rawBase = profile.effectiveBaseUrl;
    final normalizedBase =
        rawBase.endsWith('/') ? rawBase.substring(0, rawBase.length - 1) : rawBase;
    final uri = Uri.parse('$normalizedBase/audio/speech');

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'audio/mpeg',
    };
    final apiKey = keys.openAiCompatibleApiKey.trim();
    if (apiKey.isNotEmpty) {
      headers['Authorization'] = 'Bearer $apiKey';
    }

    final payload = <String, dynamic>{
      'model': profile.effectiveModelId,
      'input': text,
      'voice': profile.voiceId.trim().isEmpty ? 'alloy' : profile.voiceId.trim(),
      'response_format': 'mp3',
    };
    final instructions = profile.instructions?.trim();
    if (instructions != null && instructions.isNotEmpty) {
      payload['instructions'] = instructions;
    }

    final response = await _client.post(
      uri,
      headers: headers,
      body: jsonEncode(payload),
    );

    if (response.statusCode == 200) {
      if (response.bodyBytes.isEmpty) {
        throw const TtsException(
          'Serwer OpenAI-Compatible TTS zwrócił pusty plik audio.',
        );
      }
      return response.bodyBytes;
    }

    final bodyLower = response.body.toLowerCase();
    if (bodyLower.contains('insufficient_quota') ||
        bodyLower.contains('quota_exceeded')) {
      throw TtsException(
        'Wyczerpano limit środków na koncie OpenAI-Compatible TTS (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
        isQuotaExceeded: true,
      );
    }

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw TtsException(
        'Błąd autoryzacji OpenAI-Compatible TTS (HTTP ${response.statusCode}). Sprawdź klucz API w Ustawieniach.',
        statusCode: response.statusCode,
        isAuthError: true,
      );
    }

    if (response.statusCode == 429) {
      throw const TtsException(
        'Przekroczono limit zapytań OpenAI-Compatible TTS (HTTP 429).',
        statusCode: 429,
        isRateLimited: true,
      );
    }

    throw TtsException(
      'Błąd OpenAI-Compatible TTS (HTTP ${response.statusCode}): ${response.body}',
      statusCode: response.statusCode,
    );
  }
}
