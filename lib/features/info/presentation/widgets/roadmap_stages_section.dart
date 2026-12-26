import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/daily_plan/providers/daily_plan_controller.dart';

/// Sekcja 12-etapowego rozciągalnego planu 90 dni w `StudyPlansScreen`.
///
/// Chroniona flagą `enableDailyPlan == true`. Estetyka terminala / SDT:
/// neutralny pasek postępu z ETA z ostatnich 14 dni, brak czerwonych opóźnień
/// i ręczna decyzja użytkownika o przejściu do kolejnego etapu.
class RoadmapStagesSection extends ConsumerWidget {
  const RoadmapStagesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roadmapAsync = ref.watch(roadmapStateProvider);
    final collections = ref.watch(collectionsControllerProvider).valueOrNull ??
        const <SentenceCollection>[];

    return roadmapAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (roadmap) {
        final stage = roadmap.stageDefinition;
        final langCollections = collections
            .where(
              (c) =>
                  c.effectiveTargetLanguage.trim().toLowerCase() ==
                  roadmap.languageCode.trim().toLowerCase(),
            )
            .toList();
        final gates = stage.evaluateGates(languageCollections: langCollections);
        final progressRatio =
            (roadmap.activeDates.length / LanguageRoadmapState.targetActiveDays)
                .clamp(0.0, 1.0);
        final progressLine = roadmap.formatProgressLine(DateTime.now());

        return Container(
          key: const ValueKey('roadmap_stages_section'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.surfaceBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.route_rounded,
                    size: 16,
                    color: AppTheme.sakuraPrimary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'ROZCIĄGALNY PLAN 12 ETAPÓW (${roadmap.languageCode.toUpperCase()})',
                      style: const TextStyle(
                        color: AppTheme.sakuraPrimary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                progressLine,
                style: const TextStyle(
                  color: AppTheme.textLight,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progressRatio,
                  minHeight: 6,
                  backgroundColor: AppTheme.bgDark,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppTheme.greenMatcha,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                stage.title,
                style: const TextStyle(
                  color: AppTheme.textLight,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                stage.focusSummary,
                style: const TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'ZADANIA POZA APLIKACJĄ',
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 6),
              ...stage.checklist.map((item) {
                final done =
                    roadmap.completedChecklistItemIds.contains(item.id);
                return InkWell(
                  onTap: () => ref
                      .read(roadmapStateProvider.notifier)
                      .toggleChecklistItem(item.id),
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          done
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          size: 18,
                          color: done
                              ? AppTheme.greenMatcha
                              : AppTheme.textMuted,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.label,
                            style: TextStyle(
                              color: done
                                  ? AppTheme.textMuted
                                  : AppTheme.textLight,
                              fontSize: 12.5,
                              decoration: done
                                  ? TextDecoration.lineThrough
                                  : TextDecoration.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
              if (gates.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'BRAMKI PRZEJŚCIA (Z DANYCH APLIKACJI)',
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 6),
                ...gates.map(
                  (g) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Icon(
                          g.isMet
                              ? Icons.check_circle_outline_rounded
                              : Icons.radio_button_unchecked_rounded,
                          size: 15,
                          color: g.isMet
                              ? AppTheme.greenMatcha
                              : AppTheme.textMuted,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            g.label,
                            style: const TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        Text(
                          '${g.currentDisplay} / ${g.targetDisplay}',
                          style: TextStyle(
                            color: g.isMet
                                ? AppTheme.greenMatcha
                                : AppTheme.textLight,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  if (roadmap.canAdvanceStage)
                    FilledButton(
                      key: const ValueKey('roadmap_advance_stage_button'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.sakuraPrimary,
                        foregroundColor: AppTheme.bgDark,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => ref
                          .read(roadmapStateProvider.notifier)
                          .advanceToNextStage(),
                      child: Text(
                        'Przejdź do Etapu ${roadmap.currentStage + 1}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  else
                    const Text(
                      'Etap 12/12 — tryb utrzymaniowy',
                      style: TextStyle(
                        color: AppTheme.greenMatcha,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  const SizedBox(width: 8),
                  if (roadmap.canAdvanceStage)
                    OutlinedButton(
                      key: const ValueKey('roadmap_stay_button'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.textMuted,
                        side: const BorderSide(color: AppTheme.surfaceBorder),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: AppTheme.surfaceElevated,
                            content: Text(
                              'Zostajesz w Etapie ${roadmap.currentStage} — bez presji czasu.',
                              style: const TextStyle(color: AppTheme.textLight),
                            ),
                          ),
                        );
                      },
                      child: const Text(
                        'Zostań',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
