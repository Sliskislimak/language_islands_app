import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/app_language.dart';
import 'package:language_islands_app/core/models/oracle_island_models.dart';
import 'package:language_islands_app/core/services/oracle/oracle_island_service.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';
import 'package:language_islands_app/features/oracle_sync/providers/oracle_sync_controller.dart';
import 'package:language_islands_app/features/practice/presentation/practice_session_screen.dart';
import 'package:language_islands_app/features/settings/presentation/screens/settings_screen.dart';
import 'package:language_islands_app/features/settings/providers/app_settings_controller.dart';

class OracleIslandsScreen extends ConsumerStatefulWidget {
  const OracleIslandsScreen({super.key});

  @override
  ConsumerState<OracleIslandsScreen> createState() =>
      _OracleIslandsScreenState();
}

class _OracleIslandsScreenState extends ConsumerState<OracleIslandsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController = TabController(length: 2, vsync: this);

  // Submit form state
  bool _useLocalFile = false;
  final TextEditingController _audioUrlCtrl = TextEditingController();
  final TextEditingController _localFileCtrl = TextEditingController();
  final TextEditingController _titleCtrl = TextEditingController();
  String _targetLang = 'ru';
  String _translationLang = 'pl';
  String _cefrLevel = 'A2';
  int _maxSentences = 12;
  bool _extractWarmupClip = true;
  bool _initialLoadTriggered = false;

  bool get _isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  @override
  void dispose() {
    _tabController.dispose();
    _audioUrlCtrl.dispose();
    _localFileCtrl.dispose();
    _titleCtrl.dispose();
    super.dispose();
  }

  void _triggerInitialRefreshIfConfigured(String url, String token) {
    if (_initialLoadTriggered) return;
    if (url.trim().isEmpty || token.trim().isEmpty) return;
    _initialLoadTriggered = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(oracleSyncControllerProvider.notifier).refreshReadyIslands();
    });
  }

  Future<void> _submitJob() async {
    final notifier = ref.read(oracleSyncControllerProvider.notifier);
    final title = _titleCtrl.text.trim();

    if (_isDesktop && _useLocalFile) {
      final cleaned =
          OracleIslandService.cleanLocalFilePath(_localFileCtrl.text);
      if (cleaned.isEmpty || !File(cleaned).existsSync()) {
        _showSnack(
          'Wskazany plik nie istnieje. Sprawdź ścieżkę (np. .mp3, .m4a, .wav).',
          isError: true,
        );
        return;
      }
      await notifier.submitLocalFileJob(
        filePath: cleaned,
        targetLanguage: _targetLang,
        translationLanguage: _translationLang,
        cefrLevel: _cefrLevel,
        maxSentences: _maxSentences,
        islandTitle: title.isEmpty ? null : title,
        extractWarmupClip: _extractWarmupClip,
      );
    } else {
      final url = _audioUrlCtrl.text.trim();
      if (url.isEmpty) {
        _showSnack('Podaj bezpośredni link URL do pliku audio.', isError: true);
        return;
      }
      await notifier.submitUrlJob(
        audioUrl: url,
        targetLanguage: _targetLang,
        translationLanguage: _translationLang,
        cefrLevel: _cefrLevel,
        maxSentences: _maxSentences,
        islandTitle: title.isEmpty ? null : title,
        extractWarmupClip: _extractWarmupClip,
      );
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: TextStyle(
            color: isError ? Colors.white : AppTheme.textLight,
            fontSize: 13,
          ),
        ),
        backgroundColor:
            isError ? Colors.redAccent.shade700 : AppTheme.surfaceElevated,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(appSettingsProvider);
    final keysAsync = ref.watch(localApiKeysProvider);
    final syncState = ref.watch(oracleSyncControllerProvider);
    final localCollections =
        ref.watch(collectionsControllerProvider).valueOrNull ?? const [];
    final localIds = {for (final c in localCollections) c.id};

    final serverUrl = settingsAsync.valueOrNull?.oracleServerUrl.trim() ?? '';
    final authToken = keysAsync.valueOrNull?.oracleAuthToken.trim() ?? '';
    final isConfigured = serverUrl.isNotEmpty && authToken.isNotEmpty;

    if (isConfigured) {
      _triggerInitialRefreshIfConfigured(serverUrl, authToken);
    }

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      appBar: AppBar(
        backgroundColor: AppTheme.bgDark,
        title: const Text(
          'Wyspy z Serwera (Oracle)',
          style: TextStyle(color: AppTheme.textLight, fontSize: 17),
        ),
        actions: [
          if (isConfigured)
            IconButton(
              tooltip: 'Odśwież listę wysp',
              onPressed: syncState.isLoadingReady
                  ? null
                  : () => ref
                      .read(oracleSyncControllerProvider.notifier)
                      .refreshReadyIslands(),
              icon: const Icon(Icons.refresh_rounded, color: AppTheme.textLight),
            ),
          IconButton(
            tooltip: 'Ustawienia serwera',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
              );
            },
            icon: const Icon(Icons.settings_rounded, color: AppTheme.textMuted),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppTheme.sakuraPrimary,
          labelColor: AppTheme.sakuraPrimary,
          unselectedLabelColor: AppTheme.textMuted,
          tabs: const [
            Tab(text: 'Gotowe do pobrania'),
            Tab(text: 'Wyślij nowe audio'),
          ],
        ),
      ),
      body: settingsAsync.isLoading || keysAsync.isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.sakuraPrimary),
            )
          : !isConfigured
              ? _buildNotConfiguredView()
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildReadyTab(syncState, localIds),
                    _buildSubmitTab(syncState),
                  ],
                ),
    );
  }

  Widget _buildNotConfiguredView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.surfaceBorder),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 40,
                color: AppTheme.sakuraPrimary,
              ),
              const SizedBox(height: 12),
              const Text(
                'Serwer Oracle Cloud nie jest skonfigurowany',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppTheme.textLight,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Uzupełnij Server Base URL (Tailscale Serve) oraz lokalny Auth Token w Ustawieniach, aby pobierać i zlecać wyspy językowe.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SettingsScreen(),
                    ),
                  );
                },
                icon: const Icon(Icons.settings_rounded, size: 18),
                label: const Text('Otwórz Ustawienia'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.sakuraPrimary,
                  foregroundColor: AppTheme.bgDark,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReadyTab(OracleSyncState syncState, Set<String> localIds) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (syncState.isDownloading) _buildDownloadProgressBanner(syncState),
        if (syncState.downloadMessage != null && !syncState.isDownloading)
          _buildDownloadSuccessBanner(syncState),
        if (syncState.downloadError != null && !syncState.isDownloading)
          _buildErrorBanner(syncState.downloadError!),
        if (syncState.readyError != null)
          _buildErrorBanner(syncState.readyError!),
        if (syncState.isLoadingReady && syncState.readyIslands.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: CircularProgressIndicator(color: AppTheme.sakuraPrimary),
            ),
          )
        else if (syncState.readyIslands.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.surfaceBorder),
            ),
            child: const Text(
              'Brak gotowych wysp na serwerze. Przejdź do zakładki „Wyślij nowe audio” lub wrzuć plik przez Second Brain.',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
            ),
          )
        else
          for (final island in syncState.readyIslands) ...[
            _buildReadyIslandCard(
              island: island,
              isLocal: localIds.contains(island.islandId),
              syncState: syncState,
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _buildDownloadProgressBanner(OracleSyncState syncState) {
    final progress = syncState.downloadTotal > 0
        ? (syncState.downloadCompleted / syncState.downloadTotal)
            .clamp(0.0, 1.0)
        : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.sakuraPrimary),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.downloading_rounded,
                color: AppTheme.sakuraPrimary,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  syncState.downloadStep.isNotEmpty
                      ? syncState.downloadStep
                      : 'Pobrano ${syncState.downloadCompleted} z ${syncState.downloadTotal} plików',
                  style: const TextStyle(
                    color: AppTheme.textLight,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => ref
                    .read(oracleSyncControllerProvider.notifier)
                    .cancelDownload(),
                child: const Text(
                  'Przerwij',
                  style: TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: progress,
            backgroundColor: AppTheme.bgDark,
            color: AppTheme.sakuraPrimary,
          ),
        ],
      ),
    );
  }

  Widget _buildDownloadSuccessBanner(OracleSyncState syncState) {
    final downloaded = syncState.lastDownloadedCollection;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.greenMatcha),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle_outline_rounded,
            color: AppTheme.greenMatcha,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              syncState.downloadMessage!,
              style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
            ),
          ),
          if (downloaded != null)
            TextButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        PracticeSessionScreen(collection: downloaded),
                  ),
                );
              },
              child: const Text(
                'Otwórz wyspę',
                style: TextStyle(color: AppTheme.greenMatcha),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(String message) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.redAccent),
      ),
      child: Text(
        message,
        style: const TextStyle(color: Colors.redAccent, fontSize: 12),
      ),
    );
  }

  Widget _buildReadyIslandCard({
    required OracleReadyIsland island,
    required bool isLocal,
    required OracleSyncState syncState,
  }) {
    final isThisDownloading = syncState.downloadingIslandId == island.islandId;
    final lang = AppLanguage.fromCode(island.targetLanguage);
    final sourceLabel =
        island.isFromSecondBrain ? 'Second Brain' : 'Z aplikacji';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.surfaceBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  island.title,
                  style: const TextStyle(
                    color: AppTheme.textLight,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (island.hasWarmupClip)
                const Tooltip(
                  message: 'Zawiera klip rozgrzewkowy (Warmup)',
                  child: Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(
                      Icons.graphic_eq_rounded,
                      size: 18,
                      color: AppTheme.greenMatcha,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _Badge(
                '${lang?.flagEmoji ?? '🌐'} ${island.targetLanguage.toUpperCase()}',
              ),
              _Badge(island.cefrLevel),
              _Badge('${island.sentenceCount} zdań'),
              _Badge(_formatBytes(island.totalSizeBytes)),
              _Badge(sourceLabel),
              if (isLocal)
                const _Badge('Pobrano lokalnie', color: AppTheme.greenMatcha),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: syncState.isDownloading
                  ? null
                  : () => ref
                      .read(oracleSyncControllerProvider.notifier)
                      .downloadIsland(island.islandId),
              icon: Icon(
                isLocal
                    ? Icons.sync_rounded
                    : Icons.download_for_offline_outlined,
                size: 16,
              ),
              label: Text(
                isThisDownloading
                    ? 'Pobieranie...'
                    : (isLocal ? 'Aktualizuj' : 'Pobierz offline'),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: isLocal
                    ? AppTheme.surfaceElevated
                    : AppTheme.sakuraPrimary,
                foregroundColor:
                    isLocal ? AppTheme.textLight : AppTheme.bgDark,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubmitTab(OracleSyncState syncState) {
    final unlocked = ref.watch(unlockedLanguagesProvider);
    final langMap = <String, AppLanguage>{
      for (final l in unlocked) l.code: l,
      'ru': AppLanguage.russian,
      'pl': AppLanguage.polish,
    };
    final targetChoices = langMap.values.toList();
    if (!langMap.containsKey(_targetLang)) {
      _targetLang = 'ru';
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppTheme.surfaceBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Zleć przetworzenie nagrania',
                style: TextStyle(
                  color: AppTheme.textLight,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              if (_isDesktop) ...[
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: false,
                      label: Text('Link URL'),
                      icon: Icon(Icons.link_rounded, size: 16),
                    ),
                    ButtonSegment(
                      value: true,
                      label: Text('Plik lokalny'),
                      icon: Icon(Icons.audio_file_outlined, size: 16),
                    ),
                  ],
                  selected: {_useLocalFile},
                  onSelectionChanged: (sel) =>
                      setState(() => _useLocalFile = sel.first),
                ),
                const SizedBox(height: 12),
              ],
              if (_isDesktop && _useLocalFile)
                TextField(
                  controller: _localFileCtrl,
                  style:
                      const TextStyle(color: AppTheme.textLight, fontSize: 13),
                  decoration: _inputDecoration(
                    label: 'Ścieżka do pliku (.mp3 / .m4a / .wav)',
                    hint: r'C:\Users\...\podcast.mp3',
                  ),
                )
              else
                TextField(
                  controller: _audioUrlCtrl,
                  style:
                      const TextStyle(color: AppTheme.textLight, fontSize: 13),
                  decoration: _inputDecoration(
                    label: 'Link do audio (URL)',
                    hint: 'https://.../nagranie.mp3',
                  ),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: _titleCtrl,
                style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
                decoration: _inputDecoration(
                  label: 'Tytuł wyspy (opcjonalnie)',
                  hint: 'np. Podcast RU — Poranek',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _targetLang,
                      dropdownColor: AppTheme.surfaceElevated,
                      style: const TextStyle(
                        color: AppTheme.textLight,
                        fontSize: 13,
                      ),
                      decoration: _inputDecoration(label: 'Język docelowy'),
                      items: targetChoices
                          .map(
                            (l) => DropdownMenuItem(
                              value: l.code,
                              child: Text('${l.flagEmoji} ${l.name} (${l.code})'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _targetLang = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _translationLang,
                      dropdownColor: AppTheme.surfaceElevated,
                      style: const TextStyle(
                        color: AppTheme.textLight,
                        fontSize: 13,
                      ),
                      decoration: _inputDecoration(label: 'Tłumaczenie'),
                      items: [
                        AppLanguage.polish,
                        AppLanguage.english,
                        AppLanguage.russian,
                        AppLanguage.japanese,
                      ]
                          .map(
                            (l) => DropdownMenuItem(
                              value: l.code,
                              child: Text('${l.flagEmoji} ${l.name}'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _translationLang = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _cefrLevel,
                      dropdownColor: AppTheme.surfaceElevated,
                      style: const TextStyle(
                        color: AppTheme.textLight,
                        fontSize: 13,
                      ),
                      decoration: _inputDecoration(label: 'Poziom CEFR'),
                      items: const ['A1', 'A2', 'B1', 'B2', 'C1', 'C2']
                          .map(
                            (lvl) => DropdownMenuItem(
                              value: lvl,
                              child: Text(lvl),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _cefrLevel = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _maxSentences,
                      dropdownColor: AppTheme.surfaceElevated,
                      style: const TextStyle(
                        color: AppTheme.textLight,
                        fontSize: 13,
                      ),
                      decoration: _inputDecoration(label: 'Liczba zdań'),
                      items: const [5, 8, 10, 12, 15, 20]
                          .map(
                            (n) => DropdownMenuItem(
                              value: n,
                              child: Text('$n zdań'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _maxSentences = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: AppTheme.sakuraPrimary,
                title: const Text(
                  'Wytnij też klip rozgrzewkowy (20–35 s)',
                  style: TextStyle(color: AppTheme.textLight, fontSize: 13),
                ),
                value: _extractWarmupClip,
                onChanged: (v) => setState(() => _extractWarmupClip = v),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: syncState.isSubmittingJob ? null : _submitJob,
                  icon: syncState.isSubmittingJob
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_upload_outlined, size: 18),
                  label: const Text('Wyślij do przetworzenia'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.sakuraPrimary,
                    foregroundColor: AppTheme.bgDark,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Pliki z telefonu możesz też wrzucić w zakładce Wyspy Językowe w Second Brain, a następnie pobrać je stąd jednym kliknięciem.',
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 11,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        if (syncState.submitError != null) ...[
          const SizedBox(height: 12),
          _buildErrorBanner(syncState.submitError!),
        ],
        if (syncState.activeJob != null) ...[
          const SizedBox(height: 12),
          _buildActiveJobCard(syncState.activeJob!, syncState),
        ],
      ],
    );
  }

  Widget _buildActiveJobCard(OracleJobStatus job, OracleSyncState syncState) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: job.isReady
              ? AppTheme.greenMatcha
              : job.isFailed
                  ? Colors.redAccent
                  : AppTheme.sakuraPrimary,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${job.polishStatusLabel} (${job.progress}%)',
                  style: const TextStyle(
                    color: AppTheme.textLight,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Sprawdź status teraz',
                onPressed: () => ref
                    .read(oracleSyncControllerProvider.notifier)
                    .pollActiveJobNow(),
                icon: const Icon(
                  Icons.refresh_rounded,
                  size: 18,
                  color: AppTheme.textMuted,
                ),
              ),
            ],
          ),
          LinearProgressIndicator(
            value: (job.progress / 100.0).clamp(0.0, 1.0),
            backgroundColor: AppTheme.bgDark,
            color: job.isFailed ? Colors.redAccent : AppTheme.greenMatcha,
          ),
          const SizedBox(height: 6),
          Text(
            'Zadanie: ${job.jobId}',
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 11),
          ),
          if (job.error != null) ...[
            const SizedBox(height: 6),
            Text(
              'Błąd: ${job.error}',
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ],
          if (job.isReady && job.islandId != null) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: syncState.isDownloading
                    ? null
                    : () async {
                        _tabController.animateTo(0);
                        await ref
                            .read(oracleSyncControllerProvider.notifier)
                            .downloadIsland(job.islandId!);
                      },
                icon: const Icon(Icons.download_for_offline_outlined, size: 18),
                label: const Text('Pobierz gotową wyspę offline'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.greenMatcha,
                  foregroundColor: AppTheme.bgDark,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  InputDecoration _inputDecoration({String? label, String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
      hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
      filled: true,
      fillColor: AppTheme.bgDark,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label, {this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppTheme.textMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: AppTheme.bgDark,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: color != null
              ? color!.withValues(alpha: 0.5)
              : AppTheme.surfaceBorder,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w500),
      ),
    );
  }
}
