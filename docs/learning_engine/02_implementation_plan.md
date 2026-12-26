# Plan techniczny wdrożenia: Adaptacyjny Silnik Nauki (FSRS + ARTS + DailyPlanEngine + HVPT)

Dokument opisuje architekturę 3-etapowego wdrożenia Adaptacyjnego Silnika Nauki na gałęzi **`feat/learning-engine`** (`v2.3.0+10`).

### Status etapów
- **Krok A — Cichy silnik pamięci i automatyzmu (FSRS-6 + ARTS + Delayed-JOL):** **ZREALIZOWANY** (szczegóły i macierz powiązań w `docs/learning_engine/03_step_a_memory_engine_report.md`).
- **Krok B — `DailyPlanEngine`, rozciągalny plan 12 etapów (90 dni) i Karta „Na teraz”:** **ZREALIZOWANY** (szczegóły i macierz powiązań w `docs/learning_engine/04_step_b_daily_plan_report.md`).
- **Krok C — HVPT (Rotacja głosów TTS) + AI Coach v2 (opcjonalna korekta jutra):** **ZREALIZOWANY** (szczegóły i macierz powiązań w `docs/learning_engine/05_step_c_hvpt_and_coach_report.md`).

---

## 1. Zgodność z ograniczeniami projektu i CI/CD

| Ograniczenie | Weryfikacja i strategia |
|---|---|
| **Zakaz `ios/Podfile` / `project.pbxproj` / `Release.xcconfig`** | Jedyną nową zależnością w `pubspec.yaml` jest czystodartowy `fsrs: ^2.0.1` (zależność wyłącznie od `meta`, zero FFI/natywnych wtyczek). Katalog `ios/` pozostaje w 100% nietknięty. |
| **Offline-First & Zero tokenów domyślnie** | FSRS-6 (`defaultParameters`), ARTS (`Stopwatch` + `Enforced Delay`), `DailyPlanEngine`, `RoadmapState` i `PlanFeedback` działają w 100% lokalnie w Darcie. AI Coach pozostaje wyłączony domyślnie i wywoływany wyłącznie ręcznie. |
| **Izolacja per język (`activeLang`)** | Wszystkie nowe repozytoria (`fsrs_state.json`, `roadmap_state.json`, `plan_feedback.json`, `daily_plan_override.json`) przechowują jawne `languageCode` i są filtrowane względem `defaultTargetLanguageProvider`. |
| **Atomowy zapis JSON + brak Gist Sync** | Wszystkie nowe pliki trafiają do `{Documents}/logs/` z kolejkowanym zapisem atomowym `.tmp` → `.bak` → `rename`. Żaden z tych plików nie jest podłączony do `RemoteDatabaseRepository`. |
| **Estetyka terminala / SDT** | Zero serii (streaks), punktów XP, odznak, konfetti i czerwonych zaległości. Każda rekomendacja pokazuje surową linię `Podstawa: ...` oraz 1-klikowe `Uruchom / Zmień / Pomiń`. |

---

## 2. Zatwierdzone decyzje architektoniczne i zabezpieczenia

Rozstrzygnięcia przyjęte przed implementacją Kroku A:
1. **Zapis `delta == 0` w Recall i degradacja ARTS:** w `rating_history.json` zapisywana jest każda jawna ocena w trybie Active Recall (`1..5★`, w tym `5★ → 5★` / `4★ → 4★` z `delta == 0`, `revealLatencyMs`, `wasRtDegraded`, `fsrsEffectiveRating`). Gwiazdka użytkownika pozostaje `5★`, degradacja dotyczy FSRS i jest oznaczona w historii fiszki jako `RT → Good`. Statystyki awansów (`promotedToFiveCount`) sprawdzają `previousStars < 5 && newStars == 5`, dzięki czemu `5★ → 5★` nie zawyża licznika awansów.
2. **Uruchomienie czystej migracji:** jednorazowy dialog potwierdzający przy starcie aplikacji (gdy `learningEngineMigrationVersion < 1` i istnieją kolekcje z niezerowymi ocenami; akcje „Wyzeruj oceny i uruchom FSRS” / „Później”). Przy braku istniejących ocen wersja migracji jest podbijana automatycznie bez dialogu. Dodatkowo dostępny jest ręczny przycisk resetu w `SettingsScreen`.
3. **Pre-migracyjne regresje:** w `logs/fsrs_state.json` zapisywany jest znacznik `migratedAtUtc`, po którym `DailyPlanEngine` w Kroku B będzie filtrować zdarzenia (`timestamp >= migratedAtUtc`), aby stare regresje sprzed resetu nie wywoływały fałszywego Trybu Konsolidacji.
4. **Domyślna wartość `enableDailyPlan`:** `false` (spójnie z `enableAiCoach` — włączane ręcznie w Ustawieniach).

4 dodatkowe zabezpieczenia techniczne wdrożone w Kroku A:
1. **Korekta pomyłkowego kliknięcia gwiazdki na tej samej karcie:** `PracticeSessionNotifier` przechowuje migawkę `_PresentationRatingSnapshot` sprzed pierwszej oceny bieżącej prezentacji karty (oraz pierwotny `revealLatencyMs`). Ponowna ocena *przed* przejściem do kolejnego zdania przelicza `scheduler.reviewCard` od migawki, cofa ewentualną wstawkę `Enforced Delay` i zastępuje zdarzenie w historii (`replaceOrRecordEvent`).
2. **Limit powrotów `Enforced Delay`:** `reinforcementCountBySentenceId` w jednej sesji `FocusMode` jest ograniczone do maksymalnie `2` ponownych wstawień per zdanie (`maxEnforcedDelayReinforcements = 2`).
3. **Bezpieczny `cardId` (FNV-1a):** wymuszony dodatni, niezerowy 31-bitowy `int` (`hash & 0x7FFFFFFF`, `0 -> 1`) z deterministycznym rozstrzyganiem kolizji w `FsrsStateRepository`.
4. **Weryfikacja synchronizacji współdzielonych list (`RemoteDatabaseRepository`):** synchronizacja nie nadpisuje wyzerowanych lokalnie ocen starymi gwiazdkami z Gista i nie wypycha osobistych ocen/REPS na współdzieloną listę.

---

## 3. Architektura plików (3 etapy)

### KROK A — Cichy silnik pamięci i automatyzmu (ZREALIZOWANY)

**Nowe pliki (`lib/`):**
- `lib/core/config/learning_engine_config.dart`
- `lib/core/models/fsrs_card_record.dart`
- `lib/data/repositories/fsrs_state_repository.dart`
- `lib/core/services/learning_engine/fsrs_review_service.dart`
- `lib/core/services/learning_engine/learning_engine_migration_service.dart`

**Modyfikowane pliki (`lib/` i konfiguracja):**
- `pubspec.yaml`, `pubspec.lock` (`fsrs: ^2.0.1`)
- `lib/core/models/app_settings.dart`
- `lib/features/settings/providers/app_settings_controller.dart`
- `lib/core/models/session_telemetry.dart`
- `lib/data/repositories/collection_repository.dart`
- `lib/data/repositories/rating_history_repository.dart`
- `lib/data/repositories/remote_database_repository.dart`
- `lib/core/providers/app_providers.dart`
- `lib/features/practice/providers/practice_session_state.dart`
- `lib/features/practice/providers/practice_session_notifier.dart`
- `lib/features/practice/presentation/screens/focus_mode_screen.dart`
- `lib/features/practice/presentation/practice_session_screen.dart`
- `lib/features/practice/presentation/widgets/landscape_exercise_view.dart`
- `lib/features/practice/presentation/widgets/sentence_history_sheet.dart`
- `lib/features/main/presentation/main_navigation_screen.dart`
- `lib/features/settings/presentation/screens/settings_screen.dart`

**Nowe testy (`test/`):**
- `test/fsrs_review_service_test.dart`
- `test/fsrs_state_repository_test.dart`
- `test/arts_rt_and_enforced_delay_test.dart`
- `test/learning_engine_migration_test.dart`

---

### KROK B — `DailyPlanEngine`, Plan 12 etapów (90 dni) i Karta „Na teraz” (ZAPLANOWANY)

**Nowe pliki (`lib/`):**
- `lib/core/models/daily_plan_models.dart` (`DailyRecommendation`, `DailyPlanResult`, `PlanFeedbackEvent`, `RoadmapStageDefinition`, `LanguageRoadmapState`)
- `lib/data/repositories/plan_feedback_repository.dart` (`{Documents}/logs/plan_feedback.json`)
- `lib/data/repositories/roadmap_state_repository.dart` (`{Documents}/logs/roadmap_state.json`)
- `lib/core/services/daily_plan/daily_plan_context.dart`
- `lib/core/services/daily_plan/daily_plan_rule.dart`
- `lib/core/services/daily_plan/rules/`:
  - `cold_start_rule.dart`
  - `return_after_gap_rule.dart` (`returnAfterGapDays >= 3`)
  - `morning_sleep_consolidation_rule.dart` (zakaz Active Recall rano + okno Mazzy `6–18 h`, fallback `72 h` / najniższe `R`)
  - `consolidation_mode_rule.dart` (`energyLevel <= 2` lub `>= 3` regresje `isMasteryLoss` po `migratedAtUtc`)
  - `unrated_backlog_rule.dart` (`totalReps >= 15` przy `0★/0★`)
  - `active_recall_priority_rule.dart` (paczka maks. `10` zdań wg *Production Effect*: `isMasteryLoss` → due FSRS wg najniższego `R` → oporne `<4★` → nowe na wolne miejsca)
  - `five_star_audit_rule.dart` (`5★` bez kontaktu `>= 7` dni)
  - `jaw_fatigue_advisory.dart` (surowa notatka po 3 kolejnych sesjach z wypełnioną samooceną i `jawFatigue == false`)
- `lib/core/services/daily_plan/daily_plan_engine.dart`
- `lib/core/services/daily_plan/daily_plan_launcher.dart` (współdzielony resolver z `AiCoachController.resolveLaunchTarget`)
- `lib/features/daily_plan/providers/daily_plan_controller.dart`
- `lib/features/daily_plan/presentation/widgets/now_recommendation_card.dart`
- `lib/features/info/presentation/widgets/roadmap_stages_section.dart`

**Modyfikowane pliki (`lib/`):**
- `lib/core/models/daily_schedule_slot.dart` (`endMinutesFromTimeWindow`, klasyfikacja slotu)
- `lib/features/collections/presentation/collections_screen.dart` (osadzenie `NowRecommendationCard` przy `enableDailyPlan == true`)
- `lib/features/info/presentation/screens/study_plans_screen.dart` (`RoadmapStagesSection`)
- `lib/features/practice/presentation/practice_session_screen.dart` (`SessionSelfAssessmentSheet` również dla `enableDailyPlan == true`)
- `lib/features/settings/presentation/screens/settings_screen.dart` i `lib/features/settings/providers/app_settings_controller.dart` (przełącznik `enableDailyPlan`)

**Planowane testy (`test/`):**
- `test/daily_plan_engine_rules_test.dart`
- `test/roadmap_state_and_eta_test.dart`
- `test/plan_feedback_repository_test.dart`

---

### KROK C — HVPT (Rotacja głosów TTS) + AI Coach v2 (opcjonalna korekta jutra) (ZREALIZOWANY)

**Nowe pliki (`lib/`):**
- `lib/core/models/hvpt_voice_config.dart`
- `lib/core/models/daily_plan_override.dart`
- `lib/data/repositories/daily_plan_override_repository.dart` (`{Documents}/logs/daily_plan_override.json`)

**Modyfikowane pliki (`lib/`):**
- `lib/core/models/app_language.dart` (2–4 głosy Edge Neural per język)
- `lib/core/models/app_settings.dart` i `lib/features/settings/providers/app_settings_controller.dart` (`hvptConfigByLanguage`)
- `lib/core/services/azure_tts_service.dart` (`resolveCachedTargetAudioIfExists`, `ensureHvptTargetAudio`, rotacja bez nadpisywania `targetAudioPath` i z bezpiecznikiem kosztów BYOK)
- `lib/features/practice/providers/practice_session_notifier.dart` (rotacja wyłącznie w trybie osłuchu/Shadowingu, nigdy dla `isNativeAudio` ani w `Accent Lab`)
- `lib/core/services/ai_coach/ai_coach_context_builder.dart` i `lib/features/ai_coach/providers/ai_coach_controller.dart` (`fsrsSummary`, `planFeedbackSummary`, `roadmapProgress`, `tomorrowNote`, obsługa i walidacja `dailyPlanOverride`)
- `lib/features/ai_coach/presentation/screens/ai_coach_screen.dart` (pole notatki na jutro + baner aktywnego nadpisania z akcją `Usuń nadpisanie`)
- `lib/features/settings/presentation/screens/settings_screen.dart` (sekcja „HVPT — Rotacja głosów (Percepcja)”)

**Wdrożone testy (`test/`):**
- `test/hvpt_voice_rotation_test.dart`
- `test/ai_coach_v2_context_and_override_test.dart`

---

## 4. Schematy plików JSON (`{Documents}/logs/` i `{Documents}/settings/`)

### 4.1 `{Documents}/logs/fsrs_state.json` (Krok A — wdrożony)
```json
{
  "version": 1,
  "migratedAtUtc": "2026-12-26T16:00:00.000Z",
  "cards": {
    "ru_basics::s_01": {
      "collectionId": "ru_basics",
      "sentenceId": "s_01",
      "languageCode": "ru",
      "cardId": 1849201442,
      "lastRecallAtUtc": "2026-12-26T15:42:10.000Z",
      "lastRevealLatencyMs": 1820,
      "rtDegradedCount": 0,
      "fsrsCard": {
        "cardId": 1849201442,
        "state": 2,
        "step": null,
        "stability": 4.21,
        "difficulty": 5.12,
        "due": "2026-12-30T15:42:10.000Z",
        "lastReview": "2026-12-26T15:42:10.000Z"
      }
    }
  }
}
```

### 4.2 `{Documents}/logs/plan_feedback.json` (Krok B)
```json
{
  "version": 1,
  "events": [
    {
      "suggestionId": "sug_1766764800000",
      "ruleId": "morning_sleep_consolidation",
      "languageCode": "ru",
      "dataBasis": "6 zdań <4★ z wczorajszego wieczoru (okno 13 h)",
      "timestampUtc": "2026-12-26T07:12:00.000Z",
      "action": "accepted",
      "chosenAlternative": null
    }
  ]
}
```

### 4.3 `{Documents}/logs/roadmap_state.json` (Krok B)
```json
{
  "version": 1,
  "byLanguage": {
    "ru": {
      "languageCode": "ru",
      "currentStage": 1,
      "stageStartedAtUtc": "2026-12-26T07:00:00.000Z",
      "activeDates": ["2026-12-26"],
      "completedChecklistItemIds": ["s1_setup_schedule"]
    }
  }
}
```

### 4.4 `{Documents}/logs/daily_plan_override.json` (Krok C)
```json
{
  "version": 1,
  "byLanguage": {
    "ru": {
      "targetDateKey": "2026-12-27",
      "createdAtUtc": "2026-12-26T21:30:00.000Z",
      "note": "Jutro 3h pociągu, mało czasu wieczorem",
      "recommendation": {}
    }
  }
}
```

---

## 5. Definition of Done (DoD)

### DoD — Krok A (ZREALIZOWANY)
- [x] `pubspec.yaml` zawiera wyłącznie `fsrs: ^2.0.1` jako nową zależność; zero zmian w `ios/`.
- [x] Jednorazowy dialog migracji (i cichy bump przy braku ocen) + ręczny przycisk w Ustawieniach; zachowane `totalReps`, audio, notatki, emoji i `user_metrics.json`; ustawione `learningEngineMigrationVersion = 1` oraz `migratedAtUtc`.
- [x] Ocena w Shadowingu nie modyfikuje `fsrs_state.json`; ocena w Active Recall zawsze aktualizuje FSRS (UTC) i zapisuje `revealLatencyMs` (w tym `delta == 0` bez zawyżania `promotedToFiveCount`).
- [x] Degradacja ARTS (`5★` + `revealLatencyMs > threshold(wordCount)` i `<= 30s`) przekazuje `Rating.good` do FSRS; auto-reveal w pętli oraz pauza w tle (`AppLifecycleState`) dają `revealLatencyMs = null`.
- [x] Korekta pomyłki na tej samej karcie przelicza FSRS od migawki i cofa `Enforced Delay`.
- [x] `Enforced Delay` w `FocusMode` po `1–2★` wstawia powrót karty za `min(3, remaining)` innych kart z limitem maks. `2` powrotów per zdanie bez duplikacji w pliku kolekcji.
- [x] `SentenceHistorySheet` dyskretnie wyświetla stan FSRS (`Stan`, `Retencja R`, `Następna powtórka`, `Ostatni RT`) oraz etykiety `RT: ... ms` i `RT → Good`.
- [x] Naprawiony zapis ścieżek audio (`ownerCollectionIdFor`) w sesjach przekrojowych.
- [x] `flutter analyze --no-fatal-infos` (0 błędów/ostrzeżeń) i `flutter test` (`204/204` testy przeszły).

### DoD — Krok B (ZREALIZOWANY)
- [x] Nowe elementy UI (`NowRecommendationCard`, sekcja 12 etapów) chronione flagą `enableDailyPlan` (domyślnie `false`).
- [x] `DailyPlanEngine` z testami wszystkich reguł, 3-warstwowej degradacji, zakazu Active Recall rano, okna Mazzy (`6–18 h`), filtrowania `timestamp >= migratedAtUtc` oraz izolacji per język.
- [x] Karta „Na teraz” (`Uruchom / Zmień / Pomiń`) i logowanie w `logs/plan_feedback.json`.
- [x] `StudyPlansScreen` z 12 etapami, neutralnym ETA z 14 dni, checklistą pozasystemową i ręcznym przejściem N+1.

### DoD — Krok C (ZREALIZOWANY)
- [x] Rotacja HVPT 2–4 głosów TTS dla trybu percepcji per język (bez nadpisywania `targetAudioPath`, z bezpiecznikiem kosztów BYOK i oddzielnie od `Accent Lab` / `isNativeAudio`).
- [x] `AiCoachContextBuilder` z `fsrsSummary`, `planFeedbackSummary`, `roadmapProgress`, `tomorrowNote` oraz walidowanym, automatycznie wygasającym `daily_plan_override.json`.
- [x] `flutter analyze --no-fatal-infos` (0 błędów/ostrzeżeń) i `flutter test` (`231/231` testów przeszło), zero zmian w `ios/` i `pubspec.yaml`.
