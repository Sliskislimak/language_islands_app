import 'dart:typed_data';

import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';

class TtsException implements Exception {
  const TtsException(
    this.message, {
    this.statusCode,
    this.isRateLimited = false,
    this.isQuotaExceeded = false,
    this.isAuthError = false,
  });

  final String message;
  final int? statusCode;
  final bool isRateLimited;
  final bool isQuotaExceeded;
  final bool isAuthError;

  @override
  String toString() => message;
}

abstract class TtsProvider {
  Future<Uint8List> synthesize({
    required String text,
    required String languageCode,
    required TtsVoiceProfile profile,
    required LocalApiKeys keys,
  });
}
