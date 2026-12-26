import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:language_islands_app/core/constants/api_constants.dart';
import 'package:language_islands_app/core/models/app_language.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';
import 'package:language_islands_app/core/services/audio_path_resolver.dart';
import 'package:language_islands_app/core/services/edge_tts_client.dart';
import 'package:language_islands_app/core/services/tts/azure_tts_provider.dart';
import 'package:language_islands_app/core/services/tts/edge_free_tts_provider.dart';
import 'package:language_islands_app/core/services/tts/elevenlabs_tts_provider.dart';
import 'package:language_islands_app/core/services/tts/openai_compatible_tts_provider.dart';
import 'package:language_islands_app/core/services/tts/tts_provider.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Alias for [AzureTtsService], reflecting Edge TTS as primary engine.
typedef EdgeTtsService = AzureTtsService;

class PrefetchEstimate {
  const PrefetchEstimate({
    required this.missingTargetCount,
    required this.missingTargetChars,
    required this.missingTranslationCount,
    required this.missingTranslationChars,
    required this.targetProviderLabel,
    required this.translationProviderLabel,
    required this.isPaidApi,
  });

  final int missingTargetCount;
  final int missingTargetChars;
  final int missingTranslationCount;
  final int missingTranslationChars;
  final String targetProviderLabel;
  final String translationProviderLabel;
  final bool isPaidApi;

  int get totalMissingFiles => missingTargetCount + missingTranslationCount;
  int get totalMissingChars => missingTargetChars + missingTranslationChars;
}

class PrefetchCancellationToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
  }
}

class PrefetchResult {
  const PrefetchResult({
    required this.completed,
    required this.total,
    required this.failedCount,
    required this.cancelled,
    required this.updatedPathsBySentenceId,
    required this.updatedTranslationPathsBySentenceId,
    this.lastError,
  });

  final int completed;
  final int total;
  final int failedCount;
  final bool cancelled;
  final Map<String, String> updatedPathsBySentenceId;
  final Map<String, String> updatedTranslationPathsBySentenceId;
  final String? lastError;
}

typedef PrefetchProgressCallback = void Function(
  int completed,
  int total,
  int failedCount,
  String? lastError,
);

/// Multi-provider TTS facade supporting Edge Neural (free), Azure Speech,
/// ElevenLabs (BYOK), and OpenAI-Compatible endpoints.
///
/// Cached files are saved locally in `{Documents}/audio_cache/` and never
/// re-fetched once present on disk. Preserves backwards compatibility with
/// v1.4.0 cache filenames and existing tests.
class AzureTtsService {
  AzureTtsService({
    http.Client? client,
    Map<TtsProviderType, TtsProvider>? providers,
    this.docsDirProvider,
    this.tempDirProvider,
  }) : _client = client ?? http.Client() {
    _providers = {
      TtsProviderType.edgeFree: const EdgeFreeTtsProvider(),
      TtsProviderType.azure: AzureTtsProvider(client: _client),
      TtsProviderType.elevenLabs: ElevenLabsTtsProvider(client: _client),
      TtsProviderType.openAiCompatible:
          OpenAiCompatibleTtsProvider(client: _client),
      ...?providers,
    };
  }

  final http.Client _client;
  final Future<Directory> Function()? docsDirProvider;
  final Future<Directory> Function()? tempDirProvider;
  late final Map<TtsProviderType, TtsProvider> _providers;

  /// Edge TTS requires no API keys, so the service is always configured.
  bool get isConfigured => true;

  /// Whether Azure Speech credentials are configured (in constants or local keys).
  bool get isAzureConfigured =>
      ApiConstants.azureSubscriptionKey.isNotEmpty &&
      ApiConstants.azureSubscriptionKey != 'TWOJ_KLUCZ_AZURE';

  bool isAzureConfiguredWith(LocalApiKeys keys) =>
      keys.hasAzureKey || isAzureConfigured;

  ElevenLabsTtsProvider get elevenLabsProvider {
    final provider = _providers[TtsProviderType.elevenLabs];
    if (provider is ElevenLabsTtsProvider) return provider;
    return ElevenLabsTtsProvider(client: _client);
  }

  Future<List<ElevenLabsVoice>> fetchElevenLabsVoices(String apiKey) {
    return elevenLabsProvider.fetchVoices(apiKey);
  }

  Future<String> ensureTargetAudio(
    Sentence sentence, {
    String? targetLanguageCode,
    String? voiceName,
    String? locale,
    TtsVoiceProfile? voiceProfile,
    LocalApiKeys apiKeys = const LocalApiKeys(),
  }) async {
    final effectiveLang = AppLanguage.fromCode(targetLanguageCode);
    final effectiveProfile = voiceProfile ??
        TtsVoiceProfile(
          providerType: TtsProviderType.edgeFree,
          voiceId: voiceName ??
              effectiveLang?.voiceName ??
              ApiConstants.japaneseVoiceName,
          locale: locale ?? effectiveLang?.locale ?? 'ja-JP',
        );

    // 1a. Fast path: existing literal absolute file on disk (avoids path_provider call)
    final rawTargetPath = sentence.targetAudioPath?.trim();
    if (rawTargetPath != null && rawTargetPath.isNotEmpty) {
      final literalFile = File(rawTargetPath);
      if (await literalFile.exists() &&
          (sentence.isNativeAudio ||
              sentence.hasCustomTargetAudio ||
              voiceProfile == null ||
              _pathMatchesProfile(
                resolvedPath: literalFile.path,
                role: 'target',
                sentenceId: sentence.id,
                profile: effectiveProfile,
              ))) {
        return literalFile.path;
      }
    }

    final docsPath = await _getDocsPath();

    // 1b. Resolved relative or legacy iOS container path check
    if (rawTargetPath != null && rawTargetPath.isNotEmpty) {
      final resolved = await AudioPathResolver.resolvePath(
        rawTargetPath,
        docsDirPath: docsPath,
      );
      if (resolved != null && await File(resolved).exists()) {
        if (sentence.isNativeAudio ||
            sentence.hasCustomTargetAudio ||
            voiceProfile == null ||
            _pathMatchesProfile(
              resolvedPath: resolved,
              role: 'target',
              sentenceId: sentence.id,
              profile: effectiveProfile,
            )) {
          return resolved;
        }
      }
    }

    if (sentence.isNativeAudio) {
      throw StateError(
        'Zdanie "${sentence.id}" używa native audio, ale plik nie istnieje na dysku.',
      );
    }

    if (effectiveProfile.providerType == TtsProviderType.disabled) {
      throw const TtsException(
        'Silnik TTS dla języka docelowego jest wyłączony w Ustawieniach.',
      );
    }

    // 2. Check new provider-scoped cache file
    final newCachePath = _providerCacheFilePath(
      docsPath: docsPath,
      role: 'target',
      profile: effectiveProfile,
      sentenceId: sentence.id,
    );
    final newCacheFile = File(newCachePath);
    if (await newCacheFile.exists()) {
      return newCachePath;
    }

    // 3. Backwards compatibility: check legacy Edge cache file
    if (effectiveProfile.providerType == TtsProviderType.edgeFree) {
      final legacyPath = _legacyTargetCacheFilePath(
        docsPath: docsPath,
        sentenceId: sentence.id,
        voiceName: effectiveProfile.voiceId,
      );
      if (await File(legacyPath).exists()) {
        return legacyPath;
      }
    }

    // 4. Synthesize via active provider
    final bytes = await _synthesizeWithProfile(
      text: sentence.targetText,
      languageCode: targetLanguageCode ?? effectiveLang?.code ?? 'ja',
      profile: effectiveProfile,
      keys: apiKeys,
    );
    await newCacheFile.parent.create(recursive: true);
    await newCacheFile.writeAsBytes(bytes, flush: true);
    return newCachePath;
  }

  /// Sprawdza wyłącznie lokalny katalog `audio_cache/`, czy wariant docelowy
  /// dla podanego [profile] (`providerType` + `voiceId`) został już wcześniej
  /// zbuforowany. Nie wykonuje żadnych zapytań sieciowych.
  Future<String?> resolveCachedTargetAudioIfExists(
    Sentence sentence,
    TtsVoiceProfile profile,
  ) async {
    if (profile.providerType == TtsProviderType.disabled) return null;
    final docsPath = await _getDocsPath();
    final cachePath = _providerCacheFilePath(
      docsPath: docsPath,
      role: 'target',
      profile: profile,
      sentenceId: sentence.id,
    );
    if (await File(cachePath).exists()) {
      return cachePath;
    }
    if (profile.providerType == TtsProviderType.edgeFree) {
      final legacyPath = _legacyTargetCacheFilePath(
        docsPath: docsPath,
        sentenceId: sentence.id,
        voiceName: profile.voiceId,
      );
      if (await File(legacyPath).exists()) {
        return legacyPath;
      }
    }
    return null;
  }

  /// Rozwiązuje plik audio dla rotacji HVPT bez modyfikowania `Sentence.targetAudioPath`:
  /// - Nigdy nie uruchamia się dla `sentence.isNativeAudio == true`.
  /// - Najpierw szuka pliku w lokalnym `audio_cache/` (`resolveCachedTargetAudioIfExists`).
  /// - Dla płatnych providerów BYOK (Azure/ElevenLabs/OpenAI) działa bezpiecznik kosztów:
  ///   bez jawnego prefetchu nie wywołuje sieci i zwraca `null` (caller robi fallback do głosu głównego).
  /// - Dla darmowego `edgeFree` próbuje pobrać wariant do `audio_cache/`, a w trybie offline
  ///   zwraca `null` (bezpieczny fallback do głosu głównego).
  Future<String?> ensureHvptTargetAudio({
    required Sentence sentence,
    required String targetLanguageCode,
    required TtsVoiceProfile hvptProfile,
    LocalApiKeys apiKeys = const LocalApiKeys(),
  }) async {
    if (sentence.isNativeAudio ||
        sentence.hasCustomTargetAudio ||
        hvptProfile.providerType == TtsProviderType.disabled) {
      return null;
    }

    final cached = await resolveCachedTargetAudioIfExists(sentence, hvptProfile);
    if (cached != null) return cached;

    // Bezpiecznik kosztów: dla płatnych API (BYOK) nie generuj wariantów HVPT w locie.
    if (hvptProfile.providerType != TtsProviderType.edgeFree) {
      return null;
    }

    try {
      final docsPath = await _getDocsPath();
      final cachePath = _providerCacheFilePath(
        docsPath: docsPath,
        role: 'target',
        profile: hvptProfile,
        sentenceId: sentence.id,
      );
      final bytes = await _synthesizeWithProfile(
        text: sentence.targetText,
        languageCode: targetLanguageCode,
        profile: hvptProfile,
        keys: apiKeys,
      );
      final file = File(cachePath);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      return cachePath;
    } catch (_) {
      // Offline lub chwilowy błąd TTS — bezpieczny fallback do głosu głównego.
      return null;
    }
  }

  /// Ensures translation audio exists (either pre-recorded or synthesized on-demand).
  /// Returns null if unavailable or disabled so the player can gracefully fallback.
  Future<String?> ensureTranslationAudio(
    Sentence sentence, {
    String? voiceName,
    String? locale,
    TtsVoiceProfile? voiceProfile,
    LocalApiKeys apiKeys = const LocalApiKeys(),
  }) async {
    final effectiveProfile = voiceProfile ??
        TtsVoiceProfile(
          providerType: TtsProviderType.edgeFree,
          voiceId: voiceName ?? ApiConstants.polishVoiceName,
          locale: locale ?? 'pl-PL',
        );

    final rawTransPath = sentence.translationAudioPath?.trim();
    if (rawTransPath != null && rawTransPath.isNotEmpty) {
      final literalFile = File(rawTransPath);
      if (await literalFile.exists() &&
          (sentence.hasCustomTranslationAudio ||
              voiceProfile == null ||
              _pathMatchesProfile(
                resolvedPath: literalFile.path,
                role: 'translation',
                sentenceId: sentence.id,
                profile: effectiveProfile,
              ))) {
        return literalFile.path;
      }
    }

    final docsPath = await _getDocsPath();

    if (rawTransPath != null && rawTransPath.isNotEmpty) {
      final resolved = await AudioPathResolver.resolvePath(
        rawTransPath,
        docsDirPath: docsPath,
      );
      if (resolved != null && await File(resolved).exists()) {
        if (sentence.hasCustomTranslationAudio ||
            voiceProfile == null ||
            _pathMatchesProfile(
              resolvedPath: resolved,
              role: 'translation',
              sentenceId: sentence.id,
              profile: effectiveProfile,
            )) {
          return resolved;
        }
      }
    }

    if (effectiveProfile.providerType == TtsProviderType.disabled) {
      return null;
    }

    final newCachePath = _providerCacheFilePath(
      docsPath: docsPath,
      role: 'translation',
      profile: effectiveProfile,
      sentenceId: sentence.id,
    );
    final newCacheFile = File(newCachePath);
    if (await newCacheFile.exists()) {
      return newCachePath;
    }

    if (effectiveProfile.providerType == TtsProviderType.edgeFree) {
      final legacyPath = _legacyTranslationCacheFilePath(
        docsPath: docsPath,
        sentenceId: sentence.id,
        voiceName: effectiveProfile.voiceId,
      );
      if (await File(legacyPath).exists()) {
        return legacyPath;
      }
    }

    try {
      final bytes = await _synthesizeWithProfile(
        text: sentence.sourceText,
        languageCode: effectiveProfile.locale.split('-').first.toLowerCase(),
        profile: effectiveProfile,
        keys: apiKeys,
      );
      await newCacheFile.parent.create(recursive: true);
      await newCacheFile.writeAsBytes(bytes, flush: true);
      return newCachePath;
    } catch (e) {
      debugPrint(
        'Nie udało się wygenerować lektora tłumaczenia dla "${sentence.id}" (${effectiveProfile.voiceId}): $e',
      );
      return null;
    }
  }

  /// Synthesizes a short 3-word test sample to the system temp directory
  /// without saving anything into the sentence database.
  Future<String> synthesizeTestSample({
    required String languageCode,
    required TtsVoiceProfile profile,
    required LocalApiKeys keys,
    String? customText,
  }) async {
    if (profile.providerType == TtsProviderType.disabled) {
      throw const TtsException('Wybrany silnik TTS jest wyłączony.');
    }

    final sampleText = (customText != null && customText.trim().isNotEmpty)
        ? customText.trim()
        : _defaultSampleTextFor(languageCode);

    final bytes = await _synthesizeWithProfile(
      text: sampleText,
      languageCode: languageCode,
      profile: profile,
      keys: keys,
    );

    final tempDir = tempDirProvider != null
        ? await tempDirProvider!()
        : Directory.systemTemp;
    final sampleFile = File(
      p.join(
        tempDir.path,
        'tts_sample_${DateTime.now().millisecondsSinceEpoch}.mp3',
      ),
    );
    await sampleFile.parent.create(recursive: true);
    await sampleFile.writeAsBytes(bytes, flush: true);
    return sampleFile.path;
  }

  /// Calculates how many missing audio files and characters need to be
  /// generated before executing [prefetchAllAudio].
  Future<PrefetchEstimate> estimatePrefetchCost({
    required SentenceCollection collection,
    required bool includeTranslation,
    required AppSettings settings,
  }) async {
    final docsPath = await _getDocsPath();
    final targetLangCode = collection.effectiveTargetLanguage;
    final targetProfile = settings.targetVoiceProfileFor(targetLangCode);
    final translationProfile = settings.translationVoiceProfile;

    var missingTargetCount = 0;
    var missingTargetChars = 0;
    var missingTranslationCount = 0;
    var missingTranslationChars = 0;

    for (final sentence in collection.sentences) {
      // Target audio check
      if (!sentence.isNativeAudio &&
          !sentence.hasCustomTargetAudio &&
          targetProfile.providerType != TtsProviderType.disabled &&
          sentence.targetText.trim().isNotEmpty) {
        final hasTarget = await _hasCachedAudio(
          docsPath: docsPath,
          storedPath: sentence.targetAudioPath,
          role: 'target',
          sentenceId: sentence.id,
          profile: targetProfile,
        );
        if (!hasTarget) {
          missingTargetCount++;
          missingTargetChars += sentence.targetText.trim().length;
        }
      }

      // Translation audio check
      if (includeTranslation &&
          !sentence.hasCustomTranslationAudio &&
          translationProfile.providerType != TtsProviderType.disabled &&
          sentence.sourceText.trim().isNotEmpty) {
        final hasTrans = await _hasCachedAudio(
          docsPath: docsPath,
          storedPath: sentence.translationAudioPath,
          role: 'translation',
          sentenceId: sentence.id,
          profile: translationProfile,
        );
        if (!hasTrans) {
          missingTranslationCount++;
          missingTranslationChars += sentence.sourceText.trim().length;
        }
      }
    }

    final isPaid = targetProfile.providerType.isPaidApi ||
        (includeTranslation && translationProfile.providerType.isPaidApi);

    return PrefetchEstimate(
      missingTargetCount: missingTargetCount,
      missingTargetChars: missingTargetChars,
      missingTranslationCount: missingTranslationCount,
      missingTranslationChars: missingTranslationChars,
      targetProviderLabel:
          '${targetProfile.providerType.displayName} (${targetProfile.voiceId.isEmpty ? "brak głosu" : targetProfile.voiceId})',
      translationProviderLabel:
          '${translationProfile.providerType.displayName} (${translationProfile.voiceId.isEmpty ? "wyłączony" : translationProfile.voiceId})',
      isPaidApi: isPaid,
    );
  }

  /// Sequentially downloads all missing audio for [collection] with
  /// exponential backoff on HTTP 429, cost-safe skipping of cached/native
  /// files, cancellation support, and progress callbacks.
  Future<PrefetchResult> prefetchAllAudio({
    required SentenceCollection collection,
    required bool includeTranslation,
    required AppSettings settings,
    required LocalApiKeys apiKeys,
    PrefetchCancellationToken? cancellationToken,
    PrefetchProgressCallback? onProgress,
    Duration paidApiDelay = const Duration(milliseconds: 250),
    Duration baseBackoff = const Duration(seconds: 1),
  }) async {
    final docsPath = await _getDocsPath();
    final targetLangCode = collection.effectiveTargetLanguage;
    final targetProfile = settings.targetVoiceProfileFor(targetLangCode);
    final translationProfile = settings.translationVoiceProfile;

    final tasks = <_PrefetchTask>[];

    for (final sentence in collection.sentences) {
      if (!sentence.isNativeAudio &&
          !sentence.hasCustomTargetAudio &&
          targetProfile.providerType != TtsProviderType.disabled &&
          sentence.targetText.trim().isNotEmpty) {
        final hasTarget = await _hasCachedAudio(
          docsPath: docsPath,
          storedPath: sentence.targetAudioPath,
          role: 'target',
          sentenceId: sentence.id,
          profile: targetProfile,
        );
        if (!hasTarget) {
          tasks.add(
            _PrefetchTask(
              sentence: sentence,
              isTarget: true,
              profile: targetProfile,
              languageCode: targetLangCode,
            ),
          );
        }
      }

      if (includeTranslation &&
          !sentence.hasCustomTranslationAudio &&
          translationProfile.providerType != TtsProviderType.disabled &&
          sentence.sourceText.trim().isNotEmpty) {
        final hasTrans = await _hasCachedAudio(
          docsPath: docsPath,
          storedPath: sentence.translationAudioPath,
          role: 'translation',
          sentenceId: sentence.id,
          profile: translationProfile,
        );
        if (!hasTrans) {
          tasks.add(
            _PrefetchTask(
              sentence: sentence,
              isTarget: false,
              profile: translationProfile,
              languageCode:
                  translationProfile.locale.split('-').first.toLowerCase(),
            ),
          );
        }
      }
    }

    final total = tasks.length;
    var completed = 0;
    var failedCount = 0;
    String? lastError;
    final updatedTargetPaths = <String, String>{};
    final updatedTranslationPaths = <String, String>{};

    onProgress?.call(0, total, 0, null);

    for (var i = 0; i < tasks.length; i++) {
      if (cancellationToken?.isCancelled == true) {
        return PrefetchResult(
          completed: completed,
          total: total,
          failedCount: failedCount,
          cancelled: true,
          updatedPathsBySentenceId: updatedTargetPaths,
          updatedTranslationPathsBySentenceId: updatedTranslationPaths,
          lastError: lastError,
        );
      }

      final task = tasks[i];
      var succeeded = false;
      var stopDueToQuota = false;

      for (var attempt = 0; attempt < 3; attempt++) {
        if (cancellationToken?.isCancelled == true) break;
        try {
          final absPath = task.isTarget
              ? await ensureTargetAudio(
                  task.sentence,
                  targetLanguageCode: task.languageCode,
                  voiceProfile: task.profile,
                  apiKeys: apiKeys,
                )
              : await ensureTranslationAudio(
                  task.sentence,
                  voiceProfile: task.profile,
                  apiKeys: apiKeys,
                );

          if (absPath != null) {
            final relPath =
                AudioPathResolver.toRelativePath(absPath, docsPath);
            if (task.isTarget) {
              updatedTargetPaths[task.sentence.id] = relPath;
            } else {
              updatedTranslationPaths[task.sentence.id] = relPath;
            }
            succeeded = true;
            break;
          } else {
            lastError =
                'Nie udało się wygenerować tłumaczenia dla "${task.sentence.id}".';
            break;
          }
        } on TtsException catch (e) {
          lastError = e.message;
          if (e.isQuotaExceeded || e.isAuthError) {
            stopDueToQuota = true;
            break;
          }
          if (e.isRateLimited && attempt < 2) {
            final delay = baseBackoff * (1 << attempt);
            await Future<void>.delayed(delay);
            continue;
          }
          break;
        } catch (e) {
          lastError = e.toString();
          break;
        }
      }

      if (succeeded) {
        completed++;
      } else if (cancellationToken?.isCancelled != true) {
        failedCount++;
      }

      onProgress?.call(completed, total, failedCount, lastError);

      if (stopDueToQuota) {
        break;
      }

      if (i < tasks.length - 1 &&
          task.profile.providerType.isPaidApi &&
          paidApiDelay > Duration.zero &&
          cancellationToken?.isCancelled != true) {
        await Future<void>.delayed(paidApiDelay);
      }
    }

    return PrefetchResult(
      completed: completed,
      total: total,
      failedCount: failedCount,
      cancelled: cancellationToken?.isCancelled == true,
      updatedPathsBySentenceId: updatedTargetPaths,
      updatedTranslationPathsBySentenceId: updatedTranslationPaths,
      lastError: lastError,
    );
  }

  /// Synthesizes standalone Japanese text (e.g. Kana character, Kanji compound word)
  /// using free Edge Neural TTS and caches to disk.
  Future<String?> synthesizeJapaneseText(String text, {String? key}) {
    return synthesizeText(
      text,
      voiceName: ApiConstants.japaneseVoiceName,
      locale: 'ja-JP',
      cachePrefix: 'jp',
      key: key,
    );
  }

  /// Synthesizes standalone Russian text (e.g. Cyrillic letter, example word)
  /// using free Edge Neural TTS and caches to disk.
  Future<String?> synthesizeRussianText(String text, {String? key}) {
    return synthesizeText(
      text,
      voiceName: AppLanguage.russian.voiceName,
      locale: AppLanguage.russian.locale,
      cachePrefix: 'ru',
      key: key,
    );
  }

  /// Synthesizes standalone text using the given Edge Neural [voiceName] and caches to disk.
  Future<String?> synthesizeText(
    String text, {
    required String voiceName,
    String? locale,
    String cachePrefix = 'tts',
    String? key,
  }) async {
    final safeKey = (key ?? text).replaceAll(RegExp(r'[^\w\-.]'), '_');
    final docsPath = await _getDocsPath();
    final cacheFile =
        File(p.join(docsPath, 'audio_cache', '${cachePrefix}_$safeKey.mp3'));
    if (await cacheFile.exists()) {
      return cacheFile.path;
    }

    try {
      final bytes = await EdgeTtsClient.synthesize(
        text: text,
        voice: voiceName,
        locale: locale,
      );
      if (bytes.isNotEmpty) {
        await cacheFile.parent.create(recursive: true);
        await cacheFile.writeAsBytes(bytes, flush: true);
        return cacheFile.path;
      }
    } catch (e) {
      debugPrint('synthesizeText failed for "$text" ($voiceName): $e');
    }
    return null;
  }

  Future<Uint8List> _synthesizeWithProfile({
    required String text,
    required String languageCode,
    required TtsVoiceProfile profile,
    required LocalApiKeys keys,
  }) async {
    final provider = _providers[profile.providerType];
    if (provider == null) {
      throw TtsException(
        'Nieobsługiwany dostawca TTS: ${profile.providerType.displayName}.',
      );
    }

    try {
      return await provider.synthesize(
        text: text,
        languageCode: languageCode,
        profile: profile,
        keys: keys,
      );
    } catch (e) {
      // Optional Azure fallback when Edge Free fails and Azure key is configured
      if (profile.providerType == TtsProviderType.edgeFree &&
          isAzureConfiguredWith(keys)) {
        final azureProvider = _providers[TtsProviderType.azure]!;
        return azureProvider.synthesize(
          text: text,
          languageCode: languageCode,
          profile: profile.copyWith(providerType: TtsProviderType.azure),
          keys: keys,
        );
      }
      rethrow;
    }
  }

  Future<bool> _hasCachedAudio({
    required String docsPath,
    required String? storedPath,
    required String role,
    required String sentenceId,
    required TtsVoiceProfile profile,
  }) async {
    final newCachePath = _providerCacheFilePath(
      docsPath: docsPath,
      role: role,
      profile: profile,
      sentenceId: sentenceId,
    );
    if (await File(newCachePath).exists()) return true;

    if (profile.providerType == TtsProviderType.edgeFree) {
      final legacyPath = role == 'target'
          ? _legacyTargetCacheFilePath(
              docsPath: docsPath,
              sentenceId: sentenceId,
              voiceName: profile.voiceId,
            )
          : _legacyTranslationCacheFilePath(
              docsPath: docsPath,
              sentenceId: sentenceId,
              voiceName: profile.voiceId,
            );
      if (await File(legacyPath).exists()) return true;
    }

    if (storedPath != null && storedPath.trim().isNotEmpty) {
      final resolved = await AudioPathResolver.resolvePath(
        storedPath,
        docsDirPath: docsPath,
      );
      if (resolved != null &&
          await File(resolved).exists() &&
          _pathMatchesProfile(
            resolvedPath: resolved,
            role: role,
            sentenceId: sentenceId,
            profile: profile,
          )) {
        return true;
      }
    }

    return false;
  }

  bool _pathMatchesProfile({
    required String resolvedPath,
    required String role,
    required String sentenceId,
    required TtsVoiceProfile profile,
  }) {
    final base = p.basename(resolvedPath);
    final expectedNew = p.basename(
      _providerCacheFilePath(
        docsPath: '',
        role: role,
        profile: profile,
        sentenceId: sentenceId,
      ),
    );
    if (base == expectedNew) return true;

    if (profile.providerType == TtsProviderType.edgeFree) {
      final expectedLegacy = p.basename(
        role == 'target'
            ? _legacyTargetCacheFilePath(
                docsPath: '',
                sentenceId: sentenceId,
                voiceName: profile.voiceId,
              )
            : _legacyTranslationCacheFilePath(
                docsPath: '',
                sentenceId: sentenceId,
                voiceName: profile.voiceId,
              ),
      );
      if (base == expectedLegacy) return true;
    }

    return false;
  }

  Future<String> _getDocsPath() async {
    if (docsDirProvider != null) {
      return (await docsDirProvider!()).path;
    }
    return (await getApplicationDocumentsDirectory()).path;
  }

  static String _providerCacheFilePath({
    required String docsPath,
    required String role,
    required TtsVoiceProfile profile,
    required String sentenceId,
  }) {
    final safeId = sentenceId.replaceAll(RegExp(r'[^\w\-.]'), '_');
    final safeVoice = (profile.voiceId.trim().isEmpty
            ? 'default'
            : profile.voiceId.trim())
        .replaceAll(RegExp(r'[^\w\-.]'), '_');
    final fileName =
        '${role}_${profile.providerType.storageKey}_${safeVoice}_$safeId.mp3';
    return p.join(docsPath, 'audio_cache', fileName);
  }

  static String _legacyTargetCacheFilePath({
    required String docsPath,
    required String sentenceId,
    String? voiceName,
  }) {
    final safeId = sentenceId.replaceAll(RegExp(r'[^\w\-.]'), '_');
    if (voiceName != null && voiceName != ApiConstants.japaneseVoiceName) {
      final voicePrefix = voiceName.replaceAll(RegExp(r'[^\w\-.]'), '_');
      return p.join(
        docsPath,
        'audio_cache',
        'target_${voicePrefix}_$safeId.mp3',
      );
    }
    return p.join(docsPath, 'audio_cache', 'target_$safeId.mp3');
  }

  static String _legacyTranslationCacheFilePath({
    required String docsPath,
    required String sentenceId,
    String? voiceName,
  }) {
    final safeId = sentenceId.replaceAll(RegExp(r'[^\w\-.]'), '_');
    final voicePrefix = voiceName != null
        ? '${voiceName.replaceAll(RegExp(r'[^\w\-.]'), '_')}_'
        : '';
    return p.join(
      docsPath,
      'audio_cache',
      'translation_$voicePrefix$safeId.mp3',
    );
  }

  static String _defaultSampleTextFor(String languageCode) {
    return switch (languageCode.trim().toLowerCase()) {
      'ru' => 'Привет, как дела?',
      'ja' => 'こんにちは、元気ですか？',
      'pl' => 'Cześć, jak się masz?',
      'en' => 'Hello, how are you?',
      'de' => 'Hallo, wie geht es?',
      'es' => 'Hola, ¿cómo estás?',
      'fr' => 'Bonjour, comment ça va ?',
      'it' => 'Ciao, come stai?',
      'uk' => 'Привіт, як справи?',
      'zh' => '你好，你好吗？',
      'ko' => '안녕하세요, 잘 지내세요?',
      _ => 'Hello, how are you?',
    };
  }

  void dispose() {
    _client.close();
  }
}

class _PrefetchTask {
  const _PrefetchTask({
    required this.sentence,
    required this.isTarget,
    required this.profile,
    required this.languageCode,
  });

  final Sentence sentence;
  final bool isTarget;
  final TtsVoiceProfile profile;
  final String languageCode;
}
