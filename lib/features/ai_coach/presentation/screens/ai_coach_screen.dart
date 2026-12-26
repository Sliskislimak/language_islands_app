import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/ai_coach_models.dart';
import 'package:language_islands_app/core/models/app_language.dart';
import 'package:language_islands_app/core/models/daily_plan_override.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/ai_coach/ai_coach_service.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/ai_coach/providers/ai_coach_controller.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';
import 'package:language_islands_app/features/practice/presentation/practice_session_screen.dart';
import 'package:language_islands_app/features/settings/providers/app_settings_controller.dart';

class AiCoachScreen extends ConsumerWidget {
  const AiCoachScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coachState = ref.watch(aiCoachControllerProvider);
    final settings = ref.watch(appSettingsProvider).valueOrNull;
    final keys = ref.watch(localApiKeysProvider).valueOrNull;
    final oracleConfigured = (settings?.oracleServerUrl.trim().isNotEmpty ?? false) &&
        (keys?.oracleAuthToken.trim().isNotEmpty ?? false);

    final rawActiveLang =
        ref.watch(defaultTargetLanguageProvider).valueOrNull ?? 'ja';
    final activeLang = rawActiveLang.trim().toLowerCase().isEmpty
        ? 'ja'
        : rawActiveLang.trim().toLowerCase();
    final langObj = AppLanguage.fromCode(activeLang);
    final langBadge = langObj != null
        ? '${langObj.flagEmoji} ${langObj.code.toUpperCase()}'
        : activeLang.toUpperCase();

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      appBar: AppBar(
        backgroundColor: AppTheme.bgDark,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'AI Coach',
              style: TextStyle(
                color: AppTheme.textLight,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.surfaceBorder),
              ),
              child: Text(
                langBadge,
                style: const TextStyle(
                  color: AppTheme.sakuraPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Odśwież telemetrię i raporty',
            icon: const Icon(Icons.refresh_rounded, color: AppTheme.textMuted),
            onPressed: () =>
                unawaited(ref.read(aiCoachControllerProvider.notifier).refresh()),
          ),
        ],
      ),
      body: SafeArea(
        child: coachState.isLoading
            ? const Center(
                child: CircularProgressIndicator(color: AppTheme.sakuraPrimary),
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // 1. Górny pasek metryk (ostatnie 14 dni)
                  _buildMetricsStrip(coachState.metrics),
                  const SizedBox(height: 12),

                  // 2. Komunikaty błędów / info
                  if (coachState.errorMessage != null) ...[
                    _buildBanner(
                      text: coachState.errorMessage!,
                      color: Colors.redAccent,
                      icon: Icons.error_outline_rounded,
                    ),
                    const SizedBox(height: 12),
                  ] else if (coachState.infoMessage != null) ...[
                    _buildBanner(
                      text: coachState.infoMessage!,
                      color: AppTheme.greenMatcha,
                      icon: Icons.check_circle_outline_rounded,
                    ),
                    const SizedBox(height: 12),
                  ],

                  // 2b. Podgląd aktywnego nadpisania planu (daily_plan_override.json)
                  if (coachState.activeOverride != null) ...[
                    _buildActiveOverrideCard(
                      ref: ref,
                      override: coachState.activeOverride!,
                    ),
                    const SizedBox(height: 12),
                  ],

                  // 3. Sekcja akcji (Oracle + Tryb darmowy / schowek)
                  _buildActionsCard(
                    context: context,
                    ref: ref,
                    coachState: coachState,
                    oracleConfigured: oracleConfigured,
                  ),
                  const SizedBox(height: 12),

                  // 4. Karta aktywnego planu następnej sesji
                  if (coachState.latestReportWithPlan != null) ...[
                    _buildActivePlanCard(
                      context: context,
                      ref: ref,
                      report: coachState.latestReportWithPlan!,
                    ),
                    const SizedBox(height: 12),
                  ],

                  // 5. Archiwum raportów
                  _buildReportsArchive(context, ref, coachState.reports),
                ],
              ),
      ),
    );
  }

  Widget _buildMetricsStrip(AiCoachMetrics14d metrics) {
    return Row(
      children: [
        Expanded(
          child: _MetricTile(
            label: 'SESJE',
            value: '${metrics.sessionsCount}',
            accent: AppTheme.textLight,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _MetricTile(
            label: 'REGRESJE (5★↓)',
            value: '${metrics.masteryLossesCount}',
            accent: metrics.masteryLossesCount > 0
                ? Colors.redAccent
                : AppTheme.textMuted,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _MetricTile(
            label: 'AWANSE (5★)',
            value: '${metrics.promotedToFiveCount}',
            accent: AppTheme.greenMatcha,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _MetricTile(
            label: 'ZMĘCZENIE UST',
            value: '${metrics.jawFatigueCount}',
            accent: metrics.jawFatigueCount > 0
                ? AppTheme.yellowPrompt
                : AppTheme.textMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildBanner({
    required String text,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveOverrideCard({
    required WidgetRef ref,
    required DailyPlanOverride override,
  }) {
    final notifier = ref.read(aiCoachControllerProvider.notifier);
    return Container(
      key: const ValueKey('ai_coach_active_override_card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppTheme.yellowPrompt.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.event_note_outlined,
                color: AppTheme.yellowPrompt,
                size: 16,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Korekta planu na ${override.targetDateKey}: ${override.recommendation.title}',
                  style: const TextStyle(
                    color: AppTheme.textLight,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey('ai_coach_clear_override_button'),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.textMuted,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => unawaited(notifier.clearActiveOverride()),
                child: const Text(
                  'Usuń nadpisanie',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          if (override.note != null && override.note!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Notatka: ${override.note!.trim()}',
              style: const TextStyle(
                color: AppTheme.textMuted,
                fontSize: 12,
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            override.recommendation.rationale,
            style: const TextStyle(
              color: AppTheme.textMuted,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionsCard({
    required BuildContext context,
    required WidgetRef ref,
    required AiCoachState coachState,
    required bool oracleConfigured,
  }) {
    final notifier = ref.read(aiCoachControllerProvider.notifier);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.surfaceBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Analiza i planowanie (14 dni)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.textLight,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (coachState.isRequestingOracle) ...[
                const SizedBox(width: 8),
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.sakuraPrimary,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          TextFormField(
            key: const ValueKey('ai_coach_tomorrow_note_field'),
            initialValue: coachState.tomorrowNote,
            onChanged: notifier.setTomorrowNote,
            maxLines: 2,
            minLines: 1,
            style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
            decoration: InputDecoration(
              labelText: 'Notatka na jutro (opcjonalnie)',
              labelStyle: const TextStyle(
                color: AppTheme.textMuted,
                fontSize: 12,
              ),
              hintText: 'np. Jutro 3h pociągu, mało czasu wieczorem',
              hintStyle: TextStyle(
                color: AppTheme.textMuted.withValues(alpha: 0.6),
                fontSize: 12,
              ),
              isDense: true,
              filled: true,
              fillColor: AppTheme.bgDark,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: AppTheme.surfaceBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: AppTheme.surfaceBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: AppTheme.sakuraPrimary),
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (oracleConfigured) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.sakuraPrimary,
                foregroundColor: AppTheme.bgDark,
              ),
              onPressed: coachState.isRequestingOracle
                  ? null
                  : () => unawaited(
                        notifier.requestOracleReport(action: 'dynamics_report'),
                      ),
              icon: const Icon(Icons.analytics_outlined, size: 18),
              label: const Text('Raport Dynamiki (Oracle)'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.surfaceElevated,
                foregroundColor: AppTheme.textLight,
              ),
              onPressed: coachState.isRequestingOracle
                  ? null
                  : () => unawaited(
                        notifier.requestOracleReport(
                          action: 'next_session_plan',
                        ),
                      ),
              icon: const Icon(
                Icons.playlist_play_rounded,
                size: 20,
                color: AppTheme.greenMatcha,
              ),
              label: const Text('Zaplanuj Następną Sesję (Oracle)'),
            ),
            const SizedBox(height: 10),
          ] else ...[
            const Text(
              'Serwer Oracle Cloud nie jest skonfigurowany — możesz korzystać z trybu offline / zewnętrznego czatu AI:',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.textLight,
              side: const BorderSide(color: AppTheme.surfaceBorder),
            ),
            onPressed: () async {
              final prompt = await notifier.buildClipboardPromptText();
              await Clipboard.setData(ClipboardData(text: prompt));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Skopiowano zanonimizowany JSON + prompt do schowka.',
                  ),
                ),
              );
            },
            icon: const Icon(Icons.copy_all_rounded, size: 17),
            label: const Text('Kopiuj JSON + prompt'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.greenMatcha,
              side: const BorderSide(color: AppTheme.surfaceBorder),
            ),
            onPressed: () => _showPastePlanDialog(context, ref),
            icon: const Icon(Icons.paste_rounded, size: 17),
            label: const Text('Wklej plan JSON'),
          ),
        ],
      ),
    );
  }

  Widget _buildActivePlanCard({
    required BuildContext context,
    required WidgetRef ref,
    required AiCoachReport report,
  }) {
    final plan = report.nextSessionPlan!;
    final modeLabel =
        plan.recommendedMode == PracticeMode.recall ? 'Active Recall' : 'Shadowing';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppTheme.greenMatcha.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Plan następnej sesji',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.greenMatcha,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '$modeLabel · ${plan.focusSentenceIds.length} zdań',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _PlanChip('Reps: ${plan.recommendedReps}'),
              _PlanChip('Tempo: ${plan.recommendedSpeed.toStringAsFixed(1)}x'),
              _PlanChip('Pauza: ${(plan.recommendedPauseMs / 1000).toStringAsFixed(1)}s'),
              if (plan.recommendedWarmupMinutes > 0)
                _PlanChip('Warmup: ${plan.recommendedWarmupMinutes} min'),
            ],
          ),
          if (plan.coachRationale.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              plan.coachRationale,
              style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.greenMatcha,
              foregroundColor: AppTheme.bgDark,
            ),
            onPressed: () => _launchPlan(context, ref, plan),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text(
              'Uruchom tę sesję',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReportsArchive(
    BuildContext context,
    WidgetRef ref,
    List<AiCoachReport> reports,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.surfaceBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Archiwum raportów (${reports.length})',
            style: const TextStyle(
              color: AppTheme.textLight,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          if (reports.isEmpty)
            const Text(
              'Brak zapisanych raportów. Uruchom analizę Oracle lub skopiuj JSON + prompt i wklej plan.',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
            )
          else
            ...reports.map((report) {
              final dt = report.createdAt.toLocal();
              final dateStr =
                  '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
                  '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: AppTheme.bgDark,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.surfaceBorder),
                ),
                child: ExpansionTile(
                  tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                  childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  collapsedIconColor: AppTheme.textMuted,
                  iconColor: AppTheme.sakuraPrimary,
                  title: Text(
                    _reportTypeLabel(report.reportType),
                    style: const TextStyle(
                      color: AppTheme.textLight,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    '$dateStr · Sesje: ${report.sessionsAnalyzed} · Regresje: ${report.regressionsAnalyzed}',
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                    ),
                  ),
                  children: [
                    if (report.summaryMarkdown.isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          report.summaryMarkdown,
                          style: const TextStyle(
                            color: AppTheme.textLight,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    if (report.keyFindings.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ...report.keyFindings.map(
                        (f) => Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Text(
                              '• $f',
                              style: const TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (report.nextSessionPlan != null)
                          TextButton.icon(
                            onPressed: () => _launchPlan(
                              context,
                              ref,
                              report.nextSessionPlan!,
                            ),
                            icon: const Icon(
                              Icons.play_arrow_rounded,
                              size: 18,
                              color: AppTheme.greenMatcha,
                            ),
                            label: const Text(
                              'Uruchom plan',
                              style: TextStyle(color: AppTheme.greenMatcha),
                            ),
                          ),
                        TextButton.icon(
                          onPressed: () => unawaited(
                            ref
                                .read(aiCoachControllerProvider.notifier)
                                .deleteReport(report.id),
                          ),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: Colors.redAccent,
                          ),
                          label: const Text(
                            'Usuń',
                            style: TextStyle(color: Colors.redAccent),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  static String _reportTypeLabel(String type) {
    return switch (type) {
      'dynamics_report' => 'Raport Dynamiki (Oracle)',
      'next_session_plan' => 'Plan Następnej Sesji (Oracle)',
      'manual_import' => 'Zaimportowany Plan JSON',
      _ => type,
    };
  }

  Future<void> _launchPlan(
    BuildContext context,
    WidgetRef ref,
    NextSessionPlan plan,
  ) async {
    try {
      final collections =
          ref.read(collectionsControllerProvider).valueOrNull ??
              await ref.read(collectionRepositoryProvider).loadAll();
      final target = AiCoachController.resolveLaunchTarget(plan, collections);
      if (!context.mounted) return;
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
      // Po powrocie z sesji odśwież metryki telemetrii.
      unawaited(ref.read(aiCoachControllerProvider.notifier).refresh());
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Bad state: ', '')),
        ),
      );
    }
  }

  Future<void> _showPastePlanDialog(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: AppTheme.surface,
              title: const Text(
                'Wklej plan JSON z czatu AI',
                style: TextStyle(color: AppTheme.textLight, fontSize: 16),
              ),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: controller,
                      maxLines: 8,
                      style: const TextStyle(
                        color: AppTheme.textLight,
                        fontSize: 12,
                        fontFamily: 'monospace',
                      ),
                      decoration: const InputDecoration(
                        hintText: '{ "nextSessionPlan": { ... } }',
                        hintStyle: TextStyle(color: AppTheme.textMuted),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        error!,
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Anuluj'),
                ),
                FilledButton(
                  onPressed: () async {
                    try {
                      await ref
                          .read(aiCoachControllerProvider.notifier)
                          .importManualPlanJson(controller.text);
                      if (!dialogContext.mounted) return;
                      Navigator.of(dialogContext).pop();
                    } on AiCoachException catch (e) {
                      setDialogState(() => error = e.message);
                    } catch (e) {
                      setDialogState(() => error = e.toString());
                    }
                  },
                  child: const Text('Zapisz plan'),
                ),
              ],
            );
          },
        );
      },
    );

    controller.dispose();
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.surfaceBorder),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              color: accent,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppTheme.textMuted,
              fontSize: 9,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanChip extends StatelessWidget {
  const _PlanChip(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.bgDark,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppTheme.surfaceBorder),
      ),
      child: Text(
        text,
        style: const TextStyle(color: AppTheme.textLight, fontSize: 12),
      ),
    );
  }
}
