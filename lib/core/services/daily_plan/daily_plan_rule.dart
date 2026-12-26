import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_context.dart';

/// Kontrakt pojedynczej, niezależnie testowalnej reguły `DailyPlanEngine`.
abstract class DailyPlanRule {
  const DailyPlanRule();

  String get id;

  /// Im wyższy priorytet, tym wcześniej reguła jest rozważana.
  int get priority;

  /// Zwraca rekomendację lub `null`, jeśli reguła nie ma zastosowania.
  DailyRecommendation? evaluate(DailyPlanContext ctx);
}
