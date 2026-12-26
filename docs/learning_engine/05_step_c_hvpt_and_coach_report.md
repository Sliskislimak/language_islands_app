# Raport wdrożenia — Krok C: HVPT (Rotacja głosów TTS) i AI Coach v2

Dokument stanowi raport techniczno-naukowy z realizacji finałowego **Kroku C** Adaptacyjnego Silnika Nauki w repozytorium `language_islands_app` (gałąź `feat/learning-engine`).

Zakres Kroku C obejmuje:
1. **HVPT (*High Variability Phonetic Training*)** — opcjonalną rotację 2–4 głosów TTS w trybie czystego osłuchu/percepcji per język, z twardym rozdzieleniem od głosu Idola w `Accent Lab`, brakiem mutacji kolekcji i bezpiecznikiem kosztów dla płatnych API (BYOK).
2. **Jednorazowe nadpisanie planu na jutro (`daily_plan_override.json`)** — atomowe, automatycznie wygasające po dacie lokalnej nadpisanie integrowane z `DailyPlanEngine` z zachowaniem pełnej autonomii użytkownika (deterministyczny plan pozostaje 1-klikową alternatywą).
3. **AI Coach v2 (0 tokenów domyślnie)** — rozszerzony kontekst JSON (`fsrsSummary`, `planFeedbackSummary`, `roadmapProgress`, `tomorrowNote`) oraz ścisły walidator `dailyPlanOverride` dla obu trybów ręcznych (darmowy schowek oraz Oracle Cloud).

---

## 1. Macierz powiązań (*Traceability Matrix*)

| Podstawa naukowa / źródło | Zasada / mechanizm | Konkretne pliki i klasy w `lib/` | Testy weryfikujące w `test/` |
|---|---|---|---|
| **Uchihara, Karas & Thomson (2024)** — *Does perceptual high variability phonetic training improve L2 speech production? A meta-analysis of perception-production connection*, *Applied Psycholinguistics* (45, s. 591–623; DOI: `10.1017/S0142716424000195`, [Cambridge Core](https://www.cambridge.org/core/journals/applied-psycholinguistics/article/does-perceptual-high-variability-phonetic-training-improve-l2-speech-production-a-meta-analysis-of-perceptionproduction-connection/E38D8F5CE65DC708137B0E95F97C6BC7)) | Ekspozycja percepcyjna na wielu mówców przenosi się na poprawę produkcji mowy L2 ($g = 0.67$, 31 badań) poprzez budowanie stabilnych kategorii fonetycznych niezależnych od barwy pojedynczego lektora. | `lib/core/models/hvpt_voice_config.dart` (`HvptVoiceConfig`, `selectProfileForTurn`, `minPoolSize = 2`, `maxPoolSize = 4`), `lib/core/models/app_language.dart` (pule 2–4 głosów Edge Neural o zróżnicowanej barwie/płci dla 11 języków), `lib/features/practice/providers/practice_session_notifier.dart` (rotacja wyłącznie w `PracticeMode.shadowing`). | `test/hvpt_voice_rotation_test.dart` (pule głosów wszystkich języków, deterministyczna rotacja 2–4 głosów, walidacja `minPoolSize`). |
| **Uchihara, Karas & Thomson (2025)** — *High variability phonetic training (HVPT): A meta-analysis of L2 perceptual training studies*, *Studies in Second Language Acquisition*, 47(3) (DOI: `10.1017/S0272263125100879`, [Cambridge Core](https://www.cambridge.org/core/journals/studies-in-second-language-acquisition/article/high-variability-phonetic-training-hvpt-a-metaanalysis-of-l2-perceptual-training-studies/6ABB8C1F32D88D53EA8D05A4565E76F6)) | Silny efekt treningu wielomówcowego dla percepcji fonetycznej ($g = 0.92$, 79 badań) z generalizacją na nowych mówców ($g = 0.77$). | `lib/core/services/azure_tts_service.dart` (`resolveCachedTargetAudioIfExists`, `ensureHvptTargetAudio`), `lib/core/models/app_settings.dart` (`hvptConfigByLanguage`), `lib/features/settings/presentation/screens/settings_screen.dart` (`_buildHvptSection`). | `test/hvpt_voice_rotation_test.dart` (buforowanie w `audio_cache/`, serializacja `AppSettings.hvptConfigByLanguage`). |
| **Thomson (2018)** — *High Variability [Pronunciation] Training (HVPT): A Proven Technique About Which Every Language Teacher and Learner Ought to Know*, *Journal of Second Language Pronunciation* (4/2, s. 208–231; DOI: `10.1075/jslp.17038.tho`, [John Benjamins](https://benjamins.com/catalog/jslp.17038.tho), [PDF (UPenn)](https://languagelog.ldc.upenn.edu/myl/2018Thomson_HVPT.pdf)) | Praktyczne rozdzielenie treningu percepcji (wysoka zmienność mówców) od naśladowania konkretnego modelu wymowy (stała barwa i prozodia). | `lib/features/practice/providers/practice_session_notifier.dart` (HVPT aktywne wyłącznie w czystym osłuchu/Shadowingu, nigdy w `Accent Lab` i nigdy dla `sentence.isNativeAudio` / `hasCustomTargetAudio`). | `test/hvpt_voice_rotation_test.dart` (pomijanie `isNativeAudio`, brak nadpisywania `Sentence.targetAudioPath` w `CollectionRepository`). |
| **Ryan & Deci (2000)** — *Self-Determination Theory and the Facilitation of Intrinsic Motivation, Social Development, and Well-Being*, *American Psychologist* (55/1, s. 68–78; DOI: `10.1037/0003-066X.55.1.68`, [PubMed](https://pubmed.ncbi.nlm.nih.gov/11392867/)) & **Deci, Koestner & Ryan (1999)** — *A meta-analytic review of experiments examining the effects of extrinsic rewards on intrinsic motivation*, *Psychological Bulletin* (125/6, s. 627–668; DOI: `10.1037/0033-2909.125.6.627`, [PubMed](https://pubmed.ncbi.nlm.nih.gov/10589297/)) | Zachowanie pełnej **autonomii** i transparentności decyzji: brak przymusu algorytmicznego, ręczne wywołanie AI (0 tokenów domyślnie), możliwość natychmiastowego cofnięcia nadpisania lub przełączenia na plan deterministyczny jednym kliknięciem. | `lib/core/services/daily_plan/daily_plan_engine.dart` (aktywne nadpisanie jako `primary` z jawną podstawą `korekta planu na dziś (AI / notatka użytkownika)`, reguła deterministyczna zachowana jako `alternative`), `lib/features/daily_plan/providers/daily_plan_controller.dart` (`clearActiveOverride`), `lib/features/ai_coach/presentation/screens/ai_coach_screen.dart` (notatka na jutro, baner podglądu i przycisk `Usuń nadpisanie`). | `test/ai_coach_v2_context_and_override_test.dart` (priorytet nadpisania z zachowaniem deterministycznej alternatywy, usuwanie i automatyczne wygasanie). |

---

## 2. Architektura bezpieczeństwa kosztów TTS i separacji trybów (HVPT)

Aby wdrożyć HVPT bez ryzyka ukrytych opłat API oraz bez naruszania integralności plików kolekcji:

1. **Zero mutacji kolekcji (`collections/*.json`):** `PracticeSessionNotifier._ensureTargetAudioPath` dla wariantów HVPT zwraca tymczasową ścieżkę z `audio_cache/` i **nigdy** nie wywołuje `CollectionRepository.updateSentenceAudioPath`. Główny głos zdania pozostaje nienaruszony.
2. **Ścisła separacja trybów:**
   - Rotacja HVPT uruchamia się wyłącznie w `PracticeMode.shadowing`, gdy `hvptConfig.isEffectivelyEnabled` (`enabled == true && voiceProfiles.length >= 2`).
   - Zdania z `sentence.isNativeAudio == true` lub `sentence.hasCustomTargetAudio == true` są zawsze pomijane.
   - Ekran `Accent Lab` (naśladowanie konkretnego Idola) jest w 100% odizolowany od konfiguracji HVPT.
3. **Bezpiecznik kosztów BYOK (`AzureTtsService.ensureHvptTargetAudio`):**
   - Najpierw wykonywane jest wyłącznie lokalne sprawdzenie `resolveCachedTargetAudioIfExists(sentence, hvptProfile)` (zero zapytań sieciowych).
   - Dla płatnych providerów BYOK (`TtsProviderType.azure`, `elevenLabs`, `openAiCompatible`) w razie braku pliku w cache metoda zwraca `null` bez wywołania API (caller robi cichy fallback do głosu głównego).
   - Dla darmowego providera `TtsProviderType.edgeFree` wariant może zostać pobrany w locie do `audio_cache/`, a w trybie offline (błąd sieci) metoda bezpiecznie zwraca `null` i odtwarzany jest głos główny.

---

## 3. Kontrakt AI Coach v2 i cykl życia `daily_plan_override.json`

### 3.1 Rozszerzony kontekst JSON (`AiCoachContextBuilder.buildContext`)
Do istniejącego zanonimizowanego kontekstu 14-dniowego (bez kluczy API, tokenów i absolutnych ścieżek dyskowych) dodano 4 sekcje filtrowane per `activeLanguageCode`:
- **`fsrsSummary`**: `totalCards`, `learningCount`, `reviewCount`, `relearningCount`, `overdueCount`, `averageRetrievability`, `rtDegradedCount`.
- **`planFeedbackSummary`**: `totalEvents` oraz zagregowana tabela `byRule[ruleId]` (`accepted`, `swapped`, `dismissed`) z `{Documents}/logs/plan_feedback.json`.
- **`roadmapProgress`**: `currentStage`, `totalStages`, `activeDaysCount`, `targetActiveDays`, `estimatedDaysRemaining`, `completedStageChecklistCount`, `totalStageChecklistCount`.
- **`tomorrowNote`**: opcjonalna notatka użytkownika wpisana na ekranie `AiCoachScreen` (pomijana w JSON, gdy pusta).

### 3.2 Walidacja i automatyczne wygasanie `daily_plan_override.json`
- **Plik:** `{Documents}/logs/daily_plan_override.json` (zapis kolejkowany, atomowy `.tmp` → `.bak` → `rename`, izolowany per `languageCode`, wykluczony z GitHub Gist Sync).
- **Walidacja wejścia (`parseValidatedDailyPlanOverride`):**
  - Wymaga poprawnego formatu daty lokalnej `YYYY-MM-DD` nie starszej niż dzisiejsza data lokalna.
  - Filtruje `focusSentenceIds` wyłącznie do zdań istniejących w kolekcjach `activeLanguage` (odrzuca obce języki i nieistniejące ID).
  - Jeśli po filtracji nie pozostaje żadne poprawne zdanie ani poprawna kolekcja docelowa — nadpisanie jest odrzucane.
- **Automatyczne wygasanie (`DailyPlanOverrideRepository`):**
  - Wpis jest aktywny w `DailyPlanEngine` wyłącznie w dniu równym `targetDateKey` w czasie lokalnym (`isActiveForLocalDate`).
  - Po minięciu `targetDateKey` (`isExpiredForLocalDate`) wpis jest automatycznie usuwany z pliku przy kolejnym odczycie lub zapisie.

---

## 4. Podsumowanie weryfikacji

- **Analiza statyczna:** `flutter analyze --no-fatal-infos` — **0 błędów, 0 ostrzeżeń**.
- **Testy automatyczne:** `flutter test --reporter=compact` — **231/231 testów przeszło** (w tym 10 nowych testów Kroku C w `test/hvpt_voice_rotation_test.dart` i `test/ai_coach_v2_context_and_override_test.dart`).
- **Kontrola ograniczeń CI/CD i zależności:**
  - `ios/Podfile` nie istnieje; `git diff --name-only ios/` jest puste.
  - `git diff --name-only pubspec.yaml pubspec.lock` jest puste (zero nowych zależności w Kroku C).
  - Wszystkie pliki dokumentacji w `docs/learning_engine/` używają wyłącznie ścieżek relatywnych i publicznych linków HTTPS.
