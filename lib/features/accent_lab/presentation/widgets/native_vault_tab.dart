import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/media_backend_models.dart';
import 'package:language_islands_app/core/models/native_vault_models.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/entitlements/feature_access_policy.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/accent_lab/providers/native_vault_controller.dart';
import 'package:language_islands_app/features/settings/presentation/screens/settings_screen.dart';

class NativeVaultTab extends ConsumerStatefulWidget {
  const NativeVaultTab({
    super.key,
    required this.activeLanguageCode,
    this.userBlindSpots = const [],
    this.hasLoadedLooperClip = false,
    this.onApplyLoopToLooper,
  });

  final String activeLanguageCode;
  final List<String> userBlindSpots;
  final bool hasLoadedLooperClip;
  final void Function(int startMs, int endMs)? onApplyLoopToLooper;

  @override
  ConsumerState<NativeVaultTab> createState() => _NativeVaultTabState();
}

class _NativeVaultTabState extends ConsumerState<NativeVaultTab> {
  static const List<String> _cefrLevels = ['A1', 'A2', 'B1', 'B2'];

  final Set<String> _selectedVaultIds = <String>{};
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _localPathCtrl = TextEditingController();
  final TextEditingController _jobTitleCtrl = TextEditingController();
  bool _showNewJobForm = false;
  bool _isBuildingPrompt = false;

  bool get _isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  @override
  void dispose() {
    _urlCtrl.dispose();
    _localPathCtrl.dispose();
    _jobTitleCtrl.dispose();
    super.dispose();
  }

  static String _formatMs(int ms) {
    final safe = math.max(0, ms);
    final minutes = safe ~/ 60000;
    final seconds = (safe % 60000) ~/ 1000;
    final m = minutes.toString().padLeft(2, '0');
    final s = seconds.toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _normalizedLang() {
    final l = widget.activeLanguageCode.trim().toLowerCase();
    return l.isEmpty ? 'ru' : l;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(nativeVaultControllerProvider);
    final policy = ref.watch(featureAccessPolicyProvider);
    final activeLang = _normalizedLang();

    final langSentences = state.vaultData.sentences
        .where((s) => s.languageCode.trim().toLowerCase() == activeLang)
        .toList();
    final langLoops = state.vaultData.accentLoops
        .where((l) => l.languageCode.trim().toLowerCase() == activeLang)
        .toList();
    final langTranscripts = state.remoteTranscripts
        .where((t) =>
            t.language.trim().isEmpty ||
            t.language.trim().toLowerCase() == activeLang)
        .toList();

    final vaultedCountsByLevel = <String, int>{
      for (final lvl in _cefrLevels) lvl: 0,
    };
    for (final s in langSentences) {
      if (s.status == VaultItemStatus.vaulted) {
        final lvl = s.cefrLevel.trim().toUpperCase();
        if (vaultedCountsByLevel.containsKey(lvl)) {
          vaultedCountsByLevel[lvl] = (vaultedCountsByLevel[lvl] ?? 0) + 1;
        }
      }
    }

    final currentLevel = _cefrLevels.contains(state.selectedCefrLevel)
        ? state.selectedCefrLevel
        : 'A1';
    final visibleSentences = langSentences
        .where((s) =>
            s.cefrLevel.trim().toUpperCase() == currentLevel &&
            s.status != VaultItemStatus.archived)
        .toList();

    final visibleIds = visibleSentences.map((s) => s.vaultId).toSet();
    final activeSelectedItems = visibleSentences
        .where((s) => _selectedVaultIds.contains(s.vaultId))
        .toList();
    final selectedTranscriptIds =
        activeSelectedItems.map((s) => s.transcriptId).toSet();
    final hasMixedTranscripts = selectedTranscriptIds.length > 1;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (state.errorMessage != null) ...[
          _buildMessageBanner(
            message: state.errorMessage!,
            isError: true,
          ),
          const SizedBox(height: 12),
        ],
        if (state.statusMessage != null) ...[
          _buildMessageBanner(
            message: state.statusMessage!,
            isError: false,
          ),
          const SizedBox(height: 12),
        ],

        // Sekcja 1: Transkrypcje (0 tokenów LLM) i Import JSON
        _buildSectionCard(
          title: 'Transkrypcje (0 tokenów LLM) i Import JSON',
          trailing: policy.cloudTranscriptionAccess.isAllowed
              ? IconButton(
                  tooltip: 'Odśwież transkrypcje z serwera',
                  icon: state.isLoadingRemote
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(
                          Icons.refresh_rounded,
                          size: 18,
                          color: AppTheme.textMuted,
                        ),
                  onPressed: state.isLoadingRemote
                      ? null
                      : () => unawaited(
                            ref
                                .read(nativeVaultControllerProvider.notifier)
                                .refreshRemoteTranscripts(),
                          ),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _openJsonImportDialog(context),
                  icon: const Icon(Icons.data_object_rounded, size: 18),
                  label: const Text('Wklej wielopoziomowy JSON'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.sakuraPrimary,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _buildCloudTranscriptionArea(
                context: context,
                state: state,
                decision: policy.cloudTranscriptionAccess,
                transcripts: langTranscripts,
                activeLang: activeLang,
                currentLevel: currentLevel,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Sekcja 2: Skarbiec Poziomów (A1 / A2 / B1 / B2)
        _buildSectionCard(
          title: 'Skarbiec Poziomów (${activeLang.toUpperCase()})',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _cefrLevels.map((lvl) {
                  final count = vaultedCountsByLevel[lvl] ?? 0;
                  final selected = lvl == currentLevel;
                  return ChoiceChip(
                    label: Text('$lvl · $count'),
                    selected: selected,
                    selectedColor: AppTheme.sakuraPrimary.withValues(alpha: 0.25),
                    backgroundColor: AppTheme.bgDark,
                    side: BorderSide(
                      color: selected
                          ? AppTheme.sakuraPrimary
                          : AppTheme.surfaceBorder,
                    ),
                    labelStyle: TextStyle(
                      color: selected
                          ? AppTheme.sakuraPrimary
                          : AppTheme.textLight,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    onSelected: (_) {
                      setState(() {
                        _selectedVaultIds.removeWhere(
                          (id) => !visibleIds.contains(id),
                        );
                        _selectedVaultIds.clear();
                      });
                      ref
                          .read(nativeVaultControllerProvider.notifier)
                          .setSelectedCefrLevel(lvl);
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              if (state.isSlicing) ...[
                _buildSlicingProgressBar(state),
                const SizedBox(height: 12),
              ],
              if (visibleSentences.isEmpty)
                Text(
                  'Brak zapisanych zdań dla poziomu $currentLevel (${activeLang.toUpperCase()}). Wklej JSON ze schematem native_vault_v1 powyżej.',
                  style: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                  ),
                )
              else ...[
                ...visibleSentences.map(
                  (item) => _buildVaultSentenceTile(item),
                ),
                const SizedBox(height: 10),
                if (hasMixedTranscripts) ...[
                  const Text(
                    'Zaznaczono zdania z różnych źródeł (transcriptId). Wybierz wpisy z jednego nagrania, aby wyciąć spójną wyspę.',
                    style: TextStyle(
                      color: Colors.amberAccent,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: activeSelectedItems.isNotEmpty &&
                            !hasMixedTranscripts &&
                            !state.isSlicing &&
                            policy.cloudAudioSlicingAccess.isAllowed
                        ? () => _handleSliceSelected(
                              context: context,
                              selectedItems: activeSelectedItems,
                              cefrLevel: currentLevel,
                            )
                        : null,
                    icon: const Icon(Icons.content_cut_rounded, size: 16),
                    label: Text(
                      'Wytnij i pobierz jako Wyspę (${activeSelectedItems.length})',
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.sakuraPrimary,
                      side: const BorderSide(color: AppTheme.sakuraPrimary),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                    ),
                  ),
                ),
                if (!policy.cloudAudioSlicingAccess.isAllowed) ...[
                  const SizedBox(height: 6),
                  Text(
                    policy.cloudAudioSlicingAccess.reason,
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Sekcja 3: Pętle Akcentowe (accentLoops)
        _buildSectionCard(
          title: 'Pętle Akcentowe (${langLoops.length})',
          child: langLoops.isEmpty
              ? const Text(
                  'Brak zapisanych pętli akcentowych dla tego języka. Zaimportuj JSON zawierający tablicę accentLoops.',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: langLoops
                      .map(
                        (loop) => _buildAccentLoopTile(
                          context: context,
                          loop: loop,
                          canSliceRemote:
                              policy.cloudAudioSlicingAccess.isAllowed &&
                                  !state.isSlicing,
                        ),
                      )
                      .toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildCloudTranscriptionArea({
    required BuildContext context,
    required NativeVaultState state,
    required FeatureAccessDecision decision,
    required List<RemoteTranscriptSummary> transcripts,
    required String activeLang,
    required String currentLevel,
  }) {
    if (!decision.isAllowed) {
      final statusHint = switch (decision.status) {
        FeatureAccessStatus.disabledByFlag =>
          'Tryb Offline-Only — funkcje chmurowe są wyłączone. Ręczny import JSON działa w 100% offline.',
        FeatureAccessStatus.requiresSelfHostedConfig =>
          'Skonfiguruj serwer przetwarzania audio w Ustawieniach, aby zlecać transkrypcje i cięcie klipów.',
        FeatureAccessStatus.requiresProPlan =>
          'Usługa chmurowa wymaga aktywnego planu Cloud Pro. Lokalny Skarbiec działa bez ograniczeń.',
        FeatureAccessStatus.available => decision.reason,
      };
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.bgDark,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.surfaceBorder),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              size: 16,
              color: AppTheme.textMuted,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                statusHint,
                style: const TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 12,
                ),
              ),
            ),
            if (decision.status ==
                FeatureAccessStatus.requiresSelfHostedConfig) ...[
              const SizedBox(width: 6),
              TextButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SettingsScreen(),
                    ),
                  );
                },
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Ustawienia',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.activeJob != null) ...[
          _buildActiveJobCard(state.activeJob!),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                'Gotowe transkrypcje (${transcripts.length})',
                style: const TextStyle(
                  color: AppTheme.textLight,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () =>
                  setState(() => _showNewJobForm = !_showNewJobForm),
              icon: Icon(
                _showNewJobForm ? Icons.expand_less : Icons.add_rounded,
                size: 16,
              ),
              label: Text(
                _showNewJobForm ? 'Ukryj' : 'Nowe audio',
                style: const TextStyle(fontSize: 12),
              ),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
        if (_showNewJobForm) ...[
          const SizedBox(height: 8),
          _buildNewTranscriptJobForm(activeLang),
          const SizedBox(height: 10),
        ],
        if (transcripts.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'Brak transkrypcji na serwerze przetwarzania audio. Kliknij ikonę odświeżenia lub zleć nowe nagranie.',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
          )
        else
          ...transcripts.map(
            (tr) => Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.bgDark,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.surfaceBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr.title,
                          style: const TextStyle(
                            color: AppTheme.textLight,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Usuń transkrypcję z serwera',
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: AppTheme.textMuted,
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: () => unawaited(
                          ref
                              .read(nativeVaultControllerProvider.notifier)
                              .deleteRemoteTranscript(tr.transcriptId),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_formatMs(tr.durationMs)} · ${tr.segmentCount} segm. · ${tr.language.toUpperCase()}',
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      onPressed: _isBuildingPrompt
                          ? null
                          : () => _handleCopyPrompt(
                                context: context,
                                transcriptId: tr.transcriptId,
                                activeCefrLevel: currentLevel,
                              ),
                      icon: const Icon(Icons.copy_rounded, size: 15),
                      label: const Text(
                        'Kopiuj prompt',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.sakuraPrimary,
                        side: const BorderSide(color: AppTheme.surfaceBorder),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildNewTranscriptJobForm(String activeLang) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.bgDark,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.surfaceBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _jobTitleCtrl,
            style: const TextStyle(color: AppTheme.textLight, fontSize: 12),
            decoration: _inputDecoration('Opcjonalny tytuł nagrania'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _urlCtrl,
            style: const TextStyle(color: AppTheme.textLight, fontSize: 12),
            decoration: _inputDecoration('Adres URL pliku audio (https://...)'),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () {
                final url = _urlCtrl.text.trim();
                if (url.isEmpty) return;
                unawaited(
                  ref
                      .read(nativeVaultControllerProvider.notifier)
                      .submitUrlTranscriptJob(
                        audioUrl: url,
                        language: activeLang,
                        title: _jobTitleCtrl.text.trim(),
                      ),
                );
                _urlCtrl.clear();
              },
              child: const Text(
                'Wyślij URL do transkrypcji',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ),
          if (_isDesktop) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _localPathCtrl,
              style: const TextStyle(color: AppTheme.textLight, fontSize: 12),
              decoration:
                  _inputDecoration('Ścieżka lokalnego pliku audio (desktop)'),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () {
                  final path = _localPathCtrl.text.trim();
                  if (path.isEmpty) return;
                  unawaited(
                    ref
                        .read(nativeVaultControllerProvider.notifier)
                        .submitLocalFileTranscriptJob(
                          filePath: path,
                          language: activeLang,
                          title: _jobTitleCtrl.text.trim(),
                        ),
                  );
                  _localPathCtrl.clear();
                },
                child: const Text(
                  'Wyślij lokalny plik audio',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActiveJobCard(TranscriptJobStatus job) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.bgDark,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.sakuraPrimary.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Zadanie ${job.jobId}: ${job.status} (${job.progress}%)',
            style: const TextStyle(
              color: AppTheme.textLight,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: (job.progress / 100.0).clamp(0.0, 1.0),
            backgroundColor: AppTheme.surfaceBorder,
            color: AppTheme.sakuraPrimary,
          ),
        ],
      ),
    );
  }

  Widget _buildSlicingProgressBar(NativeVaultState state) {
    final ratio = state.sliceTotal > 0
        ? (state.sliceCompleted / state.sliceTotal).clamp(0.0, 1.0)
        : null;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.bgDark,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.sakuraPrimary.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            state.sliceProgressStep ?? 'Przetwarzanie audio...',
            style: const TextStyle(color: AppTheme.textLight, fontSize: 12),
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: ratio,
            backgroundColor: AppTheme.surfaceBorder,
            color: AppTheme.sakuraPrimary,
          ),
        ],
      ),
    );
  }

  Widget _buildVaultSentenceTile(VaultSentenceItem item) {
    final isSelected = _selectedVaultIds.contains(item.vaultId);
    final isActivated = item.status == VaultItemStatus.activated;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.bgDark,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isSelected ? AppTheme.sakuraPrimary : AppTheme.surfaceBorder,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: Checkbox(
              value: isSelected,
              activeColor: AppTheme.sakuraPrimary,
              checkColor: Colors.black,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: (checked) {
                setState(() {
                  if (checked == true) {
                    _selectedVaultIds.add(item.vaultId);
                  } else {
                    _selectedVaultIds.remove(item.vaultId);
                  }
                });
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.targetText,
                  style: const TextStyle(
                    color: AppTheme.textLight,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (item.phoneticReading != null &&
                    item.phoneticReading!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.phoneticReading!,
                    style: const TextStyle(
                      color: AppTheme.sakuraPrimary,
                      fontSize: 11,
                    ),
                  ),
                ],
                const SizedBox(height: 2),
                Text(
                  item.sourceText,
                  style: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _buildMetaBadge(
                      '[${_formatMs(item.startMs)}–${_formatMs(item.endMs)}]',
                    ),
                    _buildMetaBadge(
                      isActivated ? 'Aktywne w Wyspie' : 'Uśpione',
                      highlighted: isActivated,
                    ),
                    if (item.topicTag != null && item.topicTag!.isNotEmpty)
                      _buildMetaBadge('#${item.topicTag!}'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccentLoopTile({
    required BuildContext context,
    required VaultAccentLoop loop,
    required bool canSliceRemote,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.bgDark,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.surfaceBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  loop.title,
                  style: const TextStyle(
                    color: AppTheme.textLight,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              _buildMetaBadge(
                '[${_formatMs(loop.startMs)}–${_formatMs(loop.endMs)}]',
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            loop.targetText,
            style: const TextStyle(color: AppTheme.textLight, fontSize: 12),
          ),
          if (loop.phoneticReading != null &&
              loop.phoneticReading!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              loop.phoneticReading!,
              style: const TextStyle(
                color: AppTheme.sakuraPrimary,
                fontSize: 11,
              ),
            ),
          ],
          if (loop.phoneticFocusNote != null &&
              loop.phoneticFocusNote!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              loop.phoneticFocusNote!,
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 11),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (widget.hasLoadedLooperClip &&
                  widget.onApplyLoopToLooper != null)
                OutlinedButton.icon(
                  onPressed: () => widget.onApplyLoopToLooper!(
                    loop.startMs,
                    loop.endMs,
                  ),
                  icon: const Icon(Icons.loop_rounded, size: 15),
                  label: const Text(
                    'Ustaw A–B w Looperze',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.sakuraPrimary,
                    side: const BorderSide(color: AppTheme.sakuraPrimary),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              if (canSliceRemote)
                OutlinedButton.icon(
                  onPressed: () => _handleSliceLoop(context: context, loop: loop),
                  icon: const Icon(Icons.content_cut_rounded, size: 15),
                  label: const Text(
                    'Wytnij pętlę',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.textLight,
                    side: const BorderSide(color: AppTheme.surfaceBorder),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                )
              else
                OutlinedButton.icon(
                  onPressed: () {
                    final textToCopy = [
                      loop.targetText,
                      if (loop.phoneticReading != null) loop.phoneticReading!,
                    ].join('\n');
                    unawaited(Clipboard.setData(ClipboardData(text: textToCopy)));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Skopiowano tekst i fonetykę pętli.'),
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 15),
                  label: const Text('Kopiuj', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.textLight,
                    side: const BorderSide(color: AppTheme.surfaceBorder),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openJsonImportDialog(BuildContext context) async {
    final jsonCtrl = TextEditingController();
    String? dialogError;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: AppTheme.surfaceElevated,
              title: const Text(
                'Import wielopoziomowego JSON',
                style: TextStyle(color: AppTheme.textLight, fontSize: 16),
              ),
              content: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Wklej wynik JSON w formacie native_vault_v1 (A1/A2/B1/B2 + accentLoops).',
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final data =
                              await Clipboard.getData(Clipboard.kTextPlain);
                          if (data?.text != null) {
                            jsonCtrl.text = data!.text!;
                            setDialogState(() => dialogError = null);
                          }
                        },
                        icon: const Icon(Icons.paste_rounded, size: 16),
                        label: const Text('Wklej ze schowka'),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: jsonCtrl,
                        maxLines: 8,
                        style: const TextStyle(
                          color: AppTheme.textLight,
                          fontSize: 12,
                          fontFamily: 'monospace',
                        ),
                        decoration: _inputDecoration('{ "schemaVersion": "native_vault_v1", ... }'),
                      ),
                      if (dialogError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          dialogError!,
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Anuluj'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    try {
                      final result = await ref
                          .read(nativeVaultControllerProvider.notifier)
                          .importMultiLevelJson(
                            jsonCtrl.text,
                            fallbackLanguageCode: _normalizedLang(),
                          );
                      if (!dialogContext.mounted) return;
                      Navigator.of(dialogContext).pop();
                      if (!context.mounted) return;
                      final summary = [
                        for (final lvl in _cefrLevels)
                          if ((result.countsByLevel[lvl] ?? 0) > 0)
                            '$lvl (${result.countsByLevel[lvl]})',
                        if (result.accentLoops.isNotEmpty)
                          'Pętle (${result.accentLoops.length})',
                      ].join(', ');
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Zaimportowano: $summary'),
                        ),
                      );
                    } on FormatException catch (e) {
                      setDialogState(() => dialogError = e.message);
                    } catch (e) {
                      setDialogState(() => dialogError = e.toString());
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.sakuraPrimary,
                    foregroundColor: Colors.black,
                  ),
                  child: const Text('Importuj'),
                ),
              ],
            );
          },
        );
      },
    );
    jsonCtrl.dispose();
  }

  Future<void> _handleCopyPrompt({
    required BuildContext context,
    required String transcriptId,
    required String activeCefrLevel,
  }) async {
    setState(() => _isBuildingPrompt = true);
    try {
      final prompt = await ref
          .read(nativeVaultControllerProvider.notifier)
          .buildPromptForRemoteTranscript(
            transcriptId,
            activeCefrLevel: activeCefrLevel,
            userBlindSpots: widget.userBlindSpots,
          );
      await Clipboard.setData(ClipboardData(text: prompt));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Skopiowano prompt wielopoziomowy z transkrypcją do schowka.',
          ),
        ),
      );
    } on MediaBackendException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) {
        setState(() => _isBuildingPrompt = false);
      }
    }
  }

  Future<void> _handleSliceSelected({
    required BuildContext context,
    required List<VaultSentenceItem> selectedItems,
    required String cefrLevel,
  }) async {
    final transcriptId = selectedItems.first.transcriptId;
    final sourceLabel = selectedItems.first.audioSourceLabel;
    final title = (sourceLabel != null && sourceLabel.isNotEmpty)
        ? '$sourceLabel ($cefrLevel)'
        : 'Wyspa Native ($cefrLevel)';

    final saved = await ref
        .read(nativeVaultControllerProvider.notifier)
        .sliceAndDownloadSelected(
          transcriptId: transcriptId,
          selectedItems: selectedItems,
          islandTitle: title,
          cefrLevel: cefrLevel,
        );

    if (saved != null && mounted) {
      setState(() => _selectedVaultIds.clear());
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Pobrano wyspę „${saved.title}” (${saved.sentences.length} zdań).',
          ),
        ),
      );
    }
  }

  Future<void> _handleSliceLoop({
    required BuildContext context,
    required VaultAccentLoop loop,
  }) async {
    final saved = await ref
        .read(nativeVaultControllerProvider.notifier)
        .sliceAndDownloadSelected(
          transcriptId: loop.transcriptId,
          selectedItems: const [],
          islandTitle: loop.title,
          cefrLevel: ref.read(nativeVaultControllerProvider).selectedCefrLevel,
          extractWarmupClip: true,
          warmupLoop: loop,
        );
    if (saved != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Wycięto i pobrano klip pętli „${loop.title}”.'),
        ),
      );
    }
  }

  Widget _buildSectionCard({
    required String title,
    Widget? trailing,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.surfaceBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: AppTheme.textLight,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _buildMetaBadge(String label, {bool highlighted = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: highlighted
            ? AppTheme.sakuraPrimary.withValues(alpha: 0.16)
            : AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: highlighted ? AppTheme.sakuraPrimary : AppTheme.surfaceBorder,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: highlighted ? AppTheme.sakuraPrimary : AppTheme.textMuted,
          fontSize: 10,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _buildMessageBanner({
    required String message,
    required bool isError,
  }) {
    final accent = isError ? Colors.redAccent : AppTheme.sakuraPrimary;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.info_outline_rounded,
            color: accent,
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: AppTheme.textLight, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      filled: true,
      fillColor: AppTheme.surfaceElevated,
      hintText: hint,
      hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: AppTheme.surfaceBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: AppTheme.surfaceBorder),
      ),
    );
  }
}
