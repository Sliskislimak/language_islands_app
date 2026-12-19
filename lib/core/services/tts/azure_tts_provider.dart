import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:language_islands_app/core/constants/api_constants.dart';
import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';
import 'package:language_islands_app/core/services/tts/tts_provider.dart';

class AzureTtsProvider implements TtsProvider {
  AzureTtsProvider({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const String _outputFormat = 'audio-16khz-128kbitrate-mono-mp3';

  @override
  Future<Uint8List> synthesize({
    required String text,
    required String languageCode,
    required TtsVoiceProfile profile,
    required LocalApiKeys keys,
  }) async {
    final effectiveKey = keys.azureKey.trim().isNotEmpty
        ? keys.azureKey.trim()
        : ApiConstants.azureSubscriptionKey.trim();
    if (effectiveKey.isEmpty || effectiveKey == 'TWOJ_KLUCZ_AZURE') {
      throw const TtsException(
        'Brak klucza Azure Speech API. Uzupełnij klucz w Ustawieniach.',
        statusCode: 401,
        isAuthError: true,
      );
    }

    final effectiveRegion = keys.azureRegion.trim().isNotEmpty
        ? keys.azureRegion.trim()
        : ApiConstants.azureRegion;
    final uri = Uri.parse(
      'https://$effectiveRegion.tts.speech.microsoft.com/cognitiveservices/v1',
    );
    final ssml = '''
<speak version="1.0" xml:lang="${profile.locale}">
  <voice name="${profile.voiceId}">${_escapeXml(text)}</voice>
</speak>''';

    final response = await _client.post(
      uri,
      headers: {
        'Ocp-Apim-Subscription-Key': effectiveKey,
        'Content-Type': 'application/ssml+xml',
        'X-Microsoft-OutputFormat': _outputFormat,
        'User-Agent': 'LanguageIslandsApp',
      },
      body: ssml,
    );

    if (response.statusCode == 200) {
      if (response.bodyBytes.isEmpty) {
        throw const TtsException('Azure Speech zwrócił pusty plik audio.');
      }
      return response.bodyBytes;
    }

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw TtsException(
        'Błąd autoryzacji Azure Speech (HTTP ${response.statusCode}). Sprawdź klucz i region w Ustawieniach.',
        statusCode: response.statusCode,
        isAuthError: true,
      );
    }
    if (response.statusCode == 429) {
      throw const TtsException(
        'Przekroczono limit zapytań Azure Speech (HTTP 429). Spróbuj ponownie za chwilę.',
        statusCode: 429,
        isRateLimited: true,
      );
    }

    throw TtsException(
      'Błąd Azure Speech (HTTP ${response.statusCode}): ${response.body}',
      statusCode: response.statusCode,
    );
  }

  static String _escapeXml(String value) {
    return value
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }
}
