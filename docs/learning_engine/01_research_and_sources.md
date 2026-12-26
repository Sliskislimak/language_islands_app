# Research 7 zagadnień — źródła naukowe, projekty open-source i parametry pod implementację w Darcie

Dokument zawiera zweryfikowany przegląd badań naukowych (z bezpośrednimi linkami do otwartych PDF-ów, PubMed Central, ACL Anthology, Cambridge Core oraz ResearchGate), aktywnych projektów open-source oraz parametrów inżynierskich stanowiących podstawę naukową dla Adaptacyjnego Silnika Nauki w aplikacji `language_islands_app`.

> **Uwaga metodologiczna:** Dokumentację pakietów `fsrs` i `fsrs_dart` na `pub.dev` zweryfikowano bezpośrednio w dokumentacji pakietów. Informacje o repozytoriach Open Spaced Repetition i benchmarku uzupełniono z oficjalnej strony benchmarku (`expertium.github.io/Benchmark.html`) oraz oficjalnych wiki projektu.

---

## 1. Algorytm FSRS i model pamięci DSR (silnik powtórek dla `Speaking`)

### Badania naukowe i dokumentacja algorytmu
- **Ye, J., Su, J., & Cao, Y. (2022).** *A Stochastic Shortest Path Algorithm for Optimizing Spaced Repetition Scheduling.* ACM SIGKDD 2022, s. 4381–4390 (model pamięci oparty na ok. 220 mln logów z MaiMemo, algorytm SSP-MMC — źródło rodziny FSRS):
  - [ResearchGate (PDF)](https://www.researchgate.net/publication/369233423_A_Stochastic_Shortest_Path_Algorithm_for_Optimizing_Spaced_Repetition_Scheduling)
- **Open Spaced Repetition — specyfikacja matematyczna modelu DSR i FSRS-6:**
  - [The Algorithm (Wiki — awesome-fsrs)](https://github.com/open-spaced-repetition/awesome-fsrs/wiki/The-Algorithm)
  - [The Algorithm (Wiki — fsrs4anki)](https://github.com/open-spaced-repetition/fsrs4anki/wiki/The-Algorithm)
  - [ABC of FSRS (Wiki)](https://github.com/open-spaced-repetition/awesome-fsrs/wiki/ABC-of-FSRS)
- **Porównanie algorytmów SRS (FSRS vs SM-2, HLR, DASH, Ebisu, ACT-R na logach powtórek):**
  - [Benchmark of Spaced Repetition Algorithms (Expertium)](https://expertium.github.io/Benchmark.html)
  - [open-spaced-repetition/srs-benchmark](https://github.com/open-spaced-repetition/srs-benchmark)

### Projekty open-source (kod i pakiety)
- **`package:fsrs` (czysty Dart — wybrany ze względu na wymóg iOS SPM bez `ios/Podfile`):**
  - [pub.dev/packages/fsrs](https://pub.dev/packages/fsrs) (wersja `2.0.1`, licencja MIT, jedyna zależność: `meta`, zero FFI/natywnego kodu, wsparcie iOS/Android/Web/Desktop)
  - [API `Scheduler`](https://pub.dev/documentation/fsrs/latest/fsrs/Scheduler-class.html) | [API `State`](https://pub.dev/documentation/fsrs/latest/fsrs/State.html)
  - Repozytorium: [open-spaced-repetition/dart-fsrs](https://github.com/open-spaced-repetition/dart-fsrs) (port `py-fsrs`, implementuje **FSRS-6** z 21 domyślnymi parametrami)
- **`package:fsrs_dart` (FFI / Rust — odrzucony dla v1 z powodu ciężkich zależności natywnych):**
  - [pub.dev/packages/fsrs_dart](https://pub.dev/packages/fsrs_dart) (wiązania FFI do `fsrs-rs`, wymaga `native_toolchain_rust` i `ffi`, brak wsparcia dla `web`)
- **Ekosystem Open Spaced Repetition:**
  - [open-spaced-repetition/srs-simulator](https://github.com/open-spaced-repetition/srs-simulator) — symulator zachowań użytkownika i kolejkowania kart
  - [open-spaced-repetition/fsrs-rs](https://github.com/open-spaced-repetition/fsrs-rs) — referencyjna implementacja Rust (Scheduler + Optimizer)
  - [open-spaced-repetition/awesome-fsrs](https://github.com/open-spaced-repetition/awesome-fsrs) — kuratorowana lista wdrożeń i publikacji

### Kluczowe fakty i parametry pod implementację w Darcie
1. **Model i API `package:fsrs` (`2.0.1`, FSRS-6):**
   - `Scheduler` przyjmuje: `parameters` (domyślnie 21 wag `defaultParameters`), `desiredRetention = 0.9` (zalecany zakres wg dokumentacji OSR: `0.70`–`0.97`), `learningSteps = const [Duration(minutes: 1), Duration(minutes: 10)]`, `relearningSteps = const [Duration(minutes: 10)]`, `maximumInterval = 36500`, `enableFuzzing = true`.
   - Metody: `reviewCard(card, rating, reviewDateTime: ..., reviewDuration: ...)` zwraca rekord `({Card card, ReviewLog reviewLog})`; `getCardRetrievability(card, currentDateTime: ...)` zwraca `double` (prawdopodobieństwo przypomnienia $R \in [0, 1]$).
   - Stany karty (`State`): `State.learning` (`1`), `State.review` (`2`), `State.relearning` (`3`).
   - Oceny (`Rating`): `Rating.again` (`1`), `Rating.hard` (`2`), `Rating.good` (`3`), `Rating.easy` (`4`).
   - **Serializacja JSON i strefy czasowe:** serializacja odbywa się przez `toMap()` / `fromMap(Map<String, dynamic>)`. Pakiet wymaga wyłącznie strefy czasowej **UTC** (w przeciwnym razie rzuca `ArgumentError`).
2. **Progi i fallback:**
   - Domyślne `desiredRetention = 0.90`; priorytetyzacja należnych kart wg najniższego `getCardRetrievability`.
   - Fallback: brak zapisanej karty FSRS → inicjalizacja nowej karty w `State.learning` (UTC).
3. **Zakres poza v1:** lokalne trenowanie/optymalizacja 21 wag na urządzeniu (używane są `defaultParameters` FSRS-6) oraz migracja do wiązań Rust/FFI (`fsrs_dart`).

---

## 2. Czas reakcji jako miara automatyzmu (system ARTS i SlimStampen)

### Badania naukowe
- **Kellman, P. J. (2013).** *Adaptive and Perceptual Learning Technologies in Medical Education and Training.* *Military Medicine*, 178(suppl_10), 98–106. DOI: `10.7205/MILMED-D-13-00218`:
  - [Oxford Academic (HTML)](https://academic.oup.com/milmed/article/178/suppl_10/98/4344789) | [Direct Open PDF](https://academic.oup.com/milmed/article-pdf/178/suppl_10/98/21146325/milmed-d-13-00218.pdf) | [PubMed](https://pubmed.ncbi.nlm.nih.gov/24084310)
- **Mettler, E., Massey, C. M., & Kellman, P. J. (2011).** *Improving Adaptive Learning Technology through the Use of Response Times.* Proceedings of the 33rd Annual Conference of the Cognitive Science Society, s. 2532–2537:
  - [ERIC (ED549436)](https://eric.ed.gov/?id=ED549436)
- **Mettler, E., Massey, C. M., & Kellman, P. J. (2016).** *A Comparison of Adaptive and Fixed Schedules of Practice.* *Journal of Experimental Psychology: General* (pełny opis równania priorytetu ARTS, parametru *Enforced Delay* $D$ oraz wagi czasu reakcji):
  - [PubMed Central — pełny tekst (PMC6028005)](https://pmc.ncbi.nlm.nih.gov/articles/PMC6028005/)
- **Kellman, P. J., & Krasne, S. (2018).** *Accelerating expertise: Perceptual and adaptive learning technology in medical learning.* *Medical Teacher* (mechanizm *Category Retirement / Mastery Criteria*):
  - [PubMed Central — pełny tekst (PMC6584026)](https://pmc.ncbi.nlm.nih.gov/articles/PMC6584026/)
- **Mettler, E., & Kellman, P. J. (2014/2018).** *Adaptive Response-Time-based Category Sequencing in Perceptual Learning*:
  - [PubMed Central — pełny tekst (PMC6124487)](https://pmc.ncbi.nlm.nih.gov/articles/PMC6124487/)
- **Wilschut, T., Sense, F., van der Velde, M., Fountas, Z., Maaß, S. C., & van Rijn, H. (2021).** *Benefits of Adaptive Learning Transfer From Typing-Based Learning to Speech-Based Learning* (badanie na modelu SlimStampen/ACT-R potwierdzające, że **czas reakcji w mowie — voice onset time — jeszcze trafniej niż pisanie przewiduje siłę śladu pamięciowego**, AUC 0.85 vs 0.76):
  - [PubMed Central — pełny tekst (PMC8689065)](https://pmc.ncbi.nlm.nih.gov/articles/PMC8689065/)

### Projekty open-source (algorytmy RT-based)
- **SlimStampen / VanRijnLab:**
  - [github.com/VanRijnLab](https://github.com/VanRijnLab) (publiczne implementacje JavaScript SlimStampen / jsPsych)
  - [github.com/SlimStampen/rof-embeddings](https://github.com/SlimStampen/rof-embeddings) (estymacja *Rate of Forgetting* z czasów reakcji dla słownictwa)

### Kluczowe parametry pod implementację w Darcie
1. **Dane do zapisu:** `revealLatencyMs` (czas od pojawienia się bodźca do ręcznego odsłonięcia odpowiedzi) w rekordzie zdarzenia oceny `RatingChangeEvent` oraz `lastRevealLatencyMs` w `FsrsCardRecord`.
2. **Progi i reguły ARTS:**
   - **Degradacja oceny przy długim RT:** poprawna, ale wolna odpowiedź wskazuje na słabą siłę śladu pamięciowego. Startowa heurystyka adaptowana do długości zdania: `max(2500, wordCount * 400).clamp(2500, 4500)` ms — przekroczenie degraduje ręczne `5★` (`Rating.easy`) do `Rating.good` w FSRS.
   - **Enforced Delay ($D$):** po błędzie (`1–2★` / `Again`) karta dostaje priorytet powrotu w tej samej sesji, ale dopiero po wymuszonej liczbie kart pośrednich, aby opróżnić pamięć roboczą. W ARTS (PMC6028005) wymogiem jest $D \ge 1$; w praktyce dla Active Recall przyjęto startowo `D = 3` (z bezpiecznikiem `min(3, remainingAfterCurrent)` i limitem `maxEnforcedDelayReinforcements = 2` na zdanie).
   - **Mastery / Retirement:** docelowo trwałe wycofanie materiału wymaga spełnienia podwójnego kryterium (poprawności oraz szybkości).
3. **Fallback:** brak pomiaru `revealLatencyMs` (np. auto-reveal w pętli), wyjście aplikacji w tło (`AppLifecycleState`) albo wartość `> 30 000 ms` (przerwa/rozproszenie) → ignorowanie degradacji RT i pełne zaufanie do ręcznej oceny użytkownika.
4. **Zakres poza v1:** pełny model ACT-R z indywidualnym estymowaniem *Rate of Forgetting* (SlimStampen) oraz globalna dynamiczna konkurencja priorytetów ARTS między wszystkimi kartami naraz.

---

## 3. Regresja półtrwania i krzywa zapominania (HLR – Duolingo)

### Badania naukowe
- **Settles, B., & Meeder, B. (2016).** *A Trainable Spaced Repetition Model for Language Learning.* ACL 2016, s. 1848–1858:
  - [ACL Anthology (strona + darmowy PDF)](https://aclanthology.org/P16-1174/)
  - [Duolingo Research — bezpośredni PDF](https://research.duolingo.com/papers/settles.acl16.pdf)
- **Tabibian, B., Upadhyay, U., De, A., Zarezade, A., Schölkopf, B., & Gomez-Rodriguez, M. (2019).** *Enhancing Human Learning via Spaced Repetition Optimization* (algorytm *Memorize*, ewaluowany m.in. na zbiorze Duolingo HLR):
  - [arXiv (pełny HTML)](https://arxiv.org/html/1712.01856v2)

### Projekty open-source
- **Duolingo HLR (licencja MIT):** [github.com/duolingo/halflife-regression](https://github.com/duolingo/halflife-regression)
- **Ebisu (public domain, model bayesowski):** [github.com/fasiha/ebisu](https://github.com/fasiha/ebisu)

### Kluczowe parametry pod implementację w Darcie
1. **Wzór HLR:** $p = 2^{-\Delta / h}$, gdzie $\Delta$ oznacza czas od ostatniej powtórki, a okres półtrwania $h = 2^{\Theta \cdot x}$ zależy od historii prób oraz cech lingwistycznych wyrażenia.
2. **Zastosowanie w Kroku B (`ReturnAfterGapRule` i przyszłe wagi trudności):**
   - Po dłuższej przerwie (`returnAfterGapDays >= 3`) zamiast pokazywać ścianę zaległości, reguła ogranicza sesję rozruchową do krótkiego Shadowingu osłuchanej bazy i sortowanego wg `retrievability` Recallu (`0` nowych zdań).
   - Cechy lingwistyczne (długość zdania w słowach, złożenia) mogą w przyszłości zasilać inicjalne `Difficulty` bez nadpisywania rdzenia FSRS.
3. **Fallback:** brak historii przerw → standardowe kolejkowanie FSRS.
4. **Zakres poza v1:** trenowanie modelu HLR na cechach leksykalnych (benchmarki OSR pokazują przewagę predykcyjną FSRS nad HLR).

---

## 4. Konsolidacja snem w cyklu „wieczór → sen → rano”

### Badania naukowe
- **Mazza, S., Gerbier, E., Gustin, M.-P., Kasikci, Z., Koenig, O., Toppino, T. C., & Magnin, M. (2016).** *Relearn Faster and Retain Longer: Along With Practice, Sleep Makes Perfect.* *Psychological Science*, 27(10), 1321–1330. DOI: `10.1177/0956797616659930`:
  - [Pełny tekst PDF (repozytorium Hendrix College)](https://www.hendrix.edu/uploadedFiles/Academics/Faculty_Resources/2016_FFC/Learn%20then%20sleep.pdf)
  - [ResearchGate (rekord i abstrakt)](https://www.researchgate.net/publication/306246684_Relearn_Faster_and_Retain_Longer_Along_With_Practice_Sleep_Makes_Perfect)
- **Cepeda, N. J., Pashler, H., Vul, E., Wixted, J. T., & Rohrer, D. (2006).** *Distributed Practice in Verbal Recall Tasks: A Review and Quantitative Synthesis.* *Psychological Bulletin*, 132(3), 354–380 (meta-analiza 839 porównań w 317 eksperymentach):
  - [eScholarship UC (darmowy PDF)](https://escholarship.org/content/qt3rr6q10c/qt3rr6q10c.pdf)
  - [Augmenting Cognition (PDF)](https://augmentingcognition.com/assets/Cepeda2006.pdf) | [PubMed](https://pubmed.ncbi.nlm.nih.gov/16719566/)

### Kluczowe parametry pod implementację w Darcie (`DailyPlanEngine` — Krok B)
1. **Dane źródłowe:** znaczniki `startedAt` / `endedAt` sesji oraz `timestamp` ocen w `rating_history.json` (UTC + okno lokalnego harmonogramu).
2. **Progi czasowe (inspirowane Mazza et al., 2016):**
   - Okno konsolidacji: **`6–18` godzin** (domyślnie obejmuje wieczorne sesje z ostatnich 12–16 godzin; w badaniu Mazzy 12 h ze snem zmniejszyło liczbę powtórek do ponownego opanowania niemal o połowę i utrzymało przewagę po 6 miesiącach).
   - Poranny Zombi-Shadowing: zakaz sugerowania Active Recall jako propozycji głównej rano; kolejka zasysa przede wszystkim wieczorne regresje `<4★` oraz nowe zdania z poprzedniego wieczoru.
3. **Fallback:** brak wieczornej sesji w oknie `6–18 h` → pobranie ostatnio ćwiczonych `<4★` z ostatnich `72 h` lub kart o najniższym `retrievability`.
4. **Zakres poza v1:** integracja z trackerami snu (Apple Health / HealthKit).

---

## 5. Metapoznanie, iluzja kompetencji i *Delayed-JOL Effect*

### Badania naukowe
- **Nelson, T. O., & Dunlosky, J. (1991).** *When People's Judgments of Learning (JOLs) are Extremely Accurate at Predicting Subsequent Recall: The "Delayed-JOL Effect".* *Psychological Science*, 2(4), 267–270 (korelacja Gamma rośnie z ok. `+0.38` przy natychmiastowym JOL do ok. `+0.90` przy odroczonym JOL bez podglądu odpowiedzi):
  - [RetrievalPractice.org — bezpośredni PDF](https://pdf.retrievalpractice.org/metacognition/13_Nelson_Dunlosky_1991.pdf)
- **Dunlosky, J., & Nelson, T. O. (1994).** *Does the Sensitivity of Judgments of Learning (JOLs) to the Effects of Study Practice Depend on Whether the JOLs Are Immediate or Delayed?* (rozróżnienie *cue-only / target-absent* vs *cue-target*):
  - [Gwern archive — bezpośredni PDF](https://gwern.net/doc/psychology/spaced-repetition/1994-dunlosky.pdf)
- **Rhodes, M. G., & Tauber, S. K. (2011).** *The Influence of Delaying Judgments of Learning on Metacognitive Accuracy: A Meta-Analytic Review.* *Psychological Bulletin*:
  - [ResearchGate](https://www.researchgate.net/publication/49740681_The_Influence_of_Delaying_Judgments_of_Learning_on_Metacognitive_Accuracy_A_Meta-Analytic_Review) | [Tauber Lab Publications](https://www.tauberlab.com/Research/publications)
- **Koriat, A., & Bjork, R. A. (2005 / 2006).** *Illusions of Competence in Monitoring One's Knowledge During Study* (*JEP:LMC*, 2005 — *foresight bias*) oraz *Illusions of competence during study can be remedied by manipulations that enhance learners' sensitivity to retrieval conditions at test* (*Memory & Cognition*, 2006):
  - [Semantic Scholar (Koriat & Bjork 2005)](https://www.semanticscholar.org/paper/Illusions-of-competence-in-monitoring-one%27s-during-Koriat-Bjork/4d25bc4f205114d6026550814c8a78075728a4b5)
  - [ResearchGate (Koriat & Bjork 2006 PDF)](https://www.researchgate.net/publication/6669088_Illusions_of_competence_during_study_can_be_remedied_by_manipulations_that_enhance_learners'_sensitivity_to_retrieval_conditions_at_test)
- **Nowsze przeglądy open-access:**
  - [PMC12705826 (2025)](https://pmc.ncbi.nlm.nih.gov/articles/PMC12705826/) | [PMC10299460 (2023)](https://pmc.ncbi.nlm.nih.gov/articles/PMC10299460/) | [Bui et al. 2018 (PDF, K-State)](https://www.k-state.edu/memory/publications/pdfs/Buietal2017.pdf)

### Kluczowe parametry pod implementację w Darcie
1. **Reguły anty-iluzji kompetencji:**
   - **Twardy zakaz (wdrożone w Kroku A):** oceny w trybie *Shadowing* (odpowiedź/audio obecne) aktualizują wyłącznie `comprehensionScore` i **nigdy** nie modyfikują kart FSRS dla `Speaking`.
   - **Audyt `5★` (Krok B):** karty oznaczone `5★` bez kontaktu przez `>= 7` dni (`fiveStarAuditDays = 7`) kwalifikują się do odroczonej weryfikacji w trybie Active Recall (wyłącznie po samym bodźcu bez podglądu odpowiedzi).
2. **Fallback:** brak kliknięcia samooceny gwiazdkowej nie podnosi stanu karty FSRS.
3. **Zakres poza v1:** osobne ekrany z procentową skalą pewności siebie (0–100%).

---

## 6. Efekt Produkcji (*Production Effect*) oraz trening fonetyczny HVPT

### Badania naukowe — Production Effect
- **MacLeod, C. M., Gopie, N., Hourihan, K. L., Neary, K. R., & Ozubko, J. D. (2010).** *The Production Effect: Delineation of a Phenomenon.* *JEP:LMC*, 36(3), 671–685:
  - [University of Waterloo MACL — bezpośredni PDF](https://uwaterloo.ca/memory-attention-cognition-lab/sites/default/files/uploads/files/jep10.pdf)
  - [Lista PDF-ów laboratorium MacLeoda](https://uwaterloo.ca/memory-attention-cognition-lab/publications)
- **Icht, M., Mama, Y., & Algom, D. (2014).** *The production effect in memory: multiple species of distinctiveness.* *Frontiers in Psychology* (rozmycie efektu wyrazistości przy dużym udziale elementów głośnych — 20% / 50% / 80%):
  - [PubMed Central — pełny tekst (PMC4128297)](https://pmc.ncbi.nlm.nih.gov/articles/PMC4128297/)

### Badania naukowe — HVPT (*High Variability Phonetic Training*)
- **Uchihara, T., Karas, M., & Thomson, R. I. (2025).** *High variability phonetic training (HVPT): A meta-analysis of L2 perceptual training studies.* *Studies in Second Language Acquisition*, 47(3) — **79 badań, $g = 0{,}92$ (pre-post), $g = 0{,}67$ (treatment-control)**:
  - [Cambridge Core (HTML)](https://www.cambridge.org/core/journals/studies-in-second-language-acquisition/article/high-variability-phonetic-training-hvpt-a-meta-analysis-of-l2-perceptual-training-studies/6ABB8C1F32D88D53EA8D05A4565E76F6)
  - [Cambridge Core — PDF](https://www.cambridge.org/core/services/aop-cambridge-core/content/view/6ABB8C1F32D88D53EA8D05A4565E76F6/S0272263125100879a.pdf/high-variability-phonetic-training-hvpt-a-meta-analysis-of-l2-perceptual-training-studies.pdf) | [ResearchMap PDF](https://researchmap.jp/takumiuchihara/published_papers/50374212/attachment_file.pdf) | [ResearchGate](https://www.researchgate.net/publication/392414973_High_variability_phonetic_training_HVPT_A_meta-analysis_of_L2_perceptual_training_studies)
- **Uchihara, T., Karas, M., & Thomson, R. I. (2024).** *Does perceptual high variability phonetic training improve L2 speech production? A meta-analysis of perception-production connection.* *Applied Psycholinguistics* — **31 badań, transfer z percepcji na produkcję mowy**:
  - [Cambridge Core (HTML)](https://www.cambridge.org/core/journals/applied-psycholinguistics/article/does-perceptual-high-variability-phonetic-training-improve-l2-speech-production-a-meta-analysis-of-perceptionproduction-connection/E38D8F5CE65DC708137B0E95F97C6BC7)
  - [Cambridge Core — PDF](https://www.cambridge.org/core/services/aop-cambridge-core/content/view/E38D8F5CE65DC708137B0E95F97C6BC7/S0142716424000195a.pdf/does-perceptual-high-variability-phonetic-training-improve-l2-speech-production-a-meta-analysis-of-perceptionproduction-connection.pdf) | [ResearchMap PDF](https://researchmap.jp/takumiuchihara/published_papers/48270274/attachment_file.pdf)
- **Thomson, R. I. (2018).** *High Variability [Pronunciation] Training (HVPT): A Proven Technique About Which Every Language Teacher and Learner Ought to Know*:
  - [Language Log (UPenn) — bezpośredni PDF](https://languagelog.ldc.upenn.edu/myl/2018Thomson_HVPT.pdf)

### Kluczowe parametry pod implementację w Darcie
1. **Production Effect — precyzyjny zakres limitu paczki:**
   - Ponieważ w `PMC4128297` głośne powtarzanie dużej, jednorodnej części listy (50–80%) osłabia efekt wyrazistości, limit paczki **`5–12` trudnych zdań** (domyślnie `weakLoopBatchLimit = 10` w `LearningEngineConfig`) dotyczy **wyłącznie intensywnego głośnego pętlenia trudnych zdań (`<4★`) oraz sesji Active Recall**.
   - Limit ten **nie ogranicza** porannego, osłuchowego Zombi-Shadowingu znanej, już osłuchanej kolekcji.
2. **HVPT (Rotacja głosów TTS — Krok C):**
   - Tryb **osłuchu / percepcji**: opcjonalna rotacja **2–4 różnych głosów TTS** dla danego języka (różna barwa/płeć), bez nadpisywania `targetAudioPath` i bez wpływu na próbki `isNativeAudio`.
   - Tryb **naśladowania barwy / Idola (`Accent Lab`)**: jeden stały głos wzorcowy.
3. **Fallback:** brak pobranego wariantu głosu offline → bezpieczny powrót do domyślnego głosu bazowego.
4. **Zakres poza v1:** generowanie par minimalnych i automatyczne ocenianie fonemów przez ASR.

---

## 7. Psychologia motywacji bez gamifikacji (SDT) i projektowanie podpowiedzi

### Badania naukowe
- **Ryan, R. M., & Deci, E. L. (2000).** *Self-Determination Theory and the Facilitation of Intrinsic Motivation, Social Development, and Well-Being.* *American Psychologist*, 55(1), 68–78 (trzy podstawowe potrzeby: autonomia, kompetencja, powiązanie):
  - [selfdeterminationtheory.org — oficjalny darmowy PDF](https://selfdeterminationtheory.org/SDT/documents/2000_RyanDeci_SDT.pdf) | [PubMed](https://pubmed.ncbi.nlm.nih.gov/11392867/)
- **Deci, E. L., Koestner, R., & Ryan, R. M. (1999).** *A Meta-Analytic Review of Experiments Examining the Effects of Extrinsic Rewards on Intrinsic Motivation.* *Psychological Bulletin*, 125(6), 627–668 (meta-analiza 128 badań: warunkowe nagrody zewnętrzne obniżają motywację wewnętrzną, natomiast pozytywny feedback informacyjny ją wzmacnia):
  - [PubMed](https://pubmed.ncbi.nlm.nih.gov/10589297/) | [ResearchGate (PDF)](https://www.researchgate.net/publication/12712628_A_Meta-Analytic_Review_of_Experiments_Examining_the_Effects_of_Extrinsic_Rewards_on_Intrinsic_Motivation)
- **Sailer, M., & Homner, L. (2020).** *The Gamification of Learning: a Meta-analysis.* *Educational Psychology Review*, 32, 77–112:
  - [Uni Augsburg OPUS — darmowy PDF](https://opus.bibliothek.uni-augsburg.de/opus4/files/109056/109056.pdf) | [ERIC (EJ1245270)](https://eric.ed.gov/?id=EJ1245270) | [ResearchGate PDF](https://www.researchgate.net/journal/Educational-Psychology-Review-1573-336X/publication/335189630_The_Gamification_of_Learning_a_Meta-analysis/links/5f74f6a6a6fdcc00864ba20e/The-Gamification-of-Learning-a-Meta-analysis.pdf)
- **Hanus, M. D., & Fox, J. (2015).** *Assessing the effects of gamification in the classroom: A longitudinal study on intrinsic motivation, social comparison, satisfaction, effort, and academic performance.* *Computers & Education* (omówienie w przeglądzie meta-analitycznym):
  - [Uni Augsburg OPUS (PDF)](https://opus.bibliothek.uni-augsburg.de/opus4/frontdoor/deliver/index/docId/117367/file/117367.pdf)
- **Aplikacje językowe, autonomia i serie (SDT):**
  - [ResearchGate (2026) — Duolingo, autonomy, and motivation (SDT)](https://www.researchgate.net/publication/397239321_Duolingo_autonomy_and_motivation_Perceptions_about_third_language_learning_by_language_experts)
  - [ResearchGate (2024) — Improving English Learning Motivation With Duolingo (PDF)](https://www.researchgate.net/publication/385599228_Improving_English_Learning_Motivation_With_the_English_App_Duolingo/fulltext/672c5f195852dd723cad3ef1/Improving-English-Learning-Motivation-With-the-English-App-Duolingo.pdf)

### Kluczowe reguły UX pod implementację w Darcie (Krok B — karta „Na teraz”)
1. **Wspieranie autonomii i kompetencji bez presji:**
   - Karta rekomendacji pokazuje surową podstawę z logów (`Podstawa: ...`) bez czerwonych ostrzeżeń o zaległościach i bez presji serii.
   - Zawsze dostępne 1-klikowe akcje: **`Uruchom` / `Zmień` / `Pomiń`**.
2. **Log decyzji użytkownika (`logs/plan_feedback.json`):**
   - Format: `{ suggestionId, ruleId, languageCode, dataBasis, timestampUtc, action: 'accepted' | 'swapped' | 'dismissed', chosenAlternative? }`.
3. **Fallback:** brak wystarczającej historii logów → neutralna propozycja startowa z pełną swobodą zmiany.
4. **Zakres poza v1:** serie (*streaks*), punkty XP, odznaki, rankingi, konfetti oraz automatyczne codzienne wywołania AI bez kliknięcia użytkownika.
