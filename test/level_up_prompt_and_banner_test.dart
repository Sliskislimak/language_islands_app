import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/native_vault_models.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/accent/level_up_plan_importer.dart';
import 'package:language_islands_app/core/services/accent/level_up_prompt_builder.dart';
import 'package:language_islands_app/core/services/daily_plan/level_up_detector.dart';
import 'package:language_islands_app/core/services/entitlements/feature_access_policy.dart';
import 'package:language_islands_app/core/services/media/offline_noop_media_backend.dart';
import 'package:language_islands_app/data/repositories/native_vault_repository.dart';
import 'package:language_islands_app/features/collections/presentation/widgets/level_up_vault_banner.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';
import 'package:language_islands_app/features/daily_plan/providers/daily_plan_controller.dart';

VaultSentenceItem _vaultItem({
  required String id,
  String transcriptId = 'tr_ru_1',
  String lang = 'ru',
  String cefr = 'A2',
  String target = 'Я обычно пью кофе утром.',
  VaultItemStatus status = VaultItemStatus.vaulted,
  String? sourceLabel = 'Podcast Ep 1',
  String? topicTag = 'rutyna',
}) {
  return VaultSentenceItem(
    vaultId: id,
    transcriptId: transcriptId,
    languageCode: lang,
    cefrLevel: cefr,
    startMs: 1000,
    endMs: 4000,
    targetText: target,
    sourceText: 'Zwykle piję kawę rano.',
    audioSourceLabel: sourceLabel,
    topicTag: topicTag,
    status: status,
    createdAtUtc: DateTime.utc(2026, 4, 1),
  );
}

class _InMemoryVaultRepo extends NativeVaultRepository {
  _InMemoryVaultRepo(this._data);

  NativeVaultData _data;

  @override
  Future<NativeVaultData> loadVault() async => _data;

  @override
  Future<NativeVaultData> dismissLevelUpPrompt({
    required String languageCode,
    required String targetCefrLevel,
  }) async {
    final key = NativeVaultData.levelUpKey(languageCode, targetCefrLevel);
    final nextKeys = Set<String>.from(_data.dismissedLevelUpKeys)..add(key);
    _data = _data.copyWith(
      dismissedLevelUpKeys: Set<String>.unmodifiable(nextKeys),
    );
    return _data;
  }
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

class _FixedTargetLanguageController extends DefaultTargetLanguageController {
  _FixedTargetLanguageController(this._lang);

  final String _lang;

  @override
  Future<String> build() async => _lang;
}

class _FixedRoadmapController extends RoadmapStateController {
  _FixedRoadmapController(this._stage);

  final int _stage;

  @override
  Future<LanguageRoadmapState> build() async {
    return LanguageRoadmapState(
      languageCode: 'ru',
      currentStage: _stage,
      stageStartedAtUtc: DateTime.utc(2026, 4, 1),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LevelUpDetector', () {
    const detector = LevelUpDetector();

    test('returns null on stages 1-4 without elevated metrics', () {
      final vault = NativeVaultData(
        sentences: [_vaultItem(id: 'v_a2_1', cefr: 'A2')],
      );

      final result = detector.detect(
        languageCode: 'ru',
        vaultData: vault,
        currentRoadmapStage: 4,
        computedComprehensionCefr: 'A1',
        computedSpeakingCefr: 'A0',
      );
      expect(result, isNull);
    });

    test('returns null when target level has zero vaulted sentences', () {
      final vault = NativeVaultData(
        sentences: [
          _vaultItem(
            id: 'v_a2_act',
            cefr: 'A2',
            status: VaultItemStatus.activated,
          ),
        ],
      );

      final result = detector.detect(
        languageCode: 'ru',
        vaultData: vault,
        currentRoadmapStage: 5,
      );
      expect(result, isNull);
    });

    test('detects A1 -> A2 on stage 5 or metric A2 with vaulted sentences', () {
      final vault = NativeVaultData(
        sentences: [
          _vaultItem(id: 'v_a2_1', cefr: 'A2'),
          _vaultItem(id: 'v_a2_2', cefr: 'A2'),
        ],
      );

      final byStage = detector.detect(
        languageCode: 'ru',
        vaultData: vault,
        currentRoadmapStage: 5,
      );
      expect(byStage, isNotNull);
      expect(byStage!.previousCefrLevel, 'A1');
      expect(byStage.targetCefrLevel, 'A2');
      expect(byStage.vaultedCountForTargetLevel, 2);
      expect(byStage.triggerReason, contains('Etap 5/12'));

      final byMetric = detector.detect(
        languageCode: 'ru',
        vaultData: vault,
        currentRoadmapStage: 2,
        computedComprehensionCefr: 'A2',
      );
      expect(byMetric, isNotNull);
      expect(byMetric!.targetCefrLevel, 'A2');
      expect(byMetric.triggerReason, contains('A2'));
    });

    test('respects dismissedLevelUpKeys per language and per level', () {
      final vault = NativeVaultData(
        sentences: [
          _vaultItem(id: 'ru_a2', lang: 'ru', cefr: 'A2'),
          _vaultItem(id: 'ru_b1', lang: 'ru', cefr: 'B1'),
          _vaultItem(id: 'ja_a2', lang: 'ja', cefr: 'A2'),
        ],
        dismissedLevelUpKeys: const {'ru:A2'},
      );

      // Dismissed for ru:A2
      expect(
        detector.detect(
          languageCode: 'ru',
          vaultData: vault,
          currentRoadmapStage: 5,
        ),
        isNull,
      );

      // Does not block ja:A2
      final jaOpp = detector.detect(
        languageCode: 'ja',
        vaultData: vault,
        currentRoadmapStage: 5,
      );
      expect(jaOpp, isNotNull);
      expect(jaOpp!.languageCode, 'ja');
      expect(jaOpp.targetCefrLevel, 'A2');

      // Does not block ru:B1
      final ruB1 = detector.detect(
        languageCode: 'ru',
        vaultData: vault,
        currentRoadmapStage: 9,
      );
      expect(ruB1, isNotNull);
      expect(ruB1!.previousCefrLevel, 'A2');
      expect(ruB1.targetCefrLevel, 'B1');
    });
  });

  group('LevelUpPromptBuilder', () {
    const builder = LevelUpPromptBuilder();

    test(
        'builds all 3 blocks, enforces 60-item batch cap, redacts secrets/URLs, and includes RU phonetics rules',
        () {
      final vaultItems = List.generate(
        75,
        (i) => _vaultItem(
          id: 'v_a2_$i',
          cefr: 'A2',
          target: 'Предложение номер $i https://secret.example.com Bearer tok123',
        ),
      );

      final collections = [
        SentenceCollection(
          id: 'col_ru_a1',
          title: 'Kawiarnia /home/user/secret',
          cefrLevel: 'A1',
          tags: const ['kawa', 'podstawy'],
          isCustomIsland: true,
          targetLanguage: 'ru',
          translationLanguage: 'pl',
          sentences: const [
            Sentence(
              id: 's_mastered',
              targetText: 'Один кофе, пожалуйста.',
              sourceText: 'Jedną kawę, proszę.',
              speakingScore: 5,
            ),
            Sentence(
              id: 's_regressed',
              targetText: 'Мне нужно оплатить счёт.',
              sourceText: 'Muszę zapłacić rachunek.',
              speakingScore: 2,
            ),
          ],
        ),
      ];

      final prompt = builder.buildLevelUpPrompt(
        LevelUpPromptInput(
          languageCode: 'ru',
          previousCefrLevel: 'A1',
          targetCefrLevel: 'A2',
          collections: collections,
          vaultItemsForTargetLevel: vaultItems,
          regressedSentenceIds: const {'s_regressed'},
        ),
      );

      expect(prompt, contains('BLOK 1'));
      expect(prompt, contains('BLOK 2'));
      expect(prompt, contains('BLOK 3'));
      expect(prompt, contains('"schemaVersion": "level_up_plan_v1"'));
      expect(prompt, contains('vaultPackages'));
      expect(prompt, contains('ttsCollections'));
      expect(prompt, contains('[v_a2_0]'));
      expect(prompt, contains('[v_a2_59]'));
      expect(prompt, isNot(contains('[v_a2_60]')));
      expect(
        prompt,
        contains('(pokazano 60 z 75 uśpionych zdań — pozostałe w kolejnej partii)'),
      );
      expect(prompt, contains('ё'));
      expect(prompt, contains('WIELKIMI'));
      expect(prompt, isNot(contains('https://secret.example.com')));
      expect(prompt, isNot(contains('tok123')));
      expect(prompt, isNot(contains('/home/user/secret')));
    });
  });

  group('LevelUpPlanImporter', () {
    const importer = LevelUpPlanImporter();

    test(
        'parses markdown fenced dual-output JSON, drops unknown vaultIds into skippedReasons, and builds SentenceCollections',
        () {
      final available = [
        _vaultItem(id: 'v_ok_1', lang: 'ru', cefr: 'A2'),
        _vaultItem(id: 'v_ok_2', lang: 'ru', cefr: 'A2'),
      ];

      const raw = '''
      Oto plan przejścia:
      ```json
      {
        "schemaVersion": "level_up_plan_v1",
        "languageCode": "ru",
        "targetCefrLevel": "A2",
        "vaultPackages": [
          {
            "title": "Rutyna Native A2",
            "topicTag": "rutyna",
            "vaultIds": ["v_ok_1", "v_nonexistent_999", "v_ok_2"]
          }
        ],
        "ttsCollections": [
          {
            "id": "lvl_ru_a2_gap_1",
            "title": "U lekarza (A2)",
            "cefrLevel": "a2",
            "tags": ["zdrowie"],
            "sentences": [
              {
                "id": "s_1",
                "targetText": "У меня болит голова.",
                "phoneticReading": "у ми-НЯ ба-ЛИТ га-ла-ВА",
                "sourceText": "Boli mnie głowa.",
                "emojis": ["🩺"]
              }
            ]
          }
        ]
      }
      ```
      ''';

      final result = importer.parseJson(
        raw,
        languageCode: 'ru',
        fallbackTargetCefrLevel: 'A2',
        availableVaultItems: available,
      );

      expect(result.targetCefrLevel, 'A2');
      expect(result.vaultPackages.length, 1);
      expect(result.vaultPackages.first.vaultIds, ['v_ok_1', 'v_ok_2']);
      expect(result.skippedReasons.length, 1);
      expect(result.skippedReasons.first, contains('v_nonexistent_999'));

      expect(result.ttsCollections.length, 1);
      final col = result.ttsCollections.first;
      expect(col.id, 'lvl_ru_a2_gap_1');
      expect(col.cefrLevel, 'A2');
      expect(col.targetLanguage, 'ru');
      expect(col.sentences.length, 1);
      expect(col.sentences.first.targetText, 'У меня болит голова.');
    });
  });

  group('LevelUpVaultBanner widget tests (375x812)', () {
    testWidgets(
        'renders cleanly at 375x812 with zero overflow, supports offline TTS import, and hides on Później',
        (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final vaultRepo = _InMemoryVaultRepo(
        NativeVaultData(
          sentences: [
            _vaultItem(id: 'v_a2_1', lang: 'ru', cefr: 'A2'),
            _vaultItem(id: 'v_a2_2', lang: 'ru', cefr: 'A2'),
          ],
        ),
      );
      final spyCollections = _SpyCollectionsController();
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
            collectionsControllerProvider.overrideWith(() => spyCollections),
            defaultTargetLanguageProvider
                .overrideWith(() => _FixedTargetLanguageController('ru')),
            roadmapStateProvider
                .overrideWith(() => _FixedRoadmapController(5)),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  LevelUpVaultBanner(),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('level_up_vault_banner')), findsOneWidget);
      expect(
        find.text('Gotowość na poziom A2 · W Skarbcu Native czeka 2 zdań'),
        findsOneWidget,
      );
      expect(find.text('Kopiuj prompt A2'), findsOneWidget);
      expect(find.text('Wklej plan A2'), findsOneWidget);
      expect(find.text('Otwórz Skarbiec'), findsOneWidget);
      expect(find.text('Później'), findsOneWidget);

      // Test offline TTS collection import through modal
      await tester.tap(find.text('Wklej plan A2'));
      await tester.pumpAndSettle();

      const planJson = '''
      {
        "schemaVersion": "level_up_plan_v1",
        "targetCefrLevel": "A2",
        "vaultPackages": [
          {"title": "Native A2", "vaultIds": ["v_a2_1"]}
        ],
        "ttsCollections": [
          {
            "id": "lvl_ru_a2_offline_1",
            "title": "Luka A2 Offline",
            "cefrLevel": "A2",
            "sentences": [
              {
                "id": "s_1",
                "targetText": "Сегодня хорошая погода.",
                "sourceText": "Dzisiaj jest ładna pogoda."
              }
            ]
          }
        ]
      }
      ''';

      await tester.enterText(find.byType(TextField), planJson);
      await tester.tap(find.text('Analizuj plan'));
      await tester.pumpAndSettle();

      expect(find.text('Zapisz kolekcje TTS offline (1)'), findsOneWidget);
      expect(find.textContaining('Tryb offline: paczki Native (1)'), findsOneWidget);

      await tester.tap(find.text('Zapisz kolekcje TTS offline (1)'));
      await tester.pumpAndSettle();

      expect(spyCollections.savedCollections.length, 1);
      expect(spyCollections.savedCollections.first.id, 'lvl_ru_a2_offline_1');

      // Dismiss banner with "Później"
      await tester.tap(find.text('Później'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('level_up_vault_banner')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
