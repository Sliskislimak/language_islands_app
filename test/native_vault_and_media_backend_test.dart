import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/media_backend_models.dart';
import 'package:language_islands_app/core/models/native_vault_models.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/services/entitlements/feature_access_policy.dart';
import 'package:language_islands_app/core/services/media/offline_noop_media_backend.dart';
import 'package:language_islands_app/core/services/media/self_hosted_media_backend.dart';
import 'package:language_islands_app/core/services/oracle/oracle_island_service.dart';
import 'package:language_islands_app/data/repositories/native_vault_repository.dart';
import 'package:language_islands_app/data/repositories/remote_database_repository.dart';
import 'package:path/path.dart' as p;

VaultSentenceItem _buildVaultItem({
  required String vaultId,
  String transcriptId = 'tr_01',
  String languageCode = 'ru',
  String cefrLevel = 'A1',
  int startMs = 1000,
  int endMs = 3500,
  String targetText = 'Привет, как дела?',
  String sourceText = 'Cześć, jak się masz?',
  VaultItemStatus status = VaultItemStatus.vaulted,
  String? activatedCollectionId,
}) {
  return VaultSentenceItem(
    vaultId: vaultId,
    transcriptId: transcriptId,
    languageCode: languageCode,
    cefrLevel: cefrLevel,
    startMs: startMs,
    endMs: endMs,
    targetText: targetText,
    sourceText: sourceText,
    status: status,
    activatedCollectionId: activatedCollectionId,
    createdAtUtc: DateTime.utc(2026, 4, 1, 12, 0),
  );
}

void main() {
  group('NativeVaultRepository', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('native_vault_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('atomic write creates .bak and recovers automatically from corrupted primary file',
        () async {
      final repo = NativeVaultRepository(docsDirProvider: () async => tempDir);

      // Write #1 creates native_vault.json
      await repo.upsertSentences([
        _buildVaultItem(vaultId: 'v_1', targetText: 'Первое предложение'),
      ]);

      final vaultFile =
          File(p.join(tempDir.path, 'accent', 'native_vault.json'));
      final bakFile = File('${vaultFile.path}.bak');
      expect(await vaultFile.exists(), isTrue);

      // Write #2 rotates previous valid file to .bak and renames .tmp -> primary
      await repo.upsertSentences([
        _buildVaultItem(vaultId: 'v_2', targetText: 'Второе предложение'),
      ]);

      expect(await vaultFile.exists(), isTrue);
      expect(await bakFile.exists(), isTrue);
      expect(await File('${vaultFile.path}.tmp').exists(), isFalse);

      // Corrupt the primary file intentionally
      await vaultFile.writeAsString('{corrupted-json-payload', flush: true);

      // Fresh repository instance without in-memory cache should recover from .bak
      final freshRepo =
          NativeVaultRepository(docsDirProvider: () async => tempDir);
      final recovered = await freshRepo.loadVault();
      expect(recovered.sentences.length, 1);
      expect(recovered.sentences.first.vaultId, 'v_1');
      expect(recovered.sentences.first.targetText, 'Первое предложение');
    });

    test('concurrent writes via _enqueue preserve all items without race loss',
        () async {
      final repo = NativeVaultRepository(docsDirProvider: () async => tempDir);

      await Future.wait(
        List.generate(
          20,
          (i) => repo.upsertSentences([
            _buildVaultItem(
              vaultId: 'concurrent_$i',
              cefrLevel: i.isEven ? 'A1' : 'A2',
              targetText: 'Zdanie $i',
            ),
          ]),
        ),
      );

      final freshRepo =
          NativeVaultRepository(docsDirProvider: () async => tempDir);
      final loaded = await freshRepo.loadVault();
      expect(loaded.sentences.length, 20);
      expect(
        loaded.sentences.map((s) => s.vaultId).toSet().length,
        20,
      );
    });

    test(
        'deduplicates by vaultId and preserves activated status & collectionId on re-import',
        () async {
      final repo = NativeVaultRepository(docsDirProvider: () async => tempDir);

      await repo.upsertSentences([
        _buildVaultItem(vaultId: 'v_act', targetText: 'Старый текст'),
      ]);
      await repo.markActivated(['v_act'], 'col_native_ru_a1');

      // Re-import the same vaultId with updated text and status=vaulted
      await repo.upsertSentences([
        _buildVaultItem(
          vaultId: 'v_act',
          targetText: 'Обновлённый текст',
          status: VaultItemStatus.vaulted,
        ),
      ]);

      final items = await repo.getSentences(languageCode: 'ru');
      expect(items.length, 1);
      expect(items.first.targetText, 'Обновлённый текст');
      expect(items.first.status, VaultItemStatus.activated);
      expect(items.first.activatedCollectionId, 'col_native_ru_a1');

      // Accent loops deduplication by loopId
      await repo.upsertAccentLoops([
        VaultAccentLoop(
          loopId: 'loop_1',
          transcriptId: 'tr_01',
          languageCode: 'RU',
          title: 'Intonacja 1',
          startMs: 500,
          endMs: 2500,
          targetText: 'Ну давай',
          sourceText: 'No dawaj',
          createdAtUtc: DateTime.utc(2026, 4, 1),
        ),
      ]);
      await repo.upsertAccentLoops([
        VaultAccentLoop(
          loopId: 'loop_1',
          transcriptId: 'tr_01',
          languageCode: 'ru',
          title: 'Intonacja 1 (updated)',
          startMs: 500,
          endMs: 2600,
          targetText: 'Ну давай!',
          sourceText: 'No dawaj!',
          createdAtUtc: DateTime.utc(2026, 4, 2),
        ),
      ]);
      final vault = await repo.loadVault();
      expect(vault.accentLoops.length, 1);
      expect(vault.accentLoops.first.title, 'Intonacja 1 (updated)');
      expect(vault.accentLoops.first.languageCode, 'ru');
    });

    test(
        'enforces strict isolation per languageCode and cefrLevel, countByCefrLevel, archive, and deleteByTranscriptId',
        () async {
      final repo = NativeVaultRepository(docsDirProvider: () async => tempDir);

      await repo.upsertSentences([
        _buildVaultItem(
          vaultId: 'ru_a1_1',
          transcriptId: 'tr_ru_1',
          languageCode: 'RU',
          cefrLevel: 'a1',
        ),
        _buildVaultItem(
          vaultId: 'ru_a2_1',
          transcriptId: 'tr_ru_1',
          languageCode: 'ru',
          cefrLevel: 'A2',
        ),
        _buildVaultItem(
          vaultId: 'ru_b1_1',
          transcriptId: 'tr_ru_2',
          languageCode: 'ru',
          cefrLevel: 'B1',
        ),
        _buildVaultItem(
          vaultId: 'ru_b2_1',
          transcriptId: 'tr_ru_2',
          languageCode: 'ru',
          cefrLevel: 'B2',
        ),
        _buildVaultItem(
          vaultId: 'ja_a1_1',
          transcriptId: 'tr_ja_1',
          languageCode: 'ja',
          cefrLevel: 'A1',
          targetText: 'おはようございます',
        ),
      ]);

      await repo.upsertAccentLoops([
        VaultAccentLoop(
          loopId: 'loop_ru_1',
          transcriptId: 'tr_ru_1',
          languageCode: 'ru',
          title: 'Loop RU',
          startMs: 100,
          endMs: 1200,
          targetText: 'Хорошо',
          sourceText: 'Dobrze',
          createdAtUtc: DateTime.utc(2026, 4, 1),
        ),
      ]);

      final ruOnly = await repo.getSentences(languageCode: 'ru');
      final jaOnly = await repo.getSentences(languageCode: 'ja');
      expect(ruOnly.length, 4);
      expect(jaOnly.length, 1);
      expect(jaOnly.first.vaultId, 'ja_a1_1');

      final ruB1 = await repo.getSentences(languageCode: 'ru', cefrLevel: 'b1');
      expect(ruB1.map((s) => s.vaultId).toList(), ['ru_b1_1']);

      final countsBefore = await repo.countByCefrLevel('ru');
      expect(countsBefore, {'A1': 1, 'A2': 1, 'B1': 1, 'B2': 1});

      // Mark A1 activated and B2 archived
      await repo.markActivated(['ru_a1_1'], 'col_ru_a1');
      await repo.archiveSentences(['ru_b2_1']);

      final vaultedCounts =
          await repo.countByCefrLevel('ru', status: VaultItemStatus.vaulted);
      expect(vaultedCounts, {'A2': 1, 'B1': 1});

      final activatedCounts =
          await repo.countByCefrLevel('ru', status: VaultItemStatus.activated);
      expect(activatedCounts, {'A1': 1});

      final archivedItems = await repo.getSentences(
        languageCode: 'ru',
        status: VaultItemStatus.archived,
      );
      expect(archivedItems.map((s) => s.vaultId).toList(), ['ru_b2_1']);

      // Delete everything from tr_ru_1 (sentences + accentLoops)
      await repo.deleteByTranscriptId('tr_ru_1');
      final afterDelete = await repo.loadVault();
      expect(
        afterDelete.sentences.map((s) => s.vaultId).toSet(),
        {'ru_b1_1', 'ru_b2_1', 'ja_a1_1'},
      );
      expect(afterDelete.accentLoops, isEmpty);
    });
  });

  group('FeatureAccessPolicy (LocalFeatureFlagEntitlements) & AppSettings', () {
    test('offlineOnly disables all cloud features while keeping Native Vault available',
        () {
      const settings = AppSettings(
        backendMode: BackendMode.offlineOnly,
        enableOracleSync: true,
        enableAiCoach: true,
        oracleServerUrl: 'https://media.example.com',
      );
      const policy = LocalFeatureFlagEntitlements(
        settings: settings,
        hasSelfHostedAuthToken: true,
      );

      expect(policy.activeBackendMode, BackendMode.offlineOnly);
      expect(policy.offlineNativeVaultAccess.isAllowed, isTrue);
      expect(policy.cloudTranscriptionAccess.status,
          FeatureAccessStatus.disabledByFlag);
      expect(policy.cloudAudioSlicingAccess.status,
          FeatureAccessStatus.disabledByFlag);
      expect(policy.cloudIslandsSyncAccess.status,
          FeatureAccessStatus.disabledByFlag);
      expect(policy.cloudAiCoachAccess.status,
          FeatureAccessStatus.disabledByFlag);
    });

    test('selfHosted requires URL and token, and unlocks when configured', () {
      const unconfigured = LocalFeatureFlagEntitlements(
        settings: AppSettings(
          backendMode: BackendMode.selfHosted,
          enableOracleSync: true,
          enableAiCoach: true,
          oracleServerUrl: '',
        ),
        hasSelfHostedAuthToken: false,
      );

      expect(unconfigured.offlineNativeVaultAccess.isAllowed, isTrue);
      expect(unconfigured.cloudTranscriptionAccess.status,
          FeatureAccessStatus.requiresSelfHostedConfig);
      expect(unconfigured.cloudAudioSlicingAccess.status,
          FeatureAccessStatus.requiresSelfHostedConfig);
      expect(unconfigured.cloudIslandsSyncAccess.status,
          FeatureAccessStatus.requiresSelfHostedConfig);
      expect(unconfigured.cloudAiCoachAccess.status,
          FeatureAccessStatus.requiresSelfHostedConfig);

      const configured = LocalFeatureFlagEntitlements(
        settings: AppSettings(
          backendMode: BackendMode.selfHosted,
          enableOracleSync: true,
          enableAiCoach: true,
          oracleServerUrl: 'https://media.example.com',
        ),
        hasSelfHostedAuthToken: true,
      );

      expect(configured.cloudTranscriptionAccess.isAllowed, isTrue);
      expect(configured.cloudAudioSlicingAccess.isAllowed, isTrue);
      expect(configured.cloudIslandsSyncAccess.isAllowed, isTrue);
      expect(configured.cloudAiCoachAccess.isAllowed, isTrue);
    });

    test('managedCloudPro requires Pro plan until subscription is active', () {
      const settings = AppSettings(
        backendMode: BackendMode.managedCloudPro,
        enableOracleSync: true,
        enableAiCoach: true,
      );

      const freeUser = LocalFeatureFlagEntitlements(
        settings: settings,
        hasSelfHostedAuthToken: false,
        hasActiveProSubscription: false,
      );
      expect(freeUser.offlineNativeVaultAccess.isAllowed, isTrue);
      expect(freeUser.cloudTranscriptionAccess.status,
          FeatureAccessStatus.requiresProPlan);
      expect(freeUser.cloudAudioSlicingAccess.status,
          FeatureAccessStatus.requiresProPlan);
      expect(freeUser.cloudIslandsSyncAccess.status,
          FeatureAccessStatus.requiresProPlan);
      expect(freeUser.cloudAiCoachAccess.status,
          FeatureAccessStatus.requiresProPlan);

      const proUser = LocalFeatureFlagEntitlements(
        settings: settings,
        hasSelfHostedAuthToken: false,
        hasActiveProSubscription: true,
      );
      expect(proUser.cloudTranscriptionAccess.isAllowed, isTrue);
      expect(proUser.cloudAudioSlicingAccess.isAllowed, isTrue);
      expect(proUser.cloudIslandsSyncAccess.isAllowed, isTrue);
      expect(proUser.cloudAiCoachAccess.isAllowed, isTrue);
    });

    test('AppSettings preserves backward compatibility when backendMode is absent',
        () {
      final legacyEnabled = AppSettings.fromMap({
        'enableOracleSync': true,
        'oracleServerUrl': 'https://legacy.example.com',
      });
      expect(legacyEnabled.backendMode, isNull);
      expect(legacyEnabled.effectiveBackendMode, BackendMode.selfHosted);

      final legacyDisabled = AppSettings.fromMap({
        'enableOracleSync': false,
      });
      expect(legacyDisabled.backendMode, isNull);
      expect(legacyDisabled.effectiveBackendMode, BackendMode.offlineOnly);

      final explicit = const AppSettings(
        backendMode: BackendMode.managedCloudPro,
      );
      final roundTrip = AppSettings.fromJsonString(explicit.toJsonString());
      expect(roundTrip.backendMode, BackendMode.managedCloudPro);
      expect(roundTrip.effectiveBackendMode, BackendMode.managedCloudPro);
    });
  });

  group('MediaProcessingBackend (SelfHostedMediaBackend & OfflineNoopMediaBackend)',
      () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('media_backend_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('checkCapabilities parses modern capabilities array and legacy health',
        () async {
      final modernClient = MockClient((request) async {
        if (request.url.path == '/api/islands/health') {
          return http.Response(
            jsonEncode({
              'status': 'ok',
              'ffmpeg': true,
              'whisper': true,
              'omniroute_configured': true,
              'max_upload_mb': 150,
              'capabilities': ['islands', 'transcripts', 'slice', 'coach'],
            }),
            200,
          );
        }
        if (request.url.path == '/api/islands/ready') {
          expect(request.headers['Authorization'], 'Bearer secret_tok_123');
          return http.Response('[]', 200);
        }
        return http.Response('not found', 404);
      });

      final modernBackend = SelfHostedMediaBackend(
        baseUrl: 'https://media.example.com///',
        authToken: 'secret_tok_123',
        client: modernClient,
        islandService: OracleIslandService(client: modernClient),
      );
      final modernCaps = await modernBackend.checkCapabilities();
      expect(modernCaps.isOk, isTrue);
      expect(modernCaps.authVerified, isTrue);
      expect(modernCaps.supportsIslands, isTrue);
      expect(modernCaps.supportsTranscripts, isTrue);
      expect(modernCaps.supportsSlice, isTrue);
      expect(modernCaps.supportsCoach, isTrue);
      expect(modernCaps.maxUploadMb, 150);
      expect(modernCaps.ffmpegAvailable, isTrue);
      expect(modernCaps.whisperAvailable, isTrue);
      expect(modernCaps.omnirouteConfigured, isTrue);
      expect(
        modernCaps.rawCapabilities,
        {'islands', 'transcripts', 'slice', 'coach'},
      );

      // Legacy server without "capabilities" array
      final legacyClient = MockClient((request) async {
        if (request.url.path == '/api/islands/health') {
          return http.Response(
            jsonEncode({
              'status': 'ok',
              'ffmpeg': true,
              'whisper': false,
              'omniroute_configured': false,
              'coach_enabled': true,
            }),
            200,
          );
        }
        if (request.url.path == '/api/islands/ready') {
          return http.Response('[]', 200);
        }
        return http.Response('not found', 404);
      });

      final legacyBackend = SelfHostedMediaBackend(
        baseUrl: 'https://legacy.example.com',
        authToken: 'secret_tok_123',
        client: legacyClient,
        islandService: OracleIslandService(client: legacyClient),
      );
      final legacyCaps = await legacyBackend.checkCapabilities();
      expect(legacyCaps.authVerified, isTrue);
      expect(legacyCaps.supportsIslands, isTrue);
      expect(legacyCaps.supportsTranscripts, isFalse);
      expect(legacyCaps.supportsSlice, isFalse);
      expect(legacyCaps.supportsCoach, isTrue);
      expect(legacyCaps.rawCapabilities, isEmpty);
    });

    test('maps 401 to unauthorized without leaking auth token and 404 to unsupportedCapability',
        () async {
      const secretToken = 'SUPER_SECRET_BEARER_TOKEN_999';

      final unauthorizedClient = MockClient((request) async {
        if (request.url.path == '/api/islands/health') {
          return http.Response(jsonEncode({'status': 'ok'}), 200);
        }
        return http.Response(
          jsonEncode({'detail': 'Invalid token $secretToken'}),
          401,
        );
      });

      final unauthBackend = SelfHostedMediaBackend(
        baseUrl: 'https://media.example.com',
        authToken: secretToken,
        client: unauthorizedClient,
        islandService: OracleIslandService(client: unauthorizedClient),
      );

      await expectLater(
        () => unauthBackend.checkCapabilities(),
        throwsA(
          isA<MediaBackendException>()
              .having((e) => e.type, 'type', MediaBackendErrorType.unauthorized)
              .having((e) => e.message, 'message', isNot(contains(secretToken))),
        ),
      );

      final notFoundClient = MockClient((request) async {
        return http.Response(jsonEncode({'detail': 'Not Found'}), 404);
      });

      final notFoundBackend = SelfHostedMediaBackend(
        baseUrl: 'https://media.example.com',
        authToken: secretToken,
        client: notFoundClient,
        islandService: OracleIslandService(client: notFoundClient),
      );

      await expectLater(
        () => notFoundBackend.listTranscripts(),
        throwsA(
          isA<MediaBackendException>().having(
            (e) => e.type,
            'type',
            MediaBackendErrorType.unsupportedCapability,
          ),
        ),
      );
    });

    test('executes full mocked /api/transcripts/* lifecycle including multipart upload and slice payload verification',
        () async {
      Map<String, dynamic>? capturedUrlJobBody;
      String? capturedMultipartContentType;
      Map<String, dynamic>? capturedSliceBody;
      var deleteCalled = false;

      final mockClient = MockClient((request) async {
        final path = request.url.path;

        if (request.method == 'POST' && path == '/api/transcripts/jobs') {
          final contentType = request.headers['content-type'] ??
              request.headers['Content-Type'] ??
              '';
          if (contentType.contains('multipart/form-data')) {
            capturedMultipartContentType = contentType;
            return http.Response(jsonEncode({'jobId': 'job_file_2'}), 202);
          }
          capturedUrlJobBody =
              jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'jobId': 'job_url_1'}), 202);
        }

        if (request.method == 'GET' && path == '/api/transcripts/jobs/job_url_1') {
          return http.Response(
            jsonEncode({
              'jobId': 'job_url_1',
              'status': 'ready',
              'progress': 100,
              'transcriptId': 'tr_ru_42',
            }),
            200,
          );
        }

        if (request.method == 'GET' && path == '/api/transcripts') {
          return http.Response(
            jsonEncode({
              'transcripts': [
                {
                  'transcriptId': 'tr_ru_42',
                  'title': 'Podcast Ep 1',
                  'language': 'ru',
                  'durationMs': 185000,
                  'segmentCount': 2,
                  'createdAt': '2026-04-01T10:00:00Z',
                  'expiresAt': '2026-04-08T10:00:00Z',
                },
              ],
            }),
            200,
          );
        }

        if (request.method == 'GET' && path == '/api/transcripts/tr_ru_42') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'transcriptId': 'tr_ru_42',
                'title': 'Podcast Ep 1',
                'language': 'ru',
                'durationMs': 185000,
                'segments': [
                  {
                    'index': 0,
                    'startMs': 1000,
                    'endMs': 3500,
                    'text': 'Привет всем!',
                  },
                  {
                    'index': 1,
                    'startMs': 3600,
                    'endMs': 6100,
                    'text': 'Сегодня говорим о кофе.',
                  },
                ],
              }),
            ),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        if (request.method == 'POST' &&
            path == '/api/transcripts/tr_ru_42/slice') {
          capturedSliceBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'islandId': 'isl_ru_a1_01',
              'readyUrl': '/api/islands/isl_ru_a1_01/manifest',
            }),
            201,
          );
        }

        if (request.method == 'DELETE' && path == '/api/transcripts/tr_ru_42') {
          deleteCalled = true;
          return http.Response('', 204);
        }

        return http.Response('Unhandled ${request.method} $path', 500);
      });

      final backend = SelfHostedMediaBackend(
        baseUrl: 'https://media.example.com/',
        authToken: 'tok_abc',
        client: mockClient,
        islandService: OracleIslandService(client: mockClient),
      );

      // 1. URL job
      final urlJobId = await backend.submitTranscriptUrlJob(
        audioUrl: 'https://cdn.example.com/ep1.mp3',
        language: 'RU',
        title: 'Podcast Ep 1',
      );
      expect(urlJobId, 'job_url_1');
      expect(capturedUrlJobBody?['audioUrl'], 'https://cdn.example.com/ep1.mp3');
      expect(capturedUrlJobBody?['language'], 'ru');
      expect(capturedUrlJobBody?['title'], 'Podcast Ep 1');

      // 2. Local file multipart job
      final sampleAudio = File(p.join(tempDir.path, 'sample.mp3'));
      await sampleAudio.writeAsBytes(const [1, 2, 3, 4], flush: true);
      final fileJobId = await backend.submitTranscriptLocalFileJob(
        filePath: sampleAudio.path,
        language: 'ru',
        title: 'Local Podcast',
      );
      expect(fileJobId, 'job_file_2');
      expect(capturedMultipartContentType, contains('multipart/form-data'));

      // 3. Job status
      final jobStatus = await backend.fetchTranscriptJobStatus('job_url_1');
      expect(jobStatus.isReady, isTrue);
      expect(jobStatus.isTerminal, isTrue);
      expect(jobStatus.isFailed, isFalse);
      expect(jobStatus.transcriptId, 'tr_ru_42');

      // 4. List transcripts
      final list = await backend.listTranscripts();
      expect(list.length, 1);
      expect(list.first.transcriptId, 'tr_ru_42');
      expect(list.first.segmentCount, 2);

      // 5. Fetch transcript
      final transcript = await backend.fetchTranscript('tr_ru_42');
      expect(transcript.segments.length, 2);
      expect(transcript.segments.first.durationMs, 2500);

      // 6. Request slice with warmupRangeMs
      final sliceResult = await backend.requestSlice(
        'tr_ru_42',
        const TranscriptSliceRequest(
          islandTitle: 'Podcast A1',
          targetLanguage: 'RU',
          translationLanguage: 'PL',
          cefrLevel: 'a1',
          audioSourceLabel: 'Podcast Ep 1',
          paddingStartMs: 120,
          paddingEndMs: 150,
          extractWarmupClip: true,
          warmupStartMs: 5000,
          warmupEndMs: 20000,
          items: [
            TranscriptSliceItemRequest(
              vaultId: 'v_1',
              startMs: 1000,
              endMs: 3500,
              targetText: 'Привет всем!',
              sourceText: 'Cześć wszystkim!',
              emojis: ['👋'],
            ),
          ],
        ),
      );

      expect(sliceResult.islandId, 'isl_ru_a1_01');
      expect(sliceResult.readyUrl, '/api/islands/isl_ru_a1_01/manifest');
      expect(capturedSliceBody?['paddingStartMs'], 120);
      expect(capturedSliceBody?['paddingEndMs'], 150);
      expect(capturedSliceBody?['warmupRangeMs'], {
        'startMs': 5000,
        'endMs': 20000,
      });
      expect((capturedSliceBody?['items'] as List).length, 1);

      // Also verify warmupRangeMs is omitted when start/end not both set
      const noWarmupReq = TranscriptSliceRequest(
        islandTitle: 'No Warmup',
        targetLanguage: 'ru',
        translationLanguage: 'pl',
        cefrLevel: 'A1',
        warmupStartMs: 5000,
        items: [],
      );
      expect(noWarmupReq.toMap().containsKey('warmupRangeMs'), isFalse);

      // 7. Delete transcript
      await backend.deleteTranscript('tr_ru_42');
      expect(deleteCalled, isTrue);
    });

    test('OfflineNoopMediaBackend returns offline capabilities and rejects remote calls cleanly',
        () async {
      const offline = OfflineNoopMediaBackend();
      expect(offline.backendId, 'offline_noop');

      final caps = await offline.checkCapabilities();
      expect(caps.authVerified, isFalse);
      expect(caps.supportsIslands, isFalse);
      expect(caps.supportsTranscripts, isFalse);
      expect(caps.supportsSlice, isFalse);
      expect(caps.supportsCoach, isFalse);

      await expectLater(
        () => offline.listTranscripts(),
        throwsA(
          isA<MediaBackendException>().having(
            (e) => e.type,
            'type',
            MediaBackendErrorType.offlineMode,
          ),
        ),
      );
      await expectLater(
        () => offline.listReadyIslands(),
        throwsA(
          isA<MediaBackendException>().having(
            (e) => e.type,
            'type',
            MediaBackendErrorType.offlineMode,
          ),
        ),
      );
    });
  });

  group('GitHub Gist Sync Isolation', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('gist_isolation_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('native_vault.json is never included in Gist push payload or modified during sync',
        () async {
      final vaultRepo =
          NativeVaultRepository(docsDirProvider: () async => tempDir);
      await vaultRepo.upsertSentences([
        _buildVaultItem(
          vaultId: 'secret_vault_item_1',
          targetText: 'PRIVATE_VAULT_ONLY_SENTENCE',
          sourceText: 'Prywatne zdanie ze skarbca',
        ),
      ]);

      final vaultFile =
          File(p.join(tempDir.path, 'accent', 'native_vault.json'));
      final originalVaultContent = await vaultFile.readAsString();

      Map<String, dynamic>? capturedGistPayload;
      final mockClient = MockClient((request) async {
        if (request.method == 'PATCH' &&
            request.url.toString() ==
                'https://api.github.com/gists/abc1234567890') {
          capturedGistPayload =
              jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response('{}', 200);
        }
        return http.Response('unexpected', 500);
      });

      final remoteRepo = RemoteDatabaseRepository(
        client: mockClient,
        documentsDirectoryProvider: () async => tempDir,
      );

      final result = await remoteRepo.pushCollectionsToRemote(
        collections: [
          SentenceCollection(
            id: 'col_public_1',
            title: 'Public Island',
            cefrLevel: 'A1',
            tags: const ['test'],
            isCustomIsland: true,
            targetLanguage: 'ru',
            translationLanguage: 'pl',
            sentences: const [
              Sentence(
                id: 's_1',
                targetText: 'Доброе утро',
                sourceText: 'Dzień dobry',
              ),
            ],
          ),
        ],
        overrideUrl: 'https://gist.github.com/user/abc1234567890',
        overrideApiKey: 'ghp_test_token',
      );

      expect(result.success, isTrue);
      expect(capturedGistPayload, isNotNull);

      final filesMap =
          capturedGistPayload!['files'] as Map<String, dynamic>;
      expect(filesMap.keys.toList(), ['sentences.json']);
      expect(filesMap.containsKey('native_vault.json'), isFalse);

      final serializedPayload = jsonEncode(capturedGistPayload);
      expect(serializedPayload, isNot(contains('native_vault')));
      expect(serializedPayload, isNot(contains('secret_vault_item_1')));
      expect(serializedPayload, isNot(contains('PRIVATE_VAULT_ONLY_SENTENCE')));

      // Verify local native_vault.json remained intact
      expect(await vaultFile.readAsString(), originalVaultContent);
    });
  });
}
