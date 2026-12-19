# Language Islands (`language_islands_app`) — v2.0.0+6

Minimalistyczna, bezgamifikacyjna aplikacja Flutter (iOS / Android / Windows) do nauki języków metodą **Language Islands**, **Shadowing**, **Active Recall** oraz **Accent Lab**.

---

## 📱 Pobieranie i instalacja (iPhone / iOS)

- 📖 **Tutorial instalacji krok po kroku (SideStore + konfiguracja):** [Otwórz poradnik instalacji](https://sliskislimak.github.io/language_islands_app/)
- ⬇️ **Bezpośrednie pobieranie aplikacji (`.ipa`):** [Pobierz najnowszą wersję `Runner.ipa`](https://github.com/Sliskislimak/language_islands_app/releases/latest/download/Runner.ipa) *(kliknięcie od razu rozpoczyna pobieranie pliku `.ipa`)*
- 📦 **Lista wszystkich wydań i historia zmian:** [Strona wydań](https://sliskislimak.github.io/language_islands_app/releases.html)
- 🚀 **Konfiguracja wysyłki do Apple TestFlight:** [TESTFLIGHT_SETUP.md](docs/TESTFLIGHT_SETUP.md)
- 📝 **Pełna historia zmian v2.0.0+6:** [CHANGELOG.md](CHANGELOG.md)

---

## ✨ Najważniejsze funkcje wersji v2.0.0+6

1. **Centralny `SettingsScreen` i Feature Flags (`AppSettings` / `LocalApiKeys`):**
   - Niezależne włączanie/wyłączanie modułów (`enableAccentLab`, `enableOracleSync`, `enableAiCoach`).
   - Klucze API i tokeny przechowywane wyłącznie lokalnie w `{Documents}/settings/api_keys.local.json` (nigdy w `app_settings.json` ani GitHub Gist).
2. **Wielodostawcowy silnik TTS (BYOK) + bezpiecznik kosztów:**
   - Dostawcy w `lib/core/services/tts/`: **Edge TTS (darmowy, w tym `ru-RU-DmitryNeural`, `ja-JP-KeitaNeural`, `pl-PL-ZofiaNeural`)**, **Azure Speech**, **ElevenLabs** (pobieranie głosów z konta, `eleven_multilingual_v2` / `eleven_flash_v2_5`) oraz **OpenAI-Compatible** (`/audio/speech`).
   - Niezależny profil głosowy dla lektora tłumaczeń oraz okno szacowania liczby znaków przed masowym pobieraniem offline (`prefetchAllAudio`).
   - Ścieżki audio w JSON zapisywane relatywnie przez `AudioPathResolver` z odzyskiwaniem starych ścieżek kontenera iOS; nagrania `isNativeAudio` i użytkownika nigdy nie są nadpisywane przez TTS.
3. **Oracle Cloud / Second Brain Sync (`lib/features/oracle_sync/`):**
   - Pobieranie gotowych wysp z prawdziwym audio `native` (`audio_cache/native_{islandId}_{file}`) i klipami rozgrzewkowymi (`accent_clips/warmup_{islandId}_{file}`), bez nadpisywania lokalnych ocen i `totalReps`.
   - Zlecanie nowych wysp z linku audio lub pliku lokalnego (desktop) + przycisk **„Testuj połączenie”** w Ustawieniach.
4. **Accent Lab (`lib/features/accent_lab/`):**
   - Profile Idoli z listą „ślepych punktów”, linkami źródłowymi i zakładkami fragmentów.
   - Precyzyjny Looper A–B (`Chorusing` / `Shadowing`, prędkość `0.6x–1.2x`, przycinanie co `0.1s`/`0.5s`) oraz **Lustro A/B** (nagranie próbki użytkownika i naprzemienne porównanie Idol ⇄ Ty).
5. **Telemetria regresji gwiazdek, Smart Session Launcher i AI Coach (`lib/features/ai_coach/`):**
   - Rejestr sesji w `{Documents}/logs/session_logs.json` (wykrywanie spadków i utrat opanowania `5★↓`, opcjonalna samoocena po sesji).
   - Generowanie raportów dynamiki i planów sesji przez Oracle (`/api/coach/analyze`) lub tryb offline (**Kopiuj JSON + prompt** / **Wklej plan JSON**).
   - **Smart Session Launcher** uruchamiający celowane i przekrojowe sesje (`focusSentenceIds`, `SessionPreset`, `sentenceOwnerCollectionIds`) z bezpieczną aktualizacją pojedynczych zdań w `CollectionRepository`.

---

## 🛠️ Mapa katalogów dla deweloperów i agentów AI

- `lib/core/models/` — niemutowalne modele domenowe (`Sentence`, `SentenceCollection`, `AppSettings`, `LocalApiKeys`, `TtsVoiceProfile`, `OracleReadyIsland`, `AccentIdol`, `CompletedSessionLog`, `NextSessionPlan`).
- `lib/core/services/tts/` — wielodostawcowy silnik TTS (`TtsProvider` + implementacje).
- `lib/core/services/oracle/` — klient `OracleIslandService` dla workera Audio Island Worker.
- `lib/core/services/ai_coach/` — `AiCoachContextBuilder` i `AiCoachService`.
- `lib/core/services/audio_path_resolver.dart`, `audio_playback_service.dart`, `audio_recording_service.dart` — ścieżki relatywne, odtwarzanie z keep-alive w tle i wycinki A–B.
- `lib/data/repositories/` — repozytoria offline-first z kolejką `_enqueue` i zapisem atomowym (`.tmp` → `.bak` → rename).
- `lib/features/` — ekrany i kontrolery Riverpod (`collections`, `practice`, `settings`, `oracle_sync`, `accent_lab`, `ai_coach`, `hiragana`, `cyrillic`, `kanji`, `metrics`).
- `ios/` — projekt iOS oparty wyłącznie o **Swift Package Manager** (brak `ios/Podfile`; w `Info.plist` skonfigurowano `UIBackgroundModes: [audio]` oraz `ITSAppUsesNonExemptEncryption = false`).

---

## ✅ Weryfikacja lokalna

```bash
flutter pub get
flutter analyze
flutter test --reporter=compact
```
