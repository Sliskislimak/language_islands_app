# Adaptacyjny Silnik Nauki — Dokumentacja Projektowa i Badawcza

Katalog `docs/learning_engine/` zawiera kompletną dokumentację naukowo-inżynierską (*research → plan → traceability reports*) Adaptacyjnego Silnika Nauki wdrożonego w aplikacji `language_islands_app` na gałęzi **`feat/learning-engine`**.

Projekt łączy algorytmy pamięciowe, pomiar czasu reakcji, konsolidację snem, metapoznanie, trening fonetyczny HVPT oraz psychologię motywacji SDT (bez gamifikacji) w architekturze **100% offline-first i zero-tokenów domyślnie** (czysty Dart, bez natywnych wiązań FFI i bez zmian w konfiguracji `ios/`).

---

## Spis treści

| Plik | Rola dokumentu | Zakres |
|---|---|---|
| [`01_research_and_sources.md`](01_research_and_sources.md) | Przegląd literatury i źródeł | 7 obszarów badawczych (FSRS/DSR, ARTS/RT, HLR, konsolidacja snem, Delayed-JOL, Production Effect + HVPT, SDT) z pełną bibliografią, DOI i linkami HTTPS. |
| [`02_implementation_plan.md`](02_implementation_plan.md) | Plan architektoniczny (3 etapy) | Podział na Kroki A → B → C, schematy plików JSON, zatwierdzone decyzje projektowe i lista kontrolna Definition of Done (wszystkie 3 kroki zrealizowane). |
| [`03_step_a_memory_engine_report.md`](03_step_a_memory_engine_report.md) | Raport Kroku A | Cichy silnik pamięci FSRS-6 (`package:fsrs`), pomiar `revealLatencyMs` i degradacja ARTS, `Enforced Delay`, reguła Delayed-JOL, czysta migracja i macierz powiązań. |
| [`04_step_b_daily_plan_report.md`](04_step_b_daily_plan_report.md) | Raport Kroku B | Deterministyczny `DailyPlanEngine` (7 reguł + 3-warstwowa degradacja), rozciągalny plan 12 etapów z neutralnym ETA, Karta „Na teraz” (SDT) i log `plan_feedback.json`. |
| [`05_step_c_hvpt_and_coach_report.md`](05_step_c_hvpt_and_coach_report.md) | Raport Kroku C | Rotacja głosów TTS (HVPT) z bezpiecznikiem kosztów BYOK i rozdzieleniem od `Accent Lab`, kontekst AI Coach v2 oraz wygasające nadpisanie `daily_plan_override.json`. |
| [`06_native_vault_and_saas_architecture.md`](06_native_vault_and_saas_architecture.md) | Architektura i raport F1–F3 (ZREALIZOWANE) | Architektura heksagonalna (*Ports & Adapters*), warstwa uprawnień SaaS (`FeatureAccessPolicy`), atomowy Skarbiec Native (`native_vault.json`), UI transkrypcji/cięcia w `Accent Lab` oraz system awansu CEFR (`LevelUpDetector`, 3-blokowy prompt, baner SDT). |

---

## Przegląd architektury i kamieni milowych

| Kamień milowy | Główne komponenty w `lib/` | Pliki danych (`{Documents}/logs/`) | Podstawy naukowe | Status |
|---|---|---|---|---|
| **Krok A — Silnik pamięci i automatyzmu** | `LearningEngineConfig`, `FsrsReviewService`, `FsrsStateRepository`, `LearningEngineMigrationService`, `PracticeSessionNotifier` (RT + `Enforced Delay`), `SentenceHistorySheet` | `fsrs_state.json`, `rating_history.json` (rozszerzony o `revealLatencyMs`, `wasRtDegraded`, `fsrsEffectiveRating`) | FSRS-6 / DSR (Ye et al., 2022), ARTS (Kellman, 2013; Mettler et al., 2016), RT w mowie (Wilschut et al., 2021), Delayed-JOL (Nelson & Dunlosky, 1991; Koriat & Bjork, 2005) | **ZREALIZOWANY** (`204/204` testów) |
| **Krok B — Plan Dnia i Roadmapa 12 etapów** | `DailyPlanEngine` (7 reguł + `JawFatigueAdvisory`), `DailyPlanLauncher`, `DailyPlanController`, `NowRecommendationCard`, `RoadmapStagesSection` (pod flagą `enableDailyPlan`) | `plan_feedback.json`, `roadmap_state.json` | Konsolidacja snem (Mazza et al., 2016; Cepeda et al., 2006), HLR (Settles & Meeder, 2016), Production Effect (MacLeod et al., 2010; Icht et al., 2014), SDT (Ryan & Deci, 2000; Sailer & Homner, 2020) | **ZREALIZOWANY** (`221/221` testów) |
| **Krok C — HVPT i AI Coach v2** | `HvptVoiceConfig`, `AzureTtsService` (cost guard + cache lookup), `DailyPlanOverrideRepository`, `AiCoachContextBuilder` v2, `AiCoachController`, `AiCoachScreen`, `SettingsScreen` | `daily_plan_override.json` (+ `hvptConfigByLanguage` w `app_settings.json`) | HVPT (Uchihara, Karas & Thomson, 2024 & 2025; Thomson, 2018), SDT / autonomia (Deci, Koestner & Ryan, 1999; Ryan & Deci, 2000) | **ZREALIZOWANY** (`231/231` testów) |
| **Etapy F1–F3 — Architektura SaaS-Ready, Skarbiec Native i System Awansu CEFR** | `MediaProcessingBackend`, `FeatureAccessPolicy`, `NativeVaultRepository`, `TranscriptPromptBuilder`, `NativeVaultImporter`, `NativeVaultTab`, `LevelUpDetector`, `LevelUpPromptBuilder`, `LevelUpPlanImporter`, `LevelUpVaultBanner` | `{Documents}/accent/native_vault.json` (+ opcjonalne `backendMode` w `app_settings.json`) | Hexagonal Architecture (Cockburn, 2005), Clean Architecture (Martin, 2017), Comprehensible Input $i+1$ (Krashen, 1982), HVPT (Thomson, 2018), SDT (Deci et al., 1999; Ryan & Deci, 2000) | **ZREALIZOWANY** (`260/260` testów) |

---

## Zasady niezmienne w całym wdrożeniu

1. **Zero gamifikacji (SDT):** brak serii (streaks), punktów XP, odznak i czerwonych komunikatów o zaległościach; każda propozycja prezentuje surową podstawę z logów (`Podstawa: ...`) i 1-klikowe `Uruchom / Zmień / Pomiń`.
2. **Offline-First i 0 tokenów domyślnie:** cały silnik FSRS-6, ARTS, `DailyPlanEngine` i roadmapa działają lokalnie w czystym Darcie; AI Coach uruchamia się wyłącznie na ręczne kliknięcie użytkownika.
3. **Ścisła izolacja per język i zapis atomowy:** wszystkie nowe pliki JSON są izolowane względem `languageCode`, zapisywane kolejkowo wzorcem `.tmp` → `.bak` → `rename` i wykluczone z synchronizacji GitHub Gist.
4. **Zgodność z CI/CD iOS SPM / SideStore:** jedyną dodaną zależnością w całym wdrożeniu jest czystodartowy `fsrs: ^2.0.1`; katalog `ios/` pozostał w 100% nietknięty (brak `ios/Podfile`).
