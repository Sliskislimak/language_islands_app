import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';
import 'package:language_islands_app/core/services/tts/tts_provider.dart';

class ElevenLabsVoice {
  const ElevenLabsVoice({
    required this.voiceId,
    required this.name,
    this.category,
    this.previewUrl,
  });

  final String voiceId;
  final String name;
  final String? category;
  final String? previewUrl;

  factory ElevenLabsVoice.fromMap(Map<String, dynamic> map) {
    return ElevenLabsVoice(
      voiceId: (map['voice_id'] ?? '').toString().trim(),
      name: (map['name'] ?? '').toString().trim(),
      category: map['category']?.toString(),
      previewUrl: map['preview_url']?.toString(),
    );
  }
}

class ElevenLabsTtsProvider implements TtsProvider {
  ElevenLabsTtsProvider({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  static const String _baseUrl = 'https://api.elevenlabs.io/v1';

  @override
  Future<Uint8List> synthesize({
    required String text,
    required String languageCode,
    required TtsVoiceProfile profile,
    required LocalApiKeys keys,
  }) async {
    final apiKey = keys.elevenLabsApiKey.trim();
    if (apiKey.isEmpty) {
      throw const TtsException(
        'Brak klucza API ElevenLabs. Wpisz swój klucz w Ustawieniach (BYOK).',
        statusCode: 401,
        isAuthError: true,
      );
    }

    final voiceId = profile.voiceId.trim();
    if (voiceId.isEmpty) {
      throw const TtsException(
        'Brak wybranego voiceId dla ElevenLabs. Wybierz głos w Ustawieniach.',
      );
    }

    final uri = Uri.parse('$_baseUrl/text-to-speech/$voiceId');
    final body = jsonEncode({
      'text': text,
      'model_id': profile.effectiveModelId,
      'voice_settings': {
        'stability': profile.stability ?? 0.5,
        'similarity_boost': profile.similarityBoost ?? 0.75,
      },
    });

    final response = await _client.post(
      uri,
      headers: {
        'xi-api-key': apiKey,
        'Content-Type': 'application/json',
        'Accept': 'audio/mpeg',
      },
      body: body,
    );

    if (response.statusCode == 200) {
      if (response.bodyBytes.isEmpty) {
        throw const TtsException('ElevenLabs zwrócił pusty plik audio.');
      }
      return response.bodyBytes;
    }

    throw _parseError(response);
  }

  Future<List<ElevenLabsVoice>> fetchVoices(String apiKey) async {
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      throw const TtsException(
        'Wprowadź klucz API ElevenLabs, aby pobrać głosy z konta.',
        statusCode: 401,
        isAuthError: true,
      );
    }

    final uri = Uri.parse('$_baseUrl/voices');
    final response = await _client.get(
      uri,
      headers: {
        'xi-api-key': trimmed,
        'Accept': 'application/json',
      },
    );

    if (response.statusCode != 200) {
      throw _parseError(response);
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map || decoded['voices'] is! List) {
      return const [];
    }

    final voices = <ElevenLabsVoice>[];
    for (final item in decoded['voices'] as List) {
      if (item is Map<String, dynamic>) {
        final voice = ElevenLabsVoice.fromMap(item);
        if (voice.voiceId.isNotEmpty) voices.add(voice);
      } else if (item is Map) {
        final voice =
            ElevenLabsVoice.fromMap(Map<String, dynamic>.from(item));
        if (voice.voiceId.isNotEmpty) voices.add(voice);
      }
    }
    return voices;
  }

  TtsException _parseError(http.Response response) {
    final bodyLower = response.body.toLowerCase();
    final isQuota = bodyLower.contains('quota_exceeded') ||
        bodyLower.contains('character_limit_exceeded');

    if (isQuota) {
      return TtsException(
        'Wyczerpano pulę znaków ElevenLabs (quota_exceeded). Zmień silnik na darmowy Edge lub doładuj konto.',
        statusCode: response.statusCode,
        isQuotaExceeded: true,
      );
    }

    if (response.statusCode == 401) {
      return const TtsException(
        'Nieprawidłowy klucz API ElevenLabs (HTTP 401). Sprawdź klucz w Ustawieniach.',
        statusCode: 401,
        isAuthError: true,
      );
    }

    if (response.statusCode == 429) {
      return const TtsException(
        'Przekroczono limit równoległych zapytań ElevenLabs (HTTP 429). Ponawiam z opóźnieniem...',
        statusCode: 429,
        isRateLimited: true,
      );
    }

    return TtsException(
      'Błąd ElevenLabs (HTTP ${response.statusCode}): ${response.body}',
      statusCode: response.statusCode,
    );
  }
}
