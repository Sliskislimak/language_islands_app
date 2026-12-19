import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/models/oracle_island_models.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';
import 'package:language_islands_app/core/services/azure_tts_service.dart';
import 'package:language_islands_app/core/services/oracle/oracle_island_service.dart';
import 'package:language_islands_app/core/services/tts/tts_provider.dart';
import 'package:language_islands_app/data/repositories/remote_database_repository.dart';
import 'package:path/path.dart' as p;

class _ThrowingTtsProvider implements TtsProvider {
  @override
  Future<Uint8List> synthesize({
    required String text,
    required String languageCode,
    required TtsVoiceProfile profile,
    required LocalApiKeys keys,
  }) async {
    throw StateError('TTS must NEVER be called for isNativeAudio == true!');
  }
}

http.Response _jsonResp(Object data, [int status = 200]) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

void main() {
  const baseUrl = 'https://second-brain-hub.tailbdc6f9.ts.net:8449';
  const token = 'test_oracle_token_xyz';

  group('OracleIslandService — checkConnection & fetchers', () {
    test('checkConnection returns verified health on 200 + 200', () async {
      final client = MockClient((req) async {
        if (req.url.path == '/api/islands/health') {
          return http.Response(
            jsonEncode({
              'status': 'ok',
              'ffmpeg': true,
              'whisper': true,
              'omniroute_configured': true,
            }),
            200,
          );
        }
        if (req.url.path == '/api/islands/ready') {
          expect(req.headers['Authorization'], 'Bearer $token');
          return http.Response('[]', 200);
        }
        return http.Response('Not found', 404);
      });

      final service = OracleIslandService(client: client);
      final health = await service.checkConnection(
        baseUrl: '$baseUrl/',
        authToken: token,
      );

      expect(health.isOk, isTrue);
      expect(health.ffmpeg, isTrue);
      expect(health.whisper, isTrue);
      expect(health.omnirouteConfigured, isTrue);
      expect(health.authVerified, isTrue);
    });

    test('checkConnection throws unauthorized on 401 from /ready', () async {
      final client = MockClient((req) async {
        if (req.url.path == '/api/islands/health') {
          return http.Response(jsonEncode({'status': 'ok'}), 200);
        }
        return http.Response('Unauthorized', 401);
      });

      final service = OracleIslandService(client: client);
      await expectLater(
        () => service.checkConnection(baseUrl: baseUrl, authToken: 'wrong'),
        throwsA(
          isA<OracleApiException>()
              .having((e) => e.type, 'type', OracleApiErrorType.unauthorized),
        ),
      );
    });

    test('checkConnection throws notConfigured when url or token is empty',
        () async {
      final service = OracleIslandService(
        client: MockClient((_) async => http.Response('ok', 200)),
      );
      await expectLater(
        () => service.checkConnection(baseUrl: '', authToken: token),
        throwsA(
          isA<OracleApiException>()
              .having((e) => e.type, 'type', OracleApiErrorType.notConfigured),
        ),
      );
      await expectLater(
        () => service.checkConnection(baseUrl: baseUrl, authToken: '   '),
        throwsA(
          isA<OracleApiException>()
              .having((e) => e.type, 'type', OracleApiErrorType.notConfigured),
        ),
      );
    });

    test('fetchReadyIslands parses both array and object wrapper formats',
        () async {
      final item = {
        'islandId': 'isl_ru_1',
        'title': 'Poranek RU',
        'targetLanguage': 'ru',
        'cefrLevel': 'A2',
        'sentenceCount': 10,
        'totalSizeBytes': 102400,
        'hasWarmupClip': true,
        'sourceType': 'second_brain',
        'createdAt': '2026-12-18T18:00:00Z',
      };

      final listService = OracleIslandService(
        client: MockClient((_) async => http.Response(jsonEncode([item]), 200)),
      );
      final fromList = await listService.fetchReadyIslands(
        baseUrl: baseUrl,
        authToken: token,
      );
      expect(fromList.length, 1);
      expect(fromList.first.isFromSecondBrain, isTrue);
      expect(fromList.first.hasWarmupClip, isTrue);

      final objService = OracleIslandService(
        client: MockClient(
          (_) async => http.Response(jsonEncode({'islands': [item]}), 200),
        ),
      );
      final fromObj = await objService.fetchReadyIslands(
        baseUrl: baseUrl,
        authToken: token,
      );
      expect(fromObj.length, 1);
      expect(fromObj.first.islandId, 'isl_ru_1');
    });

    test('fetchJobStatus handles transitions and failed status', () async {
      final responses = [
        {'jobId': 'j1', 'status': 'transcribing', 'progress': 25},
        {'jobId': 'j1', 'status': 'ready', 'progress': 100, 'islandId': 'isl_1'},
        {'jobId': 'j2', 'status': 'failed', 'progress': 50, 'error': 'STT err'},
      ];
      var idx = 0;
      final service = OracleIslandService(
        client: MockClient(
          (_) async => http.Response(jsonEncode(responses[idx++]), 200),
        ),
      );

      final s1 = await service.fetchJobStatus(
        baseUrl: baseUrl,
        authToken: token,
        jobId: 'j1',
      );
      expect(s1.isTerminal, isFalse);
      expect(s1.progress, 25);

      final s2 = await service.fetchJobStatus(
        baseUrl: baseUrl,
        authToken: token,
        jobId: 'j1',
      );
      expect(s2.isReady, isTrue);
      expect(s2.islandId, 'isl_1');

      final s3 = await service.fetchJobStatus(
        baseUrl: baseUrl,
        authToken: token,
        jobId: 'j2',
      );
      expect(s3.isFailed, isTrue);
      expect(s3.error, 'STT err');
    });
  });

  group('OracleIslandService — downloadIslandOffline', () {
    late Directory tempDocs;

    setUp(() async {
      tempDocs = await Directory.systemTemp.createTemp('oracle_dl_test_');
    });

    tearDown(() async {
      if (await tempDocs.exists()) {
        await tempDocs.delete(recursive: true);
      }
    });

    test(
        'saves collision-free relative paths, warmup clip, and preserves SRS progress',
        () async {
      final client = MockClient((req) async {
        final path = req.url.path;
        if (path == '/api/islands/island_a/manifest') {
          return _jsonResp({
              'id': 'island_a',
              'title': 'Island A',
              'cefrLevel': 'A2',
              'tags': ['ru'],
              'isCustomIsland': true,
              'targetLanguage': 'ru',
              'translationLanguage': 'pl',
              'warmupAudioFilename': 'warmup.mp3',
              'sentences': [
                {
                  'id': 'a_s1',
                  'targetText': 'Привет',
                  'phoneticReading': 'привЕт',
                  'sourceText': 'Cześć',
                  'notes': 'Nowa notatka z serwera',
                  'emojis': ['👋'],
                  'isNativeAudio': true,
                  'audioSourceLabel': 'Podcast A',
                  'nativeAudioFilename': 's_01.mp3',
                },
              ],
            });
        }
        if (path == '/api/islands/island_b/manifest') {
          return _jsonResp({
              'id': 'island_b',
              'title': 'Island B',
              'cefrLevel': 'B1',
              'tags': ['pl'],
              'isCustomIsland': true,
              'targetLanguage': 'pl',
              'translationLanguage': 'pl',
              'sentences': [
                {
                  'id': 'b_s1',
                  'targetText': 'Dzień dobry',
                  'sourceText': 'Powitanie',
                  'isNativeAudio': true,
                  'audioSourceLabel': 'Podcast B',
                  'nativeAudioFilename': 's_01.mp3',
                },
              ],
            });
        }
        if (path == '/api/islands/island_a/audio/s_01.mp3') {
          return http.Response.bytes([1, 1, 1, 1], 200);
        }
        if (path == '/api/islands/island_a/audio/warmup.mp3') {
          return http.Response.bytes([9, 9, 9, 9], 200);
        }
        if (path == '/api/islands/island_b/audio/s_01.mp3') {
          return http.Response.bytes([2, 2, 2, 2], 200);
        }
        return http.Response('Not found', 404);
      });

      final service = OracleIslandService(
        client: client,
        docsDirProvider: () async => tempDocs,
      );

      // Existing collection with user progress + notes
      const existingA = SentenceCollection(
        id: 'island_a',
        title: 'Island A',
        cefrLevel: 'A2',
        tags: ['ru'],
        isCustomIsland: true,
        sentences: [
          Sentence(
            id: 'a_s1',
            targetText: 'Привет',
            sourceText: 'Cześć',
            comprehensionScore: 5,
            speakingScore: 4,
            totalReps: 11,
            notes: 'Moja własna notatka',
          ),
        ],
      );

      final colA = await service.downloadIslandOffline(
        baseUrl: baseUrl,
        authToken: token,
        islandId: 'island_a',
        existingCollection: existingA,
      );
      final colB = await service.downloadIslandOffline(
        baseUrl: baseUrl,
        authToken: token,
        islandId: 'island_b',
      );

      // Verify relative paths & collision isolation for identical `s_01.mp3`
      expect(
        colA.sentences.first.targetAudioPath,
        'audio_cache/native_island_a_s_01.mp3',
      );
      expect(
        colB.sentences.first.targetAudioPath,
        'audio_cache/native_island_b_s_01.mp3',
      );
      expect(colA.warmupAudioPath, 'accent_clips/warmup_island_a_warmup.mp3');

      final bytesA = await File(
        p.join(tempDocs.path, 'audio_cache', 'native_island_a_s_01.mp3'),
      ).readAsBytes();
      final bytesB = await File(
        p.join(tempDocs.path, 'audio_cache', 'native_island_b_s_01.mp3'),
      ).readAsBytes();
      expect(bytesA, [1, 1, 1, 1]);
      expect(bytesB, [2, 2, 2, 2]);

      // Verify SRS progress and user notes were preserved
      expect(colA.sentences.first.comprehensionScore, 5);
      expect(colA.sentences.first.speakingScore, 4);
      expect(colA.sentences.first.totalReps, 11);
      expect(colA.sentences.first.notes, 'Moja własna notatka');
      expect(colA.sentences.first.isNativeAudio, isTrue);
      expect(colA.sentences.first.audioSourceLabel, 'Podcast A');
    });

    test('blocks path traversal and cleans .tmp on cancellation', () async {
      expect(
        () => OracleIslandService.sanitizeSegment('../etc/passwd', label: 'f'),
        throwsA(isA<OracleApiException>()),
      );
      expect(
        () => OracleIslandService.sanitizeSegment('sub/file.mp3', label: 'f'),
        throwsA(isA<OracleApiException>()),
      );

      var cancelNow = false;
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/manifest')) {
          return _jsonResp({
            'id': 'isl_cancel',
            'title': 'Cancel Test',
            'cefrLevel': 'A1',
            'tags': [],
            'targetLanguage': 'ru',
            'translationLanguage': 'pl',
            'sentences': [
              {
                'id': 'c1',
                'targetText': 'Да',
                'sourceText': 'Tak',
                'nativeAudioFilename': 's_01.mp3',
              },
            ],
          });
        }
        // Trigger cancel right during audio transfer
        cancelNow = true;
        return http.Response.bytes([7, 7, 7], 200);
      });

      final service = OracleIslandService(
        client: client,
        docsDirProvider: () async => tempDocs,
      );

      await expectLater(
        () => service.downloadIslandOffline(
          baseUrl: baseUrl,
          authToken: token,
          islandId: 'isl_cancel',
          isCancelled: () => cancelNow,
        ),
        throwsA(
          isA<OracleApiException>()
              .having((e) => e.isCancelled, 'isCancelled', true),
        ),
      );

      final cacheDir = Directory(p.join(tempDocs.path, 'audio_cache'));
      if (await cacheDir.exists()) {
        final leftovers = cacheDir
            .listSync()
            .where((e) => e.path.endsWith('.tmp'))
            .toList();
        expect(leftovers, isEmpty);
      }
    });
  });

  group('Regressions — isNativeAudio never calls TTS or Base64 Gist push', () {
    late Directory tempDocs;

    setUp(() async {
      tempDocs = await Directory.systemTemp.createTemp('native_reg_test_');
    });

    tearDown(() async {
      if (await tempDocs.exists()) {
        await tempDocs.delete(recursive: true);
      }
    });

    test('isNativeAudio resolves locally without invoking TTS or Gist Base64',
        () async {
      final nativeFile = File(
        p.join(tempDocs.path, 'audio_cache', 'native_isl_1_s_01.mp3'),
      );
      await nativeFile.parent.create(recursive: true);
      await nativeFile.writeAsBytes([0x49, 0x44, 0x33, 0x01]);

      const nativeSentence = Sentence(
        id: 's_native_1',
        targetText: 'Привет',
        sourceText: 'Cześć',
        targetAudioPath: 'audio_cache/native_isl_1_s_01.mp3',
        isNativeAudio: true,
        audioSourceLabel: 'Podcast RU',
      );

      // 1. TTS service returns existing native file even when ElevenLabs profile is active
      final tts = AzureTtsService(
        docsDirProvider: () async => tempDocs,
        providers: {
          TtsProviderType.elevenLabs: _ThrowingTtsProvider(),
          TtsProviderType.edgeFree: _ThrowingTtsProvider(),
        },
      );
      final resolved = await tts.ensureTargetAudio(
        nativeSentence,
        targetLanguageCode: 'ru',
        voiceProfile: const TtsVoiceProfile(
          providerType: TtsProviderType.elevenLabs,
          voiceId: 'v_new',
          locale: 'ru-RU',
        ),
        apiKeys: const LocalApiKeys(elevenLabsApiKey: 'key'),
      );
      expect(resolved, nativeFile.path);

      // 2. RemoteDatabaseRepository NEVER encodes native audio to Base64
      final remoteRepo = RemoteDatabaseRepository(
        documentsDirectoryProvider: () async => tempDocs,
      );
      const col = SentenceCollection(
        id: 'isl_1',
        title: 'Native Island',
        cefrLevel: 'A2',
        tags: ['ru'],
        isCustomIsland: true,
        sentences: [nativeSentence],
      );
      final prepared = await remoteRepo.prepareCollectionsForPush([col]);
      expect(prepared.first.sentences.first.targetAudioBase64, isNull);
    });
  });
}
