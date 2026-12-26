import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/daily_plan/providers/daily_plan_controller.dart';
import 'package:language_islands_app/features/practice/presentation/practice_session_screen.dart';

/// Kompaktowa karta „Na teraz” (SDT, estetyka terminala, zero gamifikacji).
///
/// Osadzana nad listą w `CollectionsScreen` wyłącznie gdy `enableDailyPlan == true`.
class NowRecommendationCard extends ConsumerWidget {
  const NowRecommendationCard({
    super.key,
    this.onRequestImport,
  });

  final VoidCallback? onRequestImport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final planAsync = ref.watch(dailyPlanProvider);
    final roadmap = ref.watch(roadmapStateProvider).valueOrNull;

    return planAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (viewState) {
        if (viewState.isDismissedForCurrentSlot) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: Container(
              key: const ValueKey('now_card_dismissed_bar'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.surfaceBorder),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.terminal_rounded,
                    size: 16,
                    color: AppTheme.textMuted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Plan „Na teraz” zwinięty na ten slot',
                      style: const TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('now_card_restore_button'),
                    onPressed: () => ref
                        .read(dailyPlanProvider.notifier)
                        .restoreForCurrentSlot(),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      'Pokaż',
                      style: TextStyle(
                        color: AppTheme.sakuraPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final rec = viewState.activeRecommendation;
        final nextChecklistItem = roadmap?.nextPendingChecklistItem;

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Container(
            key: const ValueKey('now_recommendation_card'),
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
                      Icons.terminal_rounded,
                      size: 15,
                      color: AppTheme.sakuraPrimary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      viewState.showingAlternative
                          ? 'NA TERAZ · ALTERNATYWA'
                          : 'NA TERAZ',
                      style: const TextStyle(
                        color: AppTheme.sakuraPrimary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const Spacer(),
                    Flexible(
                      child: Text(
                        viewState.result.slotWindowLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  rec.title,
                  style: const TextStyle(
                    color: AppTheme.textLight,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  rec.rationale,
                  style: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.bgDark,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppTheme.surfaceBorder),
                  ),
                  child: Text(
                    'Podstawa: ${rec.dataBasis}',
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                    ),
                  ),
                ),
                if (rec.advisoryNote != null &&
                    rec.advisoryNote!.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Uwaga: ${rec.advisoryNote!}',
                    style: const TextStyle(
                      color: AppTheme.yellowPrompt,
                      fontSize: 11.5,
                    ),
                  ),
                ],
                if (nextChecklistItem != null) ...[
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () => ref
                        .read(roadmapStateProvider.notifier)
                        .toggleChecklistItem(nextChecklistItem.id),
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.check_box_outline_blank_rounded,
                            size: 16,
                            color: AppTheme.textMuted,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Etap ${roadmap!.currentStage}: ${nextChecklistItem.label}',
                              style: const TextStyle(
                                color: AppTheme.textLight,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    FilledButton(
                      key: const ValueKey('now_card_accept_button'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.sakuraPrimary,
                        foregroundColor: AppTheme.bgDark,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () async {
                        if (rec.requiresImport) {
                          onRequestImport?.call();
                          return;
                        }
                        try {
                          final target = await ref
                              .read(dailyPlanProvider.notifier)
                              .acceptAndResolveLaunchTarget(rec);
                          if (target == null || !context.mounted) return;
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => PracticeSessionScreen(
                                collection: target.collection,
                                focusSentenceIds: target.focusSentenceIds.isEmpty
                                    ? null
                                    : target.focusSentenceIds,
                                preset: target.preset,
                                sentenceOwnerCollectionIds:
                                    target.sentenceOwnerCollectionIds.isEmpty
                                        ? null
                                        : target.sentenceOwnerCollectionIds,
                              ),
                            ),
                          );
                        } catch (e) {
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: AppTheme.surfaceElevated,
                              content: Text(
                                'Nie udało się uruchomić sesji: $e',
                                style:
                                    const TextStyle(color: AppTheme.textLight),
                              ),
                            ),
                          );
                        }
                      },
                      child: Text(
                        rec.requiresImport ? 'Importuj' : 'Uruchom',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      key: const ValueKey('now_card_swap_button'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.textLight,
                        side: const BorderSide(color: AppTheme.surfaceBorder),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () =>
                          ref.read(dailyPlanProvider.notifier).swap(),
                      child: const Text(
                        'Zmień',
                        style: TextStyle(fontSize: 12.5),
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      key: const ValueKey('now_card_dismiss_button'),
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.textMuted,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => ref
                          .read(dailyPlanProvider.notifier)
                          .dismissForCurrentSlot(),
                      child: const Text(
                        'Pomiń',
                        style: TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
