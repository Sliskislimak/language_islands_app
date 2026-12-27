# Architektura SaaS-Ready (Ports & Adapters) i Atomowy Skarbiec Native (`native_vault.json`)

Dokument opisuje fundament domenowy, abstrakcję sieciową backendu mediów, warstwę uprawnień (*Feature Entitlements*) oraz lokalny, wielopoziomowy Skarbiec Native w aplikacji `language_islands_app` (gałąź `feat/learning-engine`).

## Status etapów wdrożenia

| Etap | Zakres | Status |
|---|---|---|
| **Etap F1 — Fundament domenowy, Ports & Adapters, Entitlements, Skarbiec Native** | Kontrakt DTO (`media_backend_models.dart`), port `MediaProcessingBackend` + adaptery (`SelfHostedMediaBackend`, `OfflineNoopMediaBackend`), `FeatureAccessPolicy` + `BackendMode`, atomowe repozytorium `NativeVaultRepository` (`{Documents}/accent/native_vault.json`), providery Riverpod i testy jednostkowe. | **ZREALIZOWANY** |
| **Etap F2 — Interfejs `Accent Lab` (Transkrypcje, Podgląd Skarbca, Cięcie na żądanie)** | Generator promptu 0-LLM (`TranscriptPromptBuilder`), walidator JSON (`NativeVaultImporter`), kontroler `NativeVaultController` oraz zakładka `Skarbiec` (`NativeVaultTab`) w `AccentLabScreen` z obsługą wyboru CEFR (`A1`–`B2`), pętli akcentowych i cięcia on-demand (`requestSlice` → `downloadIslandOffline` → `markActivated`). | **ZREALIZOWANY** |
| **Etap F3 — System awansu CEFR (*i+1 Promotion Engine*)** | Detektor gotowości `LevelUpDetector`, 3-blokowy generator promptu 0-LLM (`LevelUpPromptBuilder`), importer dual-output `level_up_plan_v1` (`LevelUpPlanImporter`), persystencja `dismissedLevelUpKeys` w `native_vault.json`, kontroler `LevelUpController` oraz dyskretny baner SDT `LevelUpVaultBanner` w `CollectionsScreen`. | **ZREALIZOWANY** |

---

## 1. Architektura heksagonalna (*Ports & Adapters*) i gotowość SaaS

W celu odseparowania logiki nauki języka (domeny) od konkretnej infrastruktury serwerowej (prywatnego serwera self-hosted) oraz przygotowania bezbolesnej migracji do przyszłego modelu SaaS / subskrypcji Premium zastosowano wzorzec **Architektury Heksagonalnej (*Ports & Adapters*)** (Cockburn, 2005) oraz zasadę odwrócenia zależności z *Clean Architecture* (Martin, 2017):

```mermaid
flowchart LR
  Domain["Domena nauki i UI (Accent Lab / Skarbiec / FSRS)"]
  PortMedia["Port: MediaProcessingBackend"]
  PortPolicy["Port: FeatureAccessPolicy"]
  AdapterSelf["Adapter: SelfHostedMediaBackend (/api/transcripts/* + delegacja do OracleIslandService)"]
  AdapterOffline["Adapter: OfflineNoopMediaBackend (100% Offline-Only)"]
  AdapterCloud["Przyszły adapter: ManagedCloudMediaBackend (SaaS Pro)"]
  PolicyLocal["LocalFeatureFlagEntitlements (AppSettings + LocalApiKeys + Pro stub)"]

  Domain --> PortMedia
  Domain --> PortPolicy
  PortMedia --> AdapterSelf
  PortMedia --> AdapterOffline
  PortMedia -.-> AdapterCloud
  PortPolicy --> PolicyLocal
```

### 1.1 Port `MediaProcessingBackend` i neutralne DTO
- Warstwa domenowa korzysta wyłącznie z neutralnych, niemutowalnych modeli w `lib/core/models/media_backend_models.dart` (`MediaBackendCapabilities`, `TranscriptSegment`, `RemoteTranscriptSummary`, `RemoteTranscript`, `TranscriptJobStatus`, `TranscriptSliceRequest`, `TranscriptSliceResult`, `MediaBackendException`) — bez nazw konkretnego dostawcy serwera.
- `MediaBackendCapabilities.fromMap` zachowuje **pełną wsteczną kompatybilność**: odczytuje tablicę `"capabilities"` z nowszego endpointu `/api/islands/health`, a w przypadku starszego serwera (brak pola `"capabilities"`) bezpiecznie wnioskuje `supportsIslands = true`, `supportsTranscripts = false`, `supportsSlice = false`, `supportsCoach = (coach_enabled == true)`.
- `SelfHostedMediaBackend` implementuje pełny kontrakt `/api/transcripts/*` (`jobs`, `list`, `fetch`, `delete`, `slice`) z kodowaniem segmentów ścieżki (`Uri.encodeComponent`), mapowaniem `404` → `MediaBackendErrorType.unsupportedCapability` oraz redakcją tokenów autoryzacji z treści wyjątków. Dla uniknięcia duplikacji logiki pobierania i zapisu plików audio deleguje `listReadyIslands()` oraz `downloadIslandOffline()` do zachowanego w pełni wstecznie kompatybilnego `OracleIslandService`.
- `OfflineNoopMediaBackend` eliminuje konieczność rozproszonych sprawdzeń `null` w trybie `BackendMode.offlineOnly`, gwarantując deterministyczne odpowiedzi offline.

### 1.2 Warstwa uprawnień `FeatureAccessPolicy` i `BackendMode`
- `BackendMode` (`offlineOnly`, `selfHosted`, `managedCloudPro`) jest przechowywane opcjonalnie w `AppSettings` z w pełni wstecznie kompatybilnym getterem `effectiveBackendMode` (dla starszych plików `app_settings.json` bez pola `backendMode` wyprowadza `selfHosted`, gdy `enableOracleSync == true`, lub `offlineOnly` w przeciwnym razie).
- `LocalFeatureFlagEntitlements` rozstrzyga dostępność funkcji chmurowych (`cloudTranscriptionAccess`, `cloudAudioSlicingAccess`, `cloudIslandsSyncAccess`, `cloudAiCoachAccess`) na podstawie aktywnego trybu, flag, konfiguracji URL/tokena oraz flagi subskrypcji Pro (`hasActiveProSubscription`, domyślnie `false` — przygotowanie pod StoreKit / RevenueCat).
- `offlineNativeVaultAccess` pozostaje **zawsze dostępne** (`FeatureAccessStatus.available`) niezależnie od trybu sieciowego, utrzymując gwarancję 100% *offline-first*.

---

## 2. Atomowy Skarbiec Native (`native_vault.json`) i zasada *Comprehensible Input (i+1)*

### 2.1 Uzasadnienie badawcze (Krashen, 1982)
Zgodnie z hipotezą *Input Hypothesis* ($i + 1$) sformułowaną przez Krashena (1982), przyswajanie języka zachodzi najefektywniej, gdy materiał językowy wykracza nieznacznie ponad bieżący poziom kompetencji uczącego się ($i$). Autentyczne nagrania native (podcasty, wywiady, vlogi) naturalnie zawierają mieszankę struktur od poziomu `A1` aż po `B2`/`C1`.

Bezpośrednie wstrzyknięcie wszystkich wyekstrahowanych zdań z całego nagrania do aktywnego harmonogramu FSRS-6 prowadziłoby do przeciążenia pamięci roboczej, wzrostu liczby błędów (*lapses*) i degradacji retencji. **Skarbiec Native (`native_vault.json`)** rozwiązuje ten problem architektonicznie:
- przechowuje wyekstrahowane zdania (`VaultSentenceItem`) oraz pętle fonetyczne (`VaultAccentLoop`) w stanie uśpionym (`VaultItemStatus.vaulted`), **całkowicie poza harmonogramem FSRS-6**,
- taguje każdy wpis znormalizowanym kodem języka (`languageCode`) oraz poziomem `cefrLevel` (`A1`–`B2`),
- pozwala w kolejnych etapach (F2/F3) na selektywne wycinanie klipów audio i awansowanie wyłącznie partii dopasowanych do bieżącego poziomu $i+1$, oznaczając je jako `VaultItemStatus.activated` z referencją `activatedCollectionId`.

### 2.2 Schemat i inwarianty trwałości `NativeVaultRepository`
- **Lokalizacja:** `{Documents}/accent/native_vault.json` (ściśle lokalny plik, wykluczony z GitHub Gist Sync w `RemoteDatabaseRepository`).
- **Serializacja i współbieżność:** wszystkie operacje I/O przechodzą przez wewnętrzną kolejkę asynchroniczną `_enqueue`, eliminując wyścigi przy współbieżnych zapisach.
- **Zapis atomowy i odzysk awaryjny:** zapis trafia najpierw do `native_vault.json.tmp` (`flush: true`), poprzednia poprawna wersja jest przenoszona do `native_vault.json.bak`, a następnie `.tmp` jest atomowo przemianowywany na `native_vault.json`. W przypadku uszkodzenia pliku głównego (błąd I/O lub uszkodzony JSON) `loadVault()` automatycznie odzyskuje ostatni poprawny stan z `.bak`.
- **Idempotentny import (`upsertSentences`):** deduplikacja po `vaultId` przy domyślnym `preserveActivatedState = true` gwarantuje, że ponowny import transkrypcji nie cofnie statusu `activated` ani powiązania `activatedCollectionId`.
- **Izolacja językowa i kaskadowe czyszczenie:** zapytania `getSentences` i `countByCefrLevel` ściśle filtrują po `languageCode` (lowercase) i `cefrLevel` (uppercase), a `deleteByTranscriptId` atomowo usuwa powiązane zdania i pętle akcentowe danego źródła.

---

## 3. Deterministyczny przepływ 0-LLM i cięcie audio na żądanie (Etap F2)

W Etapie F2 wdrożono pełny, pozbawiony ukrytych kosztów API przepływ pracy dla materiałów native:

1. **Generator promptu wielopoziomowego (`TranscriptPromptBuilder`):** deterministycznie (0 tokenów API) składa ponumerowaną transkrypcję `[#n] [startMs-endMs] tekst`, reguły fonetyczne dopasowane do języka (`ru`: `ё`, akcent WIELKIMI literami, akanie/ikanie i ubezdźwięcznienia; `ja`: kana/romaji), opcjonalne ślepe punkty aktywnego idola (`userBlindSpots`) oraz rygorystyczny zakaz wymyślania timestampów wraz ze schematem `native_vault_v1`.
2. **Ścisły importer i walidator (`NativeVaultImporter`):** parsuje czysty JSON oraz bloki markdown ````json ... ````, rozdziela zdania na `A1`–`B2` i `accentLoops`, odrzuca pojedyncze wpisy z niepoprawnym zakresem czasu (`startMs < 0`, `endMs <= startMs`, przekroczenie długości nagrania) bez przerywania importu poprawnych pozycji oraz generuje deterministyczne `vaultId` / `loopId`.
3. **Korzyść pamięciowa i ekonomiczna (Mobile Storage + $i+1$):** ciężkie nagrania źródłowe (podcasty/wywiady) nie są przechowywane w pamięci iPhone'a; na urządzenie trafiają dopiero wybrane przez użytkownika krótkie klipy wycięte na żądanie (`requestSlice` → `downloadIslandOffline` → `CollectionsController.saveCollection` → `NativeVaultRepository.markActivated`). Poziomy wyższe niż bieżące $i+1$ pozostają uśpione w lekkim pliku JSON (`native_vault.json`), a cały przepływ importu i przeglądania Skarbca działa w 100% offline.

---

## 4. System awansu CEFR, 3-blokowy prompt i ekonomika okna kontekstowego (Etap F3)

W finałowym **Etapie F3** domknięto pętlę *Comprehensible Input ($i+1$)* (Krashen, 1982) z poszanowaniem pełnej autonomii uczącego się (Ryan & Deci, 2000; Deci, Koestner & Ryan, 1999):

1. **Deterministyczny detektor gotowości (`LevelUpDetector`):** łączy postęp 12-etapowej roadmapy (`Etapy 5–8 → A2`, `9–11 → B1`, `12 → B2`) oraz rzeczywiste progi `LevelCalculator` (`comprehension`/`speaking`) z obecnością uśpionych zdań (`VaultItemStatus.vaulted`) w `native_vault.json`. Brak uśpionych zdań lub wcześniejsze odrzucenie klucza `"$lang:$cefr"` (`dismissedLevelUpKeys`) gwarantują brak zbędnych powiadomień.
2. **Ekonomika okna kontekstowego — 3-blokowy `LevelUpPromptBuilder`:**
   - **BLOK 1 (kompaktowy profil):** zamiast wklejać setki opanowanych zdań, przekazuje wyłącznie listę tytułów/tagów wysp, maks. 5 próbek opanowanych (sufit trudności) i maks. 8 próbek opornych/z regresją — minimalizując zużycie tokenów i kierując nowe zdania na słabe punkty.
   - **BLOK 2 (limit 60 linii ze Skarbca):** zwarty format `[vaultId] targetText — (sourceLabel / topicTag)` z twardym bezpiecznikiem `maxVaultItemsInBatch = 60` i informacją o kolejnej partii, co eliminuje duplikowanie istniejących zdań native.
   - **BLOK 3 (kontrakt dual-output `level_up_plan_v1`):** rozdziela wynik na `vaultPackages` (wyłącznie istniejące `vaultId` do cięcia na serwerze) oraz `ttsCollections` (nowe wyspy TTS wyłącznie na luki tematyczne, zapisywane w 100% offline).
3. **Nienachalny baner SDT (`LevelUpVaultBanner`):** ciemny kontener w stylu terminala (`AppTheme.surface`, zero konfetti/odznak/wymuszania) z 4 równorzędnymi akcjami (`Kopiuj prompt`, `Wklej plan`, `Otwórz Skarbiec`, `Później`).

---

## 5. Macierz powiązań (*Traceability Matrix*)

| Koncept inżynierski / badawczy | Pliki i klasy w `lib/` | Testy w `test/` |
|---|---|---|
| **Architektura heksagonalna — Port & Adaptery backendu mediów** (Cockburn, 2005; Martin, 2017) | `lib/core/models/media_backend_models.dart` (`MediaBackendCapabilities`, `TranscriptSegment`, `RemoteTranscriptSummary`, `RemoteTranscript`, `TranscriptJobStatus`, `TranscriptSliceRequest`, `TranscriptSliceResult`, `MediaBackendException`), `lib/core/services/media/media_processing_backend.dart` (`MediaProcessingBackend`), `lib/core/services/media/self_hosted_media_backend.dart` (`SelfHostedMediaBackend`), `lib/core/services/media/offline_noop_media_backend.dart` (`OfflineNoopMediaBackend`), `lib/core/providers/app_providers.dart` (`mediaProcessingBackendProvider`) | `test/native_vault_and_media_backend_test.dart` (grupa `MediaProcessingBackend`: capabilities modern + legacy, 401 bez wycieku tokena, 404 → `unsupportedCapability`, pełny cykl `/api/transcripts/*`, `OfflineNoopMediaBackend`) |
| **Gotowość SaaS i separacja polityki uprawnień (*Entitlements*)** (Martin, 2017) | `lib/core/services/entitlements/feature_access_policy.dart` (`BackendMode`, `FeatureAccessStatus`, `FeatureAccessDecision`, `FeatureAccessPolicy`, `LocalFeatureFlagEntitlements`), `lib/core/models/app_settings.dart` (`backendMode`, `effectiveBackendMode`), `lib/core/providers/app_providers.dart` (`featureAccessPolicyProvider`) | `test/native_vault_and_media_backend_test.dart` (grupa `FeatureAccessPolicy & AppSettings`: `offlineOnly`, `selfHosted`, `managedCloudPro`, wsteczna kompatybilność `AppSettings`) |
| **Comprehensible Input ($i+1$) — Wielopoziomowy uśpiony Skarbiec Native** (Krashen, 1982) | `lib/core/models/native_vault_models.dart` (`VaultItemStatus`, `VaultSentenceItem`, `VaultAccentLoop`, `NativeVaultData`), `lib/data/repositories/native_vault_repository.dart` (`NativeVaultRepository`), `lib/core/providers/app_providers.dart` (`nativeVaultRepositoryProvider`) | `test/native_vault_and_media_backend_test.dart` (grupa `NativeVaultRepository`: zapis atomowy i odzysk z `.bak`, współbieżność `_enqueue`, deduplikacja z zachowaniem `activated`, izolacja `languageCode` / `cefrLevel`, `countByCefrLevel`, `archiveSentences`, `deleteByTranscriptId`) |
| **Prywatność i izolacja od GitHub Gist Sync** | `lib/data/repositories/native_vault_repository.dart` (`{Documents}/accent/native_vault.json`), `lib/data/repositories/remote_database_repository.dart` (eksport wyłącznie `SentenceCollection`) | `test/native_vault_and_media_backend_test.dart` (grupa `GitHub Gist Sync Isolation`: weryfikacja braku `native_vault.json` i jego treści w payloadzie PATCH Gist) |
| **Deterministyczny generator promptu 0-LLM i ścisły walidator `native_vault_v1`** (Krashen, 1982; Thomson, 2018) | `lib/core/services/accent/transcript_prompt_builder.dart` (`TranscriptPromptBuilder`), `lib/core/services/accent/native_vault_importer.dart` (`NativeVaultImporter`, `NativeVaultImportResult`) | `test/transcript_prompt_and_vault_ui_test.dart` (grupy `TranscriptPromptBuilder`, `NativeVaultImporter`: segmenty `[#n]`, reguły RU, markdown JSON, odrzucanie błędnych timestampów, `FormatException`) |
| **Orkiestracja Skarbca, cięcie on-demand i UI w `Accent Lab` (SDT / Offline-First)** (Cockburn, 2005; Ryan & Deci, 2000) | `lib/features/accent_lab/providers/native_vault_controller.dart` (`NativeVaultController`, `NativeVaultState`), `lib/features/accent_lab/presentation/widgets/native_vault_tab.dart` (`NativeVaultTab`), `lib/features/accent_lab/presentation/screens/accent_lab_screen.dart` (zakładka `Skarbiec`) | `test/transcript_prompt_and_vault_ui_test.dart` (grupy `NativeVaultController`, `NativeVaultTab & AccentLabScreen`: przepływ `import` → `slice` → `download` → `markActivated`, tryb `offlineOnly`, brak overflow na `375x812`) |
| **System awansu CEFR ($i+1$), 3-blokowy prompt dual-output i baner SDT** (Krashen, 1982; Ryan & Deci, 2000; Deci, Koestner & Ryan, 1999) | `lib/core/models/native_vault_models.dart` (`dismissedLevelUpKeys`), `lib/data/repositories/native_vault_repository.dart` (`dismissLevelUpPrompt`, `resetLevelUpDismissal`), `lib/core/services/daily_plan/level_up_detector.dart` (`LevelUpDetector`, `LevelUpOpportunity`), `lib/core/services/accent/level_up_prompt_builder.dart` (`LevelUpPromptBuilder`, `LevelUpPromptInput`), `lib/core/services/accent/level_up_plan_importer.dart` (`LevelUpPlanImporter`, `LevelUpPlanImportResult`), `lib/features/collections/providers/level_up_controller.dart` (`levelUpOpportunityProvider`, `LevelUpController`), `lib/features/collections/presentation/widgets/level_up_vault_banner.dart` (`LevelUpVaultBanner`), `lib/features/collections/presentation/collections_screen.dart` | `test/level_up_prompt_and_banner_test.dart` (grupy `LevelUpDetector`, `LevelUpPromptBuilder`, `LevelUpPlanImporter`, `LevelUpVaultBanner`: progi etapów i metryk, `dismissedLevelUpKeys`, limit 60 linii, redakcja sekretów, dual-output offline import TTS, brak overflow na `375x812`) |

---

## 6. Bibliografia (*References*)

1. Cockburn, A. (2005). *Hexagonal architecture (Ports and Adapters)*. https://alistair.cockburn.us/hexagonal-architecture/
2. Martin, R. C. (2017). *Clean Architecture: A Craftsman's Guide to Software Structure and Design*. Prentice Hall. ISBN: 978-0-13-449416-6.
3. Krashen, S. D. (1982). *Principles and Practice in Second Language Acquisition*. Pergamon Press. ISBN: 978-0-08-028628-0. https://www.sdkrashen.com/content/books/principles_and_practice.pdf
4. Thomson, R. I. (2018). *High Variability [Pronunciation] Training (HVPT): A Proven Technique About Which Every Language Teacher and Learner Ought to Know*. Journal of Second Language Pronunciation, 4(2), 208-231. DOI: `10.1075/jslp.17038.tho` https://benjamins.com/catalog/jslp.17038.tho
5. Ryan, R. M., & Deci, E. L. (2000). *Self-Determination Theory and the Facilitation of Intrinsic Motivation, Social Development, and Well-Being*. American Psychologist, 55(1), 68-78. DOI: `10.1037/0003-066X.55.1.68` https://pubmed.ncbi.nlm.nih.gov/11392867/
6. Deci, E. L., Koestner, R., & Ryan, R. M. (1999). *A meta-analytic review of experiments examining the effects of extrinsic rewards on intrinsic motivation*. Psychological Bulletin, 125(6), 627-668. DOI: `10.1037/0033-2909.125.6.627` https://pubmed.ncbi.nlm.nih.gov/10589297/
