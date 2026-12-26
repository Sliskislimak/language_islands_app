import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/app_language.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/fsrs_card_record.dart';
import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/session_telemetry.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/audio_path_resolver.dart';
import 'package:language_islands_app/core/services/audio_playback_service.dart';
import 'package:language_islands_app/core/services/audio_recording_service.dart';
import 'package:language_islands_app/core/services/audio_session_bootstrap.dart';
import 'package:language_islands_app/core/services/learning_engine/fsrs_review_service.dart';
import 'package:language_islands_app/core/services/pip_service.dart';
import 'package:language_islands_app/data/repositories/fsrs_state_repository.dart';
import 'package:path_provider/path_provider.dart';
import 'package:language_islands_app/features/accent_lab/providers/accent_looper_controller.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/metrics/providers/metrics_controller.dart';
import 'package:language_islands_app/features/practice/pause_between_reps.dart';
import 'package:language_islands_app/features/practice/playback_speed.dart';
import 'package:language_islands_app/features/practice/providers/practice_session_state.dart';
import 'package:language_islands_app/features/practice/recall_thinking_duration.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';

/// Migawka stanu sprzed pierwszej oceny danej prezentacji karty (chroni przed
/// podwójnym naliczeniem review FSRS i powieleniem `Enforced Delay` przy korekcie
/// pomyłkowego kliknięcia gwiazdki na tej samej karcie).
class _PresentationRatingSnapshot {
  _PresentationRatingSnapshot({
    required this.presentationToken,
    required this.sentenceId,
    required this.ownerCollectionId,
    required this.mode,
    required this.initialStars,
    required this.initialFsrsRecord,
    required this.allocatedCardId,
    required this.capturedRevealLatencyMs,
    required this.preRateFocusQueue,
    required this.preRateActiveQueueIndex,
    required this.preRateReinforcementCounts,
  });

  final int presentationToken;
  final String sentenceId;
  final String ownerCollectionId;
  final PracticeMode mode;
  final int initialStars;
  final FsrsCardRecord? initialFsrsRecord;
  final int allocatedCardId;
  final int? capturedRevealLatencyMs;
  final List<String> preRateFocusQueue;
  final int preRateActiveQueueIndex;
  final Map<String, int> preRateReinforcementCounts;
  DateTime? lastRecordedEventTimestamp;
}

final practiceSessionProvider =
    NotifierProvider<PracticeSessionNotifier, PracticeSessionState?>(
      PracticeSessionNotifier.new,
    );

class PracticeSessionNotifier extends Notifier<PracticeSessionState?> {
  int _loopToken = 0;
  bool _isLoopRunning = false;
  int _hvptRotationCounter = 0;
  String? _manualSkipToSentenceId;
  int? _manualSkipToQueueIndex;
  late AudioPlaybackService _playback;

  // Bufor telemetrii bieżącej sesji
  String? _sessionId;
  DateTime? _sessionStartedAt;
  final List<RatingChangeEvent> _sessionRatingEvents = [];
  final Set<String> _sessionModesUsed = {};
  final Set<String> _sessionPracticedIds = {};
  int _sessionRepsExecuted = 0;
  bool _sessionFinalized = false;

  // Pomiar czasu reakcji ARTS (`revealLatencyMs`) oraz migawka bieżącej prezentacji
  DateTime Function()? _clockOverride;
  final Stopwatch _rtStopwatch = Stopwatch();
  String? _rtTrackedSentenceId;
  DateTime? _rtStimulusStartedAtUtc;
  bool _rtInvalidated = false;
  bool _rtAutoRevealed = false;
  int? _capturedRevealLatencyMs;
  String? _capturedRevealLatencySentenceId;
  int _presentationToken = 0;
  _PresentationRatingSnapshot? _presentationSnapshot;
  final Map<String, FsrsCardRecord> _inMemoryFsrsFallback = {};

  /// Pozwala w testach jednostkowych wstrzyknąć deterministyczny zegar UTC
  /// (do weryfikacji dokładnych progów `revealLatencyMs` i znaczników FSRS).
  @visibleForTesting
  void debugSetClock(DateTime Function()? clock) {
    _clockOverride = clock;
  }

  DateTime _nowUtc() =>
      (_clockOverride != null ? _clockOverride!() : DateTime.now()).toUtc();

  void _resetStimulusTracking() {
    _rtStopwatch
      ..stop()
      ..reset();
    _rtTrackedSentenceId = null;
    _rtStimulusStartedAtUtc = null;
    _rtInvalidated = false;
    _rtAutoRevealed = false;
    _capturedRevealLatencyMs = null;
    _capturedRevealLatencySentenceId = null;
    _presentationToken++;
    _presentationSnapshot = null;
  }

  void _startStimulusTimer(String? sentenceId) {
    _resetStimulusTracking();
    final current = state;
    if (current == null ||
        sentenceId == null ||
        current.mode != PracticeMode.recall ||
        current.revealedSentenceIds.contains(sentenceId)) {
      return;
    }
    _rtTrackedSentenceId = sentenceId;
    _rtStimulusStartedAtUtc = _nowUtc();
    _rtStopwatch.start();
  }

  void _captureManualRevealLatency(String sentenceId) {
    final current = state;
    if (current == null || current.mode != PracticeMode.recall) return;

    if (_rtTrackedSentenceId == sentenceId &&
        !_rtInvalidated &&
        !_rtAutoRevealed) {
      if (_capturedRevealLatencySentenceId == sentenceId &&
          _capturedRevealLatencyMs != null) {
        return;
      }
      final elapsed = (_clockOverride != null && _rtStimulusStartedAtUtc != null)
          ? _nowUtc().difference(_rtStimulusStartedAtUtc!).inMilliseconds
          : _rtStopwatch.elapsedMilliseconds;
      _rtStopwatch.stop();
      _capturedRevealLatencyMs = elapsed < 0 ? 0 : elapsed;
      _capturedRevealLatencySentenceId = sentenceId;
    } else if (_rtTrackedSentenceId != sentenceId) {
      _capturedRevealLatencyMs = null;
      _capturedRevealLatencySentenceId = null;
    }
  }

  void _markAutoRevealed(String sentenceId) {
    _rtStopwatch.stop();
    if (_rtTrackedSentenceId == sentenceId) {
      _rtAutoRevealed = true;
      _capturedRevealLatencyMs = null;
      _capturedRevealLatencySentenceId = null;
    }
  }

  /// Unieważnia bieżący pomiar czasu reakcji po przejściu aplikacji w tło
  /// (`AppLifecycleState.paused` / `inactive` / `hidden`), aby powrót po przerwie
  /// nie fałszował `revealLatencyMs`.
  void invalidateCurrentRtTimer() {
    _rtStopwatch.stop();
    _rtInvalidated = true;
    final trackedId = _rtTrackedSentenceId;
    final alreadyRevealed = trackedId != null &&
        (state?.revealedSentenceIds.contains(trackedId) ?? false);
    if (!alreadyRevealed) {
      _capturedRevealLatencyMs = null;
      _capturedRevealLatencySentenceId = null;
    }
  }

  void handleAppLifecycleStateChanged(AppLifecycleState lifecycleState) {
    if (lifecycleState != AppLifecycleState.resumed) {
      invalidateCurrentRtTimer();
    }
  }

  @override
  PracticeSessionState? build() {
    _playback = ref.read(audioPlaybackServiceProvider);
    final pip = ref.read(pipServiceProvider);
    pip.onStartedExternally = _handlePipStartedExternally;
    pip.onStoppedExternally = _handlePipStoppedExternally;
    ref.onDispose(() {
      pip.onStartedExternally = null;
      pip.onStoppedExternally = null;
      unawaited(pip.stop());
    });
    ref.onDispose(_disposePlayback);
    return null;
  }

  PipService get _pip => ref.read(pipServiceProvider);

  void _disposePlayback() {
    _manualSkipToSentenceId = null;
    _manualSkipToQueueIndex = null;
    _rtStopwatch.stop();
    _loopToken++;
    _isLoopRunning = false;
    _playback.stop();
    unawaited(_playback.stopBackgroundKeepAlive());
    unawaited(releaseAppAudioSession());
  }

  static String _modeKey(PracticeMode mode) =>
      mode == PracticeMode.recall ? 'recall' : 'shadowing';

  void startSession(
    SentenceCollection collection, {
    List<String>? focusSentenceIds,
    SessionPreset? preset,
    Map<String, String>? sentenceOwnerCollectionIds,
  }) {
    final repo = ref.read(languageSettingsRepositoryProvider);
    final defaultTransLang = repo.currentDefaultTranslationLanguage;

    final initialTargetLang = collection.effectiveTargetLanguage;
    final initialTransLang = collection.translationLanguage ?? defaultTransLang;

    var effectiveCollection = collection;
    var isFocused = false;
    var appliedFocusIds = const <String>[];

    if (focusSentenceIds != null && focusSentenceIds.isNotEmpty) {
      final byId = {for (final s in collection.sentences) s.id: s};
      final filtered = <Sentence>[];
      final seen = <String>{};
      for (final rawId in focusSentenceIds) {
        final id = rawId.trim();
        if (id.isEmpty || !seen.add(id)) continue;
        final match = byId[id];
        if (match != null) {
          filtered.add(match);
        }
      }
      if (filtered.isNotEmpty) {
        effectiveCollection = collection.copyWith(sentences: filtered);
        isFocused = true;
        appliedFocusIds = filtered.map((s) => s.id).toList();
      }
    }

    final initialMode = preset?.mode ?? PracticeMode.shadowing;
    final initialReps =
        preset?.repsPerSentence?.clamp(1, 5) ?? 3;
    final initialSpeed = preset?.playbackSpeed != null
        ? PlaybackSpeed.snapToPreset(preset!.playbackSpeed!)
        : 1.0;
    final initialPauseReps = preset?.pauseBetweenRepsMs != null
        ? Duration(milliseconds: preset!.pauseBetweenRepsMs!.clamp(250, 4000))
        : const Duration(milliseconds: 1000);
    final initialThinkDur = preset?.recallThinkingDurationMs != null
        ? Duration(
            milliseconds: preset!.recallThinkingDurationMs!.clamp(500, 15000),
          )
        : const Duration(milliseconds: 2500);
    final initialAudioTransMode =
        preset?.audioTranslationMode ?? AudioTranslationMode.disabled;

    // Reset bufora telemetrii sesji.
    _sessionId = 'sess_${DateTime.now().microsecondsSinceEpoch}';
    _sessionStartedAt = _nowUtc();
    _sessionRatingEvents.clear();
    _sessionModesUsed
      ..clear()
      ..add(_modeKey(initialMode));
    _sessionPracticedIds.clear();
    _sessionRepsExecuted = 0;
    _sessionFinalized = false;
    _inMemoryFsrsFallback.clear();

    final initialQueue =
        effectiveCollection.sentences.map((s) => s.id).toList();
    final firstId = effectiveCollection.sentences.firstOrNull?.id;

    state = PracticeSessionState(
      collection: effectiveCollection,
      mode: initialMode,
      activeSentenceId: firstId,
      targetLanguage: initialTargetLang,
      translationLanguage: initialTransLang,
      repsPerSentence: initialReps,
      playbackSpeed: initialSpeed,
      pauseBetweenReps: initialPauseReps,
      recallThinkingDuration: initialThinkDur,
      audioTranslationMode: initialAudioTransMode,
      isFocusedSession: isFocused,
      focusSentenceIds: appliedFocusIds,
      sentenceOwnerCollectionIds: sentenceOwnerCollectionIds ?? const {},
      focusQueueSentenceIds: initialQueue,
      activeQueueIndex: 0,
      reinforcementCountBySentenceId: const {},
    );
    _startStimulusTimer(firstId);
  }

  /// Czy bieżąca sesja kwalifikuje się do zapisania w `logs/session_logs.json`.
  bool get qualifiesForSessionLog {
    final startedAt = _sessionStartedAt;
    if (startedAt == null || state == null) return false;
    final elapsedSec = _nowUtc().difference(startedAt).inSeconds;
    return elapsedSec >= 60 ||
        _sessionRatingEvents.isNotEmpty ||
        _sessionRepsExecuted >= 3;
  }

  /// Zapisuje log zakończonej sesji do `SessionLogRepository` (chronione przed dublowaniem).
  Future<CompletedSessionLog?> finalizeSessionLog({
    SessionSelfAssessment? selfAssessment,
    int accentWarmupSeconds = 0,
  }) async {
    if (_sessionFinalized) return null;
    final current = state;
    final startedAt = _sessionStartedAt;
    final sessionId = _sessionId;
    if (current == null || startedAt == null || sessionId == null) {
      return null;
    }

    final endedAt = _nowUtc();
    final rawDuration = endedAt.difference(startedAt).inSeconds;
    final durationSeconds = rawDuration < 0 ? 0 : rawDuration;

    final qualifies = durationSeconds >= 60 ||
        _sessionRatingEvents.isNotEmpty ||
        _sessionRepsExecuted >= 3;
    _sessionFinalized = true;
    if (!qualifies) return null;

    final ownerIds = <String>{};
    if (current.sentenceOwnerCollectionIds.isNotEmpty) {
      for (final s in current.collection.sentences) {
        final owner = current.sentenceOwnerCollectionIds[s.id];
        if (owner != null && owner.trim().isNotEmpty) {
          ownerIds.add(owner);
        }
      }
    }
    if (ownerIds.isEmpty) {
      ownerIds.add(current.collection.id);
    }

    final log = CompletedSessionLog(
      sessionId: sessionId,
      startedAt: startedAt,
      endedAt: endedAt,
      durationSeconds: durationSeconds,
      collectionIds: ownerIds.toList(),
      modesUsed: _sessionModesUsed.toList(),
      accentWarmupSeconds: accentWarmupSeconds < 0 ? 0 : accentWarmupSeconds,
      repsExecuted: _sessionRepsExecuted,
      uniqueSentencesPracticed: _sessionPracticedIds.length,
      ratingEvents: List<RatingChangeEvent>.from(_sessionRatingEvents),
      selfAssessment: selfAssessment,
      languageCode: current.collection.effectiveTargetLanguage.trim().toLowerCase(),
    );

    try {
      await ref.read(sessionLogRepositoryProvider).appendLog(log);
    } catch (_) {
      // Nie blokujemy wyjścia z sesji w razie błędu dyskowego.
    }
    return log;
  }

  SentenceCollection _replaceSentenceInSessionCollection(
    SentenceCollection collection,
    Sentence updated,
  ) {
    final nextSentences = collection.sentences
        .map((s) => s.id == updated.id ? updated : s)
        .toList();
    return collection.copyWith(sentences: nextSentences);
  }

  void endSession() {
    pauseContinuousPlayback();
    _resetStimulusTracking();
    unawaited(_pip.stop());
    state = null;
  }

  void setMode(PracticeMode mode) {
    final current = state;
    if (current == null) return;
    if (mode != current.mode) {
      pauseContinuousPlayback();
    }
    _sessionModesUsed.add(_modeKey(mode));

    final tempState = current.copyWith(
      mode: mode,
      revealedSentenceIds: {},
      clearAudioError: true,
      reinforcementCountBySentenceId: const {},
    );
    final visible = tempState.visibleSentences;
    final nextQueue = visible.map((s) => s.id).toList();
    final idx = visible.indexWhere((s) => s.id == current.activeSentenceId);
    final safeIdx = idx >= 0 ? idx : 0;
    final nextActiveId =
        visible.isEmpty ? null : visible[safeIdx].id;

    state = tempState.copyWith(
      focusQueueSentenceIds: nextQueue,
      activeQueueIndex: safeIdx,
      activeSentenceId: nextActiveId,
      clearActiveSentenceId: nextActiveId == null,
    );
    _startStimulusTimer(nextActiveId);
  }

  void toggleReveal(String sentenceId) {
    final current = state;
    if (current == null) return;
    final next = Set<String>.from(current.revealedSentenceIds);
    if (next.contains(sentenceId)) {
      next.remove(sentenceId);
    } else {
      _captureManualRevealLatency(sentenceId);
      next.add(sentenceId);
    }
    state = current.copyWith(revealedSentenceIds: next);
  }

  void _stopAccentLabIfActive() {
    try {
      final looperState = ref.read(accentLooperControllerProvider);
      if (looperState.isBusy) {
        unawaited(ref.read(accentLooperControllerProvider.notifier).stopAll());
      }
    } catch (_) {
      // Bezpieczny fallback w izolowanych testach jednostkowych.
    }
  }

  Future<void> playSentenceAudio(Sentence sentence) async {
    final current = state;
    if (current == null) return;

    _stopAccentLabIfActive();

    if (current.isPlayingContinuous) {
      pauseContinuousPlayback();
    }

    state = current.copyWith(
      activeSentenceId: sentence.id,
      clearAudioError: true,
    );
    await _publishPipRevealed(sentence);

    try {
      final playback = ref.read(audioPlaybackServiceProvider);

      if (current.audioTranslationMode != AudioTranslationMode.disabled) {
        final translationPath = await _ensureTranslationAudioPath(sentence);
        if (translationPath != null) {
          state = state?.copyWith(
            activeAudioChannel: ActiveAudioChannel.translation,
          );
          final duration = await playback.playFileUntilComplete(
            translationPath,
            speed: current.playbackSpeed,
          );
          await _logListeningTime(duration);
          state = state?.copyWith(activeAudioChannel: ActiveAudioChannel.none);
          await Future<void>.delayed(current.pauseBetweenLanguages);
        } else {
          debugPrint(
            'Ostrzeżenie: Brak audio tłumaczenia dla zdania "${sentence.id}". '
            'Fallback do trybu Target-only.',
          );
        }
      }

      final targetPath = await _ensureTargetAudioPath(sentence);
      if (targetPath == null || state == null) return;

      state = state?.copyWith(activeAudioChannel: ActiveAudioChannel.target);
      final targetDuration = await playback.playFile(
        targetPath,
        speed: state!.playbackSpeed,
      );
      await _logListeningTime(targetDuration);
      state = state?.copyWith(activeAudioChannel: ActiveAudioChannel.none);
      ref.invalidate(collectionsControllerProvider);
    } catch (error) {
      state = state?.copyWith(
        audioError: error.toString(),
        activeAudioChannel: ActiveAudioChannel.none,
      );
    }
  }

  void updateActiveAudioChannel(ActiveAudioChannel channel) {
    final current = state;
    if (current == null) return;
    state = current.copyWith(activeAudioChannel: channel);
  }

  void clearAudioError() {
    final current = state;
    if (current == null) return;
    state = current.copyWith(clearAudioError: true);
  }

  Future<FsrsCardRecord?> _loadFsrsRecordSafe({
    required String ownerCollectionId,
    required String sentenceId,
  }) async {
    final key = FsrsCardRecord.buildCompositeKey(ownerCollectionId, sentenceId);
    try {
      final loaded = await ref.read(fsrsStateRepositoryProvider).getRecord(
            sentenceId: sentenceId,
            collectionId: ownerCollectionId,
          );
      if (loaded != null) {
        _inMemoryFsrsFallback[key] = loaded;
      }
      return loaded ?? _inMemoryFsrsFallback[key];
    } catch (_) {
      return _inMemoryFsrsFallback[key];
    }
  }

  Future<int> _allocateFsrsCardIdSafe({
    required String ownerCollectionId,
    required String sentenceId,
  }) async {
    final key = FsrsCardRecord.buildCompositeKey(ownerCollectionId, sentenceId);
    try {
      return await ref.read(fsrsStateRepositoryProvider).allocateCardId(
            collectionId: ownerCollectionId,
            sentenceId: sentenceId,
          );
    } catch (_) {
      return FsrsStateRepository.resolveCollisionFreeCardId(
        compositeKey: key,
        existingCards: _inMemoryFsrsFallback,
      );
    }
  }

  Future<void> _saveFsrsRecordSafe(FsrsCardRecord record) async {
    _inMemoryFsrsFallback[record.compositeKey] = record;
    try {
      final saved =
          await ref.read(fsrsStateRepositoryProvider).upsertRecord(record);
      _inMemoryFsrsFallback[saved.compositeKey] = saved;
    } catch (_) {
      // Błąd dyskowy (np. w izolowanym teście bez path_provider) nie blokuje sesji.
    }
  }

  ({
    List<String> queue,
    int activeIndex,
    Map<String, int> reinforcementCounts,
  }) _computeEnforcedDelayQueue({
    required List<String> baseQueue,
    required int baseActiveIndex,
    required Map<String, int> baseReinforcementCounts,
    required List<Sentence> nextVisibleSentences,
    required String ratedSentenceId,
    required PracticeMode mode,
    required int stars,
  }) {
    final visibleIds = <String>{for (final s in nextVisibleSentences) s.id};
    final effectiveBase = baseQueue.isNotEmpty
        ? List<String>.from(baseQueue)
        : nextVisibleSentences.map((s) => s.id).toList();

    final reconciled = <String>[];
    var adjustedIndex = baseActiveIndex;
    for (var i = 0; i < effectiveBase.length; i++) {
      final id = effectiveBase[i];
      if (visibleIds.contains(id)) {
        reconciled.add(id);
      } else if (i < baseActiveIndex && adjustedIndex > 0) {
        adjustedIndex--;
      }
    }

    if (reconciled.isEmpty) {
      return (
        queue: const <String>[],
        activeIndex: 0,
        reinforcementCounts: Map<String, int>.from(baseReinforcementCounts),
      );
    }

    final safeIdx = adjustedIndex.clamp(0, reconciled.length - 1);
    final counts = Map<String, int>.from(baseReinforcementCounts);

    // Enforced Delay: tylko dla Active Recall przy słabej ocenie 1–2★ (Again).
    if (mode == PracticeMode.recall && stars >= 1 && stars <= 2) {
      final config = ref.read(learningEngineConfigProvider);
      final currentCount = counts[ratedSentenceId] ?? 0;
      if (currentCount < config.maxEnforcedDelayReinforcements &&
          visibleIds.contains(ratedSentenceId)) {
        // Wyznacz pozycję bieżącego wystąpienia ocenianego zdania (preferuj kursor safeIdx).
        var anchorIdx = safeIdx;
        if (reconciled[anchorIdx] != ratedSentenceId) {
          final foundAfter = reconciled.indexOf(ratedSentenceId, safeIdx);
          final foundAny = foundAfter >= 0
              ? foundAfter
              : reconciled.indexOf(ratedSentenceId);
          if (foundAny >= 0) {
            anchorIdx = foundAny;
          }
        }

        final tailStart = (anchorIdx + 1).clamp(0, reconciled.length);
        final alreadyPendingInTail =
            reconciled.sublist(tailStart).contains(ratedSentenceId);

        if (!alreadyPendingInTail) {
          final remainingAfterCurrent =
              math.max(0, reconciled.length - 1 - anchorIdx);
          final effectiveDelay = math.min(
            config.enforcedDelayCards,
            remainingAfterCurrent,
          );
          final insertIndex =
              (anchorIdx + 1 + effectiveDelay).clamp(0, reconciled.length);
          reconciled.insert(insertIndex, ratedSentenceId);
          counts[ratedSentenceId] = currentCount + 1;
        }
      }
    }

    return (
      queue: reconciled,
      activeIndex: safeIdx,
      reinforcementCounts: counts,
    );
  }

  Future<void> rateSentence(Sentence sentence, int stars) async {
    final current = state;
    if (current == null) return;

    final clamped = stars.clamp(0, 5);
    final ownerCollectionId = current.ownerCollectionIdFor(sentence.id);

    // Jeśli użytkownik w trybie ręcznym Recall ocenił kartę bez wcześniejszego kliknięcia Reveal,
    // zatrzymaj stoper czasu reakcji w momencie kliknięcia gwiazdki.
    if (current.mode == PracticeMode.recall &&
        !current.isPlayingContinuous &&
        !current.revealedSentenceIds.contains(sentence.id) &&
        _rtTrackedSentenceId == sentence.id) {
      _captureManualRevealLatency(sentence.id);
    }

    final existingSnap = _presentationSnapshot;
    final isSamePresentationReRate = existingSnap != null &&
        existingSnap.presentationToken == _presentationToken &&
        existingSnap.sentenceId == sentence.id &&
        existingSnap.ownerCollectionId == ownerCollectionId &&
        existingSnap.mode == current.mode;

    late final _PresentationRatingSnapshot activeSnap;
    if (isSamePresentationReRate) {
      activeSnap = existingSnap;
    } else {
      FsrsCardRecord? preExistingFsrs;
      var allocatedCardId = 1;
      if (current.mode == PracticeMode.recall) {
        preExistingFsrs = await _loadFsrsRecordSafe(
          ownerCollectionId: ownerCollectionId,
          sentenceId: sentence.id,
        );
        allocatedCardId = preExistingFsrs?.cardId ??
            await _allocateFsrsCardIdSafe(
              ownerCollectionId: ownerCollectionId,
              sentenceId: sentence.id,
            );
      }
      final latencyForPresentation =
          (current.mode == PracticeMode.recall &&
                  _capturedRevealLatencySentenceId == sentence.id)
              ? _capturedRevealLatencyMs
              : null;

      activeSnap = _PresentationRatingSnapshot(
        presentationToken: _presentationToken,
        sentenceId: sentence.id,
        ownerCollectionId: ownerCollectionId,
        mode: current.mode,
        initialStars: current.scoreForActiveMode(sentence),
        initialFsrsRecord: preExistingFsrs?.copyWith(),
        allocatedCardId: allocatedCardId,
        capturedRevealLatencyMs: latencyForPresentation,
        preRateFocusQueue: List<String>.from(current.focusQueueSentenceIds),
        preRateActiveQueueIndex: current.activeQueueIndex,
        preRateReinforcementCounts:
            Map<String, int>.from(current.reinforcementCountBySentenceId),
      );
      _presentationSnapshot = activeSnap;
    }

    final effectivePreviousStars = activeSnap.initialStars;
    final updated = switch (current.mode) {
      PracticeMode.shadowing => sentence.copyWith(comprehensionScore: clamped),
      PracticeMode.recall => sentence.copyWith(speakingScore: clamped),
    };

    final repo = ref.read(collectionRepositoryProvider);
    await repo.updateSentence(ownerCollectionId, updated);
    final refreshed =
        (current.isFocusedSession || current.sentenceOwnerCollectionIds.isNotEmpty)
            ? _replaceSentenceInSessionCollection(current.collection, updated)
            : (await repo.getById(current.collection.id) ?? current.collection);

    final ownerCol = ownerCollectionId == current.collection.id
        ? current.collection
        : await repo.getById(ownerCollectionId);
    final effectiveLang = (ownerCol?.effectiveTargetLanguage ??
            current.collection.effectiveTargetLanguage)
        .trim()
        .toLowerCase();

    final reviewTimestampUtc = _nowUtc();

    // Ścisła zasada Delayed-JOL:
    // - Shadowing NIGDY nie aktualizuje karty FSRS dla `Speaking`.
    // - Active Recall (dla oceny 1..5★) ZAWSZE przelicza FSRS od migawki bieżącej prezentacji.
    FsrsReviewOutcome? fsrsOutcome;
    if (current.mode == PracticeMode.recall && clamped >= 1) {
      final fsrsService = ref.read(fsrsReviewServiceProvider);
      fsrsOutcome = fsrsService.reviewRecall(
        sentence: updated,
        collectionId: ownerCollectionId,
        languageCode: effectiveLang,
        stars: clamped,
        allocatedCardId: activeSnap.allocatedCardId,
        baseRecord: activeSnap.initialFsrsRecord,
        revealLatencyMs: activeSnap.capturedRevealLatencyMs,
        reviewDateTimeUtc: reviewTimestampUtc,
      );
      await _saveFsrsRecordSafe(fsrsOutcome.updatedRecord);
    }

    // W trybie Recall zapisujemy każdą jawną ocenę (także delta == 0, np. 5★ → 5★ / 4★ → 4★).
    // W trybie Shadowing zapisujemy zmianę oceny (clamped != effectivePreviousStars).
    final shouldRecordEvent = current.mode == PracticeMode.recall
        ? clamped >= 1 || clamped != effectivePreviousStars
        : clamped != effectivePreviousStars;

    final previousEventTs = activeSnap.lastRecordedEventTimestamp;
    RatingChangeEvent? recordedEvent;

    if (shouldRecordEvent) {
      final rawLatency = activeSnap.capturedRevealLatencyMs;
      final config = ref.read(learningEngineConfigProvider);
      final validRecordedLatency = (rawLatency != null &&
              rawLatency >= 0 &&
              rawLatency <= config.rtInvalidUpperBoundMs)
          ? rawLatency
          : null;

      recordedEvent = RatingChangeEvent(
        timestamp: reviewTimestampUtc,
        collectionId: ownerCollectionId,
        sentenceId: sentence.id,
        sentenceTargetText: sentence.targetText,
        mode: _modeKey(current.mode),
        previousStars: effectivePreviousStars,
        newStars: clamped,
        languageCode: effectiveLang,
        revealLatencyMs:
            current.mode == PracticeMode.recall ? validRecordedLatency : null,
        wasRtDegraded: fsrsOutcome?.wasRtDegraded ?? false,
        fsrsEffectiveRating: fsrsOutcome?.effectiveRating.name,
      );

      if (isSamePresentationReRate && previousEventTs != null) {
        final existingIdx = _sessionRatingEvents.lastIndexWhere(
          (e) =>
              e.sentenceId == sentence.id &&
              e.collectionId == ownerCollectionId &&
              e.mode == _modeKey(current.mode) &&
              e.timestamp.toUtc().isAtSameMomentAs(previousEventTs.toUtc()),
        );
        if (existingIdx >= 0) {
          _sessionRatingEvents[existingIdx] = recordedEvent;
        } else {
          _sessionRatingEvents.add(recordedEvent);
        }
      } else {
        _sessionRatingEvents.add(recordedEvent);
      }
      activeSnap.lastRecordedEventTimestamp = reviewTimestampUtc;
    } else if (isSamePresentationReRate && previousEventTs != null) {
      // Użytkownik w Shadowingu wrócił dokładnie do oceny początkowej sprzed kliknięcia.
      _sessionRatingEvents.removeWhere(
        (e) =>
            e.sentenceId == sentence.id &&
            e.collectionId == ownerCollectionId &&
            e.timestamp.toUtc().isAtSameMomentAs(previousEventTs.toUtc()),
      );
      activeSnap.lastRecordedEventTimestamp = null;
    }

    _sessionPracticedIds.add(sentence.id);

    var practiced = Set<String>.from(current.sessionPracticedSentenceIds);
    practiced.add(sentence.id);

    var mastered = Set<String>.from(current.sessionMasteredSentenceIds);
    if (current.mode == PracticeMode.recall && clamped == 5) {
      mastered.add(sentence.id);
    } else if (current.mode == PracticeMode.recall) {
      mastered.remove(sentence.id);
    }

    final refreshedTempState = current.copyWith(collection: refreshed);
    final queueUpdate = _computeEnforcedDelayQueue(
      baseQueue: activeSnap.preRateFocusQueue,
      baseActiveIndex: activeSnap.preRateActiveQueueIndex,
      baseReinforcementCounts: activeSnap.preRateReinforcementCounts,
      nextVisibleSentences: refreshedTempState.visibleSentences,
      ratedSentenceId: sentence.id,
      mode: current.mode,
      stars: clamped,
    );

    final nextVisible = refreshedTempState.visibleSentences;
    final nextQueueSentences = refreshedTempState
        .copyWith(
          focusQueueSentenceIds: queueUpdate.queue,
          activeQueueIndex: queueUpdate.activeIndex,
        )
        .focusQueueSentences;

    final String? nextActiveId;
    if (current.mode == PracticeMode.recall) {
      nextActiveId = nextQueueSentences.isEmpty
          ? null
          : nextQueueSentences[
                  queueUpdate.activeIndex.clamp(0, nextQueueSentences.length - 1)]
              .id;
    } else {
      final stillVisible = current.activeSentenceId != null &&
          nextVisible.any((s) => s.id == current.activeSentenceId);
      nextActiveId = stillVisible
          ? current.activeSentenceId
          : (nextVisible.isNotEmpty ? nextVisible.first.id : null);
    }

    state = current.copyWith(
      collection: refreshed,
      sessionPracticedSentenceIds: practiced,
      sessionMasteredSentenceIds: mastered,
      focusQueueSentenceIds: queueUpdate.queue,
      activeQueueIndex: queueUpdate.activeIndex,
      reinforcementCountBySentenceId: queueUpdate.reinforcementCounts,
      activeSentenceId: nextActiveId ?? current.activeSentenceId,
      clearActiveSentenceId:
          nextQueueSentences.isEmpty && nextVisible.isEmpty,
    );
    ref.invalidate(collectionsControllerProvider);
    ref.invalidate(metricsControllerProvider);

    if (recordedEvent != null) {
      try {
        await ref.read(ratingHistoryRepositoryProvider).replaceOrRecordEvent(
              event: recordedEvent,
              previousEventTimestamp:
                  isSamePresentationReRate ? previousEventTs : null,
            );
      } catch (_) {
        // Błąd dyskowy nie może blokować oceny fiszki.
      }
    }

    if (current.mode == PracticeMode.recall) {
      await _logSpeakingRating(sentence.id, clamped);
    }
    await _logSentenceRating(
      sentence: sentence,
      stars: clamped,
      mode: current.mode == PracticeMode.shadowing
          ? 'Shadowing'
          : 'Active Recall',
      languageCode: effectiveLang,
    );
  }

  Future<void> updateSentenceNotes(String sentenceId, String? notes) async {
    final current = state;
    if (current == null) return;

    final index = current.collection.sentences.indexWhere(
      (s) => s.id == sentenceId,
    );
    if (index < 0) return;

    final sentence = current.collection.sentences[index];
    final trimmed = notes?.trim();
    final updated = sentence.copyWith(
      notes: trimmed,
      clearNotes: trimmed == null || trimmed.isEmpty,
    );

    final ownerCollectionId = current.ownerCollectionIdFor(sentenceId);
    final repo = ref.read(collectionRepositoryProvider);
    await repo.updateSentence(ownerCollectionId, updated);

    final refreshed =
        (current.isFocusedSession || current.sentenceOwnerCollectionIds.isNotEmpty)
            ? _replaceSentenceInSessionCollection(current.collection, updated)
            : (await repo.getById(current.collection.id) ?? current.collection);

    state = current.copyWith(collection: refreshed);
    ref.invalidate(collectionsControllerProvider);
  }

  Future<void> updateSentence(Sentence updatedSentence) async {
    final current = state;
    if (current == null) return;

    final ownerCollectionId = current.ownerCollectionIdFor(updatedSentence.id);
    final repo = ref.read(collectionRepositoryProvider);
    await repo.updateSentence(ownerCollectionId, updatedSentence);

    final refreshed =
        (current.isFocusedSession || current.sentenceOwnerCollectionIds.isNotEmpty)
            ? _replaceSentenceInSessionCollection(
                current.collection,
                updatedSentence,
              )
            : (await repo.getById(current.collection.id) ?? current.collection);

    state = current.copyWith(collection: refreshed);
    ref.invalidate(collectionsControllerProvider);
  }

  Future<void> addSentence(Sentence newSentence) async {
    final current = state;
    if (current == null) return;

    final repo = ref.read(collectionRepositoryProvider);
    await repo.addSentence(current.collection.id, newSentence);

    final refreshed =
        await repo.getById(current.collection.id) ?? current.collection;
    final nextQueue = List<String>.from(current.focusQueueSentenceIds)
      ..add(newSentence.id);

    state = current.copyWith(
      collection: refreshed,
      focusQueueSentenceIds: nextQueue,
    );
    ref.invalidate(collectionsControllerProvider);
  }

  Future<void> deleteSentence(String sentenceId) async {
    final current = state;
    if (current == null) return;

    final repo = ref.read(collectionRepositoryProvider);
    await repo.deleteSentence(current.collection.id, sentenceId);

    final refreshed =
        await repo.getById(current.collection.id) ?? current.collection;

    final nextQueue = current.focusQueueSentenceIds
        .where((id) => id != sentenceId)
        .toList();
    final safeQueueIdx = nextQueue.isEmpty
        ? 0
        : current.activeQueueIndex.clamp(0, nextQueue.length - 1);
    final nextActive = nextQueue.isNotEmpty
        ? nextQueue[safeQueueIdx]
        : (refreshed.sentences.any((s) => s.id == current.activeSentenceId)
            ? current.activeSentenceId
            : refreshed.sentences.firstOrNull?.id);

    state = current.copyWith(
      collection: refreshed,
      focusQueueSentenceIds: nextQueue,
      activeQueueIndex: safeQueueIdx,
      activeSentenceId: nextActive,
      clearActiveSentenceId: nextActive == null,
    );
    _startStimulusTimer(nextActive);
    ref.invalidate(collectionsControllerProvider);
  }

  void setActiveSentenceIndex(int index) {
    final current = state;
    if (current == null) return;
    final sentences = current.visibleSentences;
    if (sentences.isEmpty) return;
    final clamped = index.clamp(0, sentences.length - 1);
    final targetId = sentences[clamped].id;

    final queue = current.focusQueueSentences;
    var queueIdx = current.activeQueueIndex;
    if (queue.isEmpty ||
        queueIdx < 0 ||
        queueIdx >= queue.length ||
        queue[queueIdx].id != targetId) {
      final found = queue.indexWhere((s) => s.id == targetId);
      if (found >= 0) queueIdx = found;
    }

    final changedCard = targetId != current.activeSentenceId;
    state = current.copyWith(
      activeSentenceId: targetId,
      activeQueueIndex: queueIdx,
    );
    if (changedCard) {
      _startStimulusTimer(targetId);
    }
  }

  /// Ustawia aktywny indeks w kolejce `FocusMode` ([PracticeSessionState.focusQueueSentences]).
  /// Przy przejściu na kolejną pozycję w trybie `Recall` karta startuje zakryta
  /// (nawet jeśli była już odkrywana wcześniej przed `Enforced Delay`) i uruchamia
  /// nowy pomiar czasu reakcji ARTS.
  void setFocusQueueIndex(int queueIndex) {
    final current = state;
    if (current == null) return;
    final queue = current.focusQueueSentences;
    if (queue.isEmpty) return;

    final clamped = queueIndex.clamp(0, queue.length - 1);
    final targetSentence = queue[clamped];
    final positionChanged = clamped != current.activeQueueIndex ||
        targetSentence.id != current.activeSentenceId;

    var nextRevealed = current.revealedSentenceIds;
    if (positionChanged && current.mode == PracticeMode.recall) {
      nextRevealed = Set<String>.from(current.revealedSentenceIds)
        ..remove(targetSentence.id);
    }

    if (current.isPlayingContinuous) {
      _manualSkipToSentenceId = targetSentence.id;
      _manualSkipToQueueIndex = clamped;
      state = current.copyWith(
        activeSentenceId: targetSentence.id,
        activeQueueIndex: clamped,
        revealedSentenceIds: nextRevealed,
        activeAudioChannel: ActiveAudioChannel.none,
      );
      ref.read(audioPlaybackServiceProvider).stop();
    } else {
      state = current.copyWith(
        activeSentenceId: targetSentence.id,
        activeQueueIndex: clamped,
        revealedSentenceIds: nextRevealed,
      );
      if (positionChanged ||
          (current.mode == PracticeMode.recall &&
              _rtTrackedSentenceId != targetSentence.id)) {
        _startStimulusTimer(targetSentence.id);
      }
    }
  }

  /// Synchronizuje kursor kolejki `FocusMode` przy wejściu na `FocusModeScreen`
  /// z podanym indeksem widocznej listy zdań.
  void enterFocusMode({required int initialVisibleIndex}) {
    final current = state;
    if (current == null) return;
    final visible = current.visibleSentences;
    if (visible.isEmpty) return;
    final safeVisibleIdx = initialVisibleIndex.clamp(0, visible.length - 1);
    final targetId = visible[safeVisibleIdx].id;

    final queue = current.focusQueueSentences;
    if (queue.isEmpty) return;

    var resolvedQueueIdx =
        current.activeQueueIndex.clamp(0, queue.length - 1);
    if (queue[resolvedQueueIdx].id != targetId) {
      final found = queue.indexWhere((s) => s.id == targetId);
      if (found >= 0) {
        resolvedQueueIdx = found;
      }
    }

    state = current.copyWith(
      activeSentenceId: queue[resolvedQueueIdx].id,
      activeQueueIndex: resolvedQueueIdx,
    );
    if (current.mode == PracticeMode.recall &&
        !current.revealedSentenceIds.contains(queue[resolvedQueueIdx].id) &&
        _rtTrackedSentenceId != queue[resolvedQueueIdx].id) {
      _startStimulusTimer(queue[resolvedQueueIdx].id);
    }
  }

  void toggleWeakSentencesFilter() {
    final current = state;
    if (current == null) return;
    final nextFilter = !current.filterOnlyWeakSentences;
    final tempState = current.copyWith(filterOnlyWeakSentences: nextFilter);
    final nextVisible = tempState.visibleSentences;
    final nextQueue = nextVisible.map((s) => s.id).toList();
    final idx = nextVisible.indexWhere((s) => s.id == current.activeSentenceId);
    final safeIdx = idx >= 0 ? idx : 0;
    final nextActiveId = nextVisible.isEmpty ? null : nextVisible[safeIdx].id;

    state = tempState.copyWith(
      focusQueueSentenceIds: nextQueue,
      activeQueueIndex: safeIdx,
      activeSentenceId: nextActiveId,
      clearActiveSentenceId: nextActiveId == null,
    );
    _startStimulusTimer(nextActiveId);
  }

  void cycleRecallThinkingDuration() {
    final current = state;
    if (current == null) return;
    state = current.copyWith(
      recallThinkingDuration: RecallThinkingDuration.cycle(
        current.recallThinkingDuration,
      ),
    );
  }

  Future<void> revealSentenceForFocus(Sentence sentence) async {
    final current = state;
    if (current == null) return;

    final nextRevealed = Set<String>.from(current.revealedSentenceIds);
    final wasRevealed = nextRevealed.contains(sentence.id);
    if (!wasRevealed) {
      _captureManualRevealLatency(sentence.id);
      nextRevealed.add(sentence.id);
      state = current.copyWith(revealedSentenceIds: nextRevealed);
      if (current.mode == PracticeMode.recall && !current.isPlayingContinuous) {
        await playSentenceAudio(sentence);
      }
      return;
    }

    await playSentenceAudio(sentence);
  }

  Future<void> startContinuousPlayback({String? startFromSentenceId}) async {
    final current = state;
    if (current == null || current.isPlayingContinuous || _isLoopRunning) {
      return;
    }

    _stopAccentLabIfActive();

    _isLoopRunning = true;
    final token = _loopToken;
    state = current.copyWith(
      isPlayingContinuous: true,
      currentRep: 0,
      clearAudioError: true,
    );

    try {
      await ensureAppAudioSessionActive();
      unawaited(
        ref.read(audioPlaybackServiceProvider).startBackgroundKeepAlive(),
      );
      await _runContinuousLoop(token, startFromSentenceId);
    } finally {
      _isLoopRunning = false;
      if (token == _loopToken) {
        unawaited(
          ref.read(audioPlaybackServiceProvider).stopBackgroundKeepAlive(),
        );
      }
      final after = state;
      if (after != null && after.isPlayingContinuous && token == _loopToken) {
        state = after.copyWith(
          isPlayingContinuous: false,
          currentRep: 0,
          activeAudioChannel: ActiveAudioChannel.none,
        );
      }
    }
  }

  void pauseContinuousPlayback() {
    _manualSkipToSentenceId = null;
    _manualSkipToQueueIndex = null;
    _loopToken++;
    _isLoopRunning = false;
    final playback = ref.read(audioPlaybackServiceProvider);
    playback.stop();
    unawaited(playback.stopBackgroundKeepAlive());
    unawaited(releaseAppAudioSession());
    final current = state;
    if (current == null) return;
    unawaited(_pip.clearContent());
    state = current.copyWith(
      isPlayingContinuous: false,
      currentRep: 0,
      activeAudioChannel: ActiveAudioChannel.none,
    );
  }

  Future<void> togglePictureInPicture() async {
    final current = state;
    if (current == null) return;

    final pip = _pip;
    if (current.isPipActive) {
      await pip.stop();
      final after = state;
      if (after != null) {
        state = after.copyWith(isPipActive: false);
      }
      return;
    }

    await _publishPipStyle();
    final started = await pip.start();
    final after = state;
    if (after == null) {
      if (started) await pip.stop();
      return;
    }
    state = after.copyWith(isPipActive: started);
    if (!started) return;

    final sentence = _activeSentence();
    if (sentence == null) return;
    if (after.mode == PracticeMode.shadowing ||
        after.revealedSentenceIds.contains(sentence.id)) {
      await _publishPipRevealed(sentence);
    } else {
      await _publishPipThinking(sentence);
    }
  }

  void cyclePipWindowSize() {
    final current = state;
    if (current == null) return;
    state = current.copyWith(pipWindowSize: current.pipWindowSize.next);
    unawaited(_publishPipStyle());
  }

  void cyclePipFontSize() {
    final current = state;
    if (current == null) return;
    state = current.copyWith(pipFontSize: current.pipFontSize.next);
    unawaited(_publishPipStyle());
  }

  void cyclePipTranslationSize() {
    final current = state;
    if (current == null) return;
    state = current.copyWith(
      pipTranslationSize: current.pipTranslationSize.next,
    );
    unawaited(_publishPipStyle());
  }

  void togglePipTranslationAlignment() {
    final current = state;
    if (current == null) return;
    state = current.copyWith(
      pipTranslationUnderPhonetics: !current.pipTranslationUnderPhonetics,
    );
    unawaited(_publishPipStyle());
  }

  Future<void> _publishPipStyle() async {
    final current = state;
    if (current == null) return;
    await _pip.updateStyle(
      windowWidth: current.pipWindowSize.width,
      windowHeight:
          current.pipWindowSize.height +
          (current.pipTranslationSize.delta * 2.0),
      fontDelta: current.pipWindowSize.fontDelta + current.pipFontSize.delta,
      translationSizeDelta: current.pipTranslationSize.delta,
      alignUnderPhonetics: current.pipTranslationUnderPhonetics,
    );
  }

  void _handlePipStartedExternally() {
    final current = state;
    if (current == null || current.isPipActive) return;
    state = current.copyWith(isPipActive: true);
  }

  void _handlePipStoppedExternally() {
    final current = state;
    if (current == null || !current.isPipActive) return;
    state = current.copyWith(isPipActive: false);
  }

  Sentence? _activeSentence() {
    final current = state;
    if (current == null) return null;
    final sentences = current.visibleSentences;
    if (sentences.isEmpty) return null;
    final index = _sentenceIndexForId(sentences, current.activeSentenceId);
    return sentences[index];
  }

  Future<void> _publishPipRevealed(Sentence sentence) async {
    if (state?.isPipActive != true) return;
    await _pip.updateContent(
      primaryText: sentence.targetText,
      phoneticText: sentence.phoneticReading,
      translationText: sentence.sourceText,
    );
  }

  Future<void> _publishPipThinking(Sentence sentence) async {
    if (state?.isPipActive != true) return;
    await _pip.updateContent(
      primaryText: '???',
      translationText: sentence.sourceText,
    );
  }

  void setAudioTranslationMode(AudioTranslationMode mode) {
    final current = state;
    if (current == null) return;
    state = current.copyWith(audioTranslationMode: mode);
  }

  void cycleAudioTranslationMode() {
    final current = state;
    if (current == null) return;
    state = current.copyWith(
      audioTranslationMode: current.audioTranslationMode.next,
    );
  }

  Future<void> setTranslationLanguage(String langCode) async {
    final current = state;
    if (current == null) return;
    if (current.translationLanguage == langCode) return;

    state = current.copyWith(translationLanguage: langCode);

    final updatedCollection = current.collection.copyWith(
      translationLanguage: langCode,
    );
    final repo = ref.read(collectionRepositoryProvider);
    await repo.updateCollection(updatedCollection);
    state = state?.copyWith(collection: updatedCollection);
    ref.invalidate(collectionsControllerProvider);
  }

  Future<void> setTargetLanguage(String langCode) async {
    final current = state;
    if (current == null) return;
    if (current.targetLanguage == langCode) return;

    state = current.copyWith(targetLanguage: langCode);

    final updatedCollection = current.collection.copyWith(
      targetLanguage: langCode,
    );
    final repo = ref.read(collectionRepositoryProvider);
    await repo.updateCollection(updatedCollection);
    state = state?.copyWith(collection: updatedCollection);
    ref.invalidate(collectionsControllerProvider);
  }

  void setTargetReps(int reps) {
    setRepsPerSentence(reps);
  }

  void setRepsPerSentence(int reps) {
    final current = state;
    if (current == null) return;
    final clamped = reps.clamp(1, 5);
    state = current.copyWith(repsPerSentence: clamped);
  }

  void cycleRepsPerSentence() {
    final current = state;
    if (current == null) return;
    final next = (current.repsPerSentence % 5) + 1;
    setRepsPerSentence(next);
  }

  void setPauseBetweenLanguages(Duration duration) {
    final current = state;
    if (current == null) return;
    final clampedMs = duration.inMilliseconds.clamp(500, 3000);
    state = current.copyWith(
      pauseBetweenLanguages: Duration(milliseconds: clampedMs),
    );
  }

  void setPauseBetweenSentences(Duration duration) {
    final current = state;
    if (current == null) return;
    final clampedMs = duration.inMilliseconds.clamp(500, 4000);
    state = current.copyWith(
      pauseBetweenSentences: Duration(milliseconds: clampedMs),
    );
  }

  void setPauseBetweenReps(Duration duration) {
    final current = state;
    if (current == null) return;
    final clampedMs = duration.inMilliseconds.clamp(250, 4000);
    state = current.copyWith(
      pauseBetweenReps: Duration(milliseconds: clampedMs),
    );
  }

  void cyclePauseBetweenReps() {
    final current = state;
    if (current == null) return;
    state = current.copyWith(
      pauseBetweenReps: PauseBetweenReps.cycle(current.pauseBetweenReps),
    );
  }

  void skipToNextSentence() {
    final current = state;
    if (current == null) return;

    if (current.mode == PracticeMode.recall) {
      final queue = current.focusQueueSentences;
      if (queue.isEmpty) return;
      final nextQueueIndex = (current.activeQueueIndex + 1) % queue.length;
      final nextSentence = queue[nextQueueIndex];

      if (current.isPlayingContinuous) {
        _manualSkipToQueueIndex = nextQueueIndex;
        _manualSkipToSentenceId = nextSentence.id;
        state = current.copyWith(
          activeSentenceId: nextSentence.id,
          activeQueueIndex: nextQueueIndex,
          activeAudioChannel: ActiveAudioChannel.none,
        );
        ref.read(audioPlaybackServiceProvider).stop();
      } else {
        setFocusQueueIndex(nextQueueIndex);
      }
      return;
    }

    final sentences = current.visibleSentences;
    if (sentences.isEmpty) return;

    final currentIndex = _sentenceIndexForId(
      sentences,
      current.activeSentenceId,
    );
    final nextIndex = (currentIndex + 1) % sentences.length;
    final nextSentence = sentences[nextIndex];

    if (current.isPlayingContinuous) {
      _manualSkipToSentenceId = nextSentence.id;
      state = current.copyWith(
        activeSentenceId: nextSentence.id,
        activeAudioChannel: ActiveAudioChannel.none,
      );
      ref.read(audioPlaybackServiceProvider).stop();
    } else {
      state = current.copyWith(activeSentenceId: nextSentence.id);
    }
  }

  void skipToPreviousSentence() {
    final current = state;
    if (current == null) return;

    if (current.mode == PracticeMode.recall) {
      final queue = current.focusQueueSentences;
      if (queue.isEmpty) return;
      final prevQueueIndex =
          (current.activeQueueIndex - 1 + queue.length) % queue.length;
      final prevSentence = queue[prevQueueIndex];

      if (current.isPlayingContinuous) {
        _manualSkipToQueueIndex = prevQueueIndex;
        _manualSkipToSentenceId = prevSentence.id;
        state = current.copyWith(
          activeSentenceId: prevSentence.id,
          activeQueueIndex: prevQueueIndex,
          activeAudioChannel: ActiveAudioChannel.none,
        );
        ref.read(audioPlaybackServiceProvider).stop();
      } else {
        setFocusQueueIndex(prevQueueIndex);
      }
      return;
    }

    final sentences = current.visibleSentences;
    if (sentences.isEmpty) return;

    final currentIndex = _sentenceIndexForId(
      sentences,
      current.activeSentenceId,
    );
    final prevIndex = (currentIndex - 1 + sentences.length) % sentences.length;
    final prevSentence = sentences[prevIndex];

    if (current.isPlayingContinuous) {
      _manualSkipToSentenceId = prevSentence.id;
      state = current.copyWith(
        activeSentenceId: prevSentence.id,
        activeAudioChannel: ActiveAudioChannel.none,
      );
      ref.read(audioPlaybackServiceProvider).stop();
    } else {
      state = current.copyWith(activeSentenceId: prevSentence.id);
    }
  }

  void setPlaybackSpeed(double speed) {
    final current = state;
    if (current == null) return;
    final snapped = PlaybackSpeed.snapToPreset(speed);
    state = current.copyWith(playbackSpeed: snapped);
    ref.read(audioPlaybackServiceProvider).setSpeed(snapped);
  }

  void cycleLoopMode() {
    final current = state;
    if (current == null) return;
    state = current.copyWith(loopMode: current.loopMode.next);
  }

  bool _shouldContinueLoop(int token) {
    return state?.isPlayingContinuous == true &&
        token == _loopToken &&
        _manualSkipToSentenceId == null &&
        _manualSkipToQueueIndex == null;
  }

  int _sentenceIndexForId(List<Sentence> sentences, String? id) {
    if (id == null) return 0;
    final index = sentences.indexWhere((s) => s.id == id);
    return index >= 0 ? index : 0;
  }

  Future<void> _runContinuousLoop(
    int token,
    String? startFromSentenceId,
  ) async {
    var currentId = startFromSentenceId ?? state!.activeSentenceId;
    var currentQueueIndex = state!.activeQueueIndex;
    if (startFromSentenceId != null && state!.mode == PracticeMode.recall) {
      final queue = state!.focusQueueSentences;
      final idx = queue.indexWhere((s) => s.id == startFromSentenceId);
      if (idx >= 0) {
        currentQueueIndex = idx;
      }
    }

    if (state!.visibleSentences.isEmpty) {
      pauseContinuousPlayback();
      return;
    }

    while (_shouldContinueLoop(token)) {
      if (state!.mode == PracticeMode.recall) {
        final queue = state!.focusQueueSentences;
        if (queue.isEmpty) {
          pauseContinuousPlayback();
          return;
        }
        final safeQueueIdx = currentQueueIndex.clamp(0, queue.length - 1);
        final sentence = queue[safeQueueIdx];
        await _runRecallSentence(
          sentence,
          token,
          queueIndex: safeQueueIdx,
        );

        if (_manualSkipToQueueIndex != null || _manualSkipToSentenceId != null) {
          if (_manualSkipToQueueIndex != null) {
            currentQueueIndex = _manualSkipToQueueIndex!;
          } else if (_manualSkipToSentenceId != null) {
            final idx = state!.focusQueueSentences.indexWhere(
              (s) => s.id == _manualSkipToSentenceId,
            );
            currentQueueIndex = idx >= 0 ? idx : 0;
          }
          _manualSkipToQueueIndex = null;
          _manualSkipToSentenceId = null;
          continue;
        }
        if (!_shouldContinueLoop(token)) return;

        await _interruptibleDelay(state!.pauseBetweenSentences, token);
        if (_manualSkipToQueueIndex != null || _manualSkipToSentenceId != null) {
          if (_manualSkipToQueueIndex != null) {
            currentQueueIndex = _manualSkipToQueueIndex!;
          } else if (_manualSkipToSentenceId != null) {
            final idx = state!.focusQueueSentences.indexWhere(
              (s) => s.id == _manualSkipToSentenceId,
            );
            currentQueueIndex = idx >= 0 ? idx : 0;
          }
          _manualSkipToQueueIndex = null;
          _manualSkipToSentenceId = null;
          continue;
        }
        if (!_shouldContinueLoop(token)) return;

        final nextQueue = state!.focusQueueSentences;
        if (nextQueue.isEmpty) {
          pauseContinuousPlayback();
          return;
        }
        final nextQueueIdx = safeQueueIdx + 1;
        if (nextQueueIdx >= nextQueue.length) {
          if (state!.isListLoopEnabled) {
            currentQueueIndex = 0;
            continue;
          }
          pauseContinuousPlayback();
          return;
        }
        currentQueueIndex = nextQueueIdx;
        continue;
      }

      final sentences = state!.visibleSentences;
      if (sentences.isEmpty) {
        pauseContinuousPlayback();
        return;
      }

      final sentenceIndex = _sentenceIndexForId(sentences, currentId);
      final sentence = sentences[sentenceIndex];

      await _runShadowingSentence(sentence, token);

      if (_manualSkipToSentenceId != null) {
        currentId = _manualSkipToSentenceId!;
        _manualSkipToSentenceId = null;
        _manualSkipToQueueIndex = null;
        continue;
      }
      if (!_shouldContinueLoop(token)) return;

      // Scenariusz A krok 4 / Scenariusz B krok 2: Odczekaj pauseBetweenSentencesMs i przejdź do następnego zdania
      await _interruptibleDelay(state!.pauseBetweenSentences, token);
      if (_manualSkipToSentenceId != null) {
        currentId = _manualSkipToSentenceId!;
        _manualSkipToSentenceId = null;
        _manualSkipToQueueIndex = null;
        continue;
      }
      if (!_shouldContinueLoop(token)) return;

      if (state!.mode == PracticeMode.shadowing &&
          state!.isSingleSentenceLoop) {
        currentId = sentence.id;
        continue;
      }

      final nextList = state!.visibleSentences;
      final idx = nextList.indexWhere((s) => s.id == sentence.id);
      if (idx < 0) {
        if (nextList.isEmpty) {
          pauseContinuousPlayback();
          return;
        }
        currentId = nextList.first.id;
        continue;
      }
      if (idx >= nextList.length - 1) {
        if (state!.isListLoopEnabled) {
          currentId = nextList.first.id;
          continue;
        }
        pauseContinuousPlayback();
        return;
      }
      currentId = nextList[idx + 1].id;
    }
  }

  Future<void> _runShadowingSentence(Sentence sentence, int token) async {
    state = state!.copyWith(activeSentenceId: sentence.id);
    await _publishPipRevealed(sentence);
    if (!_shouldContinueLoop(token)) return;

    await _runSentenceSequence(
      sentence: sentence,
      token: token,
      isRecallMode: false,
    );
  }

  Future<void> _runRecallSentence(
    Sentence sentence,
    int token, {
    int? queueIndex,
  }) async {
    final hidden = Set<String>.from(state!.revealedSentenceIds)
      ..remove(sentence.id);
    state = state!.copyWith(
      activeSentenceId: sentence.id,
      activeQueueIndex: queueIndex ?? state!.activeQueueIndex,
      revealedSentenceIds: hidden,
    );
    _startStimulusTimer(sentence.id);
    await _publishPipThinking(sentence);
    if (!_shouldContinueLoop(token)) return;

    await _runSentenceSequence(
      sentence: sentence,
      token: token,
      isRecallMode: true,
    );
  }

  Future<void> _runSentenceSequence({
    required Sentence sentence,
    required int token,
    required bool isRecallMode,
  }) async {
    try {
      final targetPath = await _ensureTargetAudioPath(sentence);
      if (!_shouldContinueLoop(token)) return;
      if (targetPath == null) {
        pauseContinuousPlayback();
        return;
      }

      final playback = ref.read(audioPlaybackServiceProvider);
      var translationMode = state!.audioTranslationMode;
      String? translationPath;

      if (translationMode != AudioTranslationMode.disabled) {
        translationPath = await _ensureTranslationAudioPath(sentence);
        if (!_shouldContinueLoop(token)) return;
        if (translationPath == null) {
          debugPrint(
            'Ostrzeżenie: Brak audio tłumaczenia dla zdania "${sentence.id}". '
            'Fallback do trybu Target-only.',
          );
          translationMode = AudioTranslationMode.disabled;
        }
      }

      final reps = state!.targetReps;

      switch (translationMode) {
        case AudioTranslationMode.prefix:
          // Scenariusz A: prefix (1x PL -> N x JP)
          // 1. Odtwórz translationAudio (1x)
          state = state!.copyWith(
            activeAudioChannel: ActiveAudioChannel.translation,
          );
          final tDuration = await playback.playFileUntilComplete(
            translationPath!,
            speed: state!.playbackSpeed,
          );
          await _logListeningTime(tDuration);
          state = state!.copyWith(activeAudioChannel: ActiveAudioChannel.none);
          if (!_shouldContinueLoop(token)) return;

          // 2. Odczekaj pauseBetweenLanguagesMs
          await _interruptibleDelay(state!.pauseBetweenLanguages, token);
          if (!_shouldContinueLoop(token)) return;

          // Odkryj zdanie w trybie recall po pauzie Active Recall
          if (isRecallMode) {
            final alreadyRevealed =
                state!.revealedSentenceIds.contains(sentence.id);
            if (!alreadyRevealed) {
              _markAutoRevealed(sentence.id);
              final revealed = Set<String>.from(state!.revealedSentenceIds)
                ..add(sentence.id);
              state = state!.copyWith(revealedSentenceIds: revealed);
            }
            await _publishPipRevealed(sentence);
            if (!_shouldContinueLoop(token)) return;
          }

          // 3. Pętla i od 1 do targetReps
          for (var rep = 1; rep <= reps; rep++) {
            if (!_shouldContinueLoop(token)) return;
            state = state!.copyWith(
              currentRep: rep,
              activeAudioChannel: ActiveAudioChannel.target,
            );

            final duration = await playback.playFileUntilComplete(
              targetPath,
              speed: state!.playbackSpeed,
            );
            state = state!.copyWith(
              activeAudioChannel: ActiveAudioChannel.none,
            );
            if (!_shouldContinueLoop(token)) return;

            await _logListeningTime(duration);
            await _incrementSentenceReps(sentence.id);
            if (!_shouldContinueLoop(token)) return;

            if (rep < reps) {
              await _interruptibleDelay(state!.pauseBetweenReps, token);
            }
          }
          break;

        case AudioTranslationMode.alternating:
          // Scenariusz B: alternating (PL -> JP -> PL -> JP...)
          for (var rep = 1; rep <= reps; rep++) {
            if (!_shouldContinueLoop(token)) return;
            state = state!.copyWith(currentRep: rep);

            // a. Odtwórz translationAudio
            state = state!.copyWith(
              activeAudioChannel: ActiveAudioChannel.translation,
            );
            final tDuration = await playback.playFileUntilComplete(
              translationPath!,
              speed: state!.playbackSpeed,
            );
            await _logListeningTime(tDuration);
            state = state!.copyWith(
              activeAudioChannel: ActiveAudioChannel.none,
            );
            if (!_shouldContinueLoop(token)) return;

            // b. Odczekaj pauseBetweenLanguagesMs
            await _interruptibleDelay(state!.pauseBetweenLanguages, token);
            if (!_shouldContinueLoop(token)) return;

            if (isRecallMode && rep == 1) {
              final alreadyRevealed =
                  state!.revealedSentenceIds.contains(sentence.id);
              if (!alreadyRevealed) {
                _markAutoRevealed(sentence.id);
                final revealed = Set<String>.from(state!.revealedSentenceIds)
                  ..add(sentence.id);
                state = state!.copyWith(revealedSentenceIds: revealed);
              }
              await _publishPipRevealed(sentence);
              if (!_shouldContinueLoop(token)) return;
            }

            // c. Odtwórz targetAudio
            state = state!.copyWith(
              activeAudioChannel: ActiveAudioChannel.target,
            );
            final duration = await playback.playFileUntilComplete(
              targetPath,
              speed: state!.playbackSpeed,
            );
            state = state!.copyWith(
              activeAudioChannel: ActiveAudioChannel.none,
            );
            if (!_shouldContinueLoop(token)) return;

            await _logListeningTime(duration);
            await _incrementSentenceReps(sentence.id);
            if (!_shouldContinueLoop(token)) return;

            // d. Jeśli i < targetReps, odczekaj pauseBetweenRepsMs
            if (rep < reps) {
              await _interruptibleDelay(state!.pauseBetweenReps, token);
            }
          }
          break;

        case AudioTranslationMode.disabled:
          // Tryb standardowy (tylko język docelowy)
          if (isRecallMode) {
            await _interruptibleDelay(state!.recallThinkingDuration, token);
            if (!_shouldContinueLoop(token)) return;

            final alreadyRevealed =
                state!.revealedSentenceIds.contains(sentence.id);
            if (!alreadyRevealed) {
              _markAutoRevealed(sentence.id);
              final revealed = Set<String>.from(state!.revealedSentenceIds)
                ..add(sentence.id);
              state = state!.copyWith(revealedSentenceIds: revealed);
            }
            await _publishPipRevealed(sentence);
            if (!_shouldContinueLoop(token)) return;
          }

          for (var rep = 1; rep <= reps; rep++) {
            if (!_shouldContinueLoop(token)) return;
            state = state!.copyWith(
              currentRep: rep,
              activeAudioChannel: ActiveAudioChannel.target,
            );

            final duration = await playback.playFileUntilComplete(
              targetPath,
              speed: state!.playbackSpeed,
            );
            state = state!.copyWith(
              activeAudioChannel: ActiveAudioChannel.none,
            );
            if (!_shouldContinueLoop(token)) return;

            await _logListeningTime(duration);
            await _incrementSentenceReps(sentence.id);
            if (!_shouldContinueLoop(token)) return;

            if (rep < reps) {
              await _interruptibleDelay(state!.pauseBetweenReps, token);
            }
          }
          break;
      }
    } catch (error) {
      state = state?.copyWith(
        audioError: error.toString(),
        activeAudioChannel: ActiveAudioChannel.none,
      );
      pauseContinuousPlayback();
    }
  }

  Future<void> _interruptibleDelay(Duration duration, [int? token]) async {
    final loopToken = token ?? _loopToken;
    final end = DateTime.now().add(duration);
    while (DateTime.now().isBefore(end)) {
      if (!_shouldContinueLoop(loopToken)) return;
      final remaining = end.difference(DateTime.now());
      final step = remaining > const Duration(milliseconds: 80)
          ? const Duration(milliseconds: 80)
          : remaining;
      if (step <= Duration.zero) return;
      await Future<void>.delayed(step);
    }
  }

  Future<void> _persistUpdatedSentenceInSession(Sentence updated) async {
    final current = state;
    if (current == null) return;
    final repo = ref.read(collectionRepositoryProvider);
    final ownerCollectionId = current.ownerCollectionIdFor(updated.id);
    await repo.updateSentence(ownerCollectionId, updated);

    final latest = state;
    if (latest == null) return;
    final refreshed =
        (latest.isFocusedSession || latest.sentenceOwnerCollectionIds.isNotEmpty)
            ? _replaceSentenceInSessionCollection(latest.collection, updated)
            : (await repo.getById(latest.collection.id) ?? latest.collection);
    state = state?.copyWith(collection: refreshed);
    ref.invalidate(collectionsControllerProvider);
  }

  Future<String?> _ensureTargetAudioPath(Sentence sentence) async {
    final current = state;
    if (current == null) return null;

    String? docsPath;
    try {
      docsPath = (await getApplicationDocumentsDirectory()).path;
    } catch (_) {}

    if (sentence.isNativeAudio || sentence.hasCustomTargetAudio) {
      if (sentence.targetAudioPath != null &&
          sentence.targetAudioPath!.trim().isNotEmpty) {
        final resolved = await AudioPathResolver.resolvePath(
          sentence.targetAudioPath,
          docsDirPath: docsPath,
        );
        if (resolved != null && await File(resolved).exists()) {
          return resolved;
        }
      }

      // Never overwrite native audio with synthesized TTS
      if (sentence.isNativeAudio) {
        throw StateError(
          'Brak pliku native audio dla zdania "${sentence.id}" (${sentence.audioSourceLabel ?? 'źródło native'}).',
        );
      }

      // If path was missing or points to a non-existent file, materialize from base64
      if (sentence.targetAudioBase64 != null &&
          sentence.targetAudioBase64!.trim().isNotEmpty) {
        try {
          final recordingService = ref.read(audioRecordingServiceProvider);
          final materializedPath = await recordingService.saveBase64ToAudioFile(
            base64Data: sentence.targetAudioBase64!,
            sentenceId: sentence.id,
            isTargetLanguage: true,
          );
          if (await File(materializedPath).exists()) {
            final storedPath = docsPath != null
                ? AudioPathResolver.toRelativePath(materializedPath, docsPath)
                : materializedPath;
            final withPath = sentence.copyWith(targetAudioPath: storedPath);
            await _persistUpdatedSentenceInSession(withPath);
            return materializedPath;
          }
        } catch (e) {
          debugPrint('Błąd materializacji target audio z base64: $e');
        }
      }
    }

    final tts = ref.read(azureTtsServiceProvider);
    final settingsRepo = ref.read(appSettingsRepositoryProvider);

    AppSettings settings = const AppSettings();
    LocalApiKeys keys = const LocalApiKeys();
    try {
      settings = await settingsRepo.loadSettings();
      keys = await settingsRepo.loadApiKeys();
    } catch (_) {}

    final lang =
        AppLanguage.fromCode(current.targetLanguage) ??
        AppLanguage.fromCode('ja') ??
        AppLanguage.defaultLanguage;

    // HVPT (rotacja głosów w trybie percepcji / Shadowing):
    // - Wyłącznie dla Shadowingu (nigdy dla isNativeAudio, custom voice ani w Accent Lab).
    // - Nigdy nie nadpisuje Sentence.targetAudioPath w collections/*.json.
    // - Bezpieczny fallback do głosu głównego (offline / bezpiecznik kosztów BYOK).
    if (current.mode == PracticeMode.shadowing &&
        !sentence.isNativeAudio &&
        !sentence.hasCustomTargetAudio) {
      final hvptConfig = settings.hvptConfigFor(lang.code);
      if (hvptConfig.isEffectivelyEnabled) {
        final hvptProfile =
            hvptConfig.selectProfileForTurn(_hvptRotationCounter++);
        final hvptPath = await tts.ensureHvptTargetAudio(
          sentence: sentence,
          targetLanguageCode: lang.code,
          hvptProfile: hvptProfile,
          apiKeys: keys,
        );
        if (hvptPath != null) {
          return hvptPath;
        }
      }
    }

    final profile = settings.targetVoiceProfileFor(lang.code);

    final path = await tts.ensureTargetAudio(
      sentence,
      targetLanguageCode: lang.code,
      voiceName: profile.voiceId,
      locale: profile.locale,
      voiceProfile: profile,
      apiKeys: keys,
    );
    final storedPath = docsPath != null
        ? AudioPathResolver.toRelativePath(path, docsPath)
        : path;
    if (storedPath != sentence.targetAudioPath) {
      final withPath = sentence.copyWith(targetAudioPath: storedPath);
      await _persistUpdatedSentenceInSession(withPath);
    }

    return path;
  }

  Future<String?> _ensureTranslationAudioPath(Sentence sentence) async {
    final current = state;
    if (current == null) return null;

    String? docsPath;
    try {
      docsPath = (await getApplicationDocumentsDirectory()).path;
    } catch (_) {}

    if (sentence.hasCustomTranslationAudio) {
      if (sentence.translationAudioPath != null &&
          sentence.translationAudioPath!.trim().isNotEmpty) {
        final resolved = await AudioPathResolver.resolvePath(
          sentence.translationAudioPath,
          docsDirPath: docsPath,
        );
        if (resolved != null && await File(resolved).exists()) {
          return resolved;
        }
      }
      // If path was missing or points to a non-existent file, materialize from base64
      if (sentence.translationAudioBase64 != null &&
          sentence.translationAudioBase64!.trim().isNotEmpty) {
        try {
          final recordingService = ref.read(audioRecordingServiceProvider);
          final materializedPath = await recordingService.saveBase64ToAudioFile(
            base64Data: sentence.translationAudioBase64!,
            sentenceId: sentence.id,
            isTargetLanguage: false,
          );
          if (await File(materializedPath).exists()) {
            final storedPath = docsPath != null
                ? AudioPathResolver.toRelativePath(materializedPath, docsPath)
                : materializedPath;
            final withPath =
                sentence.copyWith(translationAudioPath: storedPath);
            await _persistUpdatedSentenceInSession(withPath);
            return materializedPath;
          }
        } catch (e) {
          debugPrint('Błąd materializacji translation audio z base64: $e');
        }
      }
    }

    final tts = ref.read(azureTtsServiceProvider);
    final settingsRepo = ref.read(appSettingsRepositoryProvider);

    AppSettings settings = const AppSettings();
    LocalApiKeys keys = const LocalApiKeys();
    try {
      settings = await settingsRepo.loadSettings();
      keys = await settingsRepo.loadApiKeys();
    } catch (_) {}

    final configuredTrans = settings.translationVoiceProfile;
    if (configuredTrans.providerType == TtsProviderType.disabled) {
      return null;
    }

    final lang =
        AppLanguage.fromCode(current.translationLanguage) ??
        AppLanguage.defaultLanguage;

    // If user explicitly configured a non-default provider or matching language,
    // use translationVoiceProfile directly; otherwise respect session translationLanguage
    final effectiveProfile =
        configuredTrans.providerType == TtsProviderType.edgeFree &&
                configuredTrans.locale.split('-').first.toLowerCase() !=
                    lang.code.toLowerCase()
            ? TtsVoiceProfile(
                providerType: TtsProviderType.edgeFree,
                voiceId: lang.voiceName,
                locale: lang.locale,
              )
            : configuredTrans;

    final path = await tts.ensureTranslationAudio(
      sentence,
      voiceName: effectiveProfile.voiceId,
      locale: effectiveProfile.locale,
      voiceProfile: effectiveProfile,
      apiKeys: keys,
    );
    if (path != null) {
      final storedPath = docsPath != null
          ? AudioPathResolver.toRelativePath(path, docsPath)
          : path;
      if (storedPath != sentence.translationAudioPath) {
        final withPath = sentence.copyWith(translationAudioPath: storedPath);
        await _persistUpdatedSentenceInSession(withPath);
      }
    }

    return path;
  }

  Future<void> _incrementSentenceReps(String sentenceId) async {
    final current = state;
    if (current == null) return;

    final index = current.collection.sentences.indexWhere(
      (s) => s.id == sentenceId,
    );
    if (index < 0) return;
    final sentence = current.collection.sentences[index];

    final updated = sentence.copyWith(totalReps: sentence.totalReps + 1);
    final ownerCollectionId = current.ownerCollectionIdFor(sentenceId);
    final repo = ref.read(collectionRepositoryProvider);
    await repo.updateSentence(ownerCollectionId, updated);

    final refreshed =
        (current.isFocusedSession || current.sentenceOwnerCollectionIds.isNotEmpty)
            ? _replaceSentenceInSessionCollection(current.collection, updated)
            : (await repo.getById(current.collection.id) ?? current.collection);

    _sessionRepsExecuted++;
    _sessionPracticedIds.add(sentenceId);

    var practiced = Set<String>.from(state!.sessionPracticedSentenceIds);
    practiced.add(sentenceId);

    state = state!.copyWith(
      collection: refreshed,
      sessionPracticedSentenceIds: practiced,
      sessionRepsCount: state!.sessionRepsCount + 1,
    );
    await _logRepetition(
      sentenceId,
      targetText: sentence.targetText,
      sourceText: sentence.sourceText,
      mode: current.mode == PracticeMode.shadowing
          ? 'Shadowing'
          : 'Active Recall',
    );
    ref.invalidate(collectionsControllerProvider);
    ref.invalidate(metricsControllerProvider);
  }

  int _secondsFromDuration(Duration duration) {
    if (duration <= Duration.zero) return 0;
    final rounded = (duration.inMilliseconds / 1000).round();
    return rounded < 1 ? 1 : rounded;
  }

  Future<void> _logListeningTime(Duration duration) async {
    final seconds = _secondsFromDuration(duration);
    if (seconds <= 0) return;
    try {
      await ref
          .read(userMetricsRepositoryProvider)
          .logListeningTime(seconds: seconds);
      ref.invalidate(metricsControllerProvider);
    } on Object {
      return;
    }
  }

  Future<void> _logRepetition(
    String sentenceId, {
    String? targetText,
    String? sourceText,
    String? mode,
  }) async {
    try {
      final langCode =
          state?.collection.effectiveTargetLanguage.trim().toLowerCase();
      await ref
          .read(userMetricsRepositoryProvider)
          .logRepetition(
            count: 1,
            sentenceId: sentenceId,
            targetText: targetText,
            sourceText: sourceText,
            mode: mode,
            languageCode: langCode,
          );
      ref.invalidate(metricsControllerProvider);
    } on Object {
      return;
    }
  }

  Future<void> _logSentenceRating({
    required Sentence sentence,
    required int stars,
    required String mode,
    String? languageCode,
  }) async {
    try {
      await ref
          .read(userMetricsRepositoryProvider)
          .logSentenceRating(
            sentenceId: sentence.id,
            targetText: sentence.targetText,
            sourceText: sentence.sourceText,
            stars: stars,
            mode: mode,
            languageCode: languageCode,
          );
      ref.invalidate(metricsControllerProvider);
    } on Object {
      return;
    }
  }

  Future<void> _logSpeakingRating(String sentenceId, int stars) async {
    try {
      await ref
          .read(userMetricsRepositoryProvider)
          .logSpeakingRating(sentenceId: sentenceId, stars: stars);
    } on Object {
      return;
    }
  }
}
