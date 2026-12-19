# Changelog — Language Islands (`language_islands_app`)

## [2.0.0+6] — 2026-12-19

Kompleksowa przebudowa aplikacji pod kątem wielodostępowego silnika TTS (BYOK), synchronizacji z własnym backendem Oracle Cloud / Second Brain, laboratorium akcentu (Accent Lab) oraz analitycznej telemetrii sesji z AI Coachem i Smart Session Launcherem.

---

### Architektura dla Agentów AI i Deweloperów (Architecture & Constraints)

- **Zarządzanie stanem:** `flutter_riverpod` (`Notifier` / `AsyncNotifier`) oraz czyste niemutowalne modele Dart (bez `freezed` / `build_runner`).
- **iOS / SideStore / TestFlight:** Projekt używa wyłącznie **Swift Package Manager** (`FlutterGeneratedPluginSwiftPackage`). **NIE** należy tworzyć `ios/Podfile`. Istnieją dwa niezależne workflow CI:
  - `.github/workflows/build_ios.yml` — automatyczne wydanie unsigned `.ipa` pod **SideStore** (`v2.0.0`) z bramką `flutter test`.
  - `.github/workflows/deploy_testflight.yml` — ręczne (`workflow_dispatch`) budowanie podpisanej binarki i wysyłka do **Apple TestFlight** (`xcrun altool`).
- **Bezpieczeństwo sekretów (BYOK):** Klucze API TTS (`azureKey`, `elevenLabsApiKey`, `openAiCompatibleApiKey`) oraz `oracleAuthToken` zapisywane są wyłącznie lokalnie w `{Documents}/settings/api_keys.local.json`. Nigdy nie są serializowane do `app_settings.json`, kolekcji JSON ani GitHub Gist.
- **Zapisy atomowe i kolejkowanie:** Repozytoria (`CollectionRepository`, `AppSettingsRepository`, `UserMetricsRepository`, `ScheduleRepository`, `AccentIdolRepository`, `SessionLogRepository`, `AiReportRepository`) stosują kolejkę `_enqueue` i zapis atomowy `.tmp` → `.bak` → rename.
- **Ścieżki audio i priorytet `native`:** Nowe ścieżki zapisywane są w JSON-ach jako **relatywne** przez `AudioPathResolver` (z odzyskiwaniem starych absolutnych ścieżek kontenera iOS). Pliki z `isNativeAudio == true` oraz nagrania użytkownika (`user_recordings/`) mają absolutny priorytet i nigdy nie są nadpisywane przez TTS ani wypychane jako Base64 na Gist (poza standardowymi nagraniami zdań `targetAudioBase64` / `translationAudioBase64`, bez `audio_cache/`, `accent_clips/` ani `logs/`).

---

### Co zostało dodane i zmienione w v2.0.0+6

#### 1. Fundamenty v2.0, `SettingsScreen` i Multi-TTS BYOK (Faza 1)
- **Nowe modele i repozytoria:**
  - `lib/core/models/tts_voice_profile.dart` (`TtsProviderType`: `edgeFree`, `azure`, `elevenLabs`, `openAiCompatible`, `disabled`; `TtsVoiceProfile`).
  - `lib/core/models/app_settings.dart` (`AppSettings`: flagi modułów `enableAccentLab`, `enableOracleSync`, `enableAiCoach`, `oracleServerUrl`, profile głosowe per język `targetVoiceProfilesByLanguage`, niezależny `translationVoiceProfile`).
  - `lib/core/models/local_api_keys.dart` (`LocalApiKeys` izolowane poza ustawieniami ogólnymi).
  - `lib/data/repositories/app_settings_repository.dart` (`app_settings.json` + `api_keys.local.json`).
  - `lib/core/services/audio_path_resolver.dart` (`resolvePath`, `toRelativePath`, odzyskiwanie ścieżek iOS `/var/mobile/Containers/.../Documents/...`).
- **Wielodostawcowy silnik TTS (`lib/core/services/tts/`):**
  - Strategia `TtsProvider` + implementacje: `EdgeFreeTtsProvider` (z naprawionym dynamicznym `xml:lang` w `EdgeTtsClient`), `AzureTtsProvider`, `ElevenLabsTtsProvider` (z `fetchVoices` i obsługą `401`/`429`/`quota_exceeded`), `OpenAiCompatibleTtsProvider`.
  - Rozszerzenie `AppLanguage` o głosy alternatywne (m.in. `ru-RU-DmitryNeural`, `ja-JP-KeitaNeural`, `pl-PL-ZofiaNeural`).
  - Bezpiecznik kosztów `estimatePrefetchCost` + sekwencyjne `prefetchAllAudio` z backoffem HTTP 429 i anulowaniem (`lib/features/collections/presentation/prefetch_audio_dialog.dart`).
- **Centralny `SettingsScreen`:** `lib/features/settings/presentation/screens/settings_screen.dart` oraz `appSettingsProvider` / `localApiKeysProvider` (`lib/features/settings/providers/app_settings_controller.dart`).
- **Poprawki wielojęzyczności:** przekazanie `targetLanguageCode` w `FocusModeScreen`, zachowanie cyrylicy w `SentenceDisplayLines`, dynamiczny wybór języków w `AudioSettingsSheet`, etykieta źródła dla `isNativeAudio`.

#### 2. Klient Oracle Cloud / Second Brain Sync (Faza 3)
- **Modele i serwis:** `lib/core/models/oracle_island_models.dart` (`OracleHealthStatus`, `OracleReadyIsland`, `OracleJobStatus`, `OracleIslandManifest`, `OracleApiException`) oraz `lib/core/services/oracle/oracle_island_service.dart` (autoryzacja Bearer, sprawdzanie `/health` + `/ready`, zlecenia URL i pliku lokalnego na desktopie, atomowe pobieranie audio bez kolizji nazw: `audio_cache/native_{safeIslandId}_{safeFilename}` oraz `accent_clips/warmup_{safeIslandId}_{safeFilename}`, zachowanie istniejących ocen/reps przy aktualizacji wyspy).
- **UI i stan:** `lib/features/oracle_sync/providers/oracle_sync_controller.dart`, `lib/features/oracle_sync/presentation/screens/oracle_islands_screen.dart`, przycisk „Testuj połączenie” w `SettingsScreen` oraz integracja w `CollectionsScreen` pod flagą `enableOracleSync`.
- **Ochrona danych:** `SentenceCollection.warmupAudioPath`, `Sentence.isNativeAudio` i `Sentence.audioSourceLabel`.

#### 3. Accent Lab — Looper A–B, Idole i Lustro A/B (Faza 4)
- **Modele i repozytorium:** `lib/core/models/accent_idol.dart` (`AccentIdol`, `AccentClipBookmark`, `AccentExternalLink`) oraz `lib/data/repositories/accent_idol_repository.dart` (`{Documents}/accent/accent_idols.json`, atomowy import lokalnych klipów do `accent_clips/` z blokadą path traversal).
- **Silnik Loopera A–B:** `AudioPlaybackService.probeFileDuration` oraz cross-platform `playClipSegmentUntilComplete` (`ClippingAudioSource` na mobile + fallback `seek`/`positionStream`/watchdog `Timer` dla Windowsa), plus `AudioRecordingService.startRecordingToPath` dla nadpisywalnego nagrania `user_recordings/accent_mirror_latest.m4a`.
- **Kontroler i UI:** `lib/features/accent_lab/providers/accent_idols_controller.dart`, `lib/features/accent_lab/providers/accent_looper_controller.dart` (tryby `Chorusing` / `Shadowing`, precyzyjne docięcie A–B, Lustro A/B `playingIdol` ⇄ `playingUser`), `lib/features/accent_lab/presentation/screens/accent_lab_screen.dart`.
- **Izolacja audio i skróty:** dwukierunkowe zatrzymywanie odtwarzania między `PracticeSessionNotifier` a `AccentLooperController`, warunkowa zakładka `Akcent` w `MainNavigationScreen` (`enableAccentLab`) oraz skrót „Rozgrzewka akcentowa” w `PracticeSessionScreen`.

#### 4. Telemetria, Smart Session Launcher i AI Coach (Faza 5)
- **Telemetria lokalna:** `lib/core/models/session_telemetry.dart` (`RatingChangeEvent` z `delta`, `isRegression`, `isMasteryLoss` dla `5★ → <4★`, `SessionSelfAssessment`, `CompletedSessionLog`) oraz `lib/data/repositories/session_log_repository.dart` (`{Documents}/logs/session_logs.json`).
- **Smart Session Launcher i ochrona kolekcji:** `lib/features/practice/session_preset.dart` (`SessionPreset`), rozszerzenie `PracticeSessionNotifier.startSession` o `focusSentenceIds`, `preset` i `sentenceOwnerCollectionIds` — oceny i powtórzenia aktualizują wyłącznie pojedyncze zdanie w `CollectionRepository.updateSentence(ownerCollectionId, updated)` bez nadpisywania reszty kolekcji.
- **Samoocena po sesji:** `lib/features/practice/presentation/widgets/session_self_assessment_sheet.dart` oraz `PopScope` w `PracticeSessionScreen` (aktywne wyłącznie przy `enableAiCoach == true`).
- **AI Coach:** `lib/core/models/ai_coach_models.dart` (`NextSessionPlan`, `AiCoachReport`), `lib/data/repositories/ai_report_repository.dart` (`{Documents}/logs/ai_reports.json`), `lib/core/services/ai_coach/ai_coach_context_builder.dart` (zanonimizowany kontekst bez sekretów i absolutnych ścieżek dyskowych), `lib/core/services/ai_coach/ai_coach_service.dart`, `lib/features/ai_coach/providers/ai_coach_controller.dart` (`resolveLaunchTarget` także dla sesji przekrojowych z kilku kolekcji) i `lib/features/ai_coach/presentation/screens/ai_coach_screen.dart` (Oracle + tryb darmowy Kopiuj JSON / Wklej plan JSON).
- **Nawigacja:** responsywny pasek `BottomNavigationBarType.fixed` obsługujący do 6 zakładek bez przepełnienia na ekranach `375x812`.

#### 5. Przygotowanie wydania v2.0.0+6 i TestFlight CI
- Podbito wersję w `pubspec.yaml` do `2.0.0+6`.
- Zaktualizowano `ios/Runner/Info.plist`: dodano `ITSAppUsesNonExemptEncryption = false` oraz usunięto `voip` z `UIBackgroundModes` (zostawiając `audio`).
- Zaktualizowano `.github/workflows/build_ios.yml` dla wydania `v2.0.0` (dodano bramkę `flutter test --reporter=compact`).
- Dodano `.github/workflows/deploy_testflight.yml` oraz `docs/TESTFLIGHT_SETUP.md`.
- Pokrycie testami: **165/165 testów przechodzi** (w tym nowe pakiety `test/v2_phase1_foundations_test.dart`, `test/v2_phase3_oracle_sync_test.dart`, `test/v2_phase4_accent_lab_test.dart`, `test/v2_phase5_telemetry_ai_coach_test.dart`), `flutter analyze` — `0` błędów.
