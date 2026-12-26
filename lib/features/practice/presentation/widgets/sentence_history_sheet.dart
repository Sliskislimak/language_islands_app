import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:language_islands_app/core/models/fsrs_card_record.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/session_telemetry.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';

Future<void> showSentenceHistorySheet(
  BuildContext context, {
  required Sentence sentence,
  String? collectionId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => SentenceHistorySheet(
      sentence: sentence,
      collectionId: collectionId,
    ),
  );
}

class SentenceHistorySheet extends ConsumerStatefulWidget {
  const SentenceHistorySheet({
    super.key,
    required this.sentence,
    this.collectionId,
  });

  final Sentence sentence;
  final String? collectionId;

  @override
  ConsumerState<SentenceHistorySheet> createState() =>
      _SentenceHistorySheetState();
}

class _SentenceHistorySheetState extends ConsumerState<SentenceHistorySheet> {
  late Future<List<RatingChangeEvent>> _eventsFuture;
  FsrsCardRecord? _fsrsRecord;

  @override
  void initState() {
    super.initState();
    _eventsFuture = _loadEvents();
    _loadFsrsRecord();
  }

  @override
  void didUpdateWidget(covariant SentenceHistorySheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sentence.id != widget.sentence.id ||
        oldWidget.collectionId != widget.collectionId) {
      _eventsFuture = _loadEvents();
      _fsrsRecord = null;
      _loadFsrsRecord();
    }
  }

  Future<List<RatingChangeEvent>> _loadEvents() {
    return ref.read(ratingHistoryRepositoryProvider).getEventsForSentence(
          widget.sentence.id,
          collectionId: widget.collectionId,
        );
  }

  Future<void> _loadFsrsRecord() async {
    try {
      final record = await ref.read(fsrsStateRepositoryProvider).getRecord(
            sentenceId: widget.sentence.id,
            collectionId: widget.collectionId,
          );
      if (!mounted) return;
      if (record != null) {
        setState(() => _fsrsRecord = record);
      }
    } catch (_) {
      // Brak lokalnego pliku lub izolowane środowisko testowe — pomijamy panel FSRS.
    }
  }

  static String formatLocalDateTime(DateTime dt) {
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  static String _formatFsrsState(fsrs.State state) {
    return switch (state) {
      fsrs.State.learning => 'Learning',
      fsrs.State.review => 'Review',
      fsrs.State.relearning => 'Relearning',
    };
  }

  @override
  Widget build(BuildContext context) {
    final sentence = widget.sentence;
    final maxHeight = MediaQuery.of(context).size.height * 0.8;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(
                    Icons.history_rounded,
                    color: AppTheme.sakuraPrimary,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Szczegóły i Historia Fiszki',
                      style: TextStyle(
                        color: AppTheme.textLight,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Zamknij',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppTheme.textMuted,
                      size: 20,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: FutureBuilder<List<RatingChangeEvent>>(
                  future: _eventsFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: AppTheme.sakuraPrimary,
                          ),
                        ),
                      );
                    }

                    final events = snapshot.data ?? const <RatingChangeEvent>[];
                    final fsrsRecord = _fsrsRecord;
                    final promotions =
                        events.where((e) => e.delta > 0).length;
                    final regressions =
                        events.where((e) => e.isRegression).length;
                    final lastRecallRtMs = events
                        .where((e) => e.revealLatencyMs != null)
                        .map((e) => e.revealLatencyMs!)
                        .firstOrNull;

                    return SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Treść zdania + badge źródła
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppTheme.bgDark,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppTheme.surfaceBorder),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  sentence.targetText,
                                  style: const TextStyle(
                                    color: AppTheme.textLight,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (sentence.sourceText.trim().isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    sentence.sourceText,
                                    style: const TextStyle(
                                      color: AppTheme.textMuted,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                                if (sentence.isNativeAudio) ...[
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.greenMatcha
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: AppTheme.greenMatcha
                                            .withValues(alpha: 0.45),
                                      ),
                                    ),
                                    child: Text(
                                      (sentence.audioSourceLabel
                                                  ?.trim()
                                                  .isNotEmpty ??
                                              false)
                                          ? 'Native · ${sentence.audioSourceLabel!.trim()}'
                                          : 'Native Audio',
                                      style: const TextStyle(
                                        color: AppTheme.greenMatcha,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Podsumowanie liczbowe
                          Row(
                            children: [
                              Expanded(
                                child: _StatTile(
                                  label: 'POWTÓRZENIA',
                                  value: '${sentence.totalReps}',
                                  accent: AppTheme.textLight,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _StatTile(
                                  label: 'SHADOWING',
                                  value: '${sentence.comprehensionScore}/5 ★',
                                  accent: AppTheme.sakuraPrimary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _StatTile(
                                  label: 'RECALL',
                                  value: '${sentence.speakingScore}/5 ★',
                                  accent: AppTheme.greenMatcha,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: _StatTile(
                                  label: 'AWANSE',
                                  value: '$promotions',
                                  accent: AppTheme.greenMatcha,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _StatTile(
                                  label: 'REGRESJE',
                                  value: '$regressions',
                                  accent: regressions > 0
                                      ? Colors.redAccent
                                      : AppTheme.textMuted,
                                ),
                              ),
                            ],
                          ),

                          if (fsrsRecord != null) ...[
                            const SizedBox(height: 14),
                            _FsrsSummaryPanel(
                              record: fsrsRecord,
                              retrievability: ref
                                  .read(fsrsReviewServiceProvider)
                                  .getRetrievability(fsrsRecord.card),
                              stateLabel:
                                  _formatFsrsState(fsrsRecord.card.state),
                              lastRevealLatencyMs: lastRecallRtMs,
                            ),
                          ],

                          const SizedBox(height: 16),

                          const Text(
                            'OŚ CZASU ZMIAN OCENY',
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: 8),

                          if (events.isEmpty)
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: AppTheme.bgDark,
                                borderRadius: BorderRadius.circular(10),
                                border:
                                    Border.all(color: AppTheme.surfaceBorder),
                              ),
                              child: const Text(
                                'Brak zapisanych zmian oceny dla tej fiszki',
                                style: TextStyle(
                                  color: AppTheme.textMuted,
                                  fontSize: 13,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            )
                          else
                            ...events.map((event) => _TimelineRow(event: event)),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FsrsSummaryPanel extends StatelessWidget {
  const _FsrsSummaryPanel({
    required this.record,
    required this.retrievability,
    required this.stateLabel,
    this.lastRevealLatencyMs,
  });

  final FsrsCardRecord record;
  final double retrievability;
  final String stateLabel;
  final int? lastRevealLatencyMs;

  @override
  Widget build(BuildContext context) {
    final hasReview = record.card.lastReview != null;
    final retentionText =
        hasReview ? '${(retrievability * 100).round()}%' : '—';
    final dueText = hasReview
        ? _SentenceHistorySheetState.formatLocalDateTime(record.card.due)
        : 'Nowa karta';

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.bgDark,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.surfaceBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'SILNIK PAMIĘCI (FSRS · SPEAKING)',
            style: TextStyle(
              color: AppTheme.textMuted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _FsrsMetricCell(
                  label: 'STAN',
                  value: stateLabel,
                  color: AppTheme.textLight,
                ),
              ),
              Expanded(
                child: _FsrsMetricCell(
                  label: 'RETENCJA R',
                  value: retentionText,
                  color: hasReview ? AppTheme.greenMatcha : AppTheme.textMuted,
                ),
              ),
              if (lastRevealLatencyMs != null)
                Expanded(
                  child: _FsrsMetricCell(
                    label: 'OSTATNI RT',
                    value: '$lastRevealLatencyMs ms',
                    color: AppTheme.textLight,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Następna powtórka: $dueText',
            style: const TextStyle(
              color: AppTheme.textMuted,
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _FsrsMetricCell extends StatelessWidget {
  const _FsrsMetricCell({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppTheme.textMuted,
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.bgDark,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.surfaceBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppTheme.textMuted,
              fontSize: 10,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: accent,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.event});

  final RatingChangeEvent event;

  @override
  Widget build(BuildContext context) {
    final isRecall = event.mode == 'recall';
    final modeLabel = isRecall ? 'Recall' : 'Shadowing';
    final delta = event.delta;
    final deltaText = delta > 0
        ? '+$delta'
        : (event.isRegression ? '$delta · Regresja' : '0 · Potwierdzenie');
    final deltaColor = delta > 0
        ? AppTheme.greenMatcha
        : (event.isRegression ? Colors.redAccent : AppTheme.textMuted);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.bgDark,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: event.isMasteryLoss
              ? Colors.redAccent.withValues(alpha: 0.55)
              : AppTheme.surfaceBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                _SentenceHistorySheetState.formatLocalDateTime(event.timestamp),
                style: const TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 11,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppTheme.surfaceBorder),
                ),
                child: Text(
                  modeLabel,
                  style: const TextStyle(
                    color: AppTheme.textLight,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                '${event.previousStars}★ → ${event.newStars}★',
                style: const TextStyle(
                  color: AppTheme.textLight,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                deltaText,
                style: TextStyle(
                  color: deltaColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (event.revealLatencyMs != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppTheme.surfaceBorder),
                  ),
                  child: Text(
                    'RT: ${event.revealLatencyMs} ms',
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (event.wasRtDegraded)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.yellowPrompt.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: AppTheme.yellowPrompt.withValues(alpha: 0.5),
                    ),
                  ),
                  child: const Text(
                    'RT → Good',
                    style: TextStyle(
                      color: AppTheme.yellowPrompt,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              if (event.isMasteryLoss)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: Colors.redAccent.withValues(alpha: 0.5),
                    ),
                  ),
                  child: const Text(
                    'Utrata 5★',
                    style: TextStyle(
                      color: Colors.redAccent,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
