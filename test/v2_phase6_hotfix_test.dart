import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:language_islands_app/core/models/app_language.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/edge_tts_client.dart';
import 'package:language_islands_app/core/services/language_detector.dart';
import 'package:language_islands_app/core/services/native_audio_picker_service.dart';
import 'package:language_islands_app/core/services/tts/edge_free_tts_provider.dart';
import 'package:language_islands_app/core/services/tts/tts_provider.dart';
import 'package:language_islands_app/data/repositories/accent_idol_repository.dart';
import 'package:language_islands_app/data/repositories/app_settings_repository.dart';
import 'package:language_islands_app/data/repositories/collection_repository.dart';
import 'package:language_islands_app/data/repositories/language_settings_repository.dart';
import 'package:language_islands_app/features/collections/presentation/collections_screen.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';
import 'package:language_islands_app/features/settings/presentation/screens/settings_screen.dart';
import 'package:path/path.dart' as p;

class _MemoryLanguageSettingsRepository extends LanguageSettingsRepository {
  _MemoryLanguageSettingsRepository({
    String initialTarget = 'ja',
    Set<String>? initialUnlocked,
  })  : _target = initialTarget,
        _unlocked = initialUnlocked ?? Set<String>.from(AppLanguage.defaultUnlockedCodes);

  String _target;
  String _translation = 'pl';
  final Set<String> _unlocked;

  @override
  String get currentDefaultTargetLanguage => _target;

  @override
  String get currentDefaultTranslationLanguage => _translation;

  @override
  Future<String> loadDefaultTargetLanguage() async => _target;

  @override
  Future<void> saveDefaultTargetLanguage(String code) async {
    _target = code.trim().toLowerCase();
    _unlocked.add(_target);
  }

  @override
  Future<String> loadDefaultTranslationLanguage() async => _translation;

  @override
  Future<void> saveDefaultTranslationLanguage(String code) async {
    _translation = code.trim().toLowerCase();
    _unlocked.add(_translation);
  }

  @override
  Future<Set<String>> loadUnlockedLanguages() async => Set.unmodifiable(_unlocked);

  @override
  Future<void> saveUnlockedLanguages(Set<String> codes) async {
    _unlocked
      ..clear()
      ..addAll(codes);
  }
}

class _MemoryAppSettingsRepository extends AppSettingsRepository {
  _MemoryAppSettingsRepository({
    AppSettings initialSettings = const AppSettings(),
    LocalApiKeys initialKeys = const LocalApiKeys(),
  })  : _settings = initialSettings,
        _keys = initialKeys;

  AppSettings _settings;
  LocalApiKeys _keys;

  @override
  AppSettings get currentSettings => _settings;

  @override
  LocalApiKeys get currentApiKeys => _keys;

  @override
  Future<AppSettings> loadSettings() async => _settings;

  @override
  Future<void> saveSettings(AppSettings settings) async {
    _settings = settings;
  }

  @override
  Future<LocalApiKeys> loadApiKeys() async => _keys;

  @override
  Future<void> saveApiKeys(LocalApiKeys keys) async {
    _keys = keys;
  }
}

class _MemoryCollectionRepository extends CollectionRepository {
  _MemoryCollectionRepository([List<SentenceCollection> initial = const []]) {
    for (final c in initial) {
      _items[c.id] = c;
    }
  }

  final Map<String, SentenceCollection> _items = {};

  @override
  Future<List<SentenceCollection>> loadAll() async => _items.values.toList();

  @override
  Future<SentenceCollection?> getById(String id) async => _items[id];

  @override
  Future<void> updateCollection(SentenceCollection collection) async {
    _items[collection.id] = collection;
  }
}

void main() {
  group('NAPRAWA 1: LanguageDetector & Permanent Per-Island Language', () {
    test('detects ja (Kana/Kanji), ru (Cyrillic), and pl (diacritics / polski-dla-japonczykow even with katakana)', () {
      const jaSentences = [
        Sentence(id: 'j1', targetText: 'こんにちは、元気ですか？', sourceText: 'Cześć'),
        Sentence(id: 'j2', targetText: 'ありがとうございます', sourceText: 'Dziękuję'),
      ];
      expect(
        LanguageDetector.detect(sentences: jaSentences, title: 'Język japoński - od przyjaciółki'),
        equals('ja'),
      );

      const ruSentences = [
        Sentence(id: 'r1', targetText: 'Привет, как дела?', sourceText: 'Cześć'),
        Sentence(id: 'r2', targetText: 'Я изучаю русский язык.', sourceText: 'Uczę się rosyjskiego'),
      ];
      expect(
        LanguageDetector.detect(sentences: ruSentences, title: 'Rozmówki'),
        equals('ru'),
      );

      // Polish-for-Japanese WITH non-null katakana field MUST resolve to 'pl', NOT 'ja'!
      const plForJaWithDiacritics = [
        Sentence(
          id: 'p1',
          targetText: 'Dzień dobry, poproszę kawę.',
          sourceText: 'おはようございます、コーヒーをお願いします。',
          katakana: 'ジェン ドブルィ、ポプロシェ カヴェ',
        ),
        Sentence(
          id: 'p2',
          targetText: 'Dziękuję bardzo!',
          sourceText: 'ありがとうございます！',
          katakana: 'ジェンクイェ バルゾ',
        ),
      ];
      expect(
        LanguageDetector.detect(
          sentences: plForJaWithDiacritics,
          title: 'Pierwsze dni w Polsce (Dla Japończyków)',
          tags: const ['polski-dla-japonczykow'],
        ),
        equals('pl'),
      );

      // Even when targetText is pure ASCII without Polish diacritics, tag 'polski-dla-japonczykow'
      // beats non-null katakana!
      const plPureAsciiWithKatakana = [
        Sentence(
          id: 'p3',
          targetText: 'Tak, poprosze bilet.',
          sourceText: 'はい、切符をお願いします。',
          katakana: 'タク、ポプロシェ ビレト',
        ),
      ];
      expect(
        LanguageDetector.detect(
          sentences: plPureAsciiWithKatakana,
          title: 'Pierwsze dni w Polsce (Dla Japończyków)',
          tags: const ['polski-dla-japonczykow'],
        ),
        equals('pl'),
      );

      // Katakana acts ONLY as weak fallback when script and tags/title are inconclusive
      const neutralWithKatakana = [
        Sentence(
          id: 'k1',
          targetText: 'Konnichiwa',
          sourceText: 'Hello',
          katakana: 'コンニチワ',
        ),
      ];
      expect(
        LanguageDetector.detect(
          sentences: neutralWithKatakana,
          title: 'Lesson 1',
          tags: const ['custom'],
        ),
        equals('ja'),
      );
    });

    test('switching defaultTargetLanguageProvider from ja to ru NEVER mutates existing islands', () async {
      final tempDir = await Directory.systemTemp.createTemp('v211_lang_iso_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final colRepo = CollectionRepository(collectionsDirectoryOverride: tempDir);
      final langRepo = _MemoryLanguageSettingsRepository(initialTarget: 'ja');

      await colRepo.updateCollection(
        const SentenceCollection(
          id: 'ja_friend',
          title: 'Język japoński - od przyjaciółki',
          cefrLevel: 'A1',
          tags: ['zdalna_baza'],
          isCustomIsland: true,
          targetLanguage: 'ja',
          sentences: [
            Sentence(id: 's1', targetText: 'おはようございます', sourceText: 'Dzień dobry'),
          ],
        ),
      );
      await colRepo.updateCollection(
        const SentenceCollection(
          id: 'pl_koharu',
          title: 'Pierwsze dni w Polsce (Dla Japończyków)',
          cefrLevel: 'A1',
          tags: ['polski-dla-japonczykow'],
          isCustomIsland: true,
          targetLanguage: 'pl',
          sentences: [
            Sentence(
              id: 's2',
              targetText: 'Dzień dobry!',
              sourceText: 'おはようございます',
              katakana: 'ジェン ドブルィ',
            ),
          ],
        ),
      );
      await colRepo.updateCollection(
        const SentenceCollection(
          id: 'ru_island',
          title: 'Rosyjski Start',
          cefrLevel: 'A1',
          tags: ['ru'],
          isCustomIsland: true,
          targetLanguage: 'ru',
          sentences: [
            Sentence(id: 's3', targetText: 'Привет, как дела?', sourceText: 'Cześć'),
          ],
        ),
      );

      final container = ProviderContainer(
        overrides: [
          collectionRepositoryProvider.overrideWithValue(colRepo),
          languageSettingsRepositoryProvider.overrideWithValue(langRepo),
        ],
      );
      addTearDown(container.dispose);

      // Load collections initially
      final before = await container.read(collectionsControllerProvider.future);
      expect(before.length, equals(3));

      // Switch global active language from 'ja' to 'ru'
      await container.read(defaultTargetLanguageProvider.notifier).setLanguage('ru');
      final active = await container.read(defaultTargetLanguageProvider.future);
      expect(active, equals('ru'));

      // Verify existing islands did NOT change their targetLanguage
      final after = await colRepo.loadAll();
      final byId = {for (final c in after) c.id: c};
      expect(byId['ja_friend']!.targetLanguage, equals('ja'));
      expect(byId['pl_koharu']!.targetLanguage, equals('pl'));
      expect(byId['ru_island']!.targetLanguage, equals('ru'));

      // Filtering for 'Tylko RU' must return ONLY the Russian island
      final ruOnly = after
          .where((c) => c.effectiveTargetLanguage == active)
          .toList();
      expect(ruOnly.map((c) => c.id), equals(['ru_island']));
    });

    test('CollectionRepository auto-repairs collections corrupted with wrong targetLanguage on disk load', () async {
      final tempDir = await Directory.systemTemp.createTemp('v211_autorepair_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      // Write corrupted Japanese island stamped with targetLanguage: 'ru'
      final corruptedJaFile = File(p.join(tempDir.path, 'corrupted_ja.json'));
      await corruptedJaFile.writeAsString(
        jsonEncode({
          'id': 'corrupted_ja',
          'title': 'Język japoński - od przyjaciółki',
          'cefrLevel': 'A1',
          'tags': ['zdalna_baza'],
          'isCustomIsland': true,
          'targetLanguage': 'ru',
          'sentences': [
            {'id': 'j1', 'targetText': 'こんにちは', 'sourceText': 'Cześć'},
            {'id': 'j2', 'targetText': 'ありがとう', 'sourceText': 'Dziękuję'},
            {'id': 'j3', 'targetText': 'お願いします', 'sourceText': 'Proszę'},
          ],
        }),
        flush: true,
      );

      // Write corrupted Polish-for-Japanese island stamped with targetLanguage: 'ru'
      final corruptedPlFile = File(p.join(tempDir.path, 'corrupted_pl.json'));
      await corruptedPlFile.writeAsString(
        jsonEncode({
          'id': 'corrupted_pl',
          'title': 'Pierwsze dni w Polsce (Dla Japończyków)',
          'cefrLevel': 'A1',
          'tags': ['polski-dla-japonczykow'],
          'isCustomIsland': true,
          'targetLanguage': 'ru',
          'sentences': [
            {
              'id': 'p1',
              'targetText': 'Dzień dobry!',
              'sourceText': 'おはようございます',
              'katakana': 'ジェン ドブルィ',
            },
            {
              'id': 'p2',
              'targetText': 'Dziękuję bardzo!',
              'sourceText': 'ありがとうございます',
              'katakana': 'ジェンクイェ バルゾ',
            },
            {
              'id': 'p3',
              'targetText': 'Proszę bardzo.',
              'sourceText': 'どういたしまして',
              'katakana': 'プロシェ バルゾ',
            },
          ],
        }),
        flush: true,
      );

      final repo = CollectionRepository(collectionsDirectoryOverride: tempDir);
      final loaded = await repo.loadAll();
      final byId = {for (final c in loaded) c.id: c};

      expect(byId['corrupted_ja']!.targetLanguage, equals('ja'));
      expect(byId['corrupted_pl']!.targetLanguage, equals('pl'));

      // Verify repairs were persisted back to disk
      final persistedJa = jsonDecode(await corruptedJaFile.readAsString()) as Map<String, dynamic>;
      final persistedPl = jsonDecode(await corruptedPlFile.readAsString()) as Map<String, dynamic>;
      expect(persistedJa['targetLanguage'], equals('ja'));
      expect(persistedPl['targetLanguage'], equals('pl'));
    });
  });

  group('NAPRAWA 2: EdgeTtsClient SSML, Headers & Diagnostics', () {
    test('buildSsml keeps xml:lang="en-US" for ru-RU-DmitryNeural and escapes XML entities', () {
      final ssml = EdgeTtsClient.buildSsml(
        text: 'Привет & <тест> "Дмитрий" \'OK\'',
        voice: 'ru-RU-DmitryNeural',
      );
      expect(ssml, contains("xml:lang='en-US'"));
      expect(ssml, contains("<voice name='ru-RU-DmitryNeural'>"));
      expect(ssml, contains('Привет &amp; &lt;тест&gt; &quot;Дмитрий&quot; &apos;OK&apos;'));
      expect(ssml, isNot(contains('xml:lang="ru-RU"')));
      expect(ssml, isNot(contains("xml:lang='ru-RU'")));
    });

    test('buildWebSocketHeaders matches Sec-MS-GEC-Version and formats 32-char uppercase MUID cookie', () {
      final headers = EdgeTtsClient.buildWebSocketHeaders();
      final ua = headers['User-Agent'] as String;
      final cookie = headers['Cookie'] as String;

      expect(EdgeTtsClient.secMsGecVersion, startsWith('2-${EdgeTtsClient.chromiumMajorVersion}.'));
      expect(ua, contains('Chrome/${EdgeTtsClient.chromiumMajorVersion}.0.0.0'));
      expect(ua, contains('Edg/${EdgeTtsClient.chromiumMajorVersion}.0.0.0'));
      expect(headers['Origin'], equals('chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold'));
      expect(headers['Pragma'], equals('no-cache'));
      expect(headers['Cache-Control'], equals('no-cache'));
      expect(RegExp(r'^muid=[0-9A-F]{32};$').hasMatch(cookie), isTrue);
    });

    test('EdgeFreeTtsProvider includes voiceId in diagnostic error on empty text', () async {
      const provider = EdgeFreeTtsProvider();
      await expectLater(
        () => provider.synthesize(
          text: '   ',
          languageCode: 'ru',
          profile: const TtsVoiceProfile(
            providerType: TtsProviderType.edgeFree,
            voiceId: 'ru-RU-DmitryNeural',
            locale: 'ru-RU',
          ),
          keys: const LocalApiKeys(),
        ),
        throwsA(
          isA<TtsException>().having(
            (e) => e.message,
            'message',
            contains('ru-RU-DmitryNeural'),
          ),
        ),
      );
    });
  });

  group('NAPRAWA 3: NativeAudioPickerService & Cyrillic Filename Import', () {
    test('Cyrillic filenames transliterate cleanly without collision or empty stem', () {
      final name1 = NativeAudioPickerService.buildSafeClipFilename(
        'Берген_нью-диско.mp3',
        timestampMs: 1700000000001,
      );
      final name2 = NativeAudioPickerService.buildSafeClipFilename(
        'Другой_трек.mp3',
        timestampMs: 1700000000002,
      );
      final nameNonLatin = NativeAudioPickerService.buildSafeClipFilename(
        '日本語クリップ.m4a',
        timestampMs: 1700000000003,
      );

      expect(name1, equals('custom_bergen_nyu-disko_1700000000001.mp3'));
      expect(name2, equals('custom_drugoy_trek_1700000000002.mp3'));
      expect(name1, isNot(equals(name2)));
      expect(nameNonLatin, equals('custom_clip_1700000000003.m4a'));
    });

    test('AccentIdolRepository.importLocalClipFile imports Cyrillic file safely into accent_clips/', () async {
      final tempDir = await Directory.systemTemp.createTemp('v211_cyrillic_clip_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final src = File(p.join(tempDir.path, 'Берген_нью-диско.mp3'));
      await src.writeAsBytes(const [0x49, 0x44, 0x33, 0x03, 0x00], flush: true);

      final repo = AccentIdolRepository(docsDirProvider: () async => tempDir);
      final relPath = await repo.importLocalClipFile(src.path);

      expect(relPath, startsWith('accent_clips/custom_bergen_nyu-disko_'));
      expect(relPath, endsWith('.mp3'));
      final dest = File(p.join(tempDir.path, relPath));
      expect(await dest.exists(), isTrue);
      expect(await dest.readAsBytes(), equals(const [0x49, 0x44, 0x33, 0x03, 0x00]));
    });
  });

  group('NAPRAWA 4: Narrow iPhone 375x812 UI Polish (SettingsScreen & CollectionsScreen)', () {
    testWidgets('SettingsScreen on 375x812 shows ja in Section 2, Polish presets in Section 3, and single-line Zapisz + default URL in Section 5', (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final settingsRepo = _MemoryAppSettingsRepository();
      // Simulate an older install whose unlockedLanguages had only en, pl, ru (missing ja)
      final langRepo = _MemoryLanguageSettingsRepository(
        initialTarget: 'ru',
        initialUnlocked: {'en', 'pl', 'ru'},
      );
      final colRepo = _MemoryCollectionRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appSettingsRepositoryProvider.overrideWithValue(settingsRepo),
            languageSettingsRepositoryProvider.overrideWithValue(langRepo),
            collectionRepositoryProvider.overrideWithValue(colRepo),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Section 2: Japoński (ja) MUST be visible
      await tester.scrollUntilVisible(
        find.text('2. Silnik TTS — Język docelowy'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Japoński (ja)'), findsWidgets);

      // Section 3: Polish presets (Marek, Zofia) shown, Russian presets (Svetlana, Dmitry) NOT in Section 3
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings_trans_voice_presets')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('settings_trans_voice_pl-PL-MarekNeural')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings_trans_voice_pl-PL-ZofiaNeural')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings_trans_voice_ru-RU-DmitryNeural')),
        findsNothing,
      );

      // Section 5: 'Zapisz' button on single line and 'Wstaw domyślny URL' populates default URL
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings_save_oracle_button')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      final saveBtnFinder = find.byKey(const ValueKey('settings_save_oracle_button'));
      expect(saveBtnFinder, findsOneWidget);
      expect(find.descendant(of: saveBtnFinder, matching: find.text('Zapisz')), findsOneWidget);
      final saveBtnSize = tester.getSize(saveBtnFinder);
      expect(saveBtnSize.height, lessThanOrEqualTo(52));

      await tester.tap(find.byKey(const ValueKey('settings_oracle_default_url_button')));
      await tester.pumpAndSettle();

      final urlField = tester.widget<TextField>(
        find.byKey(const ValueKey('settings_oracle_url_field')),
      );
      expect(
        urlField.controller?.text,
        equals('https://second-brain-hub.tailbdc6f9.ts.net:8449'),
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets('CollectionsScreen on 375x812 renders full title without truncation and adds FAB bottom padding', (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final colRepo = _MemoryCollectionRepository(const [
        SentenceCollection(
          id: 'ja_1',
          title: 'Język japoński - od przyjaciółki',
          cefrLevel: 'A1',
          tags: ['zdalna_baza', 'koharu'],
          isCustomIsland: true,
          targetLanguage: 'ja',
          sentences: [
            Sentence(id: 's1', targetText: 'こんにちは', sourceText: 'Cześć'),
          ],
        ),
      ]);
      final langRepo = _MemoryLanguageSettingsRepository(initialTarget: 'ja');
      final settingsRepo = _MemoryAppSettingsRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            collectionRepositoryProvider.overrideWithValue(colRepo),
            languageSettingsRepositoryProvider.overrideWithValue(langRepo),
            appSettingsRepositoryProvider.overrideWithValue(settingsRepo),
          ],
          child: const MaterialApp(home: CollectionsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // AppBar title is fully readable and AppBar has <= 3 action widgets
      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.actions?.length ?? 0, lessThanOrEqualTo(3));

      final titleFinder = find.text('Language Islands');
      expect(titleFinder, findsOneWidget);
      final titleSize = tester.getSize(titleFinder);
      expect(titleSize.width, greaterThanOrEqualTo(120));

      // ListView has bottom padding >= 88 to clear FAB
      final listView = tester.widget<ListView>(find.byType(ListView));
      final edgeInsets = listView.padding as EdgeInsets?;
      expect(edgeInsets, isNotNull);
      expect(edgeInsets!.bottom, greaterThanOrEqualTo(88));

      expect(tester.takeException(), isNull);
    });
  });
}
