import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/accent_idol.dart';
import 'package:language_islands_app/core/models/app_language.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/native_audio_picker_service.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/accent_lab/presentation/widgets/native_vault_tab.dart';
import 'package:language_islands_app/features/accent_lab/providers/accent_idols_controller.dart';
import 'package:language_islands_app/features/accent_lab/providers/accent_looper_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';
import 'package:path/path.dart' as p;

class AccentLabScreen extends ConsumerStatefulWidget {
  const AccentLabScreen({
    super.key,
    this.initialClipRelativePath,
    this.initialClipLabel,
    this.initialStartMs,
    this.initialEndMs,
    this.initialSpeed,
    this.initialLanguageCode,
    this.initialTabIndex = 0,
  });

  final String? initialClipRelativePath;
  final String? initialClipLabel;
  final int? initialStartMs;
  final int? initialEndMs;
  final double? initialSpeed;
  final String? initialLanguageCode;
  final int initialTabIndex;

  @override
  ConsumerState<AccentLabScreen> createState() => _AccentLabScreenState();
}

class _AccentLabScreenState extends ConsumerState<AccentLabScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late final AccentLooperController _looper;
  final NativeAudioPickerService _audioPicker = NativeAudioPickerService();
  bool _isImportingClip = false;

  static const List<double> _speedPresets = [0.6, 0.7, 0.8, 0.9, 1.0, 1.1];

  bool get _isIos => !kIsWeb && Platform.isIOS;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
      vsync: this,
    );
    _looper = ref.read(accentLooperControllerProvider.notifier);

    if (widget.initialClipRelativePath != null &&
        widget.initialClipRelativePath!.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          _looper.loadClip(
            widget.initialClipRelativePath!,
            label: widget.initialClipLabel,
            initialStartMs: widget.initialStartMs,
            initialEndMs: widget.initialEndMs,
            initialSpeed: widget.initialSpeed,
          ),
        );
      });
    }
  }

  @override
  void dispose() {
    unawaited(_looper.stopAll());
    _tabController.dispose();
    super.dispose();
  }

  static String _formatMs(int ms) {
    final safe = math.max(0, ms);
    final minutes = safe ~/ 60000;
    final seconds = (safe % 60000) ~/ 1000;
    final tenths = (safe % 1000) ~/ 100;
    final m = minutes.toString().padLeft(2, '0');
    final s = seconds.toString().padLeft(2, '0');
    return '$m:$s.$tenths';
  }

  String _resolveActiveLang() {
    final raw = widget.initialLanguageCode ??
        ref.watch(defaultTargetLanguageProvider).valueOrNull ??
        ref.read(languageSettingsRepositoryProvider).currentDefaultTargetLanguage;
    final normalized = raw.trim().toLowerCase();
    return normalized.isEmpty ? 'ja' : normalized;
  }

  AccentIdol? _resolveActiveIdol(List<AccentIdol> idols, String activeLang) {
    if (idols.isEmpty) return null;
    for (final idol in idols) {
      if (idol.languageCode.trim().toLowerCase() == activeLang &&
          idol.isActiveForLanguage) {
        return idol;
      }
    }
    for (final idol in idols) {
      if (idol.languageCode.trim().toLowerCase() == activeLang) {
        return idol;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final looperState = ref.watch(accentLooperControllerProvider);
    final idolsAsync = ref.watch(accentIdolsControllerProvider);
    final clipsAsync = ref.watch(availableAccentClipsProvider);
    final activeLang = _resolveActiveLang();
    final allIdols = idolsAsync.valueOrNull ?? const <AccentIdol>[];
    final idols = allIdols
        .where((i) => i.languageCode.trim().toLowerCase() == activeLang)
        .toList();
    final clips = clipsAsync.valueOrNull ?? const <String>[];
    final activeIdol = _resolveActiveIdol(idols, activeLang);

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      appBar: AppBar(
        backgroundColor: AppTheme.bgDark,
        title: const Text(
          'Accent Lab',
          style: TextStyle(
            color: AppTheme.textLight,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          if (looperState.isBusy)
            IconButton(
              tooltip: 'Zatrzymaj audio i mikrofon',
              icon: const Icon(
                Icons.stop_circle_outlined,
                color: Colors.redAccent,
              ),
              onPressed: () => unawaited(_looper.stopAll()),
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppTheme.sakuraPrimary,
          labelColor: AppTheme.sakuraPrimary,
          unselectedLabelColor: AppTheme.textMuted,
          dividerColor: AppTheme.surfaceBorder,
          tabs: const [
            Tab(text: 'Looper A–B'),
            Tab(text: 'Idole'),
            Tab(text: 'Skarbiec'),
          ],
        ),
      ),
      body: SafeArea(
        child: TabBarView(
          controller: _tabController,
          children: [
            _buildLooperTab(
              context: context,
              state: looperState,
              clips: clips,
              idols: idols,
              activeIdol: activeIdol,
            ),
            _buildIdolsTab(
              context: context,
              idolsAsync: idolsAsync,
            ),
            NativeVaultTab(
              activeLanguageCode: activeLang,
              userBlindSpots: activeIdol?.blindSpots ?? const [],
              hasLoadedLooperClip: looperState.hasClip,
              onApplyLoopToLooper: (startMs, endMs) {
                _looper.setRange(startMs, endMs);
                _tabController.animateTo(0);
              },
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Zakładka 1: Looper A–B i Lustro A/B
  // ---------------------------------------------------------------------------

  Widget _buildLooperTab({
    required BuildContext context,
    required AccentLooperState state,
    required List<String> clips,
    required List<AccentIdol> idols,
    required AccentIdol? activeIdol,
  }) {
    final canSlide = state.totalDurationMs >= AccentLooperState.minSegmentMs;
    final sliderMax = math.max(1.0, state.totalDurationMs.toDouble());
    final startVal = state.startMs.toDouble().clamp(0.0, sliderMax);
    final endVal = state.endMs.toDouble().clamp(startVal, sliderMax);

    final dropdownItems = <String>{
      ...clips,
      if (state.clipRelativePath != null) state.clipRelativePath!,
    }.toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // 1. Pasek Blind Spots aktywnego idola
        if (activeIdol != null && activeIdol.blindSpots.isNotEmpty) ...[
          _buildBlindSpotsBanner(activeIdol),
          const SizedBox(height: 12),
        ],

        // 2. Błąd operacji
        if (state.errorMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: Colors.redAccent.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: Colors.redAccent,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    state.errorMessage!,
                    style: const TextStyle(
                      color: AppTheme.textLight,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // 3. Wybór klipu audio + zakładki aktywnego idola
        _buildSectionCard(
          title: 'Klip wzorcowy',
          trailing: IconButton(
            tooltip: 'Odśwież listę klipów',
            icon: const Icon(
              Icons.refresh_rounded,
              size: 18,
              color: AppTheme.textMuted,
            ),
            onPressed: () => ref.invalidate(availableAccentClipsProvider),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (dropdownItems.isEmpty)
                const Text(
                  'Brak klipów w accent_clips/. Pobierz wyspę z klipem Warmup z Oracle Cloud lub dodaj własny plik .mp3 / .m4a.',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
                )
              else
                DropdownButtonFormField<String>(
                  initialValue: state.clipRelativePath != null &&
                          dropdownItems.contains(state.clipRelativePath)
                      ? state.clipRelativePath
                      : null,
                  dropdownColor: AppTheme.surfaceElevated,
                  style: const TextStyle(
                    color: AppTheme.textLight,
                    fontSize: 13,
                  ),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: AppTheme.bgDark,
                    hintText: 'Wybierz klip audio...',
                    hintStyle: const TextStyle(color: AppTheme.textMuted),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide:
                          const BorderSide(color: AppTheme.surfaceBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide:
                          const BorderSide(color: AppTheme.surfaceBorder),
                    ),
                  ),
                  items: dropdownItems
                      .map(
                        (path) => DropdownMenuItem<String>(
                          value: path,
                          child: Text(
                            p.basename(path),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value == null) return;
                    unawaited(_looper.loadClip(value, label: p.basename(value)));
                  },
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('accent_lab_add_file_button'),
                    onPressed: _isImportingClip
                        ? null
                        : () => _handleAddAudioFile(context),
                    icon: _isImportingClip
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.folder_open_rounded,
                            size: 16,
                            color: AppTheme.sakuraPrimary,
                          ),
                    label: const Text(
                      'Dodaj plik .mp3 / .m4a',
                      style: TextStyle(
                        color: AppTheme.sakuraPrimary,
                        fontSize: 12,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppTheme.surfaceBorder),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('accent_lab_download_url_button'),
                    onPressed: _isImportingClip
                        ? null
                        : () => _showDownloadClipFromUrlDialog(context),
                    icon: const Icon(
                      Icons.link_rounded,
                      size: 16,
                      color: AppTheme.greenMatcha,
                    ),
                    label: const Text(
                      'Pobierz z linku URL',
                      style: TextStyle(
                        color: AppTheme.greenMatcha,
                        fontSize: 12,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppTheme.surfaceBorder),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
              if (activeIdol != null && activeIdol.clipBookmarks.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'Zakładki (${activeIdol.name}):',
                  style: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: activeIdol.clipBookmarks.map((bm) {
                    return ActionChip(
                      backgroundColor: AppTheme.surfaceElevated,
                      side: const BorderSide(color: AppTheme.surfaceBorder),
                      label: Text(
                        '${bm.label} (${_formatMs(bm.startMs)}–${_formatMs(bm.endMs)})',
                        style: const TextStyle(
                          color: AppTheme.textLight,
                          fontSize: 12,
                        ),
                      ),
                      onPressed: () {
                        unawaited(
                          _looper.loadClip(
                            bm.clipRelativePath,
                            label: bm.label,
                            initialStartMs: bm.startMs,
                            initialEndMs: bm.endMs,
                            initialSpeed: bm.defaultSpeed,
                          ),
                        );
                      },
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 12),

        // 4. Zakres A–B i precyzyjne docięcie
        _buildSectionCard(
          title: 'Zakres pętli A–B',
          trailing: Text(
            state.hasClip
                ? 'Długość: ${_formatMs(state.endMs - state.startMs)}'
                : 'Brak klipu',
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      'A: ${_formatMs(state.startMs)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.sakuraPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      'Całość: ${_formatMs(state.totalDurationMs)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      'B: ${_formatMs(state.endMs)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.greenMatcha,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              RangeSlider(
                values: RangeValues(startVal, endVal),
                min: 0.0,
                max: sliderMax,
                activeColor: AppTheme.sakuraPrimary,
                inactiveColor: AppTheme.surfaceBorder,
                onChanged: canSlide
                    ? (values) {
                        _looper.setRange(
                          values.start.round(),
                          values.end.round(),
                        );
                      }
                    : null,
              ),
              const SizedBox(height: 4),
              _buildNudgeRow(
                label: 'Punkt A',
                accentColor: AppTheme.sakuraPrimary,
                enabled: canSlide,
                onNudge: _looper.nudgeStart,
              ),
              const SizedBox(height: 6),
              _buildNudgeRow(
                label: 'Punkt B',
                accentColor: AppTheme.greenMatcha,
                enabled: canSlide,
                onNudge: _looper.nudgeEnd,
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // 5. Sterowanie pętlą, trybem i prędkością
        _buildSectionCard(
          title: 'Sterowanie pętlą',
          trailing: Text(
            'Powtórzenia: ${state.loopCount}',
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 46,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: state.isPlayingLoop
                        ? Colors.redAccent
                        : AppTheme.sakuraPrimary,
                    foregroundColor: AppTheme.bgDark,
                  ),
                  onPressed: state.hasClip
                      ? () {
                          if (state.isPlayingLoop) {
                            unawaited(_looper.stopLoop());
                          } else {
                            unawaited(_looper.startLoop());
                          }
                        }
                      : null,
                  icon: Icon(
                    state.isPlayingLoop
                        ? Icons.stop_rounded
                        : Icons.loop_rounded,
                  ),
                  label: Text(
                    state.isPlayingLoop
                        ? 'Zatrzymaj pętlę A–B'
                        : 'Start pętli A–B',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<AccentLoopMode>(
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return AppTheme.sakuraPrimary.withValues(alpha: 0.2);
                    }
                    return AppTheme.bgDark;
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return AppTheme.sakuraPrimary;
                    }
                    return AppTheme.textMuted;
                  }),
                ),
                segments: const [
                  ButtonSegment(
                    value: AccentLoopMode.chorusing,
                    label: Text('Chorusing'),
                    icon: Icon(Icons.graphic_eq_rounded, size: 16),
                  ),
                  ButtonSegment(
                    value: AccentLoopMode.shadowing,
                    label: Text('Shadowing'),
                    icon: Icon(Icons.record_voice_over_rounded, size: 16),
                  ),
                ],
                selected: {state.mode},
                onSelectionChanged: (selection) {
                  _looper.setMode(selection.first);
                },
              ),
              if (state.mode == AccentLoopMode.shadowing) ...[
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Pauza na powtórzenie',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                    ),
                    Text(
                      '${(state.pauseMs / 1000).toStringAsFixed(1)} s',
                      style: const TextStyle(
                        color: AppTheme.textLight,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: state.pauseMs.toDouble().clamp(
                        AccentLooperState.minPauseMs.toDouble(),
                        AccentLooperState.maxPauseMs.toDouble(),
                      ),
                  min: AccentLooperState.minPauseMs.toDouble(),
                  max: AccentLooperState.maxPauseMs.toDouble(),
                  divisions: 35,
                  activeColor: AppTheme.sakuraPrimary,
                  inactiveColor: AppTheme.surfaceBorder,
                  onChanged: (v) => _looper.setPauseMs(v.round()),
                ),
              ],
              const SizedBox(height: 10),
              const Text(
                'Prędkość odtwarzania',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _speedPresets.map((preset) {
                  final selected = (state.speed - preset).abs() < 0.01;
                  return ChoiceChip(
                    label: Text('${preset.toStringAsFixed(1)}x'),
                    selected: selected,
                    selectedColor:
                        AppTheme.sakuraPrimary.withValues(alpha: 0.25),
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
                    ),
                    onSelected: (_) => _looper.setSpeed(preset),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.textLight,
                  side: const BorderSide(color: AppTheme.surfaceBorder),
                ),
                onPressed: state.hasClip && idols.isNotEmpty
                    ? () => _showSaveBookmarkDialog(
                          context,
                          state: state,
                          idols: idols,
                          defaultIdol: activeIdol,
                        )
                    : null,
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: Text(
                  idols.isEmpty
                      ? 'Dodaj Idola, aby zapisać zakładkę A–B'
                      : 'Zapisz zakładkę A–B u Idola',
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // 6. Karta Lustro A/B (Idol ⇄ Ty)
        _buildMirrorCard(state),
      ],
    );
  }

  Widget _buildBlindSpotsBanner(AccentIdol idol) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppTheme.yellowPrompt.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.hearing_rounded,
                size: 16,
                color: AppTheme.yellowPrompt,
              ),
              const SizedBox(width: 6),
              Text(
                'Ślepe punkty (${idol.name})',
                style: const TextStyle(
                  color: AppTheme.yellowPrompt,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: idol.blindSpots
                .map(
                  (spot) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.bgDark,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: AppTheme.surfaceBorder),
                    ),
                    child: Text(
                      spot,
                      style: const TextStyle(
                        color: AppTheme.textLight,
                        fontSize: 12,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildNudgeRow({
    required String label,
    required Color accentColor,
    required bool enabled,
    required void Function(int deltaMs) onNudge,
  }) {
    const deltas = [
      (-500, '-0.5s'),
      (-100, '-0.1s'),
      (100, '+0.1s'),
      (500, '+0.5s'),
    ];
    return Row(
      children: [
        SizedBox(
          width: 64,
          child: Text(
            label,
            style: TextStyle(
              color: accentColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: deltas.map((entry) {
              return OutlinedButton(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: const Size(48, 30),
                  side: const BorderSide(color: AppTheme.surfaceBorder),
                  foregroundColor: AppTheme.textLight,
                ),
                onPressed: enabled ? () => onNudge(entry.$1) : null,
                child: Text(entry.$2, style: const TextStyle(fontSize: 11)),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildMirrorCard(AccentLooperState state) {
    final idolActive =
        state.isPlayingAbComparison && state.abPhase == AccentAbPhase.playingIdol;
    final userActive =
        state.isPlayingAbComparison && state.abPhase == AccentAbPhase.playingUser;

    return _buildSectionCard(
      title: 'Lustro A/B (Idol ⇄ Ty)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _buildPhaseIndicator(
                  label: 'Głos Idola',
                  icon: Icons.spatial_audio_off_rounded,
                  isActive: idolActive,
                  activeColor: AppTheme.sakuraPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildPhaseIndicator(
                  label: 'Twój głos',
                  icon: Icons.mic_rounded,
                  isActive: userActive || state.isRecordingUser,
                  activeColor: state.isRecordingUser
                      ? Colors.redAccent
                      : AppTheme.greenMatcha,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: state.isRecordingUser
                        ? Colors.redAccent
                        : AppTheme.surfaceElevated,
                    foregroundColor: state.isRecordingUser
                        ? AppTheme.textLight
                        : AppTheme.textLight,
                  ),
                  onPressed: () {
                    if (state.isRecordingUser) {
                      unawaited(_looper.stopUserRecording());
                    } else {
                      unawaited(_looper.startUserRecording());
                    }
                  },
                  icon: Icon(
                    state.isRecordingUser
                        ? Icons.stop_rounded
                        : Icons.fiber_manual_record_rounded,
                    color: state.isRecordingUser
                        ? AppTheme.textLight
                        : Colors.redAccent,
                    size: 18,
                  ),
                  label: Text(state.isRecordingUser ? 'Stop' : 'Nagraj się'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: state.isPlayingAbComparison
                        ? AppTheme.greenMatcha
                        : AppTheme.surfaceElevated,
                    foregroundColor: state.isPlayingAbComparison
                        ? AppTheme.bgDark
                        : AppTheme.textLight,
                  ),
                  onPressed: (state.hasClip && state.hasUserRecording)
                      ? () {
                          if (state.isPlayingAbComparison) {
                            unawaited(_looper.stopAbComparison());
                          } else {
                            unawaited(_looper.startAbComparison());
                          }
                        }
                      : null,
                  icon: Icon(
                    state.isPlayingAbComparison
                        ? Icons.stop_rounded
                        : Icons.compare_arrows_rounded,
                    size: 18,
                  ),
                  label: Text(
                    state.isPlayingAbComparison
                        ? 'Stop A/B'
                        : 'Porównaj A/B',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPhaseIndicator({
    required String label,
    required IconData icon,
    required bool isActive,
    required Color activeColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: isActive
            ? activeColor.withValues(alpha: 0.16)
            : AppTheme.bgDark,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isActive ? activeColor : AppTheme.surfaceBorder,
          width: isActive ? 1.5 : 1,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 16,
            color: isActive ? activeColor : AppTheme.textMuted,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isActive ? activeColor : AppTheme.textMuted,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Zakładka 2: Idole (Plemię)
  // ---------------------------------------------------------------------------

  Widget _buildIdolsTab({
    required BuildContext context,
    required AsyncValue<List<AccentIdol>> idolsAsync,
  }) {
    return idolsAsync.when(
      loading: () => const Center(
        child: CircularProgressIndicator(color: AppTheme.sakuraPrimary),
      ),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Błąd wczytywania profili idoli: $err',
            style: const TextStyle(color: Colors.redAccent),
          ),
        ),
      ),
      data: (allIdols) {
        final activeLang = _resolveActiveLang();
        final idols = allIdols
            .where((i) => i.languageCode.trim().toLowerCase() == activeLang)
            .toList();
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Profile wzorców akcentu',
                  style: TextStyle(
                    color: AppTheme.textLight,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.sakuraPrimary,
                    foregroundColor: AppTheme.bgDark,
                  ),
                  onPressed: () => _showIdolEditorDialog(context),
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                  label: const Text('Dodaj Idola'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (idols.isEmpty)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.surfaceBorder),
                ),
                child: const Text(
                  'Nie masz jeszcze żadnego Idola. Dodaj osobę, której barwę głosu, rytm i intonację chcesz naśladować, zapisuj ślepe punkty oraz zakładki A–B.',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
                ),
              )
            else
              ...idols.map((idol) => _buildIdolCard(context, idol)),
          ],
        );
      },
    );
  }

  Widget _buildIdolCard(BuildContext context, AccentIdol idol) {
    final langName = AppLanguage.fromCode(idol.languageCode)?.name ??
        idol.languageCode.toUpperCase();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: idol.isActiveForLanguage
              ? AppTheme.sakuraPrimary.withValues(alpha: 0.6)
              : AppTheme.surfaceBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        idol.name,
                        style: const TextStyle(
                          color: AppTheme.textLight,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.bgDark,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AppTheme.surfaceBorder),
                      ),
                      child: Text(
                        langName,
                        style: const TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    if (idol.isActiveForLanguage) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.sakuraPrimary.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'Aktywny',
                          style: TextStyle(
                            color: AppTheme.sakuraPrimary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!idol.isActiveForLanguage)
                IconButton(
                  tooltip: 'Ustaw jako aktywnego dla języka',
                  icon: const Icon(
                    Icons.star_border_rounded,
                    color: AppTheme.textMuted,
                    size: 20,
                  ),
                  onPressed: () {
                    unawaited(
                      ref
                          .read(accentIdolsControllerProvider.notifier)
                          .setActiveForLanguage(idol.id),
                    );
                  },
                ),
              IconButton(
                tooltip: 'Edytuj Idola',
                icon: const Icon(
                  Icons.edit_outlined,
                  color: AppTheme.textMuted,
                  size: 19,
                ),
                onPressed: () => _showIdolEditorDialog(context, existing: idol),
              ),
              IconButton(
                tooltip: 'Usuń Idola',
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.redAccent,
                  size: 19,
                ),
                onPressed: () {
                  unawaited(
                    ref
                        .read(accentIdolsControllerProvider.notifier)
                        .deleteIdol(idol.id),
                  );
                },
              ),
            ],
          ),
          if (idol.voiceNotes.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              idol.voiceNotes,
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
            ),
          ],
          if (idol.blindSpots.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: idol.blindSpots
                  .map(
                    (spot) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.bgDark,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: AppTheme.yellowPrompt.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        spot,
                        style: const TextStyle(
                          color: AppTheme.yellowPrompt,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          if (idol.clipBookmarks.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              'Zakładki A–B (kliknij, aby otworzyć w Looperze):',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 6),
            ...idol.clipBookmarks.map((bm) {
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  color: AppTheme.bgDark,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.surfaceBorder),
                ),
                child: ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 2,
                  ),
                  leading: const Icon(
                    Icons.play_circle_outline_rounded,
                    color: AppTheme.sakuraPrimary,
                    size: 20,
                  ),
                  title: Text(
                    bm.label,
                    style: const TextStyle(
                      color: AppTheme.textLight,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    '${_formatMs(bm.startMs)}–${_formatMs(bm.endMs)} · ${bm.defaultSpeed.toStringAsFixed(1)}x'
                    '${bm.pronunciationFocus != null && bm.pronunciationFocus!.isNotEmpty ? ' · ${bm.pronunciationFocus}' : ''}',
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                    ),
                  ),
                  trailing: IconButton(
                    tooltip: 'Usuń zakładkę',
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: AppTheme.textMuted,
                    ),
                    onPressed: () {
                      unawaited(
                        ref
                            .read(accentIdolsControllerProvider.notifier)
                            .removeBookmarkFromIdol(idol.id, bm.id),
                      );
                    },
                  ),
                  onTap: () {
                    _tabController.animateTo(0);
                    unawaited(
                      _looper.loadClip(
                        bm.clipRelativePath,
                        label: bm.label,
                        initialStartMs: bm.startMs,
                        initialEndMs: bm.endMs,
                        initialSpeed: bm.defaultSpeed,
                      ),
                    );
                  },
                ),
              );
            }),
          ],
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Linki źródłowe (YouTube / Spotify / podcasty)',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              TextButton.icon(
                onPressed: () => _showAddLinkDialog(context, idol),
                icon: const Icon(
                  Icons.add_link_rounded,
                  size: 16,
                  color: AppTheme.sakuraPrimary,
                ),
                label: const Text(
                  'Dodaj link',
                  style: TextStyle(
                    color: AppTheme.sakuraPrimary,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          ...idol.externalLinks.map((link) {
            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.bgDark,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.surfaceBorder),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          link.label,
                          style: const TextStyle(
                            color: AppTheme.textLight,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (link.timestampHint != null &&
                            link.timestampHint!.isNotEmpty)
                          Text(
                            'Fragment: ${link.timestampHint}',
                            style: const TextStyle(
                              color: AppTheme.sakuraPrimary,
                              fontSize: 11,
                            ),
                          ),
                        Text(
                          link.url,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Kopiuj link',
                    icon: const Icon(
                      Icons.copy_rounded,
                      size: 17,
                      color: AppTheme.greenMatcha,
                    ),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: link.url));
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Skopiowano link do schowka.'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                  ),
                  IconButton(
                    tooltip: 'Usuń link',
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: AppTheme.textMuted,
                    ),
                    onPressed: () {
                      unawaited(
                        ref
                            .read(accentIdolsControllerProvider.notifier)
                            .removeExternalLink(idol.id, link.id),
                      );
                    },
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Wspólne karty i dialogi
  // ---------------------------------------------------------------------------

  Widget _buildSectionCard({
    required String title,
    required Widget child,
    Widget? trailing,
  }) {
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
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.textLight,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing,
              ],
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Future<void> _handleAddAudioFile(BuildContext context) async {
    if (!_isIos) {
      await _showImportLocalClipDialog(context);
      return;
    }

    setState(() => _isImportingClip = true);
    try {
      final relPath = await _audioPicker.pickAudioFileOnIos();
      if (!mounted) return;
      if (relPath == null || relPath.trim().isEmpty) return;

      ref.invalidate(availableAccentClipsProvider);
      await _looper.loadClip(relPath, label: p.basename(relPath));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Dodano klip: ${p.basename(relPath)}'),
          backgroundColor: AppTheme.surfaceElevated,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Nie udało się dodać pliku audio: $e'),
          backgroundColor: Colors.redAccent.shade700,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isImportingClip = false);
    }
  }

  Future<void> _showDownloadClipFromUrlDialog(BuildContext context) async {
    final urlController = TextEditingController();
    String? error;
    var isDownloading = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: AppTheme.surface,
              title: const Text(
                'Pobierz klip z linku URL',
                style: TextStyle(color: AppTheme.textLight, fontSize: 16),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    key: const ValueKey('accent_lab_url_input'),
                    controller: urlController,
                    enabled: !isDownloading,
                    style: const TextStyle(color: AppTheme.textLight),
                    decoration: const InputDecoration(
                      labelText: 'Bezpośredni link (.mp3 / .m4a / .wav)',
                      hintText: 'https://example.com/clip.mp3',
                      labelStyle: TextStyle(color: AppTheme.textMuted),
                    ),
                  ),
                  if (isDownloading) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(
                      color: AppTheme.sakuraPrimary,
                    ),
                  ],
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
              actions: [
                TextButton(
                  onPressed: isDownloading
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Anuluj'),
                ),
                FilledButton(
                  onPressed: isDownloading
                      ? null
                      : () async {
                          setDialogState(() {
                            isDownloading = true;
                            error = null;
                          });
                          try {
                            final rel = await _audioPicker
                                .downloadAudioFromUrl(urlController.text);
                            ref.invalidate(availableAccentClipsProvider);
                            if (!dialogContext.mounted) return;
                            Navigator.of(dialogContext).pop();
                            await _looper.loadClip(
                              rel,
                              label: p.basename(rel),
                            );
                          } catch (e) {
                            if (!dialogContext.mounted) return;
                            setDialogState(() {
                              isDownloading = false;
                              error = e
                                  .toString()
                                  .replaceFirst('FormatException: ', '');
                            });
                          }
                        },
                  child: const Text('Pobierz'),
                ),
              ],
            );
          },
        );
      },
    );

    urlController.dispose();
  }

  Future<void> _showImportLocalClipDialog(BuildContext context) async {
    final pathController = TextEditingController();
    final nameController = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: AppTheme.surface,
              title: const Text(
                'Importuj lokalny klip audio',
                style: TextStyle(color: AppTheme.textLight, fontSize: 16),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: pathController,
                    style: const TextStyle(color: AppTheme.textLight),
                    decoration: const InputDecoration(
                      labelText: 'Ścieżka do pliku (.mp3 / .m4a / .wav)',
                      hintText: r'C:\Users\...\clip.mp3',
                      labelStyle: TextStyle(color: AppTheme.textMuted),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: nameController,
                    style: const TextStyle(color: AppTheme.textLight),
                    decoration: const InputDecoration(
                      labelText: 'Opcjonalna nazwa pliku',
                      labelStyle: TextStyle(color: AppTheme.textMuted),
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
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Anuluj'),
                ),
                FilledButton(
                  onPressed: () async {
                    try {
                      final rel = await ref
                          .read(accentIdolsControllerProvider.notifier)
                          .importLocalClipFile(
                            pathController.text,
                            preferredName: nameController.text.trim().isEmpty
                                ? null
                                : nameController.text.trim(),
                          );
                      if (!dialogContext.mounted) return;
                      Navigator.of(dialogContext).pop();
                      await _looper.loadClip(rel, label: p.basename(rel));
                    } catch (e) {
                      setDialogState(() {
                        error = e.toString().replaceFirst('ArgumentError: ', '');
                      });
                    }
                  },
                  child: const Text('Importuj'),
                ),
              ],
            );
          },
        );
      },
    );

    pathController.dispose();
    nameController.dispose();
  }

  Future<void> _showSaveBookmarkDialog(
    BuildContext context, {
    required AccentLooperState state,
    required List<AccentIdol> idols,
    required AccentIdol? defaultIdol,
  }) async {
    String selectedIdolId = defaultIdol?.id ?? idols.first.id;
    final labelController = TextEditingController(
      text: '${state.clipLabel ?? 'Klip'} ${_formatMs(state.startMs)}',
    );
    final focusController = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: AppTheme.surface,
              title: const Text(
                'Zapisz zakładkę A–B',
                style: TextStyle(color: AppTheme.textLight, fontSize: 16),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedIdolId,
                    dropdownColor: AppTheme.surfaceElevated,
                    style: const TextStyle(color: AppTheme.textLight),
                    decoration: const InputDecoration(
                      labelText: 'Idol',
                      labelStyle: TextStyle(color: AppTheme.textMuted),
                    ),
                    items: idols
                        .map(
                          (i) => DropdownMenuItem<String>(
                            value: i.id,
                            child: Text(i.name),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setDialogState(() => selectedIdolId = v);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: labelController,
                    style: const TextStyle(color: AppTheme.textLight),
                    decoration: const InputDecoration(
                      labelText: 'Etykieta zakładki',
                      labelStyle: TextStyle(color: AppTheme.textMuted),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: focusController,
                    style: const TextStyle(color: AppTheme.textLight),
                    decoration: const InputDecoration(
                      labelText: 'Fokus wymowy (opcjonalnie)',
                      hintText: 'np. redukcja o → a, miękkie r',
                      labelStyle: TextStyle(color: AppTheme.textMuted),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Anuluj'),
                ),
                FilledButton(
                  onPressed: () async {
                    final label = labelController.text.trim();
                    if (label.isEmpty || state.clipRelativePath == null) return;
                    final bookmark = AccentClipBookmark(
                      id: 'bm_${DateTime.now().microsecondsSinceEpoch}',
                      label: label,
                      clipRelativePath: state.clipRelativePath!,
                      startMs: state.startMs,
                      endMs: state.endMs,
                      defaultSpeed: state.speed,
                      pronunciationFocus: focusController.text.trim().isEmpty
                          ? null
                          : focusController.text.trim(),
                    );
                    await ref
                        .read(accentIdolsControllerProvider.notifier)
                        .addBookmarkToIdol(selectedIdolId, bookmark);
                    if (!dialogContext.mounted) return;
                    Navigator.of(dialogContext).pop();
                  },
                  child: const Text('Zapisz'),
                ),
              ],
            );
          },
        );
      },
    );

    labelController.dispose();
    focusController.dispose();
  }

  Future<void> _showIdolEditorDialog(
    BuildContext context, {
    AccentIdol? existing,
  }) async {
    final unlocked = ref.read(unlockedLanguagesProvider);
    final languageCodes = <String>{
      ...unlocked.map((l) => l.code),
      'ru',
      'pl',
      if (existing != null) existing.languageCode,
    }.toList();

    final nameController = TextEditingController(text: existing?.name ?? '');
    final notesController =
        TextEditingController(text: existing?.voiceNotes ?? '');
    final spotController = TextEditingController();
    String selectedLang = existing?.languageCode ??
        (languageCodes.contains('ru') ? 'ru' : languageCodes.first);
    bool isActive = existing?.isActiveForLanguage ?? true;
    final spots = List<String>.from(existing?.blindSpots ?? const []);

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: AppTheme.surface,
              title: Text(
                existing == null ? 'Nowy Idol' : 'Edytuj Idola',
                style: const TextStyle(color: AppTheme.textLight, fontSize: 16),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: nameController,
                      style: const TextStyle(color: AppTheme.textLight),
                      decoration: const InputDecoration(
                        labelText: 'Imię / pseudonim',
                        hintText: 'np. Ник Завриев',
                        labelStyle: TextStyle(color: AppTheme.textMuted),
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: selectedLang,
                      dropdownColor: AppTheme.surfaceElevated,
                      style: const TextStyle(color: AppTheme.textLight),
                      decoration: const InputDecoration(
                        labelText: 'Język',
                        labelStyle: TextStyle(color: AppTheme.textMuted),
                      ),
                      items: languageCodes.map((code) {
                        final label = AppLanguage.fromCode(code)?.name ??
                            code.toUpperCase();
                        return DropdownMenuItem<String>(
                          value: code,
                          child: Text('$label ($code)'),
                        );
                      }).toList(),
                      onChanged: (v) {
                        if (v != null) setDialogState(() => selectedLang = v);
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: notesController,
                      maxLines: 2,
                      style: const TextStyle(color: AppTheme.textLight),
                      decoration: const InputDecoration(
                        labelText: 'Notatki o głosie (barwa, rezonans, rytm)',
                        labelStyle: TextStyle(color: AppTheme.textMuted),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: spotController,
                            style: const TextStyle(color: AppTheme.textLight),
                            decoration: const InputDecoration(
                              labelText: 'Dodaj ślepy punkt',
                              hintText: 'np. akanie, ciemne ł',
                              labelStyle: TextStyle(color: AppTheme.textMuted),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.add_circle_outline_rounded,
                            color: AppTheme.sakuraPrimary,
                          ),
                          onPressed: () {
                            final text = spotController.text.trim();
                            if (text.isEmpty || spots.contains(text)) return;
                            setDialogState(() {
                              spots.add(text);
                              spotController.clear();
                            });
                          },
                        ),
                      ],
                    ),
                    if (spots.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: spots
                            .map(
                              (s) => InputChip(
                                label: Text(s),
                                backgroundColor: AppTheme.bgDark,
                                labelStyle: const TextStyle(
                                  color: AppTheme.textLight,
                                  fontSize: 12,
                                ),
                                onDeleted: () {
                                  setDialogState(() => spots.remove(s));
                                },
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Aktywny wzorzec dla tego języka',
                        style: TextStyle(
                          color: AppTheme.textLight,
                          fontSize: 13,
                        ),
                      ),
                      value: isActive,
                      activeThumbColor: AppTheme.sakuraPrimary,
                      onChanged: (v) => setDialogState(() => isActive = v),
                    ),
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
                    final name = nameController.text.trim();
                    if (name.isEmpty) return;
                    final idol = (existing ??
                            AccentIdol(
                              id: 'idol_${DateTime.now().microsecondsSinceEpoch}',
                              name: name,
                              languageCode: selectedLang,
                              createdAt: DateTime.now().toUtc(),
                            ))
                        .copyWith(
                      name: name,
                      languageCode: selectedLang,
                      voiceNotes: notesController.text.trim(),
                      blindSpots: spots,
                      isActiveForLanguage: isActive,
                    );
                    await ref
                        .read(accentIdolsControllerProvider.notifier)
                        .saveIdol(idol);
                    if (!dialogContext.mounted) return;
                    Navigator.of(dialogContext).pop();
                  },
                  child: const Text('Zapisz'),
                ),
              ],
            );
          },
        );
      },
    );

    nameController.dispose();
    notesController.dispose();
    spotController.dispose();
  }

  Future<void> _showAddLinkDialog(BuildContext context, AccentIdol idol) async {
    final labelController = TextEditingController();
    final urlController = TextEditingController();
    final tsController = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppTheme.surface,
          title: const Text(
            'Dodaj link źródłowy',
            style: TextStyle(color: AppTheme.textLight, fontSize: 16),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: labelController,
                style: const TextStyle(color: AppTheme.textLight),
                decoration: const InputDecoration(
                  labelText: 'Nazwa materiału',
                  hintText: 'np. Планетроника — Bergen',
                  labelStyle: TextStyle(color: AppTheme.textMuted),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: urlController,
                style: const TextStyle(color: AppTheme.textLight),
                decoration: const InputDecoration(
                  labelText: 'URL (YouTube / Spotify / SoundCloud)',
                  labelStyle: TextStyle(color: AppTheme.textMuted),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: tsController,
                style: const TextStyle(color: AppTheme.textLight),
                decoration: const InputDecoration(
                  labelText: 'Znacznik czasu (opcjonalnie)',
                  hintText: 'np. 03:30–03:42',
                  labelStyle: TextStyle(color: AppTheme.textMuted),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Anuluj'),
            ),
            FilledButton(
              onPressed: () async {
                final label = labelController.text.trim();
                final url = urlController.text.trim();
                if (label.isEmpty || url.isEmpty) return;
                final link = AccentExternalLink(
                  id: 'link_${DateTime.now().microsecondsSinceEpoch}',
                  label: label,
                  url: url,
                  timestampHint: tsController.text.trim().isEmpty
                      ? null
                      : tsController.text.trim(),
                );
                await ref
                    .read(accentIdolsControllerProvider.notifier)
                    .addExternalLink(idol.id, link);
                if (!dialogContext.mounted) return;
                Navigator.of(dialogContext).pop();
              },
              child: const Text('Dodaj'),
            ),
          ],
        );
      },
    );

    labelController.dispose();
    urlController.dispose();
    tsController.dispose();
  }
}
