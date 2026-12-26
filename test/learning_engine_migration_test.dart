import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/services/learning_engine/learning_engine_migration_service.dart';
import 'package:language_islands_app/data/repositories/app_settings_repository.dart';
import 'package:language_islands_app/data/repositories/collection_repository.dart';
import 'package:language_islands_app/data/repositories/fsrs_state_repository.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late AppSettingsRepository settingsRepo;
  late CollectionRepository collectionRepo;
  late FsrsStateRepository fsrsRepo;
  late LearningEngineMigrationService service;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('migration_test_');
    settingsRepo = AppSettingsRepository(
      settingsFileOverride: File(p.join(tempDir.path, 'settings', 'app_settings.json')),
      apiKeysFileOverride: File(p.join(tempDir.path, 'settings', 'api_keys.local.json')),
    );
    collectionRepo = CollectionRepository(
      collectionsDirectoryOverride: Directory(p.join(tempDir.path, 'collections')),
    );
    fsrsRepo = FsrsStateRepository(docsDirProvider: () async => tempDir);
    service = LearningEngineMigrationService(
      settingsRepository: settingsRepo,
      collectionRepository: collectionRepo,
      fsrsStateRepository: fsrsRepo,
    );
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('checkStartupMigration auto-completes silently when no rated sentences exist', () async {
    await collectionRepo.updateCollection(
      const SentenceCollection(
        id: 'col_empty_ratings',
        title: 'Fresh Island',
        cefrLevel: 'A1',
        tags: ['test'],
        isCustomIsland: true,
        targetLanguage: 'ru',
        translationLanguage: 'pl',
        sentences: [
          Sentence(
            id: 's1',
            targetText: 'Привет',
            sourceText: 'Cześć',
            comprehensionScore: 0,
            speakingScore: 0,
            totalReps: 12,
          ),
        ],
      ),
    );

    final nowUtc = DateTime.utc(2026, 7, 1, 9, 0, 0);
    final check = await service.checkStartupMigration(nowUtc: nowUtc);

    expect(check.autoCompletedSilently, isTrue);
    expect(check.needsConfirmationDialog, isFalse);
    expect(check.ratedSentencesCount, 0);

    final settings = await settingsRepo.loadSettings();
    expect(settings.learningEngineMigrationVersion, 1);

    final snap = await fsrsRepo.loadSnapshot();
    expect(snap.migratedAtUtc, nowUtc);
    expect(snap.cards.length, 1);

    // Subsequent startup check is a no-op
    final secondCheck = await service.checkStartupMigration(nowUtc: nowUtc);
    expect(secondCheck.autoCompletedSilently, isFalse);
    expect(secondCheck.needsConfirmationDialog, isFalse);
  });

  test('checkStartupMigration asks confirmation when rated sentences exist, and executeCleanMigration preserves totalReps & metadata', () async {
    await collectionRepo.updateCollection(
      const SentenceCollection(
        id: 'col_existing',
        title: 'Moja Wyspa',
        cefrLevel: 'B1',
        tags: ['daily'],
        isCustomIsland: true,
        targetLanguage: 'ru',
        translationLanguage: 'pl',
        sentences: [
          Sentence(
            id: 's1',
            targetText: 'Как дела?',
            sourceText: 'Jak się masz?',
            comprehensionScore: 5,
            speakingScore: 4,
            totalReps: 42,
            targetAudioPath: 'audio_cache/s1.mp3',
            notes: 'Akcent na ostatnią sylabę',
            emojis: ['👋', '😊'],
          ),
          Sentence(
            id: 's2',
            targetText: 'Спасибо большое',
            sourceText: 'Bardzo dziękuję',
            comprehensionScore: 3,
            speakingScore: 0,
            totalReps: 19,
          ),
        ],
      ),
    );

    final check = await service.checkStartupMigration();
    expect(check.needsConfirmationDialog, isTrue);
    expect(check.autoCompletedSilently, isFalse);
    expect(check.ratedSentencesCount, 2);

    // Ratings must NOT be touched before confirmation
    final beforeExec = await collectionRepo.getById('col_existing');
    expect(beforeExec!.sentences[0].comprehensionScore, 5);
    expect(beforeExec.sentences[0].speakingScore, 4);

    final migrationUtc = DateTime.utc(2026, 7, 2, 12, 0, 0);
    final summary = await service.executeCleanMigration(nowUtc: migrationUtc);

    expect(summary.collectionsCount, 1);
    expect(summary.resetRatingsCount, 2);
    expect(summary.initializedCardsCount, 2);
    expect(summary.migratedAtUtc, migrationUtc);

    final afterExec = await collectionRepo.getById('col_existing');
    expect(afterExec, isNotNull);
    expect(afterExec!.sentences[0].comprehensionScore, 0);
    expect(afterExec.sentences[0].speakingScore, 0);
    expect(afterExec.sentences[0].totalReps, 42);
    expect(afterExec.sentences[0].targetAudioPath, 'audio_cache/s1.mp3');
    expect(afterExec.sentences[0].notes, 'Akcent na ostatnią sylabę');
    expect(afterExec.sentences[0].emojis, ['👋', '😊']);

    expect(afterExec.sentences[1].comprehensionScore, 0);
    expect(afterExec.sentences[1].speakingScore, 0);
    expect(afterExec.sentences[1].totalReps, 19);

    final settings = await settingsRepo.loadSettings();
    expect(settings.learningEngineMigrationVersion, 1);
    expect(settings.enableDailyPlan, isFalse); // Q4 default check

    final snap = await fsrsRepo.loadSnapshot();
    expect(snap.migratedAtUtc, migrationUtc);
    expect(snap.cards.length, 2);
    for (final rec in snap.cards.values) {
      expect(rec.card.state, fsrs.State.learning);
      expect(rec.card.due.isUtc, isTrue);
      expect(rec.cardId, greaterThan(0));
    }
  });

  test('AppSettings preserves enableDailyPlan=false default and learningEngineMigrationVersion round-trip', () {
    const defaults = AppSettings();
    expect(defaults.enableDailyPlan, isFalse);
    expect(defaults.learningEngineMigrationVersion, 0);

    final encoded = defaults
        .copyWith(enableDailyPlan: true, learningEngineMigrationVersion: 1)
        .toMap();
    final decoded = AppSettings.fromMap(encoded);
    expect(decoded.enableDailyPlan, isTrue);
    expect(decoded.learningEngineMigrationVersion, 1);
  });
}
