import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:language_islands_app/core/models/fsrs_card_record.dart';
import 'package:language_islands_app/data/repositories/fsrs_state_repository.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late FsrsStateRepository repo;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('fsrs_repo_test_');
    repo = FsrsStateRepository(docsDirProvider: () async => tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('computeFnv1a31 always produces positive non-zero 31-bit integer', () {
    for (final sample in ['', 'a', 'col1::s1', 'col2::s2', '日本語::文1']) {
      final id = FsrsStateRepository.computeFnv1a31(sample);
      expect(id, greaterThan(0));
      expect(id, lessThanOrEqualTo(0x7FFFFFFF));
    }
    expect(
      FsrsStateRepository.computeFnv1a31('col1::s1'),
      equals(FsrsStateRepository.computeFnv1a31('col1::s1')),
    );
  });

  test('resolveCollisionFreeCardId resolves hash collisions deterministically', () {
    const keyA = 'colA::s1';
    const keyB = 'colB::s2';
    final hashB = FsrsStateRepository.computeFnv1a31(keyB);

    // Pre-occupy hashB with keyA to simulate collision
    final existing = <String, FsrsCardRecord>{
      keyA: FsrsCardRecord.initial(
        collectionId: 'colA',
        sentenceId: 's1',
        languageCode: 'ru',
        cardId: hashB,
      ),
    };

    final allocated = FsrsStateRepository.resolveCollisionFreeCardId(
      compositeKey: keyB,
      existingCards: existing,
    );
    expect(allocated, isNot(equals(hashB)));
    expect(allocated, greaterThan(0));
    expect(allocated, lessThanOrEqualTo(0x7FFFFFFF));
  });

  test('persists UTC card records atomically and reloads cleanly from disk', () async {
    final nowUtc = DateTime.utc(2026, 6, 15, 14, 30, 0);
    final cardId = await repo.allocateCardId(
      collectionId: 'col_ru',
      sentenceId: 'sent_1',
    );
    final record = FsrsCardRecord(
      collectionId: 'col_ru',
      sentenceId: 'sent_1',
      languageCode: 'ru',
      cardId: cardId,
      card: fsrs.Card(
        cardId: cardId,
        state: fsrs.State.review,
        step: null,
        stability: 5.0,
        difficulty: 4.5,
        due: nowUtc.add(const Duration(days: 3)),
        lastReview: nowUtc,
      ),
      lastRecallAtUtc: nowUtc,
      lastRevealLatencyMs: 1850,
      rtDegradedCount: 1,
    );

    await repo.upsertRecord(record);

    final stateFile = File(p.join(tempDir.path, 'logs', 'fsrs_state.json'));
    expect(await stateFile.exists(), isTrue);

    // Fresh repository instance reading from disk
    final repo2 = FsrsStateRepository(docsDirProvider: () async => tempDir);
    final loaded = await repo2.getRecord(
      collectionId: 'col_ru',
      sentenceId: 'sent_1',
    );
    expect(loaded, isNotNull);
    expect(loaded!.cardId, cardId);
    expect(loaded.card.state, fsrs.State.review);
    expect(loaded.card.stability, 5.0);
    expect(loaded.card.difficulty, 4.5);
    expect(loaded.card.due.isUtc, isTrue);
    expect(loaded.card.lastReview?.isUtc, isTrue);
    expect(loaded.lastRevealLatencyMs, 1850);
    expect(loaded.rtDegradedCount, 1);

    // Language isolation check
    final ruCards = await repo2.recordsForLanguage('ru');
    final jaCards = await repo2.recordsForLanguage('ja');
    expect(ruCards.length, 1);
    expect(jaCards, isEmpty);
  });

  test('resetAndMarkMigrated persists migratedAtUtc and clears old cards', () async {
    final cardId = await repo.allocateCardId(
      collectionId: 'col1',
      sentenceId: 's1',
    );
    await repo.upsertRecord(
      FsrsCardRecord.initial(
        collectionId: 'col1',
        sentenceId: 's1',
        languageCode: 'ja',
        cardId: cardId,
      ),
    );

    final migrationTime = DateTime.utc(2026, 7, 1, 8, 0, 0);
    await repo.resetAndMarkMigrated(migratedAtUtc: migrationTime);

    final repo2 = FsrsStateRepository(docsDirProvider: () async => tempDir);
    final snap = await repo2.loadSnapshot();
    expect(snap.migratedAtUtc, migrationTime);
    expect(snap.cards, isEmpty);
  });
}
