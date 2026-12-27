import 'package:language_islands_app/core/models/native_vault_models.dart';

class LevelUpOpportunity {
  const LevelUpOpportunity({
    required this.languageCode,
    required this.previousCefrLevel,
    required this.targetCefrLevel,
    required this.vaultedCountForTargetLevel,
    required this.triggerReason,
  });

  final String languageCode;
  final String previousCefrLevel;
  final String targetCefrLevel;
  final int vaultedCountForTargetLevel;
  final String triggerReason;

  String get dismissalKey =>
      NativeVaultData.levelUpKey(languageCode, targetCefrLevel);
}

/// Deterministic, offline-only detector identifying when the learner has
/// reached a higher CEFR band (A2 / B1 / B2) and dormant sentences for that
/// band are waiting in the Native Vault.
class LevelUpDetector {
  const LevelUpDetector();

  LevelUpOpportunity? detect({
    required String languageCode,
    required NativeVaultData vaultData,
    int? currentRoadmapStage,
    String? computedComprehensionCefr,
    String? computedSpeakingCefr,
  }) {
    final normLang = languageCode.trim().toLowerCase();
    if (normLang.isEmpty) return null;

    var highestRank = 1; // A1
    String? reason;

    if (currentRoadmapStage != null) {
      final stageRank = _rankFromRoadmapStage(currentRoadmapStage);
      if (stageRank > highestRank) {
        highestRank = stageRank;
        reason = _roadmapReason(currentRoadmapStage);
      }
    }

    final compRank = _rankFromCefr(computedComprehensionCefr);
    final speakRank = _rankFromCefr(computedSpeakingCefr);
    final metricRank = compRank > speakRank ? compRank : speakRank;
    if (metricRank > highestRank) {
      highestRank = metricRank;
      final levelLabel = _cefrFromRank(metricRank);
      reason = 'Poziom rozumienia/mówienia osiągnął $levelLabel';
    }

    if (highestRank <= 1) return null;

    final targetCefr = _cefrFromRank(highestRank);
    final dismissalKey = NativeVaultData.levelUpKey(normLang, targetCefr);
    if (vaultData.dismissedLevelUpKeys.contains(dismissalKey)) {
      return null;
    }

    var vaultedCount = 0;
    for (final item in vaultData.sentences) {
      if (item.languageCode.trim().toLowerCase() == normLang &&
          item.cefrLevel.trim().toUpperCase() == targetCefr &&
          item.status == VaultItemStatus.vaulted) {
        vaultedCount++;
      }
    }
    if (vaultedCount <= 0) return null;

    return LevelUpOpportunity(
      languageCode: normLang,
      previousCefrLevel: _previousCefr(targetCefr),
      targetCefrLevel: targetCefr,
      vaultedCountForTargetLevel: vaultedCount,
      triggerReason:
          reason ?? 'Poziom rozumienia/mówienia osiągnął $targetCefr',
    );
  }

  int _rankFromRoadmapStage(int stage) {
    if (stage >= 12) return 4; // B2
    if (stage >= 9) return 3; // B1
    if (stage >= 5) return 2; // A2
    return 1; // A1 (stages 1..4)
  }

  String _roadmapReason(int stage) {
    if (stage >= 12) return 'Etap 12/12 (Miesiąc 6)';
    if (stage >= 9) return 'Etap $stage/12 (Miesiąc 4–5)';
    if (stage >= 7) return 'Etap $stage/12 (Miesiąc 3)';
    return 'Etap $stage/12 (Miesiąc 2)';
  }

  int _rankFromCefr(String? cefr) {
    if (cefr == null) return 0;
    return switch (cefr.trim().toUpperCase()) {
      'A1' => 1,
      'A2' => 2,
      'B1' => 3,
      'B2' || 'C1' || 'C2' => 4,
      _ => 0,
    };
  }

  String _cefrFromRank(int rank) => switch (rank) {
        4 => 'B2',
        3 => 'B1',
        2 => 'A2',
        _ => 'A1',
      };

  String _previousCefr(String target) => switch (target) {
        'B2' => 'B1',
        'B1' => 'A2',
        _ => 'A1',
      };
}
