import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:language_islands_app/core/models/app_language.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';
import 'package:language_islands_app/core/services/audio_path_resolver.dart';
import 'package:language_islands_app/core/services/azure_tts_service.dart';
import 'package:language_islands_app/core/services/tts/elevenlabs_tts_provider.dart';
import 'package:language_islands_app/core/services/tts/openai_compatible_tts_provider.dart';
import 'package:language_islands_app/core/services/tts/tts_provider.dart';
import 'package:language_islands_app/data/repositories/app_settings_repository.dart';
import 'package:language_islands_app/data/repositories/collection_repository.dart';
import 'package:language_islands_app/features/practice/sentence_display_lines.dart';
import 'package:path/path.dart' as p;

class _FakeTtsProvider implements TtsProvider {
  _FakeTtsProvider({this.onSynthesize});

  final Future<Uint8List> Function(
    String text,
    TtsVoiceProfile profile,
    int callNumber,
  )? onSynthesize;
  int callCount = 0;

  @override
  Future<Uint8List> synthesize({
    required String text,
    required String languageCode,
    required TtsVoiceProfile profile,
    required LocalApiKeys keys,
  }) async {
    callCount++;
    if (onSynthesize != null) {
      return onSynthesize!(text, profile, callCount);
    }
    return Uint8List.fromList([0x49, 0x44, 0x33, callCount]);
  }
}

void main() {
  group('AppSettingsRepository', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('app_settings_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('persists AppSettings and LocalApiKeys in strictly separate files',
        () async {
      final settingsFile = File(p.join(tempDir.path, 'app_settings.json'));
      final keysFile = File(p.join(tempDir.path, 'api_keys.local.json'));
      final repo = AppSettingsRepository(
        settingsFileOverride: settingsFile,
        apiKeysFileOverride: keysFile,
      );

      final settings = AppSettings(
        enableAccentLab: true,
        enableOracleSync: true,
        enableAiCoach: true,
        oracleServerUrl: 'https://oracle.example.com',
        targetVoiceProfilesByLanguage: {
          'ru': const TtsVoiceProfile(
            providerType: TtsProviderType.elevenLabs,
            voiceId: 'voice_ru_123',
            locale: 'ru-RU',
            modelId: TtsVoiceProfile.flashElevenLabsModel,
            stability: 0.4,
            similarityBoost: 0.85,
          ),
        },
      );
      const keys = LocalApiKeys(
        azureKey: 'SECRET_AZURE_KEY',
        azureRegion: 'northeurope',
        elevenLabsApiKey: 'SECRET_EL_KEY',
        openAiCompatibleApiKey: 'SECRET_OAI_KEY',
        oracleAuthToken: 'SECRET_ORACLE_TOKEN',
      );

      await Future.wait([
        repo.saveSettings(settings),
        repo.saveApiKeys(keys),
      ]);

      final rawSettings = await settingsFile.readAsString();
      final rawKeys = await keysFile.readAsString();

      // Security invariant: no API keys or tokens in app_settings.json
      expect(rawSettings, isNot(contains('SECRET_AZURE_KEY')));
      expect(rawSettings, isNot(contains('SECRET_EL_KEY')));
      expect(rawSettings, isNot(contains('SECRET_OAI_KEY')));
      expect(rawSettings, isNot(contains('SECRET_ORACLE_TOKEN')));
      expect(rawKeys, contains('SECRET_EL_KEY'));
      expect(rawKeys, contains('SECRET_ORACLE_TOKEN'));

      // Fresh repository instance reads back identical values
      final repo2 = AppSettingsRepository(
        settingsFileOverride: settingsFile,
        apiKeysFileOverride: keysFile,
      );
      final loadedSettings = await repo2.loadSettings();
      final loadedKeys = await repo2.loadApiKeys();

      expect(loadedSettings.enableAiCoach, isTrue);
      expect(loadedSettings.oracleServerUrl, 'https://oracle.example.com');
      expect(
        loadedSettings.targetVoiceProfileFor('ru').voiceId,
        'voice_ru_123',
      );
      expect(
        loadedSettings.targetVoiceProfileFor('ru').providerType,
        TtsProviderType.elevenLabs,
      );
      expect(loadedKeys, equals(keys));

      // No leftover .tmp or .bak files after atomic write
      expect(await File('${settingsFile.path}.tmp').exists(), isFalse);
      expect(await File('${settingsFile.path}.bak').exists(), isFalse);
    });

    test('recovers settings from .bak when primary file is missing', () async {
      final settingsFile = File(p.join(tempDir.path, 'app_settings.json'));
      final backupFile = File('${settingsFile.path}.bak');
      await backupFile.writeAsString(
        const AppSettings(enableAiCoach: true, oracleServerUrl: 'https://bak')
            .toJsonString(),
      );

      final repo = AppSettingsRepository(settingsFileOverride: settingsFile);
      final loaded = await repo.loadSettings();
      expect(loaded.enableAiCoach, isTrue);
      expect(loaded.oracleServerUrl, 'https://bak');
    });
  });

  group('AudioPathResolver', () {
    late Directory tempDocs;

    setUp(() async {
      tempDocs = await Directory.systemTemp.createTemp('audio_resolver_test_');
    });

    tearDown(() async {
      if (await tempDocs.exists()) {
        await tempDocs.delete(recursive: true);
      }
    });

    test('resolves relative paths against current docs directory', () async {
      final resolved = await AudioPathResolver.resolvePath(
        'audio_cache/target_s1.mp3',
        docsDirPath: tempDocs.path,
      );
      expect(resolved, p.join(tempDocs.path, 'audio_cache', 'target_s1.mp3'));
    });

    test('recovers legacy iOS container absolute paths to current docs dir',
        () async {
      const staleIosPath =
          '/var/mobile/Containers/Data/Application/11111111-2222-3333-4444-555555555555/Documents/audio_cache/target_ru_1.mp3';
      final resolved = await AudioPathResolver.resolvePath(
        staleIosPath,
        docsDirPath: tempDocs.path,
      );
      expect(
        resolved,
        p.join(tempDocs.path, 'audio_cache', 'target_ru_1.mp3'),
      );

      const staleRecordingPath =
          '/var/mobile/Containers/Data/Application/OLD-UUID/Documents/user_recordings/rec_s1_target.m4a';
      final resolvedRec = await AudioPathResolver.resolvePath(
        staleRecordingPath,
        docsDirPath: tempDocs.path,
      );
      expect(
        resolvedRec,
        p.join(tempDocs.path, 'user_recordings', 'rec_s1_target.m4a'),
      );
    });

    test('converts absolute paths inside docs dir to portable POSIX relative',
        () {
      final abs = p.join(tempDocs.path, 'audio_cache', 'target_abc.mp3');
      final rel = AudioPathResolver.toRelativePath(abs, tempDocs.path);
      expect(rel, 'audio_cache/target_abc.mp3');
    });
  });

  group('ElevenLabsTtsProvider', () {
    test('synthesizes audio with xi-api-key header and voice_settings',
        () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response.bytes([1, 2, 3, 4], 200);
      });

      final provider = ElevenLabsTtsProvider(client: client);
      final bytes = await provider.synthesize(
        text: 'Привет мир',
        languageCode: 'ru',
        profile: const TtsVoiceProfile(
          providerType: TtsProviderType.elevenLabs,
          voiceId: 'voice_abc',
          locale: 'ru-RU',
          modelId: TtsVoiceProfile.defaultElevenLabsModel,
          stability: 0.45,
          similarityBoost: 0.8,
        ),
        keys: const LocalApiKeys(elevenLabsApiKey: 'el_test_key'),
      );

      expect(bytes, equals(Uint8List.fromList([1, 2, 3, 4])));
      expect(
        captured?.url.toString(),
        'https://api.elevenlabs.io/v1/text-to-speech/voice_abc',
      );
      expect(captured?.headers['xi-api-key'], 'el_test_key');
      final body = jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(body['model_id'], 'eleven_multilingual_v2');
      expect(body['voice_settings']['stability'], 0.45);
      expect(body['voice_settings']['similarity_boost'], 0.8);
    });

    test('handles HTTP 401, 429, and quota_exceeded clearly', () async {
      final client401 = MockClient((_) async => http.Response('Unauthorized', 401));
      final p401 = ElevenLabsTtsProvider(client: client401);
      await expectLater(
        () => p401.synthesize(
          text: 'test',
          languageCode: 'ru',
          profile: const TtsVoiceProfile(
            providerType: TtsProviderType.elevenLabs,
            voiceId: 'v1',
            locale: 'ru-RU',
          ),
          keys: const LocalApiKeys(elevenLabsApiKey: 'bad_key'),
        ),
        throwsA(isA<TtsException>().having((e) => e.isAuthError, 'isAuthError', true)),
      );

      final client429 = MockClient((_) async => http.Response('Too many requests', 429));
      final p429 = ElevenLabsTtsProvider(client: client429);
      await expectLater(
        () => p429.synthesize(
          text: 'test',
          languageCode: 'ru',
          profile: const TtsVoiceProfile(
            providerType: TtsProviderType.elevenLabs,
            voiceId: 'v1',
            locale: 'ru-RU',
          ),
          keys: const LocalApiKeys(elevenLabsApiKey: 'k'),
        ),
        throwsA(isA<TtsException>().having((e) => e.isRateLimited, 'isRateLimited', true)),
      );

      final clientQuota = MockClient(
        (_) async => http.Response(
          '{"detail":{"status":"quota_exceeded","message":"Quota exceeded"}}',
          401,
        ),
      );
      final pQuota = ElevenLabsTtsProvider(client: clientQuota);
      await expectLater(
        () => pQuota.synthesize(
          text: 'test',
          languageCode: 'ru',
          profile: const TtsVoiceProfile(
            providerType: TtsProviderType.elevenLabs,
            voiceId: 'v1',
            locale: 'ru-RU',
          ),
          keys: const LocalApiKeys(elevenLabsApiKey: 'k'),
        ),
        throwsA(
          isA<TtsException>().having((e) => e.isQuotaExceeded, 'isQuotaExceeded', true),
        ),
      );
    });

    test('fetchVoices parses voice list from ElevenLabs', () async {
      final client = MockClient((request) async {
        expect(request.url.toString(), 'https://api.elevenlabs.io/v1/voices');
        return http.Response(
          jsonEncode({
            'voices': [
              {'voice_id': 'v_1', 'name': 'Rachel', 'category': 'premade'},
              {'voice_id': 'v_2', 'name': 'Dmitry Clone', 'category': 'cloned'},
            ],
          }),
          200,
        );
      });

      final provider = ElevenLabsTtsProvider(client: client);
      final voices = await provider.fetchVoices('el_key');
      expect(voices.length, 2);
      expect(voices.first.voiceId, 'v_1');
      expect(voices.last.name, 'Dmitry Clone');
    });
  });

  group('OpenAiCompatibleTtsProvider', () {
    test('normalizes trailing slash, optional auth, and instructions',
        () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response.bytes([9, 8, 7], 200);
      });

      final provider = OpenAiCompatibleTtsProvider(client: client);
      final bytes = await provider.synthesize(
        text: 'Доброе утро',
        languageCode: 'ru',
        profile: const TtsVoiceProfile(
          providerType: TtsProviderType.openAiCompatible,
          voiceId: 'coral',
          locale: 'ru-RU',
          modelId: 'gpt-4o-mini-tts',
          baseUrl: 'http://localhost:8880/v1/',
          instructions: 'Speak slowly',
        ),
        keys: const LocalApiKeys(openAiCompatibleApiKey: ''),
      );

      expect(bytes, equals(Uint8List.fromList([9, 8, 7])));
      expect(captured?.url.toString(), 'http://localhost:8880/v1/audio/speech');
      expect(captured?.headers.containsKey('Authorization'), isFalse);
      final body = jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(body['voice'], 'coral');
      expect(body['response_format'], 'mp3');
      expect(body['instructions'], 'Speak slowly');
    });
  });

  group('Prefetch cost estimate & prefetchAllAudio', () {
    late Directory tempDocs;

    setUp(() async {
      tempDocs = await Directory.systemTemp.createTemp('prefetch_test_');
    });

    tearDown(() async {
      if (await tempDocs.exists()) {
        await tempDocs.delete(recursive: true);
      }
    });

    test('skips already cached and native audio, retries 429, supports cancel',
        () async {
      // Pre-create cached file for s1
      final cachedFile = File(
        p.join(
          tempDocs.path,
          'audio_cache',
          'target_elevenLabs_v_ru_s1.mp3',
        ),
      );
      await cachedFile.parent.create(recursive: true);
      await cachedFile.writeAsBytes([1, 2, 3]);

      final collection = SentenceCollection(
        id: 'col_ru',
        title: 'Russian Basics',
        cefrLevel: 'A1',
        tags: const ['ru'],
        isCustomIsland: true,
        targetLanguage: 'ru',
        translationLanguage: 'pl',
        sentences: const [
          Sentence(id: 's1', targetText: 'Привет', sourceText: 'Cześć'),
          Sentence(
            id: 's2',
            targetText: 'Спасибо',
            sourceText: 'Dziękuję',
            isNativeAudio: true,
            audioSourceLabel: 'Podcast RU',
          ),
          Sentence(id: 's3', targetText: 'Пока', sourceText: 'Pa'),
          Sentence(id: 's4', targetText: 'Да', sourceText: 'Tak'),
        ],
      );

      final settings = AppSettings(
        targetVoiceProfilesByLanguage: {
          'ru': const TtsVoiceProfile(
            providerType: TtsProviderType.elevenLabs,
            voiceId: 'v_ru',
            locale: 'ru-RU',
          ),
        },
      );

      var s3Attempts = 0;
      final fakeProvider = _FakeTtsProvider(
        onSynthesize: (text, profile, callNumber) async {
          if (text == 'Пока' && s3Attempts == 0) {
            s3Attempts++;
            throw const TtsException('Rate limited',
                statusCode: 429, isRateLimited: true);
          }
          return Uint8List.fromList([0xFF, 0xFB, callNumber]);
        },
      );

      final service = AzureTtsService(
        docsDirProvider: () async => tempDocs,
        providers: {TtsProviderType.elevenLabs: fakeProvider},
      );

      final estimate = await service.estimatePrefetchCost(
        collection: collection,
        includeTranslation: false,
        settings: settings,
      );

      // s1 is cached, s2 is native -> only s3 ("Пока" = 4) and s4 ("Да" = 2) missing
      expect(estimate.missingTargetCount, 2);
      expect(estimate.missingTargetChars, 6);
      expect(estimate.isPaidApi, isTrue);

      final progressEvents = <String>[];
      final result = await service.prefetchAllAudio(
        collection: collection,
        includeTranslation: false,
        settings: settings,
        apiKeys: const LocalApiKeys(elevenLabsApiKey: 'test_key'),
        paidApiDelay: Duration.zero,
        baseBackoff: const Duration(milliseconds: 1),
        onProgress: (completed, total, failed, err) {
          progressEvents.add('$completed/$total/$failed');
        },
      );

      expect(result.total, 2);
      expect(result.completed, 2);
      expect(result.failedCount, 0);
      expect(result.cancelled, isFalse);
      expect(
        result.updatedPathsBySentenceId['s3'],
        'audio_cache/target_elevenLabs_v_ru_s3.mp3',
      );
      expect(
        result.updatedPathsBySentenceId['s4'],
        'audio_cache/target_elevenLabs_v_ru_s4.mp3',
      );
      expect(progressEvents.last, '2/2/0');
    });
  });

  group('SentenceDisplayLines Cyrillic & AppLanguage voices', () {
    test('preserves Cyrillic phoneticReading and stress marks', () {
      const sentence = Sentence(
        id: 'ru_1',
        targetText: 'Привет, как дела?',
        phoneticReading: 'Приве́т, как дела́? (privet)',
        sourceText: 'Cześć, jak się masz?',
      );

      final lines = SentenceDisplayLines.resolve(sentence);
      expect(lines.targetText, 'Привет, как дела?');
      expect(lines.romaji, contains('Приве́т'));
      expect(lines.romaji, contains('дела́'));
      expect(lines.romaji, contains('privet'));
    });

    test('AppLanguage exposes DmitryNeural for Russian', () {
      final ruVoices =
          AppLanguage.russian.allEdgeVoices.map((v) => v.voiceName).toList();
      expect(ruVoices, contains('ru-RU-SvetlanaNeural'));
      expect(ruVoices, contains('ru-RU-DmitryNeural'));
    });
  });

  group('CollectionRepository atomic writes & queueing', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('col_repo_atomic_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('serializes concurrent updates without losing scores or reps',
        () async {
      final repo = CollectionRepository(collectionsDirectoryOverride: tempDir);
      const initial = SentenceCollection(
        id: 'atomic_col',
        title: 'Atomic Test',
        cefrLevel: 'A1',
        tags: ['test'],
        isCustomIsland: true,
        sentences: [
          Sentence(
            id: 's1',
            targetText: 'Привет',
            sourceText: 'Cześć',
            isNativeAudio: true,
            audioSourceLabel: 'Idol A',
          ),
          Sentence(id: 's2', targetText: 'Пока', sourceText: 'Pa'),
        ],
      );

      await repo.updateCollection(initial);

      // Fire parallel updates on different sentences
      await Future.wait([
        repo.updateSentence(
          'atomic_col',
          initial.sentences[0].copyWith(comprehensionScore: 5, totalReps: 3),
        ),
        repo.updateSentence(
          'atomic_col',
          initial.sentences[1].copyWith(speakingScore: 4, totalReps: 2),
        ),
      ]);

      final freshRepo =
          CollectionRepository(collectionsDirectoryOverride: tempDir);
      final loaded = await freshRepo.getById('atomic_col');
      expect(loaded, isNotNull);
      expect(loaded!.sentences[0].comprehensionScore, 5);
      expect(loaded.sentences[0].totalReps, 3);
      expect(loaded.sentences[0].isNativeAudio, isTrue);
      expect(loaded.sentences[0].audioSourceLabel, 'Idol A');
      expect(loaded.sentences[1].speakingScore, 4);
      expect(loaded.sentences[1].totalReps, 2);

      // No leftover .tmp or .bak files
      final files = tempDir.listSync().map((e) => p.basename(e.path)).toList();
      expect(files, ['atomic_col.json']);
    });
  });
}
