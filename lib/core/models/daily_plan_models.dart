import 'package:language_islands_app/core/models/audio_translation_mode.dart';
import 'package:language_islands_app/core/models/practice_mode.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';

/// Pojedyncza rekomendacja sesji wygenerowana przez lokalny silnik `DailyPlanEngine`.
class DailyRecommendation {
  const DailyRecommendation({
    required this.suggestionId,
    required this.ruleId,
    required this.title,
    required this.rationale,
    required this.dataBasis,
    required this.preset,
    required this.focusSentenceIds,
    required this.sentenceOwnerCollectionIds,
    required this.collectionId,
    required this.targetLanguage,
    this.isMorningLock = false,
    this.advisoryNote,
    this.requiresImport = false,
  });

  final String suggestionId;
  final String ruleId;
  final String title;
  final String rationale;
  final String dataBasis;
  final SessionPreset preset;
  final List<String> focusSentenceIds;
  final Map<String, String> sentenceOwnerCollectionIds;
  final String? collectionId;
  final String targetLanguage;
  final bool isMorningLock;
  final String? advisoryNote;
  final bool requiresImport;

  DailyRecommendation copyWith({
    String? suggestionId,
    String? ruleId,
    String? title,
    String? rationale,
    String? dataBasis,
    SessionPreset? preset,
    List<String>? focusSentenceIds,
    Map<String, String>? sentenceOwnerCollectionIds,
    String? collectionId,
    bool clearCollectionId = false,
    String? targetLanguage,
    bool? isMorningLock,
    String? advisoryNote,
    bool clearAdvisoryNote = false,
    bool? requiresImport,
  }) {
    return DailyRecommendation(
      suggestionId: suggestionId ?? this.suggestionId,
      ruleId: ruleId ?? this.ruleId,
      title: title ?? this.title,
      rationale: rationale ?? this.rationale,
      dataBasis: dataBasis ?? this.dataBasis,
      preset: preset ?? this.preset,
      focusSentenceIds: focusSentenceIds ?? this.focusSentenceIds,
      sentenceOwnerCollectionIds:
          sentenceOwnerCollectionIds ?? this.sentenceOwnerCollectionIds,
      collectionId: clearCollectionId
          ? null
          : (collectionId ?? this.collectionId),
      targetLanguage: targetLanguage ?? this.targetLanguage,
      isMorningLock: isMorningLock ?? this.isMorningLock,
      advisoryNote: clearAdvisoryNote
          ? null
          : (advisoryNote ?? this.advisoryNote),
      requiresImport: requiresImport ?? this.requiresImport,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'suggestionId': suggestionId,
      'ruleId': ruleId,
      'title': title,
      'rationale': rationale,
      'dataBasis': dataBasis,
      'preset': <String, dynamic>{
        if (preset.mode != null) 'mode': preset.mode!.name,
        if (preset.repsPerSentence != null)
          'repsPerSentence': preset.repsPerSentence,
        if (preset.playbackSpeed != null) 'playbackSpeed': preset.playbackSpeed,
        if (preset.pauseBetweenRepsMs != null)
          'pauseBetweenRepsMs': preset.pauseBetweenRepsMs,
        if (preset.recallThinkingDurationMs != null)
          'recallThinkingDurationMs': preset.recallThinkingDurationMs,
        if (preset.audioTranslationMode != null)
          'audioTranslationMode': preset.audioTranslationMode!.name,
        if (preset.warmupClipRelativePath != null)
          'warmupClipRelativePath': preset.warmupClipRelativePath,
      },
      'focusSentenceIds': focusSentenceIds,
      'sentenceOwnerCollectionIds': sentenceOwnerCollectionIds,
      if (collectionId != null) 'collectionId': collectionId,
      'targetLanguage': targetLanguage,
      'isMorningLock': isMorningLock,
      if (advisoryNote != null && advisoryNote!.trim().isNotEmpty)
        'advisoryNote': advisoryNote!.trim(),
      'requiresImport': requiresImport,
    };
  }

  factory DailyRecommendation.fromMap(Map<String, dynamic> map) {
    final presetMap = map['preset'] is Map
        ? Map<String, dynamic>.from(map['preset'] as Map)
        : const <String, dynamic>{};
    final rawMode = presetMap['mode'] as String?;
    final rawAudioMode = presetMap['audioTranslationMode'] as String?;

    PracticeMode? parsedMode;
    if (rawMode == 'recall') {
      parsedMode = PracticeMode.recall;
    } else if (rawMode == 'shadowing') {
      parsedMode = PracticeMode.shadowing;
    }

    AudioTranslationMode? parsedAudioMode;
    for (final v in AudioTranslationMode.values) {
      if (v.name == rawAudioMode) {
        parsedAudioMode = v;
        break;
      }
    }

    final rawFocus = map['focusSentenceIds'];
    final focusIds = rawFocus is List
        ? rawFocus.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const <String>[];

    final rawOwners = map['sentenceOwnerCollectionIds'];
    final owners = <String, String>{};
    if (rawOwners is Map) {
      rawOwners.forEach((k, v) {
        if (k != null && v != null) {
          owners[k.toString()] = v.toString();
        }
      });
    }

    return DailyRecommendation(
      suggestionId: map['suggestionId'] as String? ?? '',
      ruleId: map['ruleId'] as String? ?? 'override',
      title: map['title'] as String? ?? 'Sesja treningowa',
      rationale: map['rationale'] as String? ?? '',
      dataBasis: map['dataBasis'] as String? ?? 'Nadpisanie ręczne',
      preset: SessionPreset(
        mode: parsedMode,
        repsPerSentence: (presetMap['repsPerSentence'] as num?)?.toInt(),
        playbackSpeed: (presetMap['playbackSpeed'] as num?)?.toDouble(),
        pauseBetweenRepsMs: (presetMap['pauseBetweenRepsMs'] as num?)?.toInt(),
        recallThinkingDurationMs:
            (presetMap['recallThinkingDurationMs'] as num?)?.toInt(),
        audioTranslationMode: parsedAudioMode,
        warmupClipRelativePath: presetMap['warmupClipRelativePath'] as String?,
      ),
      focusSentenceIds: focusIds,
      sentenceOwnerCollectionIds: owners,
      collectionId: map['collectionId'] as String?,
      targetLanguage:
          (map['targetLanguage'] as String? ?? 'ja').trim().toLowerCase(),
      isMorningLock: map['isMorningLock'] == true,
      advisoryNote: map['advisoryNote'] as String?,
      requiresImport: map['requiresImport'] == true,
    );
  }
}

/// Wynik ewaluacji `DailyPlanEngine` dla bieżącego momentu i języka.
class DailyPlanResult {
  const DailyPlanResult({
    required this.primary,
    required this.alternative,
    required this.activeSlotId,
    required this.slotWindowLabel,
    this.jawFatigueAdvisory,
  });

  final DailyRecommendation primary;
  final DailyRecommendation alternative;
  final String activeSlotId;
  final String slotWindowLabel;
  final String? jawFatigueAdvisory;
}

/// Akcja użytkownika na karcie „Na teraz” zgodnie z zasadami SDT (autonomia).
enum PlanFeedbackAction {
  accepted,
  swapped,
  dismissed,
}

/// Rekord decyzji użytkownika zapisywany w `{Documents}/logs/plan_feedback.json`.
class PlanFeedbackEvent {
  const PlanFeedbackEvent({
    required this.suggestionId,
    required this.ruleId,
    required this.languageCode,
    required this.dataBasis,
    required this.timestampUtc,
    required this.action,
    this.chosenAlternative,
  });

  final String suggestionId;
  final String ruleId;
  final String languageCode;
  final String dataBasis;
  final DateTime timestampUtc;
  final PlanFeedbackAction action;
  final String? chosenAlternative;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'suggestionId': suggestionId,
      'ruleId': ruleId,
      'languageCode': languageCode.trim().toLowerCase(),
      'dataBasis': dataBasis,
      'timestampUtc': timestampUtc.toUtc().toIso8601String(),
      'action': action.name,
      if (chosenAlternative != null && chosenAlternative!.trim().isNotEmpty)
        'chosenAlternative': chosenAlternative!.trim(),
    };
  }

  factory PlanFeedbackEvent.fromMap(Map<String, dynamic> map) {
    final rawAction = (map['action'] as String? ?? 'accepted').trim();
    final action = PlanFeedbackAction.values.firstWhere(
      (a) => a.name == rawAction,
      orElse: () => PlanFeedbackAction.accepted,
    );
    final rawTs = map['timestampUtc'] as String?;
    final parsedTs =
        rawTs != null ? DateTime.tryParse(rawTs)?.toUtc() : null;

    return PlanFeedbackEvent(
      suggestionId: map['suggestionId'] as String? ?? '',
      ruleId: map['ruleId'] as String? ?? '',
      languageCode:
          (map['languageCode'] as String? ?? 'ja').trim().toLowerCase(),
      dataBasis: map['dataBasis'] as String? ?? '',
      timestampUtc: parsedTs ?? DateTime.now().toUtc(),
      action: action,
      chosenAlternative: map['chosenAlternative'] as String?,
    );
  }
}

/// Pojedyncze zadanie pozasystemowe (poza aplikacją) w ramach etapu planu.
class RoadmapChecklistItem {
  const RoadmapChecklistItem({
    required this.id,
    required this.label,
  });

  final String id;
  final String label;
}

/// Wyliczony status pojedynczej twardej bramki przejścia opartej o dane z aplikacji.
class RoadmapGateEvaluation {
  const RoadmapGateEvaluation({
    required this.label,
    required this.currentDisplay,
    required this.targetDisplay,
    required this.isMet,
  });

  final String label;
  final String currentDisplay;
  final String targetDisplay;
  final bool isMet;
}

/// Statyczna definicja pojedynczego etapu w 12-etapowym rozciągalnym planie 90 dni.
class RoadmapStageDefinition {
  const RoadmapStageDefinition({
    required this.stageNumber,
    required this.monthNumber,
    required this.title,
    required this.focusSummary,
    required this.checklist,
    required this.minCustomIslands,
    required this.minShadowingFiveStarRatio,
    required this.minRecallFiveStarRatio,
    required this.minCumulativeReps,
  });

  final int stageNumber;
  final int monthNumber;
  final String title;
  final String focusSummary;
  final List<RoadmapChecklistItem> checklist;
  final int minCustomIslands;
  final double minShadowingFiveStarRatio;
  final double minRecallFiveStarRatio;
  final int minCumulativeReps;

  /// Wylicza twarde bramki przejścia dla aktywnego języka na podstawie lokalnych danych.
  List<RoadmapGateEvaluation> evaluateGates({
    required List<SentenceCollection> languageCollections,
  }) {
    final customIslandsCount =
        languageCollections.where((c) => c.isCustomIsland).length;
    var totalSentences = 0;
    var shadowingFive = 0;
    var recallFive = 0;
    var totalReps = 0;

    for (final col in languageCollections) {
      for (final s in col.sentences) {
        totalSentences++;
        if (s.comprehensionScore >= 5) shadowingFive++;
        if (s.speakingScore >= 5) recallFive++;
        totalReps += s.totalReps;
      }
    }

    final shadowingRatio =
        totalSentences == 0 ? 0.0 : shadowingFive / totalSentences;
    final recallRatio = totalSentences == 0 ? 0.0 : recallFive / totalSentences;

    final gates = <RoadmapGateEvaluation>[];
    if (minCustomIslands > 0) {
      gates.add(
        RoadmapGateEvaluation(
          label: 'Własne Wyspy Językowe',
          currentDisplay: '$customIslandsCount',
          targetDisplay: '$minCustomIslands',
          isMet: customIslandsCount >= minCustomIslands,
        ),
      );
    }
    if (minCumulativeReps > 0) {
      gates.add(
        RoadmapGateEvaluation(
          label: 'Skumulowane powtórzenia (REPS)',
          currentDisplay: '$totalReps',
          targetDisplay: '$minCumulativeReps',
          isMet: totalReps >= minCumulativeReps,
        ),
      );
    }
    if (minShadowingFiveStarRatio > 0) {
      gates.add(
        RoadmapGateEvaluation(
          label: 'Shadowing 5★',
          currentDisplay: '${(shadowingRatio * 100).round()}%',
          targetDisplay: '${(minShadowingFiveStarRatio * 100).round()}%',
          isMet: shadowingRatio >= minShadowingFiveStarRatio,
        ),
      );
    }
    if (minRecallFiveStarRatio > 0) {
      gates.add(
        RoadmapGateEvaluation(
          label: 'Active Recall 5★',
          currentDisplay: '${(recallRatio * 100).round()}%',
          targetDisplay: '${(minRecallFiveStarRatio * 100).round()}%',
          isMet: recallRatio >= minRecallFiveStarRatio,
        ),
      );
    }
    return gates;
  }

  /// 12 etapów metodycznych (Miesiąc 1: 1–4, Miesiąc 2: 5–8, Miesiąc 3: 9–12).
  static const List<RoadmapStageDefinition> allStages = [
    // Miesiąc 1: Fundamenty, Wyspy, Audyt Akcentu i pierwsza rozmowa
    RoadmapStageDefinition(
      stageNumber: 1,
      monthNumber: 1,
      title: 'Etap 1 · Fundamenty i protokół dnia',
      focusSummary:
          'Ustawienie stałych okien dnia, pierwsze osłuchanie bazy (0.9x) i nawyk porannego Zombi-Shadowingu.',
      checklist: [
        RoadmapChecklistItem(
          id: 's1_schedule',
          label: 'Dopasuj 4 filary godzin w codziennym protokole',
        ),
        RoadmapChecklistItem(
          id: 's1_first_island',
          label: 'Przygotuj pierwszą Wyspę Językową (15–20 zdań o sobie)',
        ),
      ],
      minCustomIslands: 1,
      minShadowingFiveStarRatio: 0.25,
      minRecallFiveStarRatio: 0.0,
      minCumulativeReps: 100,
    ),
    RoadmapStageDefinition(
      stageNumber: 2,
      monthNumber: 1,
      title: 'Etap 2 · Budowa 2–3 Wysp Językowych',
      focusSummary:
          'Rozbudowa tematów codziennych i pierwsze sesje Active Recall z pomiarem czasu reakcji (ARTS).',
      checklist: [
        RoadmapChecklistItem(
          id: 's2_record_5min',
          label: 'Nagraj 5-minutowy monolog ze swojej Wyspy Językowej',
        ),
        RoadmapChecklistItem(
          id: 's2_microtest',
          label: 'Wykonaj mikrotest 5+5 min (5 min odsłuch + 5 min mówienie)',
        ),
      ],
      minCustomIslands: 2,
      minShadowingFiveStarRatio: 0.40,
      minRecallFiveStarRatio: 0.15,
      minCumulativeReps: 250,
    ),
    RoadmapStageDefinition(
      stageNumber: 3,
      monthNumber: 1,
      title: 'Etap 3 · Audyt Akcentu i Idole',
      focusSummary:
          'Kalibracja rytmu i intonacji z wybranym Idolem w Accent Lab oraz czyszczenie słabych punktów <4★.',
      checklist: [
        RoadmapChecklistItem(
          id: 's3_accent_audit',
          label: 'Przeprowadź Audyt Akcentu (porównanie A/B z native speakerem)',
        ),
        RoadmapChecklistItem(
          id: 's3_jaw_calibration',
          label: 'Zrób jedną sesję 0.9x z wyraźną, głośną artykulacją',
        ),
      ],
      minCustomIslands: 2,
      minShadowingFiveStarRatio: 0.55,
      minRecallFiveStarRatio: 0.25,
      minCumulativeReps: 450,
    ),
    RoadmapStageDefinition(
      stageNumber: 4,
      monthNumber: 1,
      title: 'Etap 4 · Pierwsza prawdziwa rozmowa',
      focusSummary:
          'Przeniesienie opanowanych wysp do 10–15 min rozmowy na żywo lub z partnerem językowym.',
      checklist: [
        RoadmapChecklistItem(
          id: 's4_first_talk',
          label: 'Odbądź pierwszą 10–15 min rozmowę na bazie swoich Wysp',
        ),
        RoadmapChecklistItem(
          id: 's4_capture_gaps',
          label: 'Spisz 5–10 brakujących zwrotów z rozmowy do nowej wyspy',
        ),
      ],
      minCustomIslands: 3,
      minShadowingFiveStarRatio: 0.65,
      minRecallFiveStarRatio: 0.35,
      minCumulativeReps: 700,
    ),
    // Miesiąc 2: Pętla głosówek AI i Pre-Input Comprehension
    RoadmapStageDefinition(
      stageNumber: 5,
      monthNumber: 2,
      title: 'Etap 5 · Start pętli głosówek do AI',
      focusSummary:
          'Codzienne 2–3 min wiadomości głosowe na tematy z wysp + wyciąganie naturalnych korekt.',
      checklist: [
        RoadmapChecklistItem(
          id: 's5_voice_loop',
          label: 'Wyślij pierwszą serię 3 głosówek do AI i zapisz poprawki',
        ),
        RoadmapChecklistItem(
          id: 's5_audit_5star',
          label: 'Wykonaj Szybki Audyt 5★ na najstarszej wyspie',
        ),
      ],
      minCustomIslands: 4,
      minShadowingFiveStarRatio: 0.70,
      minRecallFiveStarRatio: 0.45,
      minCumulativeReps: 1000,
    ),
    RoadmapStageDefinition(
      stageNumber: 6,
      monthNumber: 2,
      title: 'Etap 6 · Pre-Input Comprehension',
      focusSummary:
          'Słuchanie naturalnych materiałów z wcześniejszym osłuchaniem kluczowych struktur w aplikacji.',
      checklist: [
        RoadmapChecklistItem(
          id: 's6_pre_input',
          label: 'Przesłuchaj 15 min materiału native po rundzie Pre-Input',
        ),
        RoadmapChecklistItem(
          id: 's6_extract_island',
          label: 'Dodaj 10 naturalnych zdań z podcastu/wideo do kolekcji',
        ),
      ],
      minCustomIslands: 5,
      minShadowingFiveStarRatio: 0.75,
      minRecallFiveStarRatio: 0.50,
      minCumulativeReps: 1400,
    ),
    RoadmapStageDefinition(
      stageNumber: 7,
      monthNumber: 2,
      title: 'Etap 7 · Gęstsze łączenie wysp',
      focusSummary:
          'Płynne przeskakiwanie między tematami w Active Recall (sesje przekrojowe FSRS).',
      checklist: [
        RoadmapChecklistItem(
          id: 's7_cross_talk',
          label: 'Nagraj 5-min opowieść łączącą 2 różne Wyspy Językowe',
        ),
        RoadmapChecklistItem(
          id: 's7_live_chat',
          label: 'Przeprowadź 15-min rozmowę bez notatek',
        ),
      ],
      minCustomIslands: 6,
      minShadowingFiveStarRatio: 0.78,
      minRecallFiveStarRatio: 0.58,
      minCumulativeReps: 1850,
    ),
    RoadmapStageDefinition(
      stageNumber: 8,
      monthNumber: 2,
      title: 'Etap 8 · Podsumowanie Miesiąca 2',
      focusSummary:
          'Konsolidacja całej bazy i redukcja długich czasów reakcji RT powyżej progu.',
      checklist: [
        RoadmapChecklistItem(
          id: 's8_midterm_recording',
          label: 'Porównaj swoje nowe nagranie 5-min z nagraniem z Etapu 2',
        ),
        RoadmapChecklistItem(
          id: 's8_clean_weak',
          label: 'Oczyść zaległe zdania <4★ w 2 sesjach konsolidacyjnych',
        ),
      ],
      minCustomIslands: 6,
      minShadowingFiveStarRatio: 0.80,
      minRecallFiveStarRatio: 0.65,
      minCumulativeReps: 2300,
    ),
    // Miesiąc 3: Tempo 1.05x–1.1x, Think 1.5s–2.0s, freestyle speaking i szlif detali
    RoadmapStageDefinition(
      stageNumber: 9,
      monthNumber: 3,
      title: 'Etap 9 · Przyspieszenie tempa (1.05x)',
      focusSummary:
          'Trening Shadowingu w tempie 1.05x i skrócenie okna odpowiedzi w Recall do 2.0s.',
      checklist: [
        RoadmapChecklistItem(
          id: 's9_speed_shadowing',
          label: 'Wykonaj 3 sesje Shadowingu znanej bazy przy prędkości 1.05x',
        ),
        RoadmapChecklistItem(
          id: 's9_think_2s',
          label: 'Przetestuj Active Recall z Think Time 2.0s',
        ),
      ],
      minCustomIslands: 7,
      minShadowingFiveStarRatio: 0.82,
      minRecallFiveStarRatio: 0.70,
      minCumulativeReps: 2800,
    ),
    RoadmapStageDefinition(
      stageNumber: 10,
      monthNumber: 3,
      title: 'Etap 10 · Automatyzm 1.1x i Think 1.5s',
      focusSummary:
          'Redukcja wahań przy mówieniu i utrzymywanie wysokiego R w silniku FSRS.',
      checklist: [
        RoadmapChecklistItem(
          id: 's10_speed_110',
          label: 'Przejdź jedną znaną wyspę w tempie 1.1x bez zacięć',
        ),
        RoadmapChecklistItem(
          id: 's10_freestyle_5min',
          label: 'Zrób 5-min sesję freestyle speaking na losowy temat',
        ),
      ],
      minCustomIslands: 8,
      minShadowingFiveStarRatio: 0.85,
      minRecallFiveStarRatio: 0.75,
      minCumulativeReps: 3400,
    ),
    RoadmapStageDefinition(
      stageNumber: 11,
      monthNumber: 3,
      title: 'Etap 11 · Freestyle Speaking i niuanse',
      focusSummary:
          'Swobodne rozmowy poza scenariuszem wysp oraz wyłapywanie drobnych nawyków akcentowych.',
      checklist: [
        RoadmapChecklistItem(
          id: 's11_unscripted_talk',
          label: 'Przeprowadź 20-min rozmowę na nieprzygotowany temat',
        ),
        RoadmapChecklistItem(
          id: 's11_accent_polish',
          label: 'Wykonaj drugi Audyt Akcentu (szlif 3 najczęstszych błędów)',
        ),
      ],
      minCustomIslands: 9,
      minShadowingFiveStarRatio: 0.88,
      minRecallFiveStarRatio: 0.80,
      minCumulativeReps: 4000,
    ),
    RoadmapStageDefinition(
      stageNumber: 12,
      monthNumber: 3,
      title: 'Etap 12 · Szlif detali i pełna autonomia',
      focusSummary:
          'Utrwalenie długoterminowej retencji FSRS, pełny audyt 5★ i przejście na tryb utrzymaniowy.',
      checklist: [
        RoadmapChecklistItem(
          id: 's12_final_recording',
          label: 'Nagraj finałowy 10-min monolog/rozmowę podsumowującą 90 dni',
        ),
        RoadmapChecklistItem(
          id: 's12_next_horizon',
          label: 'Wybierz kolejne 3 tematy zaawansowane na następny kwartał',
        ),
      ],
      minCustomIslands: 10,
      minShadowingFiveStarRatio: 0.90,
      minRecallFiveStarRatio: 0.85,
      minCumulativeReps: 4800,
    ),
  ];

  static RoadmapStageDefinition forStage(int stageNumber) {
    final clamped = stageNumber.clamp(1, allStages.length);
    return allStages[clamped - 1];
  }
}

/// Persystowany stan 12-etapowego rozciągalnego planu dla pojedynczego języka.
class LanguageRoadmapState {
  const LanguageRoadmapState({
    required this.languageCode,
    this.currentStage = 1,
    required this.stageStartedAtUtc,
    this.activeDates = const [],
    this.completedChecklistItemIds = const {},
  });

  final String languageCode;
  final int currentStage;
  final DateTime stageStartedAtUtc;

  /// Unikalne daty lokalne z aktywnością w tym języku (`YYYY-MM-DD`), posortowane.
  final List<String> activeDates;
  final Set<String> completedChecklistItemIds;

  static const int targetActiveDays = 90;

  factory LanguageRoadmapState.initial(String languageCode, {DateTime? nowUtc}) {
    return LanguageRoadmapState(
      languageCode: languageCode.trim().toLowerCase(),
      currentStage: 1,
      stageStartedAtUtc: (nowUtc ?? DateTime.now().toUtc()).toUtc(),
      activeDates: const [],
      completedChecklistItemIds: const {},
    );
  }

  RoadmapStageDefinition get stageDefinition =>
      RoadmapStageDefinition.forStage(currentStage);

  bool get canAdvanceStage => currentStage < RoadmapStageDefinition.allStages.length;

  /// Zwraca najbliższe nieodhaczone zadanie pozasystemowe dla bieżącego etapu.
  RoadmapChecklistItem? get nextPendingChecklistItem {
    for (final item in stageDefinition.checklist) {
      if (!completedChecklistItemIds.contains(item.id)) {
        return item;
      }
    }
    return null;
  }

  /// Liczba aktywnych dni w ostatnich 14 dniach kalendarzowych względem [nowLocal].
  int activeDaysInLast14Days(DateTime nowLocal) {
    final today = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final windowStart = today.subtract(const Duration(days: 13));
    var count = 0;
    for (final dateStr in activeDates) {
      final parsed = _parseLocalDateKey(dateStr);
      if (parsed == null) continue;
      if (!parsed.isBefore(windowStart) && !parsed.isAfter(today)) {
        count++;
      }
    }
    return count;
  }

  /// Dynamiczne szacowane ETA (w dniach kalendarzowych do ukończenia 90 aktywnych dni)
  /// na podstawie tempa z ostatnich 14 dni. Zwraca `null` przy 0 aktywnych dni
  /// (bezpieczny fallback: „zbieranie tempa”).
  int? estimatedCalendarDaysRemaining(DateTime nowLocal) {
    final remainingActive = targetActiveDays - activeDates.length;
    if (remainingActive <= 0) return 0;

    final recent14 = activeDaysInLast14Days(nowLocal);
    if (recent14 <= 0) return null;

    final dailyRate = recent14 / 14.0;
    return (remainingActive / dailyRate).ceil();
  }

  /// Neutralna, pozbawiona presji etykieta postępu (SDT).
  String formatProgressLine(DateTime nowLocal) {
    final eta = estimatedCalendarDaysRemaining(nowLocal);
    final etaPart = eta == null
        ? 'Prognoza: zbieranie tempa'
        : (eta == 0 ? 'Cel 90 dni osiągnięty' : 'Prognoza: ~$eta dni');
    return 'Etap $currentStage/12 · Dni aktywne: ${activeDates.length}/$targetActiveDays · $etaPart';
  }

  LanguageRoadmapState copyWith({
    String? languageCode,
    int? currentStage,
    DateTime? stageStartedAtUtc,
    List<String>? activeDates,
    Set<String>? completedChecklistItemIds,
  }) {
    return LanguageRoadmapState(
      languageCode: languageCode ?? this.languageCode,
      currentStage: (currentStage ?? this.currentStage).clamp(1, 12),
      stageStartedAtUtc: stageStartedAtUtc ?? this.stageStartedAtUtc,
      activeDates: activeDates ?? this.activeDates,
      completedChecklistItemIds:
          completedChecklistItemIds ?? this.completedChecklistItemIds,
    );
  }

  Map<String, dynamic> toMap() {
    final sortedDates = List<String>.from(activeDates)..sort();
    final sortedChecklist = completedChecklistItemIds.toList()..sort();
    return <String, dynamic>{
      'languageCode': languageCode.trim().toLowerCase(),
      'currentStage': currentStage.clamp(1, 12),
      'stageStartedAtUtc': stageStartedAtUtc.toUtc().toIso8601String(),
      'activeDates': sortedDates,
      'completedChecklistItemIds': sortedChecklist,
    };
  }

  factory LanguageRoadmapState.fromMap(Map<String, dynamic> map) {
    final rawDates = map['activeDates'];
    final dates = rawDates is List
        ? rawDates
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
        : <String>[];
    dates.sort();

    final rawChecklist = map['completedChecklistItemIds'];
    final checklist = rawChecklist is List
        ? rawChecklist
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toSet()
        : <String>{};

    final rawStart = map['stageStartedAtUtc'] as String?;
    final parsedStart =
        rawStart != null ? DateTime.tryParse(rawStart)?.toUtc() : null;

    return LanguageRoadmapState(
      languageCode:
          (map['languageCode'] as String? ?? 'ja').trim().toLowerCase(),
      currentStage: ((map['currentStage'] as num?)?.toInt() ?? 1).clamp(1, 12),
      stageStartedAtUtc: parsedStart ?? DateTime.now().toUtc(),
      activeDates: dates,
      completedChecklistItemIds: checklist,
    );
  }

  static String formatLocalDateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime? _parseLocalDateKey(String key) {
    final parts = key.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d);
  }
}
