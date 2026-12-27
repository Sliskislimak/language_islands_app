import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/native_vault_models.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/accent/level_up_plan_importer.dart';
import 'package:language_islands_app/core/services/accent/level_up_prompt_builder.dart';
import 'package:language_islands_app/core/services/daily_plan/level_up_detector.dart';
import 'package:language_islands_app/features/accent_lab/providers/native_vault_controller.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';
import 'package:language_islands_app/features/daily_plan/providers/daily_plan_controller.dart';
import 'package:language_islands_app/features/metrics/domain/level_calculator.dart';

const LevelUpDetector _levelUpDetector = LevelUpDetector();
const LevelUpPromptBuilder _levelUpPromptBuilder = LevelUpPromptBuilder();
const LevelUpPlanImporter _levelUpPlanImporter = LevelUpPlanImporter();

final levelUpOpportunityProvider = Provider<LevelUpOpportunity?>((ref) {
  final rawLang = ref.watch(defaultTargetLanguageProvider).valueOrNull ??
      ref
          .read(languageSettingsRepositoryProvider)
          .currentDefaultTargetLanguage;
  final activeLang =
      rawLang.trim().toLowerCase().isEmpty ? 'ja' : rawLang.trim().toLowerCase();

  final vaultState = ref.watch(nativeVaultControllerProvider);
  final roadmap = ref.watch(roadmapStateProvider).valueOrNull;
  final collections =
      ref.watch(collectionsControllerProvider).valueOrNull ?? const [];

  var fiveStarShadowing = 0;
  var fiveStarRecall = 0;
  for (final col in collections) {
    if (col.effectiveTargetLanguage.trim().toLowerCase() != activeLang) {
      continue;
    }
    for (final s in col.sentences) {
      if (s.comprehensionScore >= 5) fiveStarShadowing++;
      if (s.speakingScore >= 5) fiveStarRecall++;
    }
  }

  final compCefr =
      LevelCalculator.calculateComprehension(fiveStarShadowing).currentLevel;
  final speakCefr =
      LevelCalculator.calculateSpeaking(fiveStarRecall).currentLevel;

  return _levelUpDetector.detect(
    languageCode: activeLang,
    vaultData: vaultState.vaultData,
    currentRoadmapStage: roadmap?.currentStage,
    computedComprehensionCefr: compCefr,
    computedSpeakingCefr: speakCefr,
  );
});

final levelUpControllerProvider = Provider<LevelUpController>((ref) {
  return LevelUpController(ref);
});

class LevelUpController {
  LevelUpController(this._ref);

  final Ref _ref;

  Future<String?> buildLevelUpPromptForActiveLanguage() async {
    final opp = _ref.read(levelUpOpportunityProvider);
    if (opp == null) return null;

    final collections =
        _ref.read(collectionsControllerProvider).valueOrNull ?? const [];
    final vaultState = _ref.read(nativeVaultControllerProvider);
    final targetVaultItems = vaultState.vaultData.sentences
        .where(
          (s) =>
              s.languageCode.trim().toLowerCase() == opp.languageCode &&
              s.cefrLevel.trim().toUpperCase() == opp.targetCefrLevel &&
              s.status == VaultItemStatus.vaulted,
        )
        .toList();

    final regressedIds = <String>{};
    try {
      final events = await _ref
          .read(ratingHistoryRepositoryProvider)
          .getRecentEvents(languageCode: opp.languageCode, days: 60);
      for (final ev in events) {
        if (ev.isRegression) {
          regressedIds.add(ev.sentenceId);
        }
      }
    } catch (_) {
      // Optional telemetry — safe to skip if unavailable in offline/test env.
    }

    return _levelUpPromptBuilder.buildLevelUpPrompt(
      LevelUpPromptInput(
        languageCode: opp.languageCode,
        previousCefrLevel: opp.previousCefrLevel,
        targetCefrLevel: opp.targetCefrLevel,
        collections: collections,
        vaultItemsForTargetLevel: targetVaultItems,
        regressedSentenceIds: regressedIds,
      ),
    );
  }

  Future<LevelUpPlanImportResult> parseLevelUpPlan(String rawJson) async {
    final opp = _ref.read(levelUpOpportunityProvider);
    final rawLang = opp?.languageCode ??
        _ref.read(defaultTargetLanguageProvider).valueOrNull ??
        'ru';
    final activeLang =
        rawLang.trim().toLowerCase().isEmpty ? 'ru' : rawLang.trim().toLowerCase();
    final targetCefr = opp?.targetCefrLevel ?? 'A2';

    final vaultState = _ref.read(nativeVaultControllerProvider);
    return _levelUpPlanImporter.parseJson(
      rawJson,
      languageCode: activeLang,
      fallbackTargetCefrLevel: targetCefr,
      availableVaultItems: vaultState.vaultData.sentences,
    );
  }

  Future<int> importTtsCollections(List<SentenceCollection> collections) async {
    final notifier = _ref.read(collectionsControllerProvider.notifier);
    var saved = 0;
    for (final col in collections) {
      await notifier.saveCollection(col);
      saved++;
    }
    return saved;
  }

  Future<List<SentenceCollection>> sliceVaultPackage(
    LevelUpVaultPackagePlan pkg, {
    required String cefrLevel,
  }) async {
    final policy = _ref.read(featureAccessPolicyProvider);
    if (!policy.cloudAudioSlicingAccess.isAllowed) {
      return const [];
    }

    final byTranscript = <String, List<VaultSentenceItem>>{};
    for (final item in pkg.resolvedItems) {
      byTranscript.putIfAbsent(item.transcriptId, () => []).add(item);
    }

    final vaultCtrl = _ref.read(nativeVaultControllerProvider.notifier);
    final savedCollections = <SentenceCollection>[];
    var partIndex = 1;
    for (final entry in byTranscript.entries) {
      final title = byTranscript.length == 1
          ? pkg.title
          : '${pkg.title} (cz. $partIndex)';
      final result = await vaultCtrl.sliceAndDownloadSelected(
        transcriptId: entry.key,
        selectedItems: entry.value,
        islandTitle: title,
        cefrLevel: cefrLevel,
      );
      if (result != null) {
        savedCollections.add(result);
      }
      partIndex++;
    }
    return savedCollections;
  }

  Future<void> dismissCurrentOpportunity() async {
    final opp = _ref.read(levelUpOpportunityProvider);
    if (opp == null) return;
    await _ref.read(nativeVaultRepositoryProvider).dismissLevelUpPrompt(
          languageCode: opp.languageCode,
          targetCefrLevel: opp.targetCefrLevel,
        );
    await _ref.read(nativeVaultControllerProvider.notifier).refreshVault();
  }
}
