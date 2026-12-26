# Raport z wdrożenia Kroku A: Cichy silnik pamięci i automatyzmu (FSRS-6 + ARTS + Delayed-JOL)

- **Gałąź:** `feat/friend-shared-list-sync`
- **Status:** **ZREALIZOWANY I ZWERYFIKOWANY**
- **Data:** 2026-12-26
- **Zakres:** Krok A (silnik pamięci FSRS-6, pomiar czasu reakcji ARTS, `Enforced Delay`, zasada *Delayed-JOL*, czysta migracja, panel FSRS w historii fiszki, poprawka `ownerCollectionIdFor` w audio).

---

## 1. Macierz powiązań (Traceability Matrix)

| Podstawa naukowa / źródło | Zasada / algorytm | Pliki i klasy w `lib/` | Testy weryfikujące w `test/` |
|---|---|---|---|
| **Ye, Su & Cao (2022)**, ACM SIGKDD; specyfikacja OSR **FSRS-6**; `package:fsrs` (`2.0.1`) | 3-składnikowy model pamięci **DSR** (*Difficulty, Stability, Retrievability*), stany `Learning`/`Review`/`Relearning`, mapowanie `1–2★→Again`, `3★→Hard`, `4★→Good`, `5★→Easy`, UTC, `desiredRetention = 0.90`, `defaultParameters` (21 wag bez lokalnego trenowania) | `lib/core/config/learning_engine_config.dart` (`LearningEngineConfig`), `lib/core/models/fsrs_card_record.dart` (`FsrsCardRecord`, `FsrsStateSnapshot`), `lib/data/repositories/fsrs_state_repository.dart` (`FsrsStateRepository`), `lib/core/services/learning_engine/fsrs_review_service.dart` (`FsrsReviewService`), `lib/core/providers/app_providers.dart` | `test/fsrs_review_service_test.dart`, `test/fsrs_state_repository_test.dart` |
| **Nelson & Dunlosky (1991)**; **Dunlosky & Nelson (1994)**; **Koriat & Bjork (2005, 2006)** (*Delayed-JOL Effect*) | Ścisła separacja trybów: ocena w *Shadowing* (odpowiedź obecna) aktualizuje wyłącznie `comprehensionScore` i **nigdy** nie modyfikuje karty FSRS dla `Speaking`. Tylko próba *target-absent retrieval* w *Active Recall* aktualizuje FSRS (w tym `5★ → 5★` z `delta == 0`, bez zawyżania `promotedToFiveCount`) | `lib/features/practice/providers/practice_session_notifier.dart` (`rateSentence`), `lib/core/models/session_telemetry.dart` (`RatingChangeEvent.isPromotion`), `lib/data/repositories/rating_history_repository.dart` (`replaceOrRecordEvent`) | `test/arts_rt_and_enforced_delay_test.dart` |
| **Kellman (2013)**, DOI `10.7205/MILMED-D-13-00218`; **Mettler, Massey & Kellman (2016)** (`PMC6028005`); **Wilschut et al. (2021)** (`PMC8689065`) | **ARTS / RT-guard:** pomiar `revealLatencyMs` od pojawienia się bodźca do ręcznego odsłonięcia; w pętli automatycznej pomiar zapisywany tylko przed auto-reveal (auto-reveal → `null`); wyjście aplikacji w tło (`AppLifecycleState`) unieważnia pomiar; wolne `5★` ulega cichej degradacji do `Rating.good` w FSRS (`RT → Good` w UI) | `lib/core/config/learning_engine_config.dart` (`shouldDegradeFiveStar`, `rtThresholdMsForSentence`, `estimateWordCount`), `lib/core/services/learning_engine/fsrs_review_service.dart`, `lib/features/practice/providers/practice_session_notifier.dart` (`Stopwatch`, `handleAppLifecycleStateChanged`), `lib/features/practice/presentation/screens/focus_mode_screen.dart`, `lib/features/practice/presentation/practice_session_screen.dart`, `lib/features/practice/presentation/widgets/sentence_history_sheet.dart` | `test/fsrs_review_service_test.dart`, `test/arts_rt_and_enforced_delay_test.dart` |
| **Mettler, Massey & Kellman (2016)** (`PMC6028005`) — *Enforced Delay* ($D \ge 1$) | Po słabej ocenie `1–2★` (`Again`) w trybie Active Recall zdanie wraca w tej samej sesji dopiero po wymuszonej liczbie kart pośrednich (`min(3, remainingAfterCurrent)`), z automatycznym ponownym ukryciem karty i limitem powrotów na sesję bez mutowania `collection.sentences` | `lib/features/practice/providers/practice_session_state.dart` (`focusQueueSentenceIds`, `activeQueueIndex`, `reinforcementCountBySentenceId`), `lib/features/practice/providers/practice_session_notifier.dart` (`_computeEnforcedDelayQueue`, `setFocusQueueIndex`, `skipToNextSentence`, `skipToPreviousSentence`, `_runContinuousLoop`), `lib/features/practice/presentation/screens/focus_mode_screen.dart`, `lib/features/practice/presentation/widgets/landscape_exercise_view.dart` | `test/arts_rt_and_enforced_delay_test.dart` |
| Wymóg inżynierski: czysta migracja i izolacja danych | Zachowanie kolekcji, zdań, `totalReps`, audio, notatek, emoji i `user_metrics.json`; wyzerowanie ocen do `0★` i inicjalizacja FSRS (`State.learning`, UTC) z `migratedAtUtc`; jednorazowy dialog startowy + ręczny reset w Ustawieniach; ochrona współdzielonych list Gist | `lib/core/services/learning_engine/learning_engine_migration_service.dart`, `lib/data/repositories/collection_repository.dart` (`resetAllRatingsPreservingReps`), `lib/data/repositories/remote_database_repository.dart`, `lib/core/models/app_settings.dart`, `lib/features/main/presentation/main_navigation_screen.dart`, `lib/features/settings/presentation/screens/settings_screen.dart` | `test/learning_engine_migration_test.dart` |
| Poprawka błędu cross-collection w sesjach przekrojowych | Użycie `ownerCollectionIdFor(sentence.id)` zamiast `current.collection.id` przy zapisie ścieżek audio target/translation | `lib/features/practice/providers/practice_session_notifier.dart` (`_persistUpdatedSentenceInSession`) | Istniejące testy sesji + weryfikacja kompilacyjna |

---

## 2. Jawny podział parametrów w `LearningEngineConfig`

| Parametr | Wartość | Klasyfikacja | Uzasadnienie |
|---|---|---|---|
| `defaultParameters` (21 wag FSRS-6) | Domyślne z `package:fsrs` | **Z badań / benchmarku OSR** | Parametry FSRS-6 wyuczone w projekcie Open Spaced Repetition; brak lokalnego trenowania na urządzeniu w v1. |
| `desiredRetention` | `0.90` | **Z badań / standard FSRS** | Domyślna wartość referencyjna w `package:fsrs` i dokumentacji Open Spaced Repetition (zalecany zakres `0.70`–`0.97`). |
| Zakaz aktualizacji FSRS w Shadowingu | Stała zasada | **Z badań (*Delayed-JOL*)** | Nelson & Dunlosky (1991), Dunlosky & Nelson (1994): oceny *target-present* są systematycznie zawyżone względem rzeczywistego odtwarzania. |
| Degradacja wolnego `5★` → `Rating.good` | Stała zasada | **Z badań (ARTS / SlimStampen)** | Mettler et al. (2016) oraz Wilschut et al. (2021): czas reakcji w mowie silnie koreluje z siłą śladu pamięciowego. |
| Wymuszony odstęp po błędzie ($D \ge 1$) | `D >= 1` | **Z badań (ARTS, PMC6028005)** | Zapobiega powtórzeniu karty wyłącznie z pamięci roboczej. |
| `rtDegradationBaseMs`, `rtPerWordMs`, `rtMaxThresholdMs` | `2500`, `400`, `4500` ms | **Heurystyka startowa** | Wzór `max(2500, wordCount * 400).clamp(2500, 4500)` — do ewentualnej kalibracji na realnych logach `revealLatencyMs` po 30–60 dniach. |
| `rtInvalidUpperBoundMs` | `30000` ms | **Heurystyka startowa** | Odrzucenie pomiarów zniekształconych rozproszeniem/przerwą użytkownika. |
| `enforcedDelayCards` | `3` | **Heurystyka startowa** | Praktyczny odstęp `D = 3` (z bezpiecznikiem `min(3, remainingAfterCurrent)` dla krótkich kolejek). |
| `maxEnforcedDelayReinforcements` | `2` | **Heurystyka startowa** | Bezpiecznik UX zapobiegający nieskończonej pętli na jednym trudnym zdaniu w pojedynczej sesji. |
| `returnAfterGapDays`, `sleepConsolidationMinHours`/`MaxHours`, `fiveStarAuditDays`, `unratedBacklogMinReps`, `weakLoopBatchLimit` | `3`, `6`/`18`, `7`, `15`, `10` | **Progi pod Krok B (heurystyki oparte na badaniach)** | Zdefiniowane centralnie w `LearningEngineConfig` dla przyszłego `DailyPlanEngine`. |

---

## 3. Architektura danych, zabezpieczenia i czysta migracja

1. **Magazyn stanu FSRS (`{Documents}/logs/fsrs_state.json`):**
   - Zapis kolejkowany i atomowy (`.tmp` → `.bak` → `rename`), wykluczony z synchronizacji GitHub Gist.
   - Klucz złożony `collectionId::sentenceId` eliminuje kolizje identycznych `sentence.id` pomiędzy różnymi kolekcjami.
   - `cardId` wyliczany deterministycznie funkcją FNV-1a jako dodatni, niezerowy 31-bitowy `int` (`hash & 0x7FFFFFFF`, `0 -> 1`) z rozstrzyganiem potencjalnych kolizji w `FsrsStateRepository`.
   - Wszystkie znaczniki czasu w modelu `FsrsCardRecord` oraz wywołaniach `fsrs.Scheduler` wymuszają `.toUtc()`; parser `fromMap` bezpiecznie rzutuje liczby (`num → double`) bez podatności na błędy dekodowania JSON.
2. **Rozszerzenie `RatingChangeEvent` (`rating_history.json`):**
   - Dodano opcjonalne pola wstecznie kompatybilne: `revealLatencyMs`, `wasRtDegraded`, `fsrsEffectiveRating` oraz helper `isPromotion` (`newStars > previousStars`).
   - Zapis `delta == 0` w trybie Active Recall umożliwia pełne śledzenie audytów `5★` i czasów reakcji.
   - Korekta pomyłki na tej samej prezentacji karty (`_PresentationRatingSnapshot`) przelicza FSRS od stanu początkowego i podmienia wpis w historii przez `replaceOrRecordEvent`.
3. **Jednorazowa czysta migracja (`LearningEngineMigrationService`):**
   - Gdy `learningEngineMigrationVersion < 1`: przy braku ocenionych zdań wersja jest podbijana automatycznie bez dialogu; gdy istnieją ocenione zdania, `MainNavigationScreen` wyświetla jednorazowy dialog potwierdzający („Wyzeruj oceny i uruchom FSRS” / „Później”).
   - `executeCleanMigration` atomowo zeruje `comprehensionScore` i `speakingScore` (`CollectionRepository.resetAllRatingsPreservingReps`), zachowując 100% kolekcji, zdań, ścieżek audio, notatek, emoji, `totalReps` i `user_metrics.json`, zapisuje `migratedAtUtc` i czyste karty `State.learning` (UTC) w `logs/fsrs_state.json`, a następnie ustawia `learningEngineMigrationVersion = 1` w `app_settings.json`.
   - `RemoteDatabaseRepository` chroni lokalnie wyzerowane oceny przed nadpisaniem starymi gwiazdkami podczas synchronizacji współdzielonych list.
4. **Podgląd w UI:**
   - `SentenceHistorySheet` ładuje rekord FSRS nieblokująco (nie zawiesza `FutureBuilder` historii w testach i środowiskach bez pliku FSRS) oraz wyświetla sekcję `SILNIK PAMIĘCI (FSRS · SPEAKING)` (`STAN`, `RETENCJA R`, `OSTATNI RT`, `Następna powtórka`) oraz etykiety `RT: ... ms` i `RT → Good` na osi czasu.

---

## 4. Podsumowanie weryfikacji

- **`flutter analyze --no-fatal-infos`:** **0 błędów, 0 ostrzeżeń** (wyłącznie istniejące w projekcie informacje `deprecated_member_use` dla `package:flutter/material.dart` w nowszym SDK Flutter).
- **`flutter test --reporter=compact`:** **204/204 testy przeszły** (`All tests passed!`), w tym 4 nowe zestawy testów Kroku A:
  - `test/fsrs_review_service_test.dart`
  - `test/fsrs_state_repository_test.dart`
  - `test/arts_rt_and_enforced_delay_test.dart`
  - `test/learning_engine_migration_test.dart`
- **Integralność iOS / CI/CD:** brak pliku `ios/Podfile` oraz **zero zmian** w katalogu `ios/`.
