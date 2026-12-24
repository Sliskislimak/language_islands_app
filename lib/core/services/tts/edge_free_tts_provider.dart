import 'dart:typed_data';

import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';
import 'package:language_islands_app/core/services/edge_tts_client.dart';
import 'package:language_islands_app/core/services/tts/tts_provider.dart';

class EdgeFreeTtsProvider implements TtsProvider {
  const EdgeFreeTtsProvider();

  @override
  Future<Uint8List> synthesize({
    required String text,
    required String languageCode,
    required TtsVoiceProfile profile,
    required LocalApiKeys keys,
  }) async {
    final voice = profile.voiceId.trim();
    if (voice.isEmpty) {
      throw const TtsException('Brak wybranego głosu dla Edge TTS.');
    }
    try {
      final bytes = await EdgeTtsClient.synthesize(
        text: text,
        voice: voice,
        locale: profile.locale,
      );
      if (bytes.isEmpty) {
        throw TtsException(
          'Edge TTS zwrócił pusty strumień audio (voiceId: $voice).',
        );
      }
      return bytes;
    } on EdgeTtsException catch (e) {
      throw TtsException(e.message);
    }
  }
}
