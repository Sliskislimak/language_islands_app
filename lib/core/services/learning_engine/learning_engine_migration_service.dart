import 'package:language_islands_app/core/models/fsrs_card_record.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/data/repositories/app_settings_repository.dart';
import 'package:language_islands_app/data/repositories/collection_repository.dart';
import 'package:language_islands_app/data/repositories/fsrs_state_repository.dart';

/// Wynik sprawdzenia stanu migracji przy starcie aplikacji.
class LearningEngineMigrationCheck {
  const LearningEngineMigrationCheck({
    required this.needsConfirmationDialog,
    required this.ratedSentencesCount,
    required this.totalSentencesCount,
    required this.collectionsCount,
    required this.autoCompletedSilently,
  });

  /// Czy należy wyświetlić jednorazowy dialog potwierdzający wyzerowanie gwiazdek.
  final bool needsConfirmationDialog;

  /// Liczba zdań posiadających obecnie niezerowe oceny (`comprehensionScore > 0` lub `speakingScore > 0`).
  final int ratedSentencesCount;
  final int totalSentencesCount;
  final int collectionsCount;

  /// `true`, jeśli brak było jakichkolwiek istniejących ocen i wersja migracji
  /// została od razu podbita do `1` bez pokazywania dialogu.
  final bool autoCompletedSilently;
}

/// Raport z wykonanej czystej migracji silnika FSRS.
class LearningEngineMigrationSummary {
  const LearningEngineMigrationSummary({
    required this.collectionsCount,
    required this.initializedCardsCount,
    required this.resetRatingsCount,
    required this.migratedAtUtc,
  });

  final int collectionsCount;
  final int initializedCardsCount;
  final int resetRatingsCount;
  final DateTime migratedAtUtc;
}

/// Serwis czystej migracji materiałów pod Adaptacyjny Silnik Nauki (FSRS v1).
///
/// Gwarancje:
/// - Zachowuje w 100% kolekcje, zdania, `totalReps`, ścieżki audio, notatki, emoji
///   oraz globalne metryki w `user_metrics.json`.
/// - Zeruje wyłącznie `comprehensionScore = 0` i `speakingScore = 0`.
/// - Inicjalizuje czysty stan FSRS (`State.learning`, UTC) w `logs/fsrs_state.json`
///   z bezkolizyjnymi 31-bitowymi identyfikatorami `cardId` (FNV-1a).
/// - Oznacza wykonanie migracji (`learningEngineMigrationVersion = 1`) w `app_settings.json`.
class LearningEngineMigrationService {
  const LearningEngineMigrationService({
    required this.settingsRepository,
    required this.collectionRepository,
    required this.fsrsStateRepository,
  });

  static const int currentMigrationVersion = 1;

  final AppSettingsRepository settingsRepository;
  final CollectionRepository collectionRepository;
  final FsrsStateRepository fsrsStateRepository;

  /// Sprawdza przy starcie aplikacji, czy migracja v1 została już wykonana.
  ///
  /// - Gdy `learningEngineMigrationVersion >= 1`: nie robi nic.
  /// - Gdy `< 1` i brak jakichkolwiek niezerowych ocen: inicjalizuje czysty
  ///   `fsrs_state.json` i podbija wersję do `1` bez pokazywania dialogu.
  /// - Gdy `< 1` i istnieją niezerowe oceny: zwraca `needsConfirmationDialog: true`.
  Future<LearningEngineMigrationCheck> checkStartupMigration({
    DateTime? nowUtc,
  }) async {
    final settings = await settingsRepository.loadSettings();
    if (settings.learningEngineMigrationVersion >= currentMigrationVersion) {
      return const LearningEngineMigrationCheck(
        needsConfirmationDialog: false,
        ratedSentencesCount: 0,
        totalSentencesCount: 0,
        collectionsCount: 0,
        autoCompletedSilently: false,
      );
    }

    final collections = await collectionRepository.loadAll();
    var totalSentences = 0;
    var ratedSentences = 0;

    for (final col in collections) {
      totalSentences += col.sentences.length;
      for (final s in col.sentences) {
        if (s.comprehensionScore > 0 || s.speakingScore > 0) {
          ratedSentences++;
        }
      }
    }

    if (ratedSentences == 0) {
      final utcNow = (nowUtc ?? DateTime.now().toUtc()).toUtc();
      final initialCards = _buildInitialCardsMap(collections, utcNow);
      await fsrsStateRepository.resetAndMarkMigrated(
        migratedAtUtc: utcNow,
        initialCards: initialCards,
      );
      await settingsRepository.saveSettings(
        settings.copyWith(
          learningEngineMigrationVersion: currentMigrationVersion,
        ),
      );
      return LearningEngineMigrationCheck(
        needsConfirmationDialog: false,
        ratedSentencesCount: 0,
        totalSentencesCount: totalSentences,
        collectionsCount: collections.length,
        autoCompletedSilently: true,
      );
    }

    return LearningEngineMigrationCheck(
      needsConfirmationDialog: true,
      ratedSentencesCount: ratedSentences,
      totalSentencesCount: totalSentences,
      collectionsCount: collections.length,
      autoCompletedSilently: false,
    );
  }

  /// Wykonuje czystą migrację (wywołaną z jednorazowego dialogu lub ręcznie z Ustawień).
  Future<LearningEngineMigrationSummary> executeCleanMigration({
    DateTime? nowUtc,
  }) async {
    final utcNow = (nowUtc ?? DateTime.now().toUtc()).toUtc();
    final resetCount =
        await collectionRepository.resetAllRatingsPreservingReps();
    final collections = await collectionRepository.loadAll();
    final initialCards = _buildInitialCardsMap(collections, utcNow);

    await fsrsStateRepository.resetAndMarkMigrated(
      migratedAtUtc: utcNow,
      initialCards: initialCards,
    );

    final settings = await settingsRepository.loadSettings();
    await settingsRepository.saveSettings(
      settings.copyWith(
        learningEngineMigrationVersion: currentMigrationVersion,
      ),
    );

    return LearningEngineMigrationSummary(
      collectionsCount: collections.length,
      initializedCardsCount: initialCards.length,
      resetRatingsCount: resetCount,
      migratedAtUtc: utcNow,
    );
  }

  static Map<String, FsrsCardRecord> _buildInitialCardsMap(
    List<SentenceCollection> collections,
    DateTime nowUtc,
  ) {
    final cards = <String, FsrsCardRecord>{};
    for (final col in collections) {
      final langCode = col.effectiveTargetLanguage.trim().toLowerCase();
      for (final sentence in col.sentences) {
        final compositeKey =
            FsrsCardRecord.buildCompositeKey(col.id, sentence.id);
        if (cards.containsKey(compositeKey)) continue;
        final cardId = FsrsStateRepository.resolveCollisionFreeCardId(
          compositeKey: compositeKey,
          existingCards: cards,
        );
        cards[compositeKey] = FsrsCardRecord.initial(
          collectionId: col.id,
          sentenceId: sentence.id,
          languageCode: langCode.isEmpty ? 'ja' : langCode,
          cardId: cardId,
          nowUtc: nowUtc,
        );
      }
    }
    return cards;
  }
}
