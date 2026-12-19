import 'package:language_islands_app/core/models/audio_translation_mode.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';

/// Parametry presetu przekazywane przez Smart Session Launcher / AI Coach
/// przy uruchamianiu sesji treningowej.
class SessionPreset {
  const SessionPreset({
    this.mode,
    this.repsPerSentence,
    this.playbackSpeed,
    this.pauseBetweenRepsMs,
    this.recallThinkingDurationMs,
    this.audioTranslationMode,
    this.warmupClipRelativePath,
  });

  final PracticeMode? mode;
  final int? repsPerSentence;
  final double? playbackSpeed;
  final int? pauseBetweenRepsMs;
  final int? recallThinkingDurationMs;
  final AudioTranslationMode? audioTranslationMode;
  final String? warmupClipRelativePath;

  SessionPreset copyWith({
    PracticeMode? mode,
    int? repsPerSentence,
    double? playbackSpeed,
    int? pauseBetweenRepsMs,
    int? recallThinkingDurationMs,
    AudioTranslationMode? audioTranslationMode,
    String? warmupClipRelativePath,
  }) {
    return SessionPreset(
      mode: mode ?? this.mode,
      repsPerSentence: repsPerSentence ?? this.repsPerSentence,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      pauseBetweenRepsMs: pauseBetweenRepsMs ?? this.pauseBetweenRepsMs,
      recallThinkingDurationMs:
          recallThinkingDurationMs ?? this.recallThinkingDurationMs,
      audioTranslationMode: audioTranslationMode ?? this.audioTranslationMode,
      warmupClipRelativePath:
          warmupClipRelativePath ?? this.warmupClipRelativePath,
    );
  }
}
