import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:language_islands_app/core/models/accent_idol.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/media_backend_models.dart';
import 'package:language_islands_app/core/models/native_vault_models.dart';
import 'package:language_islands_app/core/models/oracle_island_models.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/accent/native_vault_importer.dart';
import 'package:language_islands_app/core/services/accent/transcript_prompt_builder.dart';
import 'package:language_islands_app/core/services/entitlements/feature_access_policy.dart';
import 'package:language_islands_app/core/services/media/media_processing_backend.dart';
import 'package:language_islands_app/core/services/media/offline_noop_media_backend.dart';
import 'package:language_islands_app/data/repositories/native_vault_repository.dart';
import 'package:language_islands_app/features/accent_lab/presentation/screens/accent_lab_screen.dart';
import 'package:language_islands_app/features/accent_lab/presentation/widgets/native_vault_tab.dart';
import 'package:language_islands_app/features/accent_lab/providers/accent_idols_controller.dart';
import 'package:language_islands_app/features/accent_lab/providers/native_vault_controller.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';

class _FakeMediaBackend implements MediaProcessingBackend {
  _FakeMediaBackend({
    this.transcripts = const [],
  });

  final List<RemoteTranscriptSummary> transcripts;

  TranscriptSliceRequest? lastSliceRequest;
  String? lastSliceTranscriptId;
  int downloadCalls = 0;

  @override
  String get backendId => 'fake_media_backend';

  @override
  Future<MediaBackendCapabilities> checkCapabilities() async {
    return const MediaBackendCapabilities(
      status: 'ok',
      authVerified: true,
      supportsIslands: true,
      supportsTranscripts: true,
      supportsSlice: true,
      supportsCoach: true,
      ffmpegAvailable: true,
      whisperAvailable: true,
      omnirouteConfigured: true,
      rawCapabilities: {'islands', 'transcripts', 'slice', 'coach'},
    );
  }

  @override
  Future<List<RemoteTranscriptSummary>> listTranscripts() async => transcripts;

  @override
  Future<RemoteTranscript> fetchTranscript(String transcriptId) async {
    return RemoteTranscript(
      transcriptId: transcriptId,
      title: 'Podcast Native Ep 1',
      language: 'ru',
      durationMs: 90000,
      segments: const [
        TranscriptSegment(
          index: 0,
          startMs: 1200,
          endMs: 4200,
          text: 'Сегодня мы поговорим о музыке.',
        ),
      ],
    );
  }

  @override
  Future<TranscriptSliceResult> requestSlice(
    String transcriptId,
    TranscriptSliceRequest request,
  ) async {
    lastSliceTranscriptId = transcriptId;
    lastSliceRequest = request;
    return const TranscriptSliceResult(
      islandId: 'isl_sliced_ru_a1',
      readyUrl: '/api/islands/isl_sliced_ru_a1/manifest',
    );
  }

  @override
  Future<SentenceCollection> downloadIslandOffline({
    required String islandId,
    SentenceCollection? existingCollection,
    void Function(int completed, int total, String currentStep)? onProgress,
    bool Function()? isCancelled,
  }) async {
    downloadCalls++;
    onProgress?.call(1, 1, 'Pobrano 1 z 1 plików');
    return SentenceCollection(
          id: islandId,
          title: 'Podcast Native (A1)',
          cefrLevel: 'A1',
          tags: const ['native_vault'],
          isCustomIsland: true,
          targetLanguage: 'ru',
          translationLanguage: 'pl',
          sentences: const [
            Sentence(
              id: 's_sliced_1',
              targetText: 'Привет, как дела?',
              sourceText: 'Cześć, jak się masz?',
              isNativeAudio: true,
            ),
          ],
        );
  }

  @override
  Future<void> deleteTranscript(String transcriptId) async {}

  @override
  Future<TranscriptJobStatus> fetchTranscriptJobStatus(String jobId) async {
    return TranscriptJobStatus(
      jobId: jobId,
      status: 'ready',
      progress: 100,
      transcriptId: 'tr_01',
    );
  }

  @override
  Future<List<OracleReadyIsland>> listReadyIslands() async => const [];

  @override
  Future<String> submitTranscriptLocalFileJob({
    required String filePath,
    required String language,
    String? title,
    String sourceType = 'app_upload',
  }) async =>
      'job_file_1';

  @override
  Future<String> submitTranscriptUrlJob({
    required String audioUrl,
    required String language,
    String? title,
    String sourceType = 'app_upload',
  }) async =>
      'job_url_1';
}

class _SpyCollectionsController extends CollectionsController {
  final List<SentenceCollection> savedCollections = [];

  @override
  Future<List<SentenceCollection>> build() async => const [];

  @override
  Future<void> saveCollection(SentenceCollection collection) async {
    savedCollections.add(collection);
    state = AsyncData(List<SentenceCollection>.unmodifiable(savedCollections));
  }
}

class _FakeAccentIdolsController extends AccentIdolsController {
  @override
  Future<List<AccentIdol>> build() async => const [];
}

class _FixedTargetLanguageController extends DefaultTargetLanguageController {
  _FixedTargetLanguageController(this._lang);

  final String _lang;

  @override
  Future<String> build() async => _lang;
}

class _InMemoryNativeVaultRepository extends NativeVaultRepository {
  _InMemoryNativeVaultRepository(this._data);

  NativeVaultData _data;

  @override
  Future<NativeVaultData> loadVault() async => _data;

  @override
  Future<NativeVaultData> upsertSentences(
    List<VaultSentenceItem> incoming, {
    bool preserveActivatedState = true,
  }) async {
    _data = _data.copyWith(sentences: incoming);
    return _data;
  }
}

const String _sampleMultiLevelJson = '''
{
  "schemaVersion": "native_vault_v1",
  "transcriptId": "tr_ru_ep1",
  "languageCode": "ru",
  "sourceLabel": "Podcast Bergen",
  "accentLoops": [
    {
      "title": "Akanie w intro",
      "startMs": 1000,
      "endMs": 4500,
      "targetText": "Сегодня мы поговорим о музыке.",
      "phoneticReading": "си-ВОД-ня мы па-га-ва-РИМ а МУ-зы-ке",
      "sourceText": "Dzisiaj porozmawiamy o muzyce.",
      "phoneticFocusNote": "Wyraźna redukcja nieakcentowanego o"
    }
  ],
  "levels": {
    "A1": [
      {
        "vaultId": "v_ru_a1_1",
        "startMs": 1000,
        "endMs": 3200,
        "targetText": "Привет, как дела?",
        "phoneticReading": "при-ВЕТ, как ди-ЛА?",
        "sourceText": "Cześć, jak się masz?",
        "topicTag": "powitanie",
        "emojis": ["👋", "🎧", "☕", "EXTRA_SHOULD_CLAMP"]
      }
    ],
    "A2": [
      {
        "startMs": 5000,
        "endMs": 8200,
        "targetText": "Я обычно слушаю подкасты утром.",
        "phoneticReading": "я а-БЫЧ-на СЛУ-ша-ю пад-КАС-ты УТ-рам",
        "sourceText": "Zwykle słucham podcastów rano.",
        "topicTag": "rutyna"
      }
    ],
    "B1": [
      {
        "startMs": 9000,
        "endMs": 12500,
        "targetText": "Мне кажется, что это отличная идея.",
        "sourceText": "Wydaje mi się, że to świetny pomysł."
      }
    ],
    "B2": [
      {
        "startMs": 13000,
        "endMs": 17000,
        "targetText": "Несмотря на усталость, мы закончили проект.",
        "sourceText": "Mimo zmęczenia ukończyliśmy projekt."
      }
    ]
  }
}
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TranscriptPromptBuilder', () {
    test(
        'includes numbered segments, RU phonetics rules, timestamp rule, userBlindSpots, and native_vault_v1 schema',
        () {
      const builder = TranscriptPromptBuilder();
      const transcript = RemoteTranscript(
        transcriptId: 'tr_ru_42',
        title: 'Планетроника — Bergen',
        language: 'ru',
        durationMs: 120000,
        segments: [
          TranscriptSegment(
            index: 0,
            startMs: 12400,
            endMs: 15820,
            text: 'Сегодня мы поговорим о музыке.',
          ),
          TranscriptSegment(
            index: 1,
            startMs: 15900,
            endMs: 19200,
            text: 'Это всё очень интересно.',
          ),
        ],
      );

      final prompt = builder.buildMultiLevelExtractionPrompt(
        transcript: transcript,
        activeCefrLevel: 'A1',
        userBlindSpots: const ['akanie', 'miękkie ль'],
      );

      expect(prompt, contains('[#1] [12400-15820] Сегодня мы поговорим о музыке.'));
      expect(prompt, contains('[#2] [15900-19200] Это всё очень интересно.'));
      expect(prompt, contains('ё'));
      expect(prompt, contains('WIELKIMI'));
      expect(prompt, contains('ZAKAZ zgadywania'));
      expect(prompt, contains('Ślepe punkty użytkownika'));
      expect(prompt, contains('- akanie'));
      expect(prompt, contains('- miękkie ль'));
      expect(prompt, contains('"schemaVersion": "native_vault_v1"'));
      expect(prompt, contains('"transcriptId": "tr_ru_42"'));
    });
  });

  group('NativeVaultImporter', () {
    const importer = NativeVaultImporter();

    test('parses plain JSON and fenced markdown JSON into A1..B2 and accentLoops',
        () {
      final plainResult = importer.parseJson(
        _sampleMultiLevelJson,
        fallbackLanguageCode: 'ru',
      );
      expect(plainResult.transcriptId, 'tr_ru_ep1');
      expect(plainResult.languageCode, 'ru');
      expect(plainResult.countsByLevel, {'A1': 1, 'A2': 1, 'B1': 1, 'B2': 1});
      expect(plainResult.sentences.length, 4);
      expect(plainResult.accentLoops.length, 1);
      // Emojis clamped to max 3
      expect(plainResult.sentences.first.emojis.length, 3);
      // Deterministic vaultId generated for A2 entry without explicit vaultId
      final a2Item =
          plainResult.sentences.firstWhere((s) => s.cefrLevel == 'A2');
      expect(a2Item.vaultId, isNotEmpty);

      final fencedInput =
          'Oto wynik analizy:\n```json\n$_sampleMultiLevelJson\n```\nPowodzenia!';
      final fencedResult = importer.parseJson(
        fencedInput,
        fallbackLanguageCode: 'ru',
      );
      expect(fencedResult.sentences.length, 4);
      expect(fencedResult.accentLoops.length, 1);
    });

    test(
        'rejects invalid time ranges and records skippedReasons while keeping valid items',
        () {
      const mixedJson = '''
      {
        "schemaVersion": "native_vault_v1",
        "transcriptId": "tr_mix",
        "languageCode": "ru",
        "levels": {
          "A1": [
            {
              "startMs": 5000,
              "endMs": 5000,
              "targetText": "Zły zakres równy",
              "sourceText": "Bad equal range"
            },
            {
              "startMs": -100,
              "endMs": 2000,
              "targetText": "Ujemny start",
              "sourceText": "Negative start"
            },
            {
              "startMs": 1000,
              "endMs": 3000,
              "targetText": "Poprawne zdanie",
              "sourceText": "Valid sentence"
            }
          ],
          "C2": [
            {
              "startMs": 1000,
              "endMs": 2000,
              "targetText": "Ignorowany poziom",
              "sourceText": "Ignored level"
            }
          ]
        }
      }
      ''';

      final result = importer.parseJson(
        mixedJson,
        fallbackLanguageCode: 'ru',
        maxDurationMs: 10000,
      );

      expect(result.sentences.length, 1);
      expect(result.sentences.first.targetText, 'Poprawne zdanie');
      expect(result.skippedReasons.length, 3);
    });

    test('throws FormatException for malformed JSON or zero valid entries', () {
      expect(
        () => importer.parseJson('{invalid json', fallbackLanguageCode: 'ru'),
        throwsFormatException,
      );
      expect(
        () => importer.parseJson(
          '{"schemaVersion": "native_vault_v1", "levels": {"A1": []}}',
          fallbackLanguageCode: 'ru',
        ),
        throwsFormatException,
      );
    });
  });

  group('NativeVaultController', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('vault_ctrl_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
        'full flow: importMultiLevelJson -> sliceAndDownloadSelected -> saveCollection -> markActivated',
        () async {
      final vaultRepo =
          NativeVaultRepository(docsDirProvider: () async => tempDir);
      final fakeBackend = _FakeMediaBackend();
      final spyCollections = _SpyCollectionsController();

      const policy = LocalFeatureFlagEntitlements(
        settings: AppSettings(
          backendMode: BackendMode.selfHosted,
          enableOracleSync: true,
          oracleServerUrl: 'https://media.example.com',
        ),
        hasSelfHostedAuthToken: true,
      );

      final container = ProviderContainer(
        overrides: [
          nativeVaultRepositoryProvider.overrideWithValue(vaultRepo),
          mediaProcessingBackendProvider.overrideWithValue(fakeBackend),
          featureAccessPolicyProvider.overrideWithValue(policy),
          collectionsControllerProvider.overrideWith(() => spyCollections),
          defaultTargetLanguageProvider
              .overrideWith(() => _FixedTargetLanguageController('ru')),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(nativeVaultControllerProvider.notifier);
      final importResult = await ctrl.importMultiLevelJson(
        _sampleMultiLevelJson,
        fallbackLanguageCode: 'ru',
      );
      expect(importResult.sentences.length, 4);

      final a1Items = container
          .read(nativeVaultControllerProvider)
          .vaultData
          .sentences
          .where((s) => s.cefrLevel == 'A1')
          .toList();
      expect(a1Items.length, 1);
      expect(a1Items.first.status, VaultItemStatus.vaulted);

      final savedCollection = await ctrl.sliceAndDownloadSelected(
        transcriptId: 'tr_ru_ep1',
        selectedItems: a1Items,
        islandTitle: 'Podcast Bergen (A1)',
        cefrLevel: 'A1',
      );

      expect(savedCollection, isNotNull);
      expect(fakeBackend.lastSliceTranscriptId, 'tr_ru_ep1');
      expect(fakeBackend.lastSliceRequest?.items.length, 1);
      expect(fakeBackend.downloadCalls, 1);
      expect(spyCollections.savedCollections.length, 1);
      expect(spyCollections.savedCollections.first.id, 'isl_sliced_ru_a1');

      final updatedA1 = container
          .read(nativeVaultControllerProvider)
          .vaultData
          .sentences
          .firstWhere((s) => s.vaultId == 'v_ru_a1_1');
      expect(updatedA1.status, VaultItemStatus.activated);
      expect(updatedA1.activatedCollectionId, 'isl_sliced_ru_a1');
    });

    test('offlineOnly mode allows JSON import while blocking cloud slicing cleanly',
        () async {
      final vaultRepo =
          NativeVaultRepository(docsDirProvider: () async => tempDir);
      const offlinePolicy = LocalFeatureFlagEntitlements(
        settings: AppSettings(backendMode: BackendMode.offlineOnly),
        hasSelfHostedAuthToken: false,
      );

      final container = ProviderContainer(
        overrides: [
          nativeVaultRepositoryProvider.overrideWithValue(vaultRepo),
          mediaProcessingBackendProvider
              .overrideWithValue(const OfflineNoopMediaBackend()),
          featureAccessPolicyProvider.overrideWithValue(offlinePolicy),
          collectionsControllerProvider
              .overrideWith(_SpyCollectionsController.new),
          defaultTargetLanguageProvider
              .overrideWith(() => _FixedTargetLanguageController('ru')),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(nativeVaultControllerProvider.notifier);
      final imported = await ctrl.importMultiLevelJson(
        _sampleMultiLevelJson,
        fallbackLanguageCode: 'ru',
      );
      expect(imported.sentences.length, 4);

      final sliced = await ctrl.sliceAndDownloadSelected(
        transcriptId: 'tr_ru_ep1',
        selectedItems: imported.sentences.take(1).toList(),
        islandTitle: 'Test',
        cefrLevel: 'A1',
      );
      expect(sliced, isNull);
      expect(
        container.read(nativeVaultControllerProvider).errorMessage,
        isNotNull,
      );
    });
  });

  group('NativeVaultTab & AccentLabScreen widget tests (375x812)', () {
    testWidgets(
        'renders NativeVaultTab in offlineOnly mode at 375x812 with zero overflow and switches A1/A2 chips',
        (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final vaultRepo = _InMemoryNativeVaultRepository(
        NativeVaultData(
          sentences: [
            VaultSentenceItem(
              vaultId: 'ui_a1_1',
              transcriptId: 'tr_1',
              languageCode: 'ru',
              cefrLevel: 'A1',
              startMs: 1000,
              endMs: 3000,
              targetText: 'Привет, как дела?',
              sourceText: 'Cześć, jak się masz?',
              createdAtUtc: DateTime.utc(2026, 4, 1),
            ),
            VaultSentenceItem(
              vaultId: 'ui_a2_1',
              transcriptId: 'tr_1',
              languageCode: 'ru',
              cefrLevel: 'A2',
              startMs: 4000,
              endMs: 7000,
              targetText: 'Я люблю слушать подкасты.',
              sourceText: 'Lubię słuchać podcastów.',
              createdAtUtc: DateTime.utc(2026, 4, 1),
            ),
          ],
        ),
      );

      const offlinePolicy = LocalFeatureFlagEntitlements(
        settings: AppSettings(backendMode: BackendMode.offlineOnly),
        hasSelfHostedAuthToken: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            nativeVaultRepositoryProvider.overrideWithValue(vaultRepo),
            featureAccessPolicyProvider.overrideWithValue(offlinePolicy),
            mediaProcessingBackendProvider
                .overrideWithValue(const OfflineNoopMediaBackend()),
            collectionsControllerProvider
                .overrideWith(_SpyCollectionsController.new),
            defaultTargetLanguageProvider
                .overrideWith(() => _FixedTargetLanguageController('ru')),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: NativeVaultTab(activeLanguageCode: 'ru'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Wklej wielopoziomowy JSON'), findsOneWidget);
      expect(find.text('A1 · 1'), findsOneWidget);
      expect(find.text('A2 · 1'), findsOneWidget);
      expect(find.text('Привет, как дела?'), findsOneWidget);

      await tester.tap(find.text('A2 · 1'));
      await tester.pumpAndSettle();
      expect(find.text('Я люблю слушать подкасты.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'renders AccentLabScreen with Skarbiec tab in selfHosted mode at 375x812 with zero overflow',
        (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final vaultRepo = _InMemoryNativeVaultRepository(const NativeVaultData());
      final fakeBackend = _FakeMediaBackend(
        transcripts: [
          RemoteTranscriptSummary(
            transcriptId: 'tr_ru_1',
            title: 'Podcast Ep 1',
            language: 'ru',
            durationMs: 120000,
            segmentCount: 24,
            createdAt: DateTime.utc(2026, 4, 1),
          ),
        ],
      );
      const selfHostedPolicy = LocalFeatureFlagEntitlements(
        settings: AppSettings(
          backendMode: BackendMode.selfHosted,
          enableOracleSync: true,
          oracleServerUrl: 'https://media.example.com',
        ),
        hasSelfHostedAuthToken: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            nativeVaultRepositoryProvider.overrideWithValue(vaultRepo),
            featureAccessPolicyProvider.overrideWithValue(selfHostedPolicy),
            mediaProcessingBackendProvider.overrideWithValue(fakeBackend),
            accentIdolsControllerProvider
                .overrideWith(_FakeAccentIdolsController.new),
            availableAccentClipsProvider.overrideWith((_) async => const []),
            collectionsControllerProvider
                .overrideWith(_SpyCollectionsController.new),
            defaultTargetLanguageProvider
                .overrideWith(() => _FixedTargetLanguageController('ru')),
          ],
          child: const MaterialApp(
            home: AccentLabScreen(initialLanguageCode: 'ru'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Skarbiec'), findsOneWidget);
      await tester.tap(find.text('Skarbiec'));
      await tester.pumpAndSettle();

      expect(find.text('Wklej wielopoziomowy JSON'), findsOneWidget);
      expect(find.text('Nowe audio'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
