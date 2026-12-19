import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/audio_path_resolver.dart';
import 'package:language_islands_app/core/services/audio_playback_service.dart';
import 'package:language_islands_app/core/services/audio_recording_service.dart';
import 'package:language_islands_app/core/services/audio_session_bootstrap.dart';
import 'package:language_islands_app/features/practice/providers/practice_session_notifier.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum AccentLoopMode { chorusing, shadowing }

enum AccentAbPhase { idle, playingIdol, playingUser }

final accentDocsDirProvider = Provider<Future<Directory> Function()>(
  (ref) => getApplicationDocumentsDirectory,
);

final accentLooperDelayProvider =
    Provider<Future<void> Function(Duration duration)>(
  (ref) => Future<void>.delayed,
);

class AccentLooperState {
  const AccentLooperState({
    this.clipRelativePath,
    this.clipLabel,
    this.totalDurationMs = 0,
    this.startMs = 0,
    this.endMs = 0,
    this.speed = 0.9,
    this.mode = AccentLoopMode.chorusing,
    this.pauseMs = 1500,
    this.isPlayingLoop = false,
    this.loopCount = 0,
    this.isRecordingUser = false,
    this.userRecordingPath,
    this.isPlayingAbComparison = false,
    this.abPhase = AccentAbPhase.idle,
    this.errorMessage,
  });

  static const int minSegmentMs = 300;
  static const double minSpeed = 0.6;
  static const double maxSpeed = 1.2;
  static const int minPauseMs = 500;
  static const int maxPauseMs = 4000;

  final String? clipRelativePath;
  final String? clipLabel;
  final int totalDurationMs;
  final int startMs;
  final int endMs;
  final double speed;
  final AccentLoopMode mode;
  final int pauseMs;
  final bool isPlayingLoop;
  final int loopCount;
  final bool isRecordingUser;
  final String? userRecordingPath;
  final bool isPlayingAbComparison;
  final AccentAbPhase abPhase;
  final String? errorMessage;

  bool get hasClip =>
      clipRelativePath != null &&
      clipRelativePath!.trim().isNotEmpty &&
      totalDurationMs > 0;

  bool get hasUserRecording =>
      userRecordingPath != null && userRecordingPath!.trim().isNotEmpty;

  bool get isBusy => isPlayingLoop || isRecordingUser || isPlayingAbComparison;

  AccentLooperState copyWith({
    String? clipRelativePath,
    bool clearClip = false,
    String? clipLabel,
    int? totalDurationMs,
    int? startMs,
    int? endMs,
    double? speed,
    AccentLoopMode? mode,
    int? pauseMs,
    bool? isPlayingLoop,
    int? loopCount,
    bool? isRecordingUser,
    String? userRecordingPath,
    bool clearUserRecording = false,
    bool? isPlayingAbComparison,
    AccentAbPhase? abPhase,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AccentLooperState(
      clipRelativePath:
          clearClip ? null : (clipRelativePath ?? this.clipRelativePath),
      clipLabel: clearClip ? null : (clipLabel ?? this.clipLabel),
      totalDurationMs: totalDurationMs ?? this.totalDurationMs,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      speed: speed ?? this.speed,
      mode: mode ?? this.mode,
      pauseMs: pauseMs ?? this.pauseMs,
      isPlayingLoop: isPlayingLoop ?? this.isPlayingLoop,
      loopCount: loopCount ?? this.loopCount,
      isRecordingUser: isRecordingUser ?? this.isRecordingUser,
      userRecordingPath: clearUserRecording
          ? null
          : (userRecordingPath ?? this.userRecordingPath),
      isPlayingAbComparison:
          isPlayingAbComparison ?? this.isPlayingAbComparison,
      abPhase: abPhase ?? this.abPhase,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final accentLooperControllerProvider =
    NotifierProvider<AccentLooperController, AccentLooperState>(
  AccentLooperController.new,
);

class AccentLooperController extends Notifier<AccentLooperState> {
  int _runToken = 0;
  bool _disposed = false;
  late AudioPlaybackService _playback;
  late AudioRecordingService _recording;

  @override
  AccentLooperState build() {
    _disposed = false;
    _playback = ref.read(audioPlaybackServiceProvider);
    _recording = ref.read(audioRecordingServiceProvider);
    ref.onDispose(() {
      _disposed = true;
      _runToken++;
      unawaited(_playback.stop());
      unawaited(_playback.stopBackgroundKeepAlive());
      unawaited(_recording.stopRecording().catchError((_) => null));
    });
    return const AccentLooperState();
  }

  Future<Directory> _getDocsDir() => ref.read(accentDocsDirProvider)();

  Future<void> _delay(Duration duration) =>
      ref.read(accentLooperDelayProvider)(duration);

  void _stopPracticeSessionIfActive() {
    try {
      ref.read(practiceSessionProvider.notifier).pauseContinuousPlayback();
    } catch (_) {
      // W testach jednostkowych PracticeSessionNotifier może nie być używany.
    }
  }

  Future<String?> _resolveClipAbsolutePath(String? relativePath) async {
    if (relativePath == null || relativePath.trim().isEmpty) return null;
    final docsDir = await _getDocsDir();
    return AudioPathResolver.resolvePath(
      relativePath,
      docsDirPath: docsDir.path,
    );
  }

  Future<String> _mirrorRecordingAbsolutePath() async {
    final docsDir = await _getDocsDir();
    final dir = Directory(p.join(docsDir.path, 'user_recordings'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return p.join(dir.path, 'accent_mirror_latest.m4a');
  }

  (int, int) _clampRange({
    required int totalDurationMs,
    required int requestedStartMs,
    required int requestedEndMs,
    bool preferMoveEnd = true,
  }) {
    if (totalDurationMs <= 0) {
      return (0, 0);
    }
    if (totalDurationMs < AccentLooperState.minSegmentMs) {
      return (0, totalDurationMs);
    }

    var start = requestedStartMs.clamp(0, totalDurationMs);
    var end = requestedEndMs.clamp(0, totalDurationMs);

    if (end - start < AccentLooperState.minSegmentMs) {
      if (preferMoveEnd) {
        end = math.min(totalDurationMs, start + AccentLooperState.minSegmentMs);
        if (end - start < AccentLooperState.minSegmentMs) {
          start = math.max(0, end - AccentLooperState.minSegmentMs);
        }
      } else {
        start = math.max(0, end - AccentLooperState.minSegmentMs);
        if (end - start < AccentLooperState.minSegmentMs) {
          end = math.min(totalDurationMs, start + AccentLooperState.minSegmentMs);
        }
      }
    }
    return (start, end);
  }

  /// Ładuje klip z `accent_clips/` (lub ścieżki relatywnej) i bada jego długość.
  Future<void> loadClip(
    String relativePath, {
    String? label,
    int? initialStartMs,
    int? initialEndMs,
    double? initialSpeed,
  }) async {
    await stopAll();
    if (_disposed) return;

    final resolvedPath = await _resolveClipAbsolutePath(relativePath);
    if (_disposed) return;

    if (resolvedPath == null || !await File(resolvedPath).exists()) {
      state = state.copyWith(
        clearClip: true,
        totalDurationMs: 0,
        startMs: 0,
        endMs: 0,
        errorMessage: 'Nie znaleziono pliku klipu na urządzeniu.',
      );
      return;
    }

    final probed = await _playback.probeFileDuration(resolvedPath);
    if (_disposed) return;

    final probedMs = probed?.inMilliseconds ?? 0;
    final totalMs = probedMs > 0
        ? probedMs
        : math.max(
            initialEndMs ?? 10000,
            AccentLooperState.minSegmentMs,
          );

    final rawStart = initialStartMs ?? 0;
    final rawEnd = initialEndMs ?? math.min(6000, totalMs);
    final (clampedStart, clampedEnd) = _clampRange(
      totalDurationMs: totalMs,
      requestedStartMs: rawStart,
      requestedEndMs: rawEnd,
    );

    final mirrorPath = await _mirrorRecordingAbsolutePath();
    final hasMirror = await File(mirrorPath).exists();
    if (_disposed) return;

    final nextSpeed = initialSpeed != null
        ? initialSpeed
            .clamp(AccentLooperState.minSpeed, AccentLooperState.maxSpeed)
            .toDouble()
        : state.speed;

    state = state.copyWith(
      clipRelativePath: relativePath,
      clipLabel: label ?? p.basename(relativePath),
      totalDurationMs: totalMs,
      startMs: clampedStart,
      endMs: clampedEnd,
      speed: nextSpeed,
      loopCount: 0,
      userRecordingPath: hasMirror ? mirrorPath : state.userRecordingPath,
      clearError: true,
    );
  }

  void setRange(int startMs, int endMs) {
    if (state.totalDurationMs <= 0) return;
    final (nextStart, nextEnd) = _clampRange(
      totalDurationMs: state.totalDurationMs,
      requestedStartMs: startMs,
      requestedEndMs: endMs,
    );
    state = state.copyWith(
      startMs: nextStart,
      endMs: nextEnd,
      clearError: true,
    );
  }

  void nudgeStart(int deltaMs) {
    if (state.totalDurationMs <= 0) return;
    final maxStart = math.max(
      0,
      state.endMs - AccentLooperState.minSegmentMs,
    );
    final candidate = (state.startMs + deltaMs).clamp(0, maxStart);
    final (nextStart, nextEnd) = _clampRange(
      totalDurationMs: state.totalDurationMs,
      requestedStartMs: candidate,
      requestedEndMs: state.endMs,
      preferMoveEnd: true,
    );
    state = state.copyWith(
      startMs: nextStart,
      endMs: nextEnd,
      clearError: true,
    );
  }

  void nudgeEnd(int deltaMs) {
    if (state.totalDurationMs <= 0) return;
    final minEnd = math.min(
      state.totalDurationMs,
      state.startMs + AccentLooperState.minSegmentMs,
    );
    final candidate =
        (state.endMs + deltaMs).clamp(minEnd, state.totalDurationMs);
    final (nextStart, nextEnd) = _clampRange(
      totalDurationMs: state.totalDurationMs,
      requestedStartMs: state.startMs,
      requestedEndMs: candidate,
      preferMoveEnd: false,
    );
    state = state.copyWith(
      startMs: nextStart,
      endMs: nextEnd,
      clearError: true,
    );
  }

  void setSpeed(double speed) {
    final clamped = speed
        .clamp(AccentLooperState.minSpeed, AccentLooperState.maxSpeed)
        .toDouble();
    state = state.copyWith(speed: clamped);
  }

  void setMode(AccentLoopMode mode) {
    state = state.copyWith(mode: mode);
  }

  void setPauseMs(int pauseMs) {
    final clamped = pauseMs.clamp(
      AccentLooperState.minPauseMs,
      AccentLooperState.maxPauseMs,
    );
    state = state.copyWith(pauseMs: clamped);
  }

  /// Uruchamia ciągłą pętlę A–B (Chorusing lub Shadowing).
  Future<void> startLoop() async {
    if (!state.hasClip) {
      state = state.copyWith(
        errorMessage: 'Wybierz najpierw klip audio do pętli A–B.',
      );
      return;
    }

    await stopAll();
    if (_disposed) return;

    _stopPracticeSessionIfActive();

    final resolvedPath = await _resolveClipAbsolutePath(state.clipRelativePath);
    if (_disposed) return;
    if (resolvedPath == null || !await File(resolvedPath).exists()) {
      state = state.copyWith(
        errorMessage: 'Plik klipu nie istnieje na dysku.',
      );
      return;
    }

    final token = ++_runToken;
    state = state.copyWith(
      isPlayingLoop: true,
      isPlayingAbComparison: false,
      abPhase: AccentAbPhase.idle,
      clearError: true,
    );

    try {
      await ensureAppAudioSessionActive();
      unawaited(_playback.startBackgroundKeepAlive());

      while (!_disposed && _runToken == token && state.isPlayingLoop) {
        final currentStart = state.startMs;
        final currentEnd = state.endMs;
        final currentSpeed = state.speed;

        await _playback.playClipSegmentUntilComplete(
          filePath: resolvedPath,
          startMs: currentStart,
          endMs: currentEnd,
          speed: currentSpeed,
        );

        if (_disposed || _runToken != token || !state.isPlayingLoop) {
          break;
        }

        state = state.copyWith(loopCount: state.loopCount + 1);

        final waitMs = state.mode == AccentLoopMode.chorusing
            ? 150
            : state.pauseMs;
        await _delay(Duration(milliseconds: waitMs));
      }
    } catch (e) {
      if (!_disposed && _runToken == token) {
        state = state.copyWith(
          isPlayingLoop: false,
          errorMessage: 'Błąd odtwarzania pętli A–B: $e',
        );
      }
    } finally {
      if (!_disposed && _runToken == token) {
        unawaited(_playback.stopBackgroundKeepAlive());
        if (state.isPlayingLoop) {
          state = state.copyWith(isPlayingLoop: false);
        }
      }
    }
  }

  Future<void> stopLoop() async {
    if (!state.isPlayingLoop) return;
    _runToken++;
    state = state.copyWith(isPlayingLoop: false);
    await _playback.stop();
  }

  /// Rozpoczyna nagrywanie głosu użytkownika do Lustra A/B.
  Future<void> startUserRecording() async {
    await stopAll();
    if (_disposed) return;

    _stopPracticeSessionIfActive();
    await _playback.stop();
    await _playback.stopBackgroundKeepAlive();
    if (_disposed) return;

    final allowed = await _recording.hasPermission();
    if (_disposed) return;
    if (!allowed) {
      state = state.copyWith(
        errorMessage: 'Brak uprawnień do mikrofonu.',
      );
      return;
    }

    try {
      final targetPath = await _mirrorRecordingAbsolutePath();
      await _recording.startRecordingToPath(targetPath);
      if (_disposed) return;

      state = state.copyWith(
        isRecordingUser: true,
        abPhase: AccentAbPhase.idle,
        clearError: true,
      );
    } catch (e) {
      if (!_disposed) {
        state = state.copyWith(
          isRecordingUser: false,
          errorMessage: 'Nie udało się uruchomić nagrywania: $e',
        );
      }
    }
  }

  /// Kończy nagrywanie użytkownika i przywraca sesję audio głośnika.
  Future<void> stopUserRecording() async {
    if (!state.isRecordingUser) return;
    try {
      final recordedPath = await _recording.stopRecording();
      await ensureAppAudioSessionActive();
      if (_disposed) return;

      final fallbackPath = await _mirrorRecordingAbsolutePath();
      final finalPath = (recordedPath != null && recordedPath.trim().isNotEmpty)
          ? recordedPath
          : (await File(fallbackPath).exists() ? fallbackPath : null);

      state = state.copyWith(
        isRecordingUser: false,
        userRecordingPath: finalPath,
        clearError: true,
      );
    } catch (e) {
      if (!_disposed) {
        state = state.copyWith(
          isRecordingUser: false,
          errorMessage: 'Błąd zatrzymywania nagrania: $e',
        );
      }
    }
  }

  /// Odtwarza naprzemiennie: Głos Idola [A..B] → pauza 400 ms → Twoje nagranie → pauza 600 ms.
  Future<void> startAbComparison() async {
    if (!state.hasClip) {
      state = state.copyWith(
        errorMessage: 'Wybierz najpierw klip Idola do porównania A/B.',
      );
      return;
    }
    if (!state.hasUserRecording) {
      state = state.copyWith(
        errorMessage: 'Nagraj najpierw swoją próbkę, aby uruchomić Lustro A/B.',
      );
      return;
    }

    await stopAll();
    if (_disposed) return;

    _stopPracticeSessionIfActive();

    final idolPath = await _resolveClipAbsolutePath(state.clipRelativePath);
    final userPath = state.userRecordingPath!;
    if (_disposed) return;

    if (idolPath == null || !await File(idolPath).exists()) {
      state = state.copyWith(
        errorMessage: 'Plik klipu Idola nie istnieje na dysku.',
      );
      return;
    }
    if (!await File(userPath).exists()) {
      state = state.copyWith(
        clearUserRecording: true,
        errorMessage: 'Plik Twojego nagrania nie istnieje. Nagraj próbkę ponownie.',
      );
      return;
    }

    final token = ++_runToken;
    state = state.copyWith(
      isPlayingAbComparison: true,
      isPlayingLoop: false,
      abPhase: AccentAbPhase.playingIdol,
      clearError: true,
    );

    try {
      // Krytyczne na iOS po nagrywaniu mikrofonem, aby dźwięk trafił na głośnik.
      await ensureAppAudioSessionActive();
      unawaited(_playback.startBackgroundKeepAlive());

      while (!_disposed && _runToken == token && state.isPlayingAbComparison) {
        state = state.copyWith(abPhase: AccentAbPhase.playingIdol);
        await _playback.playClipSegmentUntilComplete(
          filePath: idolPath,
          startMs: state.startMs,
          endMs: state.endMs,
          speed: state.speed,
        );
        if (_disposed || _runToken != token || !state.isPlayingAbComparison) {
          break;
        }

        await _delay(const Duration(milliseconds: 400));
        if (_disposed || _runToken != token || !state.isPlayingAbComparison) {
          break;
        }

        state = state.copyWith(abPhase: AccentAbPhase.playingUser);
        await _playback.playFileUntilComplete(userPath, speed: 1.0);
        if (_disposed || _runToken != token || !state.isPlayingAbComparison) {
          break;
        }

        await _delay(const Duration(milliseconds: 600));
      }
    } catch (e) {
      if (!_disposed && _runToken == token) {
        state = state.copyWith(
          isPlayingAbComparison: false,
          abPhase: AccentAbPhase.idle,
          errorMessage: 'Błąd porównania A/B: $e',
        );
      }
    } finally {
      if (!_disposed && _runToken == token) {
        unawaited(_playback.stopBackgroundKeepAlive());
        state = state.copyWith(
          isPlayingAbComparison: false,
          abPhase: AccentAbPhase.idle,
        );
      }
    }
  }

  Future<void> stopAbComparison() async {
    if (!state.isPlayingAbComparison) return;
    _runToken++;
    state = state.copyWith(
      isPlayingAbComparison: false,
      abPhase: AccentAbPhase.idle,
    );
    await _playback.stop();
  }

  /// Bezpiecznie zatrzymuje pętlę, porównanie A/B, keep-alive oraz mikrofon.
  Future<void> stopAll() async {
    final wasRecording = state.isRecordingUser;
    final wasPlaying = state.isPlayingLoop || state.isPlayingAbComparison;
    _runToken++;

    if (!_disposed && (wasRecording || wasPlaying || state.abPhase != AccentAbPhase.idle)) {
      state = state.copyWith(
        isPlayingLoop: false,
        isPlayingAbComparison: false,
        isRecordingUser: false,
        abPhase: AccentAbPhase.idle,
      );
    }

    if (wasRecording) {
      try {
        await _recording.stopRecording();
      } catch (_) {}
    }
    if (wasPlaying) {
      try {
        await _playback.stop();
      } catch (_) {}
    }
  }
}
