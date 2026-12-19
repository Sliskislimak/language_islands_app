import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/azure_tts_service.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';

Future<void> showPrefetchAudioDialog(
  BuildContext context,
  SentenceCollection collection,
) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PrefetchAudioDialog(collection: collection),
  );
}

class _PrefetchAudioDialog extends ConsumerStatefulWidget {
  const _PrefetchAudioDialog({required this.collection});

  final SentenceCollection collection;

  @override
  ConsumerState<_PrefetchAudioDialog> createState() =>
      _PrefetchAudioDialogState();
}

class _PrefetchAudioDialogState extends ConsumerState<_PrefetchAudioDialog> {
  bool _includeTranslation = false;
  bool _isEstimating = true;
  bool _isRunning = false;
  bool _isDone = false;

  AppSettings _settings = const AppSettings();
  LocalApiKeys _apiKeys = const LocalApiKeys();
  PrefetchEstimate? _estimate;

  int _completed = 0;
  int _total = 0;
  int _failedCount = 0;
  String? _lastError;
  bool _wasCancelled = false;

  PrefetchCancellationToken? _cancellationToken;

  @override
  void initState() {
    super.initState();
    _loadEstimate();
  }

  Future<void> _loadEstimate() async {
    setState(() => _isEstimating = true);
    try {
      final settingsRepo = ref.read(appSettingsRepositoryProvider);
      _settings = await settingsRepo.loadSettings();
      _apiKeys = await settingsRepo.loadApiKeys();
      final estimate =
          await ref.read(azureTtsServiceProvider).estimatePrefetchCost(
                collection: widget.collection,
                includeTranslation: _includeTranslation,
                settings: _settings,
              );
      if (!mounted) return;
      setState(() {
        _estimate = estimate;
        _isEstimating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _lastError = e.toString();
        _isEstimating = false;
      });
    }
  }

  Future<void> _startPrefetch() async {
    final token = PrefetchCancellationToken();
    _cancellationToken = token;

    setState(() {
      _isRunning = true;
      _isDone = false;
      _completed = 0;
      _total = _estimate?.totalMissingFiles ?? 0;
      _failedCount = 0;
      _lastError = null;
      _wasCancelled = false;
    });

    final result = await ref.read(azureTtsServiceProvider).prefetchAllAudio(
          collection: widget.collection,
          includeTranslation: _includeTranslation,
          settings: _settings,
          apiKeys: _apiKeys,
          cancellationToken: token,
          onProgress: (completed, total, failed, error) {
            if (!mounted) return;
            setState(() {
              _completed = completed;
              _total = total;
              _failedCount = failed;
              _lastError = error;
            });
          },
        );

    // Persist updated relative paths in CollectionRepository
    if (result.updatedPathsBySentenceId.isNotEmpty ||
        result.updatedTranslationPathsBySentenceId.isNotEmpty) {
      final repo = ref.read(collectionRepositoryProvider);
      final latest = await repo.getById(widget.collection.id) ?? widget.collection;
      final updatedSentences = latest.sentences.map((s) {
        final newTarget = result.updatedPathsBySentenceId[s.id];
        final newTrans = result.updatedTranslationPathsBySentenceId[s.id];
        if (newTarget == null && newTrans == null) return s;
        return s.copyWith(
          targetAudioPath: newTarget ?? s.targetAudioPath,
          translationAudioPath: newTrans ?? s.translationAudioPath,
        );
      }).toList();
      await repo.updateCollection(latest.copyWith(sentences: updatedSentences));
      ref.invalidate(collectionsControllerProvider);
    }

    if (!mounted) return;
    setState(() {
      _isRunning = false;
      _isDone = true;
      _wasCancelled = result.cancelled;
      _completed = result.completed;
      _total = result.total;
      _failedCount = result.failedCount;
      _lastError = result.lastError;
    });
  }

  @override
  Widget build(BuildContext context) {
    final estimate = _estimate;

    return AlertDialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppTheme.surfaceBorder),
      ),
      title: Row(
        children: [
          const Icon(
            Icons.download_for_offline_outlined,
            color: AppTheme.sakuraPrimary,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Pobierz audio offline',
              style: const TextStyle(color: AppTheme.textLight, fontSize: 16),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 360,
        child: _isEstimating
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: CircularProgressIndicator(
                    color: AppTheme.sakuraPrimary,
                  ),
                ),
              )
            : _isRunning || _isDone
                ? _buildProgressContent()
                : _buildEstimateContent(estimate),
      ),
      actions: _buildActions(estimate),
    );
  }

  Widget _buildEstimateContent(PrefetchEstimate? estimate) {
    if (estimate == null) {
      return Text(
        _lastError ?? 'Nie udało się oszacować kosztów pobierania.',
        style: const TextStyle(color: Colors.redAccent, fontSize: 13),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.collection.title,
          style: const TextStyle(
            color: AppTheme.textLight,
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppTheme.bgDark,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: estimate.isPaidApi
                  ? AppTheme.yellowPrompt.withValues(alpha: 0.6)
                  : AppTheme.surfaceBorder,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _EstimateRow(
                label: 'Dostawca docelowy',
                value: estimate.targetProviderLabel,
              ),
              const SizedBox(height: 4),
              _EstimateRow(
                label: 'Brakujące zdania docelowe',
                value:
                    '${estimate.missingTargetCount} (~${estimate.missingTargetChars} znaków)',
              ),
              if (_includeTranslation) ...[
                const SizedBox(height: 4),
                _EstimateRow(
                  label: 'Dostawca tłumaczenia',
                  value: estimate.translationProviderLabel,
                ),
                const SizedBox(height: 4),
                _EstimateRow(
                  label: 'Brakujące tłumaczenia',
                  value:
                      '${estimate.missingTranslationCount} (~${estimate.missingTranslationChars} znaków)',
                ),
              ],
              const Divider(height: 16),
              _EstimateRow(
                label: 'Łącznie do wygenerowania',
                value:
                    '${estimate.totalMissingFiles} plików (~${estimate.totalMissingChars} znaków)',
                highlight: true,
              ),
            ],
          ),
        ),
        if (estimate.isPaidApi && estimate.totalMissingFiles > 0) ...[
          const SizedBox(height: 8),
          const Text(
            'Uwaga: wybrany silnik korzysta z płatnego API (BYOK). Pliki już zbuforowane i native audio są automatycznie pomijane.',
            style: TextStyle(color: AppTheme.yellowPrompt, fontSize: 11),
          ),
        ],
        if (estimate.totalMissingFiles == 0) ...[
          const SizedBox(height: 10),
          const Text(
            'Wszystkie zdania tej kolekcji mają już zapisane audio offline.',
            style: TextStyle(color: AppTheme.greenMatcha, fontSize: 12),
          ),
        ],
        const SizedBox(height: 8),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          activeColor: AppTheme.sakuraPrimary,
          title: const Text(
            'Pobierz także audio tłumaczenia',
            style: TextStyle(color: AppTheme.textLight, fontSize: 13),
          ),
          value: _includeTranslation,
          onChanged: (val) {
            _includeTranslation = val == true;
            _loadEstimate();
          },
        ),
      ],
    );
  }

  Widget _buildProgressContent() {
    final progress =
        _total > 0 ? ((_completed + _failedCount) / _total).clamp(0.0, 1.0) : 1.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _isRunning
              ? 'Pobieranie audio (${_completed + _failedCount} / $_total)...'
              : _wasCancelled
                  ? 'Przerwano pobieranie.'
                  : 'Zakończono pobieranie.',
          style: const TextStyle(
            color: AppTheme.textLight,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        LinearProgressIndicator(
          value: _isRunning ? progress : 1.0,
          backgroundColor: AppTheme.bgDark,
          color: _failedCount > 0 ? AppTheme.yellowPrompt : AppTheme.greenMatcha,
        ),
        const SizedBox(height: 10),
        Text(
          'Pobrano: $_completed · Błędy: $_failedCount · Łącznie: $_total',
          style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
        ),
        if (_lastError != null && _lastError!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Ostatni błąd: $_lastError',
            style: const TextStyle(color: Colors.redAccent, fontSize: 11),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildActions(PrefetchEstimate? estimate) {
    if (_isRunning) {
      return [
        TextButton(
          onPressed: () => _cancellationToken?.cancel(),
          child: const Text(
            'Przerwij',
            style: TextStyle(color: Colors.redAccent),
          ),
        ),
      ];
    }

    if (_isDone) {
      return [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          style: FilledButton.styleFrom(
            backgroundColor: AppTheme.sakuraPrimary,
            foregroundColor: AppTheme.bgDark,
          ),
          child: const Text('Zamknij'),
        ),
      ];
    }

    return [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Anuluj'),
      ),
      FilledButton(
        onPressed: (estimate != null && estimate.totalMissingFiles > 0)
            ? _startPrefetch
            : null,
        style: FilledButton.styleFrom(
          backgroundColor: AppTheme.sakuraPrimary,
          foregroundColor: AppTheme.bgDark,
        ),
        child: const Text('Rozpocznij'),
      ),
    ];
  }
}

class _EstimateRow extends StatelessWidget {
  const _EstimateRow({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: highlight ? AppTheme.sakuraPrimary : AppTheme.textLight,
              fontSize: 12,
              fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}
