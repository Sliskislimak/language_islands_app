import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/data/repositories/plan_feedback_repository.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late PlanFeedbackRepository repo;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('plan_feedback_test_');
    repo = PlanFeedbackRepository(docsDirProvider: () async => tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('records accepted, swapped, and dismissed events atomically and filters by language', () async {
    final t1 = DateTime.utc(2026, 7, 10, 8, 0);
    final t2 = DateTime.utc(2026, 7, 10, 13, 0);
    final t3 = DateTime.utc(2026, 7, 10, 21, 0);

    await repo.recordEvent(
      PlanFeedbackEvent(
        suggestionId: 'sug_1',
        ruleId: 'morning_sleep_consolidation',
        languageCode: 'ru',
        dataBasis: '6 zdań <4★',
        timestampUtc: t1,
        action: PlanFeedbackAction.accepted,
      ),
    );
    await repo.recordEvent(
      PlanFeedbackEvent(
        suggestionId: 'sug_2',
        ruleId: 'active_recall_priority',
        languageCode: 'ru',
        dataBasis: '5 należnych FSRS',
        timestampUtc: t2,
        action: PlanFeedbackAction.swapped,
        chosenAlternative: 'alt_light_shadowing',
      ),
    );
    await repo.recordEvent(
      PlanFeedbackEvent(
        suggestionId: 'sug_3',
        ruleId: 'cold_start',
        languageCode: 'ja',
        dataBasis: '0 powtórzeń',
        timestampUtc: t3,
        action: PlanFeedbackAction.dismissed,
      ),
    );

    final file = File(p.join(tempDir.path, 'logs', 'plan_feedback.json'));
    expect(await file.exists(), isTrue);

    final repo2 = PlanFeedbackRepository(docsDirProvider: () async => tempDir);
    final ruEvents = await repo2.eventsForLanguage('ru');
    final jaEvents = await repo2.eventsForLanguage('ja');

    expect(ruEvents.length, 2);
    expect(ruEvents.first.action, PlanFeedbackAction.swapped);
    expect(ruEvents.first.chosenAlternative, 'alt_light_shadowing');
    expect(ruEvents.last.action, PlanFeedbackAction.accepted);

    expect(jaEvents.length, 1);
    expect(jaEvents.first.action, PlanFeedbackAction.dismissed);
  });
}
