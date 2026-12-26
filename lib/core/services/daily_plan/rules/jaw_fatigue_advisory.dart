import 'package:language_islands_app/core/services/daily_plan/daily_plan_context.dart';

/// Helper Warstwy 3: sprawdza ostatnie 3 sesje, które faktycznie mają wypełnioną
/// samoocenę (`selfAssessment != null`, po `migratedAtUtc`).
///
/// Nigdy nie wyzwala alertu przy braku samooceny. Gdy we wszystkich 3 kolejnych
/// sesjach z ankietą `jawFatigue == false`, zwraca pojedynczą surową notatkę
/// o zwolnieniu do `0.9x` i wyraźniejszej, głośniejszej artykulacji.
class JawFatigueAdvisory {
  const JawFatigueAdvisory();

  static const int requiredConsecutiveSessions = 3;

  String? evaluate(DailyPlanContext ctx) {
    final assessedSessions = ctx.postMigrationSessionLogs
        .where((s) => s.selfAssessment != null)
        .take(requiredConsecutiveSessions)
        .toList();

    if (assessedSessions.length < requiredConsecutiveSessions) {
      return null;
    }

    final allWithoutFatigue = assessedSessions.every(
      (s) => s.selfAssessment!.jawFatigue == false,
    );
    if (!allWithoutFatigue) {
      return null;
    }

    return '3 kolejne samooceny bez zmęczenia aparatu mowy — rozważ tempo 0.9x i głośniejszą, wyraźniejszą artykulację.';
  }
}
