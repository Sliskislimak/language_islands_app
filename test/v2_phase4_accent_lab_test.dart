import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:language_islands_app/core/models/accent_idol.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/audio_playback_service.dart';
import 'package:language_islands_app/core/services/audio_recording_service.dart';
import 'package:language_islands_app/core/services/mock_audio_recording_service.dart';
import 'package:language_islands_app/data/repositories/accent_idol_repository.dart';
import 'package:language_islands_app/features/accent_lab/providers/accent_idols_controller.dart';
import 'package:language_islands_app/features/accent_lab/providers/accent_looper_controller.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/main/presentation/main_navigation_screen.dart';
import 'package:language_islands_app/features/settings/providers/app_settings_controller.dart';
import 'package:path/path.dart' as p;

class _FakeAccentAudioPlaybackService extends AudioPlaybackService {
  _FakeAccentAudioPlaybackService({
    this.probedDuration = const Duration(seconds: 20),
    this.onSegmentPlay,
    this.onFilePlay,
  }) : super(player: AudioPlayer());

  final Duration? probedDuration;
  final Future<void> Function(
    String filePath,
    int startMs,
    int endMs,
    double speed,
  )? onSegmentPlay;
  final Future<void> Function(String filePath, double speed)? onFilePlay;

  int segmentCalls = 0;
  int fullFileCalls = 0;
  int stopCalls = 0;
  int keepAliveStartCalls = 0;
  int keepAliveStopCalls = 0;

  @override
  Future<Duration?> probeFileDuration(String filePath) async => probedDuration;

  @override
  Future<void> startBackgroundKeepAlive() async {
    keepAliveStartCalls++;
  }

  @override
  Future<void> stopBackgroundKeepAlive() async {
    keepAliveStopCalls++;
  }

  @override
  Future<void> playClipSegmentUntilComplete({
    required String filePath,
    required int startMs,
    required int endMs,
    double speed = 1.0,
  }) async {
    segmentCalls++;
    if (onSegmentPlay != null) {
      await onSegmentPlay!(filePath, startMs, endMs, speed);
    }
  }

  @override
  Future<Duration> playFileUntilComplete(
    String filePath, {
    double speed = 1.0,
  }) async {
    fullFileCalls++;
    if (onFilePlay != null) {
      await onFilePlay!(filePath, speed);
    }
    return const Duration(milliseconds: 500);
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> dispose() async {}
}

class _FakeCollectionsController extends CollectionsController {
  @override
  Future<List<SentenceCollection>> build() async => const [];
}

class _FakeAppSettingsController extends AppSettingsController {
  _FakeAppSettingsController(this._initial);

  final AppSettings _initial;

  @override
  Future<AppSettings> build() async => _initial;

  @override
  Future<void> updateSettings(AppSettings updated) async {
    state = AsyncData(updated);
  }
}

class _FakeAccentIdolsController extends AccentIdolsController {
  @override
  Future<List<AccentIdol>> build() async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AccentIdolRepository', () {
    late Directory tempDir;
    late AccentIdolRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('accent_idol_repo_test_');
      repo = AccentIdolRepository(docsDirProvider: () async => tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('atomic save/load and single active idol per language', () async {
      final ru1 = AccentIdol(
        id: 'idol_ru_1',
        name: 'Ник Завриев',
        languageCode: 'ru',
        voiceNotes: 'Niski baryton, wyraźne akanie',
        blindSpots: const ['akanie', 'ciemne ł'],
        isActiveForLanguage: true,
        clipBookmarks: const [
          AccentClipBookmark(
            id: 'bm_1',
            label: 'Intro Bergen',
            clipRelativePath: 'accent_clips/warmup_bergen.mp3',
            startMs: 1200,
            endMs: 4800,
            defaultSpeed: 0.85,
          ),
        ],
        externalLinks: const [
          AccentExternalLink(
            id: 'lnk_1',
            label: 'Планетроника — Bergen',
            url: 'https://example.com/bergen',
            timestampHint: '03:30–03:42',
          ),
        ],
        createdAt: DateTime.utc(2026, 1, 10),
      );
      final ru2 = AccentIdol(
        id: 'idol_ru_2',
        name: 'Дмитрий',
        languageCode: 'ru',
        isActiveForLanguage: true,
        createdAt: DateTime.utc(2026, 1, 11),
      );
      final ja1 = AccentIdol(
        id: 'idol_ja_1',
        name: 'Ken',
        languageCode: 'ja',
        isActiveForLanguage: true,
        createdAt: DateTime.utc(2026, 1, 12),
      );

      await repo.saveIdol(ru1);
      await repo.saveIdol(ru2);
      await repo.saveIdol(ja1);

      final loaded = await repo.loadAll();
      expect(loaded, hasLength(3));

      final loadedRu1 = loaded.firstWhere((e) => e.id == 'idol_ru_1');
      final loadedRu2 = loaded.firstWhere((e) => e.id == 'idol_ru_2');
      final loadedJa1 = loaded.firstWhere((e) => e.id == 'idol_ja_1');

      // Zapisanie ru2 jako aktywnego wyłącza ru1, ale nie rusza ja1.
      expect(loadedRu1.isActiveForLanguage, isFalse);
      expect(loadedRu2.isActiveForLanguage, isTrue);
      expect(loadedJa1.isActiveForLanguage, isTrue);
      expect(loadedRu1.clipBookmarks.single.label, 'Intro Bergen');
      expect(loadedRu1.externalLinks.single.timestampHint, '03:30–03:42');

      // Przełączenie aktywnego z powrotem na ru1.
      final switched = await repo.setActiveForLanguage('idol_ru_1');
      expect(
        switched.firstWhere((e) => e.id == 'idol_ru_1').isActiveForLanguage,
        isTrue,
      );
      expect(
        switched.firstWhere((e) => e.id == 'idol_ru_2').isActiveForLanguage,
        isFalse,
      );
      expect(
        switched.firstWhere((e) => e.id == 'idol_ja_1').isActiveForLanguage,
        isTrue,
      );

      final jsonFile = File(p.join(tempDir.path, 'accent', 'accent_idols.json'));
      expect(await jsonFile.exists(), isTrue);
    });

    test('importLocalClipFile strips Windows quotes, saves relative path, blocks traversal', () async {
      final srcFile = File(p.join(tempDir.path, 'raw_sample.mp3'));
      await srcFile.writeAsBytes(const [1, 2, 3, 4, 5], flush: true);

      // Ścieżka w cudzysłowach jak z Windows „Kopiuj jako ścieżkę”.
      final quotedPath = '"${srcFile.path}"';
      final relPath = await repo.importLocalClipFile(
        quotedPath,
        preferredName: 'bergen intro.mp3',
      );

      expect(relPath, startsWith('accent_clips/custom_'));
      expect(relPath, endsWith('.mp3'));
      expect(relPath.contains('..'), isFalse);

      final copied = File(p.join(tempDir.path, relPath));
      expect(await copied.exists(), isTrue);
      expect(await copied.readAsBytes(), equals(const [1, 2, 3, 4, 5]));

      // Blokada path traversal w preferredName.
      await expectLater(
        () => repo.importLocalClipFile(
          srcFile.path,
          preferredName: '../evil.mp3',
        ),
        throwsFormatException,
      );

      // Blokada nieobsługiwanego rozszerzenia.
      final badFile = File(p.join(tempDir.path, 'notes.txt'));
      await badFile.writeAsString('text');
      await expectLater(
        () => repo.importLocalClipFile(badFile.path),
        throwsFormatException,
      );
    });
  });

  group('AccentLooperController', () {
    late Directory tempDir;
    late File clipFile;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('accent_looper_test_');
      final clipsDir = Directory(p.join(tempDir.path, 'accent_clips'));
      await clipsDir.create(recursive: true);
      clipFile = File(p.join(clipsDir.path, 'warmup_test.mp3'));
      await clipFile.writeAsBytes(const [0, 1, 2, 3], flush: true);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('validates A-B range, min 300ms gap, nudges and speed clamp 0.6..1.2', () async {
      final fakePlayback = _FakeAccentAudioPlaybackService(
        probedDuration: const Duration(milliseconds: 10000),
      );
      final mockRecorder = MockAudioRecordingService();

      final container = ProviderContainer(
        overrides: [
          audioPlaybackServiceProvider.overrideWithValue(fakePlayback),
          audioRecordingServiceProvider.overrideWithValue(mockRecorder),
          accentDocsDirProvider.overrideWithValue(() async => tempDir),
          accentLooperDelayProvider.overrideWithValue((_) async {}),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accentLooperControllerProvider.notifier);
      await notifier.loadClip('accent_clips/warmup_test.mp3', label: 'Warmup');

      var state = container.read(accentLooperControllerProvider);
      expect(state.totalDurationMs, 10000);
      expect(state.startMs, 0);
      expect(state.endMs, 6000);

      // Próba ustawienia zakresu krótszego niż 300 ms wymusza minimalny odstęp 300 ms.
      notifier.setRange(2000, 2100);
      state = container.read(accentLooperControllerProvider);
      expect(state.endMs - state.startMs, greaterThanOrEqualTo(300));

      // nudgeStart / nudgeEnd
      notifier.setRange(2000, 3000);
      notifier.nudgeStart(-500);
      notifier.nudgeEnd(500);
      state = container.read(accentLooperControllerProvider);
      expect(state.startMs, 1500);
      expect(state.endMs, 3500);

      // Próba dociśnięcia A poza B - 300ms zatrzymuje się na B - 300ms.
      notifier.nudgeStart(5000);
      state = container.read(accentLooperControllerProvider);
      expect(state.startMs, 3200);
      expect(state.endMs, 3500);

      // Clamp prędkości 0.6..1.2
      notifier.setSpeed(0.2);
      expect(container.read(accentLooperControllerProvider).speed, 0.6);
      notifier.setSpeed(2.5);
      expect(container.read(accentLooperControllerProvider).speed, 1.2);
    });

    test('startLoop / stopLoop increments loopCount and stops cleanly', () async {
      late ProviderContainer container;
      final fakePlayback = _FakeAccentAudioPlaybackService(
        probedDuration: const Duration(milliseconds: 5000),
        onSegmentPlay: (_, __, ___, ____) async {
          // Zatrzymaj po 2 iteracjach.
          if (container.read(accentLooperControllerProvider).loopCount >= 1) {
            unawaited(
              container.read(accentLooperControllerProvider.notifier).stopLoop(),
            );
          }
        },
      );
      final mockRecorder = MockAudioRecordingService();

      container = ProviderContainer(
        overrides: [
          audioPlaybackServiceProvider.overrideWithValue(fakePlayback),
          audioRecordingServiceProvider.overrideWithValue(mockRecorder),
          accentDocsDirProvider.overrideWithValue(() async => tempDir),
          accentLooperDelayProvider.overrideWithValue((_) async {}),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accentLooperControllerProvider.notifier);
      await notifier.loadClip('accent_clips/warmup_test.mp3');
      await notifier.startLoop();

      final state = container.read(accentLooperControllerProvider);
      expect(state.isPlayingLoop, isFalse);
      expect(state.loopCount, greaterThanOrEqualTo(1));
      expect(fakePlayback.segmentCalls, greaterThanOrEqualTo(2));
    });

    test('records user sample with MockAudioRecordingService and cycles A/B phases', () async {
      late ProviderContainer container;
      final observedPhases = <AccentAbPhase>[];

      final fakePlayback = _FakeAccentAudioPlaybackService(
        probedDuration: const Duration(milliseconds: 5000),
        onSegmentPlay: (_, __, ___, ____) async {
          observedPhases
              .add(container.read(accentLooperControllerProvider).abPhase);
        },
        onFilePlay: (_, __) async {
          observedPhases
              .add(container.read(accentLooperControllerProvider).abPhase);
          // Zatrzymaj po pełnym cyklu Idol -> Ty.
          unawaited(
            container
                .read(accentLooperControllerProvider.notifier)
                .stopAbComparison(),
          );
        },
      );
      final mockRecorder = MockAudioRecordingService();

      container = ProviderContainer(
        overrides: [
          audioPlaybackServiceProvider.overrideWithValue(fakePlayback),
          audioRecordingServiceProvider.overrideWithValue(mockRecorder),
          accentDocsDirProvider.overrideWithValue(() async => tempDir),
          accentLooperDelayProvider.overrideWithValue((_) async {}),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accentLooperControllerProvider.notifier);
      await notifier.loadClip('accent_clips/warmup_test.mp3');

      await notifier.startUserRecording();
      expect(
        container.read(accentLooperControllerProvider).isRecordingUser,
        isTrue,
      );
      await notifier.stopUserRecording();

      final afterRec = container.read(accentLooperControllerProvider);
      expect(afterRec.isRecordingUser, isFalse);
      expect(afterRec.hasUserRecording, isTrue);
      expect(
        afterRec.userRecordingPath,
        endsWith('accent_mirror_latest.m4a'),
      );

      // Upewnij się, że plik mockowego nagrania istnieje na dysku przed A/B.
      final recFile = File(afterRec.userRecordingPath!);
      if (!await recFile.exists()) {
        await recFile.create(recursive: true);
        await recFile.writeAsBytes(const [7, 8, 9], flush: true);
      }

      await notifier.startAbComparison();

      expect(
        observedPhases,
        equals([AccentAbPhase.playingIdol, AccentAbPhase.playingUser]),
      );
      expect(
        container.read(accentLooperControllerProvider).abPhase,
        AccentAbPhase.idle,
      );
    });
  });

  group('MainNavigationScreen Accent Lab feature flag', () {
    testWidgets(
      'shows Akcent tab when enableAccentLab is true and hides safely without RangeError when toggled false',
      (tester) async {
        final fakePlayback = _FakeAccentAudioPlaybackService();
        final mockRecorder = MockAudioRecordingService();

        late ProviderContainer container;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appSettingsProvider.overrideWith(
                () => _FakeAppSettingsController(
                  const AppSettings(enableAccentLab: true),
                ),
              ),
              accentIdolsControllerProvider
                  .overrideWith(_FakeAccentIdolsController.new),
              availableAccentClipsProvider.overrideWith((_) async => const []),
              audioPlaybackServiceProvider.overrideWithValue(fakePlayback),
              audioRecordingServiceProvider.overrideWithValue(mockRecorder),
              collectionsControllerProvider
                  .overrideWith(_FakeCollectionsController.new),
            ],
            child: Builder(
              builder: (context) {
                container = ProviderScope.containerOf(context);
                return const MaterialApp(
                  home: MainNavigationScreen(),
                );
              },
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // 5. zakładka „Akcent” widoczna przy enableAccentLab: true.
        expect(find.text('Akcent'), findsOneWidget);

        // Przejdź na 5. zakładkę (indeks 4).
        await tester.tap(find.text('Akcent'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Accent Lab'), findsOneWidget);

        // Wyłącz flagę enableAccentLab podczas pobytu na 5. zakładce — brak RangeError.
        await container
            .read(appSettingsProvider.notifier)
            .updateSettings(const AppSettings(enableAccentLab: false));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('Akcent'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
