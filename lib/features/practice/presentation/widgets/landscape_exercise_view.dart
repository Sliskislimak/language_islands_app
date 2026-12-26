import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/app_language.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/practice/presentation/widgets/audio_settings_sheet.dart';
import 'package:language_islands_app/features/practice/providers/practice_session_notifier.dart';
import 'package:language_islands_app/features/practice/providers/practice_session_state.dart';
import 'package:language_islands_app/features/practice/sentence_display_lines.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Vertical row slots available in [LandscapeExerciseView].
enum LandscapeRowType {
  target,
  katakana,
  romaji,
  translation;

  static const List<LandscapeRowType> defaultOrder = [
    LandscapeRowType.target,
    LandscapeRowType.katakana,
    LandscapeRowType.romaji,
    LandscapeRowType.translation,
  ];

  String labelFor(String targetLangName) => switch (this) {
        LandscapeRowType.target => '$targetLangName (tekst docelowy)',
        LandscapeRowType.katakana => 'Katakana / Hiragana',
        LandscapeRowType.romaji => 'Zapis fonetyczny',
        LandscapeRowType.translation => 'Tłumaczenie (PL)',
      };

  String hiddenLabelFor(String targetLangName) => switch (this) {
        LandscapeRowType.target => '$targetLangName ukryty',
        LandscapeRowType.katakana => 'Katakana ukryta',
        LandscapeRowType.romaji => 'Zapis fonetyczny ukryty',
        LandscapeRowType.translation => 'Tłumaczenie ukryte',
      };

  Key get toggleKey => switch (this) {
        LandscapeRowType.target =>
          const ValueKey('landscape_toggle_target_visibility'),
        LandscapeRowType.katakana =>
          const ValueKey('landscape_toggle_katakana_visibility'),
        LandscapeRowType.romaji =>
          const ValueKey('landscape_toggle_romaji_visibility'),
        LandscapeRowType.translation =>
          const ValueKey('landscape_toggle_translation_visibility'),
      };

  Color get accentColor => switch (this) {
        LandscapeRowType.target => AppTheme.sakuraPrimary,
        LandscapeRowType.katakana => AppTheme.phoneticText,
        LandscapeRowType.romaji => AppTheme.yellowPrompt,
        LandscapeRowType.translation => AppTheme.textMuted,
      };

  static LandscapeRowType? tryParse(String raw) {
    for (final value in LandscapeRowType.values) {
      if (value.name == raw) return value;
    }
    return null;
  }

  static List<LandscapeRowType> normalizeOrder(Iterable<String> rawNames) {
    final result = <LandscapeRowType>[];
    for (final raw in rawNames) {
      final parsed = tryParse(raw);
      if (parsed != null && !result.contains(parsed)) {
        result.add(parsed);
      }
    }
    for (final fallback in defaultOrder) {
      if (!result.contains(fallback)) {
        result.add(fallback);
      }
    }
    return result;
  }
}

/// Dedicated horizontal Desk / Landscape mode view for Shadowing & Active Recall.
///
/// Optimized for desk/stand use with high-contrast, auto-fitted typography
/// across the full screen width and a compact top bar.
class LandscapeExerciseView extends ConsumerStatefulWidget {
  const LandscapeExerciseView({
    super.key,
    required this.onExit,
  });

  /// Action when user taps exit / return to list.
  final VoidCallback onExit;

  @override
  ConsumerState<LandscapeExerciseView> createState() =>
      _LandscapeExerciseViewState();
}

class _LandscapeExerciseViewState extends ConsumerState<LandscapeExerciseView> {
  static const String _orderPrefsKey = 'landscape_row_order_v1';
  static const String _hiddenPrefsKey = 'landscape_hidden_rows_v1';

  final FocusNode _focusNode = FocusNode();

  List<LandscapeRowType> _rowOrder =
      List<LandscapeRowType>.from(LandscapeRowType.defaultOrder);
  Set<LandscapeRowType> _hiddenRows = <LandscapeRowType>{};
  bool _isEditingLayout = false;

  @override
  void initState() {
    super.initState();
    _loadLayoutPrefs();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _loadLayoutPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedOrder = prefs.getStringList(_orderPrefsKey);
      final savedHidden = prefs.getStringList(_hiddenPrefsKey);
      if (!mounted) return;
      setState(() {
        if (savedOrder != null && savedOrder.isNotEmpty) {
          _rowOrder = LandscapeRowType.normalizeOrder(savedOrder);
        }
        if (savedHidden != null) {
          _hiddenRows = savedHidden
              .map(LandscapeRowType.tryParse)
              .whereType<LandscapeRowType>()
              .toSet();
        }
      });
    } catch (_) {
      // Ignore storage errors gracefully in tests or restricted environments.
    }
  }

  Future<void> _saveLayoutPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _orderPrefsKey,
        _rowOrder.map((e) => e.name).toList(),
      );
      await prefs.setStringList(
        _hiddenPrefsKey,
        _hiddenRows.map((e) => e.name).toList(),
      );
    } catch (_) {
      // Best-effort persistence.
    }
  }

  void _toggleRowVisibility(LandscapeRowType row) {
    setState(() {
      if (_hiddenRows.contains(row)) {
        _hiddenRows.remove(row);
      } else {
        _hiddenRows.add(row);
      }
    });
    _saveLayoutPrefs();
  }

  void _reorderActiveRows(
    List<LandscapeRowType> activeRows,
    int oldIndex,
    int newIndex,
  ) {
    if (oldIndex < newIndex) newIndex -= 1;
    if (oldIndex == newIndex) return;
    if (oldIndex < 0 || oldIndex >= activeRows.length) return;
    if (newIndex < 0 || newIndex >= activeRows.length) return;

    final reorderedActive = List<LandscapeRowType>.from(activeRows);
    final moved = reorderedActive.removeAt(oldIndex);
    reorderedActive.insert(newIndex, moved);

    // Map reordered active rows back into the full _rowOrder slots
    // so currently absent rows (e.g. katakana on Russian cards) keep their positions.
    var cursor = 0;
    final nextFull = <LandscapeRowType>[];
    for (final slot in _rowOrder) {
      if (reorderedActive.contains(slot)) {
        nextFull.add(reorderedActive[cursor++]);
      } else {
        nextFull.add(slot);
      }
    }

    setState(() {
      _rowOrder = nextFull;
    });
    _saveLayoutPrefs();
  }

  void _resetLayoutToDefault() {
    setState(() {
      _rowOrder = List<LandscapeRowType>.from(LandscapeRowType.defaultOrder);
      _hiddenRows = <LandscapeRowType>{};
    });
    _saveLayoutPrefs();
  }

  void _enterInlineEditMode() {
    if (!_isEditingLayout) {
      HapticFeedback.mediumImpact();
      setState(() => _isEditingLayout = true);
    }
  }

  Future<void> _openLayoutSettingsSheet(
    BuildContext context,
    String targetLangName,
  ) async {
    HapticFeedback.mediumImpact();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.swap_vert_rounded,
                          color: AppTheme.sakuraPrimary,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Układ i widoczność wierszy',
                            style: TextStyle(
                              color: AppTheme.textLight,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            _resetLayoutToDefault();
                            setSheetState(() {});
                          },
                          child: const Text(
                            'Domyślny',
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.of(sheetContext).pop(),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.sakuraPrimary,
                            foregroundColor: AppTheme.bgDark,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                          ),
                          child: const Text('Gotowe'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Przeciągnij uchwyt, aby zmienić kolejność, lub stuknij oko, aby ukryć element.',
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 240),
                      child: ReorderableListView.builder(
                        shrinkWrap: true,
                        buildDefaultDragHandles: false,
                        itemCount: _rowOrder.length,
                        onReorder: (oldIndex, newIndex) {
                          _reorderActiveRows(_rowOrder, oldIndex, newIndex);
                          setSheetState(() {});
                        },
                        itemBuilder: (_, index) {
                          final row = _rowOrder[index];
                          final isHidden = _hiddenRows.contains(row);
                          return Padding(
                            key: ValueKey('sheet_row_${row.name}'),
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Material(
                              color: AppTheme.bgDark,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: const BorderSide(
                                  color: AppTheme.surfaceBorder,
                                ),
                              ),
                              child: ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 0,
                                ),
                                leading: ReorderableDragStartListener(
                                  index: index,
                                  child: const Padding(
                                    padding: EdgeInsets.all(4),
                                    child: Icon(
                                      Icons.drag_indicator_rounded,
                                      color: AppTheme.textMuted,
                                      size: 20,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  row.labelFor(targetLangName),
                                  style: TextStyle(
                                    color: isHidden
                                        ? AppTheme.textMuted
                                        : AppTheme.textLight,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    decoration: isHidden
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                                trailing: IconButton(
                                  key: ValueKey('sheet_toggle_${row.name}'),
                                  icon: Icon(
                                    isHidden
                                        ? Icons.visibility_off_rounded
                                        : Icons.visibility_outlined,
                                    size: 20,
                                    color: isHidden
                                        ? AppTheme.textMuted
                                        : row.accentColor,
                                  ),
                                  tooltip: isHidden ? 'Pokaż' : 'Ukryj',
                                  onPressed: () {
                                    _toggleRowVisibility(row);
                                    setSheetState(() {});
                                  },
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _handleRevealOrPlay(
    Sentence sentence,
    PracticeMode mode,
    bool isRevealed,
  ) async {
    final notifier = ref.read(practiceSessionProvider.notifier);
    if (mode == PracticeMode.recall) {
      if (!isRevealed) {
        await notifier.revealSentenceForFocus(sentence);
      } else {
        await notifier.playSentenceAudio(sentence);
      }
    } else {
      await notifier.playSentenceAudio(sentence);
    }
  }

  void _handleRate(Sentence sentence, int stars) {
    ref.read(practiceSessionProvider.notifier).rateSentence(sentence, stars);
  }

  void _handleSkipNext() {
    ref.read(practiceSessionProvider.notifier).skipToNextSentence();
  }

  void _handleSkipPrevious() {
    ref.read(practiceSessionProvider.notifier).skipToPreviousSentence();
  }

  void _handleToggleContinuous(PracticeSessionState session) {
    final notifier = ref.read(practiceSessionProvider.notifier);
    if (session.isPlayingContinuous) {
      notifier.pauseContinuousPlayback();
    } else {
      notifier.startContinuousPlayback();
    }
  }

  void _handleSetMode(PracticeMode mode) {
    ref.read(practiceSessionProvider.notifier).setMode(mode);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(practiceSessionProvider);
    if (session == null) {
      return Scaffold(
        backgroundColor: AppTheme.bgDark,
        body: const Center(
          child: Text(
            'Sesja zakończona',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 16),
          ),
        ),
      );
    }

    final isRecallQueue = session.mode == PracticeMode.recall;
    final sentences = isRecallQueue
        ? session.focusQueueSentences
        : session.visibleSentences;
    if (sentences.isEmpty) {
      return Scaffold(
        backgroundColor: AppTheme.bgDark,
        body: SafeArea(
          child: Column(
            children: [
              _buildTopBar(
                context: context,
                session: session,
                sentence: null,
                currentIndex: 0,
                totalCount: 0,
                score: 0,
              ),
              Expanded(
                child: Center(
                  child: Text(
                    session.filterOnlyWeakSentences
                        ? 'Wszystkie zdania opanowane na minimum 4 gwiazdki!'
                        : 'Brak zdań w kolekcji',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final safeIndex = isRecallQueue
        ? session.activeQueueIndex.clamp(0, sentences.length - 1)
        : () {
            final currentId = session.activeSentenceId;
            final foundIndex = sentences.indexWhere((s) => s.id == currentId);
            return foundIndex >= 0 ? foundIndex : 0;
          }();
    final sentence = sentences[safeIndex];
    final isRevealed = session.revealedSentenceIds.contains(sentence.id);
    final mode = session.mode;
    final score = switch (mode) {
      PracticeMode.shadowing => sentence.comprehensionScore,
      PracticeMode.recall => sentence.speakingScore,
    };

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): () {
          _handleRevealOrPlay(sentence, mode, isRevealed);
        },
        const SingleActivator(LogicalKeyboardKey.arrowRight): _handleSkipNext,
        const SingleActivator(LogicalKeyboardKey.enter): _handleSkipNext,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): _handleSkipPrevious,
        const SingleActivator(LogicalKeyboardKey.digit1): () =>
            _handleRate(sentence, 1),
        const SingleActivator(LogicalKeyboardKey.digit2): () =>
            _handleRate(sentence, 2),
        const SingleActivator(LogicalKeyboardKey.digit3): () =>
            _handleRate(sentence, 3),
        const SingleActivator(LogicalKeyboardKey.digit4): () =>
            _handleRate(sentence, 4),
        const SingleActivator(LogicalKeyboardKey.digit5): () =>
            _handleRate(sentence, 5),
        const SingleActivator(LogicalKeyboardKey.numpad1): () =>
            _handleRate(sentence, 1),
        const SingleActivator(LogicalKeyboardKey.numpad2): () =>
            _handleRate(sentence, 2),
        const SingleActivator(LogicalKeyboardKey.numpad3): () =>
            _handleRate(sentence, 3),
        const SingleActivator(LogicalKeyboardKey.numpad4): () =>
            _handleRate(sentence, 4),
        const SingleActivator(LogicalKeyboardKey.numpad5): () =>
            _handleRate(sentence, 5),
      },
      child: Focus(
        focusNode: _focusNode,
        autofocus: true,
        child: Scaffold(
          backgroundColor: AppTheme.bgDark,
          body: SafeArea(
            left: true,
            right: true,
            top: true,
            bottom: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTopBar(
                  context: context,
                  session: session,
                  sentence: sentence,
                  currentIndex: safeIndex,
                  totalCount: sentences.length,
                  score: score,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 8,
                    ),
                    child: _buildCoreContent(
                      sentence: sentence,
                      mode: mode,
                      isRevealed: isRevealed,
                      activeChannel: session.activeAudioChannel,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Compact Top App Bar (~46 px high) with desk controls.
  Widget _buildTopBar({
    required BuildContext context,
    required PracticeSessionState session,
    required Sentence? sentence,
    required int currentIndex,
    required int totalCount,
    required int score,
  }) {
    return Container(
      height: 46,
      decoration: const BoxDecoration(
        color: AppTheme.surface,
        border: Border(
          bottom: BorderSide(color: AppTheme.surfaceBorder, width: 1),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 620;

          final exitButton = IconButton(
            icon: const Icon(
              Icons.view_list_rounded,
              color: AppTheme.textLight,
              size: 20,
            ),
            tooltip: 'Powrót do listy',
            splashRadius: 18,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: widget.onExit,
          );

          final modeToggle = Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: AppTheme.bgDark,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.surfaceBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _CompactModeChip(
                  label: 'Shadowing',
                  isSelected: session.mode == PracticeMode.shadowing,
                  onTap: () => _handleSetMode(PracticeMode.shadowing),
                ),
                _CompactModeChip(
                  label: 'Recall',
                  isSelected: session.mode == PracticeMode.recall,
                  onTap: () => _handleSetMode(PracticeMode.recall),
                ),
              ],
            ),
          );

          final counterBadge = totalCount > 0
              ? Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceElevated,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${currentIndex + 1}/$totalCount',
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              : null;

          final starRating = sentence != null
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(5, (index) {
                    final star = index + 1;
                    final filled = star <= score.clamp(0, 5);
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => _handleRate(sentence, star),
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 4,
                          ),
                          child: Icon(
                            Icons.star_rounded,
                            size: 24,
                            color: filled
                                ? AppTheme.greenMatcha
                                : AppTheme.surfaceBorder,
                          ),
                        ),
                      ),
                    );
                  }),
                )
              : null;

          final controls = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(
                  Icons.skip_previous_rounded,
                  color: AppTheme.textLight,
                  size: 22,
                ),
                tooltip: 'Poprzednie zdanie',
                splashRadius: 18,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onPressed: totalCount > 0 ? _handleSkipPrevious : null,
              ),
              const SizedBox(width: 2),
              IconButton(
                icon: Icon(
                  session.isPlayingContinuous
                      ? Icons.pause_circle_filled_rounded
                      : Icons.play_circle_fill_rounded,
                  color: AppTheme.sakuraPrimary,
                  size: 30,
                ),
                tooltip: session.isPlayingContinuous
                    ? 'Wstrzymaj odtwarzanie'
                    : 'Odtwarzaj ciągle',
                splashRadius: 20,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                onPressed: totalCount > 0
                    ? () => _handleToggleContinuous(session)
                    : null,
              ),
              const SizedBox(width: 2),
              IconButton(
                icon: const Icon(
                  Icons.skip_next_rounded,
                  color: AppTheme.textLight,
                  size: 22,
                ),
                tooltip: 'Następne zdanie',
                splashRadius: 18,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onPressed: totalCount > 0 ? _handleSkipNext : null,
              ),
              const SizedBox(width: 4),
              if (_isEditingLayout)
                IconButton(
                  key: const ValueKey('landscape_layout_done_button'),
                  icon: const Icon(
                    Icons.check_circle_rounded,
                    color: AppTheme.sakuraPrimary,
                    size: 22,
                  ),
                  tooltip: 'Zakończ układanie',
                  splashRadius: 18,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: () => setState(() => _isEditingLayout = false),
                )
              else
                Tooltip(
                  message:
                      'Ustawienia odtwarzacza & audio (przytrzymaj, aby ułożyć wiersze)',
                  triggerMode: TooltipTriggerMode.manual,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: const ValueKey('landscape_tune_long_press'),
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => showAudioSettingsSheet(context, ref),
                      onLongPress: () {
                        final targetLang =
                            AppLanguage.find(session.targetLanguage);
                        _openLayoutSettingsSheet(
                          context,
                          targetLang?.name ?? 'Japoński',
                        );
                      },
                      child: const SizedBox(
                        width: 32,
                        height: 32,
                        child: Icon(
                          Icons.tune_rounded,
                          color: AppTheme.textLight,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );

          if (isNarrow) {
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  exitButton,
                  const SizedBox(width: 6),
                  modeToggle,
                  if (counterBadge != null) ...[
                    const SizedBox(width: 6),
                    counterBadge,
                  ],
                  if (starRating != null) ...[
                    const SizedBox(width: 8),
                    starRating,
                  ],
                  const SizedBox(width: 8),
                  controls,
                ],
              ),
            );
          }

          return Row(
            children: [
              exitButton,
              const SizedBox(width: 8),
              modeToggle,
              if (counterBadge != null) ...[
                const SizedBox(width: 10),
                counterBadge,
              ],
              const Spacer(),
              if (starRating != null) starRating,
              const Spacer(),
              controls,
            ],
          );
        },
      ),
    );
  }

  /// Core Content Area: dynamically ordered rows with auto-fit scaling,
  /// per-row eye visibility toggles, and inline drag-to-reorder on long press.
  Widget _buildCoreContent({
    required Sentence sentence,
    required PracticeMode mode,
    required bool isRevealed,
    required ActiveAudioChannel activeChannel,
  }) {
    final lines = SentenceDisplayLines.resolve(sentence);
    final isTargetActive = activeChannel.isTarget;
    final isTranslationActive = activeChannel.isTranslation;
    final isRecallHidden = mode == PracticeMode.recall && !isRevealed;
    final session = ref.watch(practiceSessionProvider);
    final targetLang = session?.targetLanguage != null
        ? AppLanguage.find(session!.targetLanguage)
        : null;
    final targetLangName = targetLang?.name ?? 'Japoński';

    final activeRows = _rowOrder.where((row) {
      return switch (row) {
        LandscapeRowType.target => !isRecallHidden,
        LandscapeRowType.katakana => !isRecallHidden && lines.katakana != null,
        LandscapeRowType.romaji => !isRecallHidden && lines.romaji != null,
        LandscapeRowType.translation => true,
      };
    }).toList();

    if (_isEditingLayout && activeRows.isNotEmpty) {
      return _buildInlineReorderEditor(
        activeRows: activeRows,
        sentence: sentence,
        lines: lines,
        targetLangName: targetLangName,
      );
    }

    Widget buildRow(LandscapeRowType row) {
      final isHidden = _hiddenRows.contains(row);
      return switch (row) {
        LandscapeRowType.target => _AutoFitRow(
            key: const ValueKey('landscape_row_target'),
            text: lines.targetText,
            style: TextStyle(
              color: AppTheme.sakuraPrimary,
              fontSize: 44,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
              shadows: isTargetActive
                  ? const [
                      Shadow(
                        color: AppTheme.sakuraAccent,
                        blurRadius: 18,
                      ),
                    ]
                  : null,
            ),
            isHighlighted: isTargetActive,
            badgeText: isTargetActive
                ? (sentence.hasCustomTargetAudio
                    ? '🎙️ Głos docelowy'
                    : 'Audio docelowe')
                : null,
            badgeColor: AppTheme.sakuraPrimary,
            isHidden: isHidden,
            hiddenLabel: row.hiddenLabelFor(targetLangName),
            toggleKey: row.toggleKey,
            toggleTooltip: isHidden
                ? 'Pokaż tekst docelowy'
                : 'Ukryj tekst docelowy',
            onToggleVisibility: () => _toggleRowVisibility(row),
            onLongPress: _enterInlineEditMode,
            onTap: () => _handleRevealOrPlay(sentence, mode, isRevealed),
          ),
        LandscapeRowType.katakana => _AutoFitRow(
            key: const ValueKey('landscape_row_katakana'),
            text: lines.katakana ?? '',
            style: TextStyle(
              color: isTargetActive
                  ? AppTheme.sakuraAccent
                  : AppTheme.phoneticText,
              fontSize: 26,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.0,
            ),
            isHighlighted: isTargetActive,
            isHidden: isHidden,
            hiddenLabel: row.hiddenLabelFor(targetLangName),
            toggleKey: row.toggleKey,
            toggleTooltip: isHidden ? 'Pokaż katakanę' : 'Ukryj katakanę',
            onToggleVisibility: () => _toggleRowVisibility(row),
            onLongPress: _enterInlineEditMode,
            onTap: () => _handleRevealOrPlay(sentence, mode, isRevealed),
          ),
        LandscapeRowType.romaji => _AutoFitRow(
            key: const ValueKey('landscape_row_romaji'),
            text: lines.romaji ?? '',
            style: TextStyle(
              color: AppTheme.yellowPrompt,
              fontSize: 22,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.6,
              shadows: isTargetActive
                  ? const [
                      Shadow(
                        color: AppTheme.yellowPrompt,
                        blurRadius: 12,
                      ),
                    ]
                  : null,
            ),
            isHighlighted: isTargetActive,
            isHidden: isHidden,
            hiddenLabel: row.hiddenLabelFor(targetLangName),
            toggleKey: row.toggleKey,
            toggleTooltip: isHidden
                ? 'Pokaż zapis fonetyczny'
                : 'Ukryj zapis fonetyczny',
            onToggleVisibility: () => _toggleRowVisibility(row),
            onLongPress: _enterInlineEditMode,
            onTap: () => _handleRevealOrPlay(sentence, mode, isRevealed),
          ),
        LandscapeRowType.translation => _AutoFitRow(
            key: const ValueKey('landscape_row_translation'),
            text: sentence.sourceText,
            style: TextStyle(
              color: isTranslationActive
                  ? AppTheme.yellowPrompt
                  : (isRecallHidden ? AppTheme.textLight : AppTheme.textMuted),
              fontSize: isRecallHidden ? 30 : 24,
              fontWeight: isTranslationActive || isRecallHidden
                  ? FontWeight.w700
                  : FontWeight.w500,
              letterSpacing: 0.4,
              shadows: isTranslationActive
                  ? const [
                      Shadow(
                        color: AppTheme.yellowPrompt,
                        blurRadius: 18,
                      ),
                    ]
                  : null,
            ),
            isHighlighted: isTranslationActive,
            badgeText: isTranslationActive
                ? 'Lektor tłumaczenia (PL)'
                : (isRecallHidden
                    ? (targetLangName == 'Japoński'
                        ? 'Pytanie (Przypomnij sobie japoński)'
                        : 'Pytanie (Przypomnij sobie ${targetLangName.toLowerCase()})')
                    : null),
            badgeColor: isTranslationActive
                ? AppTheme.yellowPrompt
                : AppTheme.textMuted,
            isHidden: isHidden,
            hiddenLabel: row.hiddenLabelFor(targetLangName),
            toggleKey: row.toggleKey,
            toggleTooltip: isHidden
                ? 'Pokaż tłumaczenie'
                : 'Ukryj tłumaczenie',
            onToggleVisibility: () => _toggleRowVisibility(row),
            onLongPress: _enterInlineEditMode,
            onTap: () => _handleRevealOrPlay(sentence, mode, isRevealed),
          ),
      };
    }

    final children = <Widget>[const Spacer(flex: 3)];

    if (isRecallHidden) {
      children.add(_buildConcealedRecallBlock(sentence, mode, targetLangName));
      children.add(const Spacer(flex: 2));
      children.add(buildRow(LandscapeRowType.translation));
    } else {
      for (var i = 0; i < activeRows.length; i++) {
        if (i > 0) {
          children.add(const Spacer(flex: 1));
        }
        children.add(buildRow(activeRows[i]));
      }
    }

    children.add(const Spacer(flex: 3));

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _buildInlineReorderEditor({
    required List<LandscapeRowType> activeRows,
    required Sentence sentence,
    required SentenceDisplayLines lines,
    required String targetLangName,
  }) {
    String previewFor(LandscapeRowType row) => switch (row) {
          LandscapeRowType.target => lines.targetText,
          LandscapeRowType.katakana => lines.katakana ?? '',
          LandscapeRowType.romaji => lines.romaji ?? '',
          LandscapeRowType.translation => sentence.sourceText,
        };

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Przytrzymaj uchwyt ⋮⋮ i przeciągnij wiersz w wybrane miejsce',
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                key: const ValueKey('landscape_layout_reset_button'),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.textMuted,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: _resetLayoutToDefault,
                child: const Text('Domyślny', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 6),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.sakuraPrimary,
                  foregroundColor: AppTheme.bgDark,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: () => setState(() => _isEditingLayout = false),
                child: const Text(
                  'Gotowe',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        Flexible(
          child: ReorderableListView.builder(
            shrinkWrap: true,
            buildDefaultDragHandles: false,
            itemCount: activeRows.length,
            onReorder: (oldIndex, newIndex) {
              _reorderActiveRows(activeRows, oldIndex, newIndex);
            },
            itemBuilder: (context, index) {
              final row = activeRows[index];
              final isHidden = _hiddenRows.contains(row);
              return Padding(
                key: ValueKey('inline_reorder_${row.name}'),
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Material(
                  color: AppTheme.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(
                      color: row.accentColor.withValues(alpha: 0.45),
                    ),
                  ),
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 2,
                    ),
                    leading: ReorderableDragStartListener(
                      index: index,
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          color: AppTheme.textMuted,
                          size: 22,
                        ),
                      ),
                    ),
                    title: Text(
                      row.labelFor(targetLangName),
                      style: const TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      previewFor(row),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isHidden
                            ? AppTheme.textMuted.withValues(alpha: 0.6)
                            : AppTheme.textLight,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        decoration:
                            isHidden ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    trailing: IconButton(
                      key: ValueKey('inline_toggle_${row.name}'),
                      icon: Icon(
                        isHidden
                            ? Icons.visibility_off_rounded
                            : Icons.visibility_outlined,
                        size: 20,
                        color: isHidden ? AppTheme.textMuted : row.accentColor,
                      ),
                      tooltip: isHidden ? 'Pokaż' : 'Ukryj',
                      onPressed: () => _toggleRowVisibility(row),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Concealed block shown during Active Recall before answer is revealed.
  Widget _buildConcealedRecallBlock(
    Sentence sentence,
    PracticeMode mode, [
    String targetLangName = 'Japoński',
  ]) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '• • •   [ $targetLangName ukryty ]   • • •',
          style: const TextStyle(
            color: AppTheme.textMuted,
            fontSize: 16,
            fontWeight: FontWeight.w500,
            letterSpacing: 2.0,
          ),
        ),
        const SizedBox(height: 12),
        Material(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: () => _handleRevealOrPlay(sentence, mode, false),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppTheme.yellowPrompt.withValues(alpha: 0.7),
                  width: 1.2,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Icon(
                    Icons.visibility_outlined,
                    size: 20,
                    color: AppTheme.yellowPrompt,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Odsłoń odpowiedź (Spacja)',
                    style: TextStyle(
                      color: AppTheme.yellowPrompt,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Dynamic auto-fit single line row that fills the width without clipping or overflowing.
class _AutoFitRow extends StatelessWidget {
  const _AutoFitRow({
    super.key,
    required this.text,
    required this.style,
    this.isHighlighted = false,
    this.badgeText,
    this.badgeColor,
    this.isHidden = false,
    this.hiddenLabel,
    this.toggleKey,
    this.toggleTooltip,
    this.onToggleVisibility,
    this.onLongPress,
    this.onTap,
  });

  final String text;
  final TextStyle style;
  final bool isHighlighted;
  final String? badgeText;
  final Color? badgeColor;
  final bool isHidden;
  final String? hiddenLabel;
  final Key? toggleKey;
  final String? toggleTooltip;
  final VoidCallback? onToggleVisibility;
  final VoidCallback? onLongPress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final effectiveBadgeColor = badgeColor ?? AppTheme.sakuraPrimary;

    final contentChild = isHidden
        ? Center(
            child: Material(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                key: toggleKey,
                onTap: onToggleVisibility,
                onLongPress: onLongPress,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppTheme.surfaceBorder,
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.visibility_off_rounded,
                        size: 18,
                        color: AppTheme.textMuted,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        hiddenLabel ?? 'Ukryte',
                        style: const TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        : GestureDetector(
            onTap: onTap,
            onLongPress: onLongPress,
            behavior: HitTestBehavior.opaque,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: isHighlighted
                  ? const EdgeInsets.symmetric(horizontal: 14, vertical: 4)
                  : const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: isHighlighted
                  ? BoxDecoration(
                      color: effectiveBadgeColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: effectiveBadgeColor.withValues(alpha: 0.65),
                        width: 1.5,
                      ),
                    )
                  : null,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (badgeText != null) ...[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.volume_up_rounded,
                          size: 14,
                          color: effectiveBadgeColor,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          badgeText!,
                          style: TextStyle(
                            color: effectiveBadgeColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                  ],
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.center,
                    child: Text(
                      text,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      style: style,
                    ),
                  ),
                ],
              ),
            ),
          );

    if (onToggleVisibility == null || isHidden) {
      return contentChild;
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: contentChild,
        ),
        Positioned(
          right: 0,
          child: IconButton(
            key: toggleKey,
            icon: Icon(
              Icons.visibility_outlined,
              size: 19,
              color: AppTheme.textMuted.withValues(alpha: 0.65),
            ),
            tooltip: toggleTooltip ?? 'Ukryj',
            splashRadius: 18,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: onToggleVisibility,
          ),
        ),
      ],
    );
  }
}

/// Compact toggle chip for mode selection in the landscape top bar.
class _CompactModeChip extends StatelessWidget {
  const _CompactModeChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isSelected ? AppTheme.sakuraAccent : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          child: Text(
            label,
            style: TextStyle(
              color: isSelected ? Colors.white : AppTheme.textMuted,
              fontSize: 11,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
