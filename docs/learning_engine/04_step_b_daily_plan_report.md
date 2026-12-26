# Raport z wdrożenia Kroku B: `DailyPlanEngine`, rozciągalny Plan 12 etapów (90 dni) i Karta „Na teraz”

- **Gałąź:** `feat/learning-engine`
- **Status:** **ZREALIZOWANY I ZWERYFIKOWANY**
- **Data:** 2026-12-26
- **Zakres:** Krok B (czystodartowy silnik reguł `DailyPlanEngine`, 3-warstwowa degradacja przy braku danych, konsolidacja snem Mazzy, rozciągalny plan 12 etapów z 14-dniowym ETA, karta „Na teraz” zgodna z SDT, atomowy log decyzji `logs/plan_feedback.json` oraz współdzielony `DailyPlanLauncher`).

---

## 1. Macierz powiązań (Traceability Matrix)

| Podstawa naukowa / źródło | Zasada / reguła | Pliki i klasy w `lib/` | Testy weryfikujące w `test/` |
|---|---|---|---|
| **Mazza et al. (2016)**, *Psychological Science*, DOI `10.1177/0956797616659930`; **Cepeda et al. (2006)**, *Psychological Bulletin* | Cykl „wieczór → sen → rano” (*saving during relearning*): twardy zakaz Active Recall w oknie porannym (`isMorningLock = true`, konfigurowalne okna `DailyScheduleSlot` z fallbackiem `06:00–12:00`); poranny Zombi-Shadowing zasysa wieczorne zdania `<4★` z okna `6–18 h` (fallback `72 h` / najniższe `R`) | `lib/core/models/daily_schedule_slot.dart` (`endMinutesFromTimeWindow`, `isMorningWindow`, `resolveActiveSlot`), `lib/core/services/daily_plan/rules/morning_sleep_consolidation_rule.dart` (`MorningSleepConsolidationRule`) | `test/daily_plan_engine_rules_test.dart` |
| **Settles & Meeder (2016)**, ACL 2016 (HLR — Duolingo) + *spacing effect* | Obsługa dłuższych przerw bez ściany zaległości: `ReturnAfterGapRule` po przerwie `>= 3` dni w aktywnym języku proponuje Sesję Rozruchową (`0` nowych zdań, znana baza sortowana po najniższym `R` i strefie `3–4★`) | `lib/core/services/daily_plan/rules/return_after_gap_rule.dart` (`ReturnAfterGapRule`), `lib/core/services/daily_plan/daily_plan_context.dart` (`daysSinceLastActivity`) | `test/daily_plan_engine_rules_test.dart` |
| **Nelson & Dunlosky (1991)**, *Psychological Science*; **Dunlosky & Nelson (1994)** (*Delayed-JOL Effect*) | Ochrona przed iluzją kompetencji: `FiveStarAuditRule` wyłapuje karty `5★` bez kontaktu przez `>= 7` dni i proponuje Szybki Audyt `5★` w trybie Active Recall (`Think 2.0s`, bez podglądu odpowiedzi) | `lib/core/services/daily_plan/rules/five_star_audit_rule.dart` (`FiveStarAuditRule`) | `test/daily_plan_engine_rules_test.dart` |
| **Icht, Mama & Algom (2014)**, *Frontiers in Psychology* (`PMC4128297`); **MacLeod et al. (2010)** (*Production Effect*) | Ograniczenie intensywnej paczki Active Recall do maks. `10` zdań (`weakLoopBatchLimit = 10`) dla zachowania wyrazistości (*distinctiveness*) bez narzucania tego limitu na poranny osłuchowy Zombi-Shadowing; priorytetyzacja `isMasteryLoss` → due FSRS wg najniższego `R` → oporne `<4★` → nowe `< 10` | `lib/core/services/daily_plan/rules/active_recall_priority_rule.dart` (`ActiveRecallPriorityRule`), `lib/core/config/learning_engine_config.dart` | `test/daily_plan_engine_rules_test.dart` |
| **Deci, Koestner & Ryan (1999)**, *Psychological Bulletin*; **Ryan & Deci (2000)**, *American Psychologist*; **Sailer & Homner (2020)**, *Educational Psychology Review* (SDT bez gamifikacji) | Wspieranie autonomii i kompetencji bez presji serii/XP/czerwonych zaległości: karta „Na teraz” z jawną stopką `Podstawa: ...`, 1-klikowymi akcjami `Uruchom / Zmień / Pomiń` (zwinięcie z możliwością `Pokaż`), ręcznym przejściem między 12 etapami oraz logowaniem decyzji w `logs/plan_feedback.json` | `lib/core/models/daily_plan_models.dart`, `lib/data/repositories/plan_feedback_repository.dart`, `lib/data/repositories/roadmap_state_repository.dart`, `lib/features/daily_plan/providers/daily_plan_controller.dart`, `lib/features/daily_plan/presentation/widgets/now_recommendation_card.dart`, `lib/features/info/presentation/widgets/roadmap_stages_section.dart` | `test/plan_feedback_repository_test.dart`, `test/roadmap_state_and_eta_test.dart`, `test/daily_plan_ui_feature_flag_test.dart` |
| Odporność na luki w danych i spójność architektoniczna | 3-warstwowa degradacja (`ColdStartRule`, `UnratedBacklogRule`, `ConsolidationModeRule`, `JawFatigueAdvisory`), filtrowanie regresji po `migratedAtUtc`, wspólny `DailyPlanLauncher` dla `DailyPlanController` i `AiCoachController`, pełne bramkowanie flagą `enableDailyPlan = false` | `lib/core/services/daily_plan/daily_plan_engine.dart`, `lib/core/services/daily_plan/daily_plan_launcher.dart`, `lib/core/services/daily_plan/rules/{cold_start,unrated_backlog,consolidation_mode}_rule.dart`, `lib/core/services/daily_plan/rules/jaw_fatigue_advisory.dart`, `lib/features/ai_coach/providers/ai_coach_controller.dart` | `test/daily_plan_engine_rules_test.dart`, `test/daily_plan_ui_feature_flag_test.dart` |

---

## 2. Jawny podział parametrów (z badań vs heurystyki startowe)

| Parametr / Mechanizm | Wartość | Klasyfikacja | Uzasadnienie i plan kalibracji |
|---|---|---|---|
| Zakaz Active Recall w oknie porannym + konsolidacja wieczór → rano | Stała zasada (`isMorningLock`) | **Z badań (Mazza et al., 2016)** | Przeplecenie sesji snem redukuje liczbę powtórek przy ponownym uczeniu się i wydłuża retencję. |
| Sortowanie należnych kart FSRS po najniższym `R` | Stała zasada | **Z badań / OSR (`srs-simulator`)** | Maksymalizuje prawdopodobieństwo uratowania kart najbliższych zapomnieniu. |
| Brak gamifikacji + akcje `Uruchom / Zmień / Pomiń` + jawna linia `Podstawa:` | Stała zasada UX | **Z badań (SDT: Ryan & Deci 2000; Deci et al. 1999)** | Informacyjny feedback wzmacnia motywację wewnętrzną; brak presji serii i czerwonych zaległości chroni autonomię. |
| `sleepConsolidationMinHours` / `MaxHours` | `6` / `18` h | **Heurystyka startowa (na bazie Mazza 12 h)** | Obejmuje realistyczne okno wieczór–rano (12–16 h) z zapasem dla różnych godzin snu. |
| `returnAfterGapDays` | `3` dni | **Heurystyka startowa** | Próg uruchomienia Sesji Rozruchowej (`0` nowych zdań). |
| `fiveStarAuditDays` | `7` dni | **Heurystyka startowa (*Delayed-JOL*)** | Minimalny odstęp dla odroczonego Audytu `5★`. |
| `unratedBacklogMinReps` | `15` powtórzeń | **Heurystyka startowa** | Próg wykrywania „niemych powtórzeń” bez gwiazdek (`0★/0★`). |
| `weakLoopBatchLimit` | `10` zdań | **Heurystyka startowa (na bazie `PMC4128297`)** | Środek optymalnego przedziału `5–12` trudnych zdań dla Active Recall; nie ogranicza porannego Shadowingu. |
| `energyLevel <= 2` lub `>= 3` `isMasteryLoss`, `3` sesje z `jawFatigue == false` | `2`, `3`, `3` | **Heurystyka startowa** | Do przyszłej kalibracji na podstawie wskaźników akceptacji/odrzucenia w `logs/plan_feedback.json` po 30–60 dniach użytkowania. |

---

## 3. Architektura 3-warstwowej degradacji i rozciągalnego planu 12 etapów

1. **Warstwa 1 (twarda telemetria pasywna — zawsze dostępna):**
   - Aktywny slot względem `daily_schedule.json` (z bezpiecznym dopasowaniem w przerwach między oknami), `totalReps`, gwiazdki `Shadowing`/`Recall`, `rating_history.json` (filtrowane po `migratedAtUtc`), `fsrs_state.json`, `user_metrics.json`.
2. **Warstwa 2 (fallbacki i proxy przy brakach danych):**
   - Brak samooceny (`null` lub `> 24 h`) traktowany jest jako stan neutralny (`energy 3/5`), bez komunikatów o brakującej ankiecie i bez wyzwalania `JawFatigueAdvisory`; linia `dataBasis` jawnie informuje `twarde logi (brak samooceny z ostatnich 24 h)`.
   - `ColdStartRule` obsługuje pusty język (import) i `0 REPS`; `UnratedBacklogRule` wyłapuje `>= 15 REPS` bez ocen; `ReturnAfterGapRule` łagodzi powrót po przerwie `>= 3` dni; `MorningSleepConsolidationRule` posiada kaskadę fallbacków (`6–18 h` → `72 h` → najniższe `R` / osłuchana baza).
3. **Warstwa 3 (opcjonalna samoocena z ostatnich 24 h):**
   - `ConsolidationModeRule` (energia `<= 2/5` lub `>= 3` post-migracyjne `isMasteryLoss`) przełącza plan w tryb bez nowych zdań.
   - `JawFatigueAdvisory` weryfikuje wyłącznie ostatnie 3 sesje, które faktycznie posiadają wypełnioną ankietę (`selfAssessment != null`).
4. **Rozciągalny Plan 12 etapów (90 dni aktywnych):**
   - Zamiast sztywnego kalendarza („Dzień 14 z 90” z czerwonymi opóźnieniami), `LanguageRoadmapState` śledzi `currentStage` (`1..12`), unikalne daty aktywne (`activeDates`), checklistę zadań pozasystemowych oraz twarde bramki przejścia wyliczane z kolekcji danego języka.
   - Dynamiczne **ETA** wyliczane jest z tempa aktywnych dni w ostatnich 14 dniach (przy `0` aktywnych dni bezpieczny fallback: `Prognoza: zbieranie tempa`). Przejście do kolejnego etapu jest w 100% ręczne (`Przejdź do Etapu N+1` / `Zostań`).

---

## 4. Podsumowanie weryfikacji

- **`flutter analyze --no-fatal-infos`:** **0 błędów, 0 ostrzeżeń**.
- **`flutter test --reporter=compact`:** pełny zestaw testów (wszystkie dotychczasowe + nowe testy Kroku B: `daily_plan_engine_rules_test.dart`, `roadmap_state_and_eta_test.dart`, `plan_feedback_repository_test.dart`, `daily_plan_ui_feature_flag_test.dart`).
- **Ograniczenia iOS / CI/CD:** `0` zmian w `pubspec.yaml` i `pubspec.lock`, brak `ios/Podfile`, `0` zmian w katalogu `ios/`.
