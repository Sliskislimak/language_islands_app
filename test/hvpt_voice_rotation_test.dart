import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:language_islands_app/core/models/app_language.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/hvpt_voice_config.dart';
import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';
import 'package:language_islands_app/core/services/azure_tts_service.dart';
import 'package:language_islands_app/core/services/tts/tts_provider.dart';
import 'package:language_islands_app/data/repositories/collection_repository.dart';

class _FakeTtsProvider implements TtsProvider {
  _FakeTtsProvider({
    required this.type,
    this.shouldThrow = false,
  });

  final TtsProviderType type;

  final bool shouldThrow;
  int synthesizeCallCount = 0;
  final List<String> requestedVoiceIds = [];

  @override
  Future<Uint8List> synthesize({
    required String text,
    required String languageCode,
    required TtsVoiceProfile profile,
    required LocalApiKeys keys,
  }) async {
    synthesizeCallCount++;
    requestedVoiceIds.add(profile.voiceId);
    if (shouldThrow) {
      throw const TtsException('Offline / network error');
    }
    return Uint8List.fromList([1, 2, 3, 4, 5]);
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('hvpt_rotation_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('HvptVoiceConfig & AppLanguage pools', () {
    test('every supported AppLanguage provides at least 2 Edge Neural voices', () {
      for (final lang in AppLanguage.supportedLanguages) {
        expect(
          lang.allEdgeVoices.length,
          greaterThanOrEqualTo(HvptVoiceConfig.minPoolSize),
          reason: 'Language ${lang.code} must have >= 2 voices for HVPT',
        );
      }
    });

    test('HvptVoiceConfig cycles deterministically across 2-4 voices and serializes cleanly', () {
      final config = HvptVoiceConfig.defaultForLanguage('ru', enabled: true);
      expect(config.isEffectivelyEnabled, isTrue);
      expect(config.voiceProfiles.length, greaterThanOrEqualTo(2));
      expect(config.voiceProfiles.length, lessThanOrEqualTo(4));

      final v0 = config.selectProfileForTurn(0);
      final v1 = config.selectProfileForTurn(1);
      final vWrap = config.selectProfileForTurn(config.voiceProfiles.length);

      expect(v0.voiceId, isNot(equals(v1.voiceId)));
      expect(vWrap.voiceId, equals(v0.voiceId));

      // Pool with < 2 voices is not effectively enabled even when enabled == true.
      final singleVoice = config.copyWith(
        voiceProfiles: [config.voiceProfiles.first],
      );
      expect(singleVoice.isEffectivelyEnabled, isFalse);

      // AppSettings round-trip preserves hvptConfigByLanguage per language.
      final settings = const AppSettings().withHvptConfig('ru', config);
      final restored = AppSettings.fromMap(settings.toMap());
      expect(restored.hvptConfigFor('ru').enabled, isTrue);
      expect(
        restored.hvptConfigFor('ru').voiceProfiles.map((e) => e.voiceId).toList(),
        equals(config.voiceProfiles.map((e) => e.voiceId).toList()),
      );
      expect(restored.hvptConfigFor('ja').enabled, isFalse);
    });
  });

  group('AzureTtsService HVPT safety & cost guard', () {
    test('skips HVPT for native audio sentences without calling any provider', () async {
      final fakeEdge = _FakeTtsProvider(type: TtsProviderType.edgeFree);
      final service = AzureTtsService(
        docsDirProvider: () async => tempDir,
        providers: {TtsProviderType.edgeFree: fakeEdge},
      );

      final nativeSentence = Sentence(
        id: 'native_1',
        targetText: 'Привет',
        sourceText: 'Cześć',
        isNativeAudio: true,
      );
      const profile = TtsVoiceProfile(
        providerType: TtsProviderType.edgeFree,
        voiceId: 'ru-RU-SvetlanaNeural',
        locale: 'ru-RU',
      );

      final path = await service.ensureHvptTargetAudio(
        sentence: nativeSentence,
        targetLanguageCode: 'ru',
        hvptProfile: profile,
      );

      expect(path, isNull);
      expect(fakeEdge.synthesizeCallCount, equals(0));
    });

    test('BYOK paid provider cost guard: never hits network for uncached HVPT variant, uses cache if present', () async {
      final fakeAzure = _FakeTtsProvider(type: TtsProviderType.azure);
      final fakeEleven = _FakeTtsProvider(type: TtsProviderType.elevenLabs);
      final service = AzureTtsService(
        docsDirProvider: () async => tempDir,
        providers: {
          TtsProviderType.azure: fakeAzure,
          TtsProviderType.elevenLabs: fakeEleven,
        },
      );

      final sentence = Sentence(
        id: 's_byok_1',
        targetText: 'Доброе утро',
        sourceText: 'Dzień dobry',
      );

      const azureProfile = TtsVoiceProfile(
        providerType: TtsProviderType.azure,
        voiceId: 'ru-RU-DariyaNeural',
        locale: 'ru-RU',
      );
      const elevenProfile = TtsVoiceProfile(
        providerType: TtsProviderType.elevenLabs,
        voiceId: 'voice_abc_123',
        locale: 'ru-RU',
      );

      // 1. Uncached paid variants -> cost guard returns null, 0 network calls.
      final uncachedAzure = await service.ensureHvptTargetAudio(
        sentence: sentence,
        targetLanguageCode: 'ru',
        hvptProfile: azureProfile,
      );
      final uncachedEleven = await service.ensureHvptTargetAudio(
        sentence: sentence,
        targetLanguageCode: 'ru',
        hvptProfile: elevenProfile,
      );

      expect(uncachedAzure, isNull);
      expect(uncachedEleven, isNull);
      expect(fakeAzure.synthesizeCallCount, equals(0));
      expect(fakeEleven.synthesizeCallCount, equals(0));

      // 2. If a paid variant was explicitly pre-cached via ensureTargetAudio,
      //    resolveCachedTargetAudioIfExists & ensureHvptTargetAudio reuse it with 0 extra network calls.
      final prefetchedPath = await service.ensureTargetAudio(
        sentence,
        targetLanguageCode: 'ru',
        voiceProfile: azureProfile,
      );
      expect(fakeAzure.synthesizeCallCount, equals(1));

      final hvptCachedPath = await service.ensureHvptTargetAudio(
        sentence: sentence,
        targetLanguageCode: 'ru',
        hvptProfile: azureProfile,
      );
      expect(hvptCachedPath, equals(prefetchedPath));
      expect(fakeAzure.synthesizeCallCount, equals(1));
    });

    test('edgeFree synthesizes HVPT variant into audio_cache, falls back safely offline, and never mutates CollectionRepository targetAudioPath', () async {
      final onlineEdge = _FakeTtsProvider(type: TtsProviderType.edgeFree);
      final offlineEdge = _FakeTtsProvider(
        type: TtsProviderType.edgeFree,
        shouldThrow: true,
      );

      final colsDir = Directory('${tempDir.path}/collections');
      final repo = CollectionRepository(collectionsDirectoryOverride: colsDir);
      final originalSentence = Sentence(
        id: 's_ru_1',
        targetText: 'Как дела?',
        sourceText: 'Jak się masz?',
        targetAudioPath: 'audio_cache/primary_dmitry.mp3',
      );
      final collection = SentenceCollection(
        id: 'col_ru',
        title: 'Rosyjski Start',
        cefrLevel: 'A1',
        isCustomIsland: false,
        tags: const [],
        targetLanguage: 'ru',
        sentences: [originalSentence],
      );
      await repo.importFromJsonString(collection.toJsonString());

      final onlineService = AzureTtsService(
        docsDirProvider: () async => tempDir,
        providers: {TtsProviderType.edgeFree: onlineEdge},
      );
      const hvptVoice2 = TtsVoiceProfile(
        providerType: TtsProviderType.edgeFree,
        voiceId: 'ru-RU-SvetlanaNeural',
        locale: 'ru-RU',
      );

      final variantPath = await onlineService.ensureHvptTargetAudio(
        sentence: originalSentence,
        targetLanguageCode: 'ru',
        hvptProfile: hvptVoice2,
      );
      expect(variantPath, isNotNull);
      expect(await File(variantPath!).exists(), isTrue);
      expect(onlineEdge.synthesizeCallCount, equals(1));

      // Second playback hits cache with zero network calls.
      final cachedPath = await onlineService.resolveCachedTargetAudioIfExists(
        originalSentence,
        hvptVoice2,
      );
      expect(cachedPath, equals(variantPath));

      // Offline fallback for uncached 3rd voice returns null cleanly (no exception).
      final offlineService = AzureTtsService(
        docsDirProvider: () async => tempDir,
        providers: {TtsProviderType.edgeFree: offlineEdge},
      );
      const hvptVoice3 = TtsVoiceProfile(
        providerType: TtsProviderType.edgeFree,
        voiceId: 'ru-RU-DariyaNeural',
        locale: 'ru-RU',
      );
      final offlineResult = await offlineService.ensureHvptTargetAudio(
        sentence: originalSentence,
        targetLanguageCode: 'ru',
        hvptProfile: hvptVoice3,
      );
      expect(offlineResult, isNull);

      // CollectionRepository remains completely untouched (targetAudioPath not overwritten).
      final reloaded = await repo.getById('col_ru');
      expect(
        reloaded!.sentences.first.targetAudioPath,
        equals('audio_cache/primary_dmitry.mp3'),
      );
    });
  });
}
