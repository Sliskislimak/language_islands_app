import 'package:language_islands_app/core/models/audio_translation_mode.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/features/practice/pip_style.dart';

export 'package:language_islands_app/core/models/audio_translation_mode.dart';

enum LoopMode {
  off,
  list,
  single;

  LoopMode get next => switch (this) {
        LoopMode.off => LoopMode.list,
        LoopMode.list => LoopMode.single,
        LoopMode.single => LoopMode.off,
      };
}

class PracticeSessionState {
  const PracticeSessionState({
    required this.collection,
    required this.mode,
    this.activeSentenceId,
    this.revealedSentenceIds = const {},
    this.audioError,
    this.isPlayingContinuous = false,
    this.repsPerSentence = 3,
    this.currentRep = 0,
    this.pauseBetweenReps = const Duration(milliseconds: 1000),
    this.pauseBetweenLanguages = const Duration(milliseconds: 1500),
    this.pauseBetweenSentences = const Duration(milliseconds: 1500),
    this.playbackSpeed = 1.0,
    this.loopMode = LoopMode.off,
    this.audioTranslationMode = AudioTranslationMode.disabled,
    this.activeAudioChannel = ActiveAudioChannel.none,
    this.sessionPracticedSentenceIds = const {},
    this.sessionRepsCount = 0,
    this.sessionMasteredSentenceIds = const {},
    this.recallThinkingDuration = const Duration(milliseconds: 2500),
    this.filterOnlyWeakSentences = false,
    this.isPipActive = false,
    this.pipWindowSize = PipWindowSize.medium,
    this.pipFontSize = PipFontSize.standard,
    this.pipTranslationSize = PipTranslationSize.small,
    this.pipTranslationUnderPhonetics = true,
    this.translationLanguage = 'en',
    this.targetLanguage = 'ja',
    this.isFocusedSession = false,
    this.focusSentenceIds = const [],
    this.sentenceOwnerCollectionIds = const {},
    this.focusQueueSentenceIds = const [],
    this.activeQueueIndex = 0,
    this.reinforcementCountBySentenceId = const {},
  });

  final SentenceCollection collection;
  final PracticeMode mode;
  final String? activeSentenceId;
  final Set<String> revealedSentenceIds;
  final String? audioError;
  final String translationLanguage;
  final String targetLanguage;

  /// Czy sesja została uruchomiona w trybie celowanym (podzbiór zdań / AI Coach).
  final bool isFocusedSession;

  /// Uporządkowana lista ID zdań dla sesji celowanej.
  final List<String> focusSentenceIds;

  /// Mapa `sentenceId -> ownerCollectionId` chroniąca oryginalne kolekcje przy sesji celowanej/przekrojowej.
  final Map<String, String> sentenceOwnerCollectionIds;

  /// Efemeryczna kolejka ID zdań dla `FocusMode` / `Recall` (obsługuje `Enforced Delay`
  /// bez duplikowania zdań w pliku kolekcji).
  final List<String> focusQueueSentenceIds;

  /// Aktualny indeks kursora w [focusQueueSentenceIds].
  final int activeQueueIndex;

  /// Licznik ponownych wstawień `Enforced Delay` per `sentenceId` w bieżącej sesji.
  final Map<String, int> reinforcementCountBySentenceId;

  String ownerCollectionIdFor(String sentenceId) =>
      sentenceOwnerCollectionIds[sentenceId] ?? collection.id;

  final bool isPlayingContinuous;
  final int repsPerSentence;
  final int currentRep;
  final Duration pauseBetweenReps;
  final Duration pauseBetweenLanguages;
  final Duration pauseBetweenSentences;
  final double playbackSpeed;
  final LoopMode loopMode;

  /// Audio translation / lektor mode (disabled, prefix, alternating).
  final AudioTranslationMode audioTranslationMode;

  /// Currently playing audio channel for visual highlights (none, translation, target).
  final ActiveAudioChannel activeAudioChannel;

  /// Synonym for [repsPerSentence] in accordance with playback specifications.
  int get targetReps => repsPerSentence;

  int get pauseBetweenLanguagesMs => pauseBetweenLanguages.inMilliseconds;
  int get pauseBetweenRepsMs => pauseBetweenReps.inMilliseconds;
  int get pauseBetweenSentencesMs => pauseBetweenSentences.inMilliseconds;

  bool get isListLoopEnabled => loopMode == LoopMode.list;

  bool get isSingleSentenceLoop => loopMode == LoopMode.single;

  final Set<String> sessionPracticedSentenceIds;
  final int sessionRepsCount;
  final Set<String> sessionMasteredSentenceIds;

  final Duration recallThinkingDuration;
  final bool filterOnlyWeakSentences;

  final bool isPipActive;
  final PipWindowSize pipWindowSize;
  final PipFontSize pipFontSize;
  final PipTranslationSize pipTranslationSize;
  final bool pipTranslationUnderPhonetics;

  int scoreForActiveMode(Sentence sentence) {
    return switch (mode) {
      PracticeMode.shadowing => sentence.comprehensionScore,
      PracticeMode.recall => sentence.speakingScore,
    };
  }

  int get dueCount {
    return collection.sentences.where((sentence) {
      final score = scoreForActiveMode(sentence);
      return score > 0 && score < 5;
    }).length;
  }

  int get newCount {
    return collection.sentences
        .where((sentence) => sentence.totalReps == 0)
        .length;
  }

  List<Sentence> get visibleSentences {
    if (!filterOnlyWeakSentences) return collection.sentences;
    return collection.sentences
        .where((sentence) => scoreForActiveMode(sentence) < 4)
        .toList();
  }

  /// Lista zdań rozwinięta wg kolejki [focusQueueSentenceIds] (z uwzględnieniem
  /// aktywnego filtra słabych zdań oraz powrotów `Enforced Delay`).
  List<Sentence> get focusQueueSentences {
    final visible = visibleSentences;
    if (visible.isEmpty) return const [];
    if (focusQueueSentenceIds.isEmpty) return visible;

    final byId = <String, Sentence>{for (final s in visible) s.id: s};
    final resolved = <Sentence>[];
    for (final id in focusQueueSentenceIds) {
      final match = byId[id];
      if (match != null) {
        resolved.add(match);
      }
    }
    return resolved.isEmpty ? visible : resolved;
  }

  PracticeSessionState copyWith({
    SentenceCollection? collection,
    PracticeMode? mode,
    String? activeSentenceId,
    bool clearActiveSentenceId = false,
    Set<String>? revealedSentenceIds,
    String? audioError,
    bool clearAudioError = false,
    bool? isPlayingContinuous,
    int? repsPerSentence,
    int? targetReps,
    int? currentRep,
    Duration? pauseBetweenReps,
    Duration? pauseBetweenLanguages,
    Duration? pauseBetweenSentences,
    double? playbackSpeed,
    LoopMode? loopMode,
    AudioTranslationMode? audioTranslationMode,
    ActiveAudioChannel? activeAudioChannel,
    Set<String>? sessionPracticedSentenceIds,
    int? sessionRepsCount,
    Set<String>? sessionMasteredSentenceIds,
    Duration? recallThinkingDuration,
    bool? filterOnlyWeakSentences,
    bool? isPipActive,
    PipWindowSize? pipWindowSize,
    PipFontSize? pipFontSize,
    PipTranslationSize? pipTranslationSize,
    bool? pipTranslationUnderPhonetics,
    String? translationLanguage,
    String? targetLanguage,
    bool? isFocusedSession,
    List<String>? focusSentenceIds,
    Map<String, String>? sentenceOwnerCollectionIds,
    List<String>? focusQueueSentenceIds,
    int? activeQueueIndex,
    Map<String, int>? reinforcementCountBySentenceId,
  }) {
    return PracticeSessionState(
      collection: collection ?? this.collection,
      mode: mode ?? this.mode,
      activeSentenceId: clearActiveSentenceId
          ? null
          : (activeSentenceId ?? this.activeSentenceId),
      revealedSentenceIds: revealedSentenceIds ?? this.revealedSentenceIds,
      audioError: clearAudioError ? null : (audioError ?? this.audioError),
      isPlayingContinuous: isPlayingContinuous ?? this.isPlayingContinuous,
      repsPerSentence: targetReps ?? repsPerSentence ?? this.repsPerSentence,
      currentRep: currentRep ?? this.currentRep,
      pauseBetweenReps: pauseBetweenReps ?? this.pauseBetweenReps,
      pauseBetweenLanguages:
          pauseBetweenLanguages ?? this.pauseBetweenLanguages,
      pauseBetweenSentences:
          pauseBetweenSentences ?? this.pauseBetweenSentences,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      loopMode: loopMode ?? this.loopMode,
      audioTranslationMode: audioTranslationMode ?? this.audioTranslationMode,
      activeAudioChannel: activeAudioChannel ?? this.activeAudioChannel,
      sessionPracticedSentenceIds:
          sessionPracticedSentenceIds ?? this.sessionPracticedSentenceIds,
      sessionRepsCount: sessionRepsCount ?? this.sessionRepsCount,
      sessionMasteredSentenceIds:
          sessionMasteredSentenceIds ?? this.sessionMasteredSentenceIds,
      recallThinkingDuration:
          recallThinkingDuration ?? this.recallThinkingDuration,
      filterOnlyWeakSentences:
          filterOnlyWeakSentences ?? this.filterOnlyWeakSentences,
      isPipActive: isPipActive ?? this.isPipActive,
      pipWindowSize: pipWindowSize ?? this.pipWindowSize,
      pipFontSize: pipFontSize ?? this.pipFontSize,
      pipTranslationSize: pipTranslationSize ?? this.pipTranslationSize,
      pipTranslationUnderPhonetics:
          pipTranslationUnderPhonetics ?? this.pipTranslationUnderPhonetics,
      translationLanguage: translationLanguage ?? this.translationLanguage,
      targetLanguage: targetLanguage ?? this.targetLanguage,
      isFocusedSession: isFocusedSession ?? this.isFocusedSession,
      focusSentenceIds: focusSentenceIds ?? this.focusSentenceIds,
      sentenceOwnerCollectionIds:
          sentenceOwnerCollectionIds ?? this.sentenceOwnerCollectionIds,
      focusQueueSentenceIds:
          focusQueueSentenceIds ?? this.focusQueueSentenceIds,
      activeQueueIndex: activeQueueIndex ?? this.activeQueueIndex,
      reinforcementCountBySentenceId:
          reinforcementCountBySentenceId ?? this.reinforcementCountBySentenceId,
    );
  }
}
