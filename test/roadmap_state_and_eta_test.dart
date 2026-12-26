import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/data/repositories/roadmap_state_repository.dart';

void main() {
  late Directory tempDir;
  late RoadmapStateRepository repo;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('roadmap_state_test_');
    repo = RoadmapStateRepository(docsDirProvider: () async => tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('12 methodological stages exist and cover months 1..3', () {
    expect(RoadmapStageDefinition.allStages.length, 12);
    expect(RoadmapStageDefinition.forStage(1).monthNumber, 1);
    expect(RoadmapStageDefinition.forStage(5).monthNumber, 2);
    expect(RoadmapStageDefinition.forStage(12).monthNumber, 3);
  });

  test('ETA calculation handles 0 active days gracefully and computes 14-day pace accurately', () {
    final nowLocal = DateTime(2026, 7, 15, 10, 0);

    // Edge case: 0 active days -> null ETA + neutral fallback label
    final emptyState = LanguageRoadmapState.initial('ru');
    expect(emptyState.activeDaysInLast14Days(nowLocal), 0);
    expect(emptyState.estimatedCalendarDaysRemaining(nowLocal), isNull);
    expect(
      emptyState.formatProgressLine(nowLocal),
      'Etap 1/12 · Dni aktywne: 0/90 · Prognoza: zbieranie tempa',
    );

    // 7 active days in the last 14 days (pace 0.5 day/day) -> 83 remaining / 0.5 = 166 calendar days
    final sevenDays = List.generate(
      7,
      (i) => LanguageRoadmapState.formatLocalDateKey(
        nowLocal.subtract(Duration(days: i * 2)),
      ),
    );
    final activeState = emptyState.copyWith(
      currentStage: 2,
      activeDates: sevenDays,
    );
    expect(activeState.activeDaysInLast14Days(nowLocal), 7);
    expect(activeState.estimatedCalendarDaysRemaining(nowLocal), 166);
    expect(
      activeState.formatProgressLine(nowLocal),
      'Etap 2/12 · Dni aktywne: 7/90 · Prognoza: ~166 dni',
    );
  });

  test('RoadmapStateRepository persists stages, checklist toggles, and isolates per language', () async {
    await repo.toggleChecklistItem(languageCode: 'ru', itemId: 's1_schedule');
    await repo.advanceStage(languageCode: 'ru');
    await repo.recordActiveDates(
      languageCode: 'ru',
      dateKeys: const ['2026-07-10', '2026-07-12'],
    );

    final repo2 = RoadmapStateRepository(docsDirProvider: () async => tempDir);
    final ru = await repo2.loadForLanguage('ru');
    final ja = await repo2.loadForLanguage('ja');

    expect(ru.currentStage, 2);
    expect(ru.completedChecklistItemIds, contains('s1_schedule'));
    expect(ru.activeDates, ['2026-07-10', '2026-07-12']);

    expect(ja.currentStage, 1);
    expect(ja.completedChecklistItemIds, isEmpty);
    expect(ja.activeDates, isEmpty);
  });
}
