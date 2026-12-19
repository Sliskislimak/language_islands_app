import 'package:flutter/material.dart';
import 'package:language_islands_app/core/models/session_telemetry.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';

/// Szybki arkusz samooceny po zakończonej sesji (wyświetlany tylko przy `enableAiCoach == true`).
Future<SessionSelfAssessment?> showSessionSelfAssessmentSheet(
  BuildContext context, {
  required int repsExecuted,
  required int regressionsCount,
}) {
  return showModalBottomSheet<SessionSelfAssessment>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) => _SessionSelfAssessmentSheet(
      repsExecuted: repsExecuted,
      regressionsCount: regressionsCount,
    ),
  );
}

class _SessionSelfAssessmentSheet extends StatefulWidget {
  const _SessionSelfAssessmentSheet({
    required this.repsExecuted,
    required this.regressionsCount,
  });

  final int repsExecuted;
  final int regressionsCount;

  @override
  State<_SessionSelfAssessmentSheet> createState() =>
      _SessionSelfAssessmentSheetState();
}

class _SessionSelfAssessmentSheetState
    extends State<_SessionSelfAssessmentSheet> {
  int _energyLevel = 3;
  bool _jawFatigue = false;
  int _accentConfidence = 3;
  final _noteController = TextEditingController();

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Samoocena sesji (AI Coach)',
                    style: TextStyle(
                      color: AppTheme.textLight,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Reps: ${widget.repsExecuted} · Spadki: ${widget.regressionsCount}',
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildRatingSelector(
                label: 'Poziom energii (1–5)',
                value: _energyLevel,
                onChanged: (v) => setState(() => _energyLevel = v),
              ),
              const SizedBox(height: 10),
              _buildRatingSelector(
                label: 'Pewność akcentu / wymowy (1–5)',
                value: _accentConfidence,
                onChanged: (v) => setState(() => _accentConfidence = v),
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Zmęczenie aparatu mowy (szczęka / język)',
                  style: TextStyle(color: AppTheme.textLight, fontSize: 13),
                ),
                value: _jawFatigue,
                activeThumbColor: AppTheme.sakuraPrimary,
                onChanged: (v) => setState(() => _jawFatigue = v),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _noteController,
                maxLines: 2,
                style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Krótka notatka (opcjonalnie)',
                  hintText: 'np. trudna zbitka, szybkie tempo, zmęczenie...',
                  labelStyle: const TextStyle(color: AppTheme.textMuted),
                  filled: true,
                  fillColor: AppTheme.bgDark,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: AppTheme.surfaceBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: AppTheme.surfaceBorder),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.textMuted,
                        side: const BorderSide(color: AppTheme.surfaceBorder),
                      ),
                      onPressed: () => Navigator.of(context).pop(null),
                      child: const Text('Pomiń'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.sakuraPrimary,
                        foregroundColor: AppTheme.bgDark,
                      ),
                      onPressed: () {
                        final note = _noteController.text.trim();
                        Navigator.of(context).pop(
                          SessionSelfAssessment(
                            energyLevel: _energyLevel,
                            jawFatigue: _jawFatigue,
                            accentConfidence: _accentConfidence,
                            freeTextNote: note.isEmpty ? null : note,
                          ),
                        );
                      },
                      child: const Text('Zapisz'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRatingSelector({
    required String label,
    required int value,
    required ValueChanged<int> onChanged,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(5, (index) {
            final score = index + 1;
            final selected = score == value;
            return Padding(
              padding: const EdgeInsets.only(left: 4),
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => onChanged(score),
                child: Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? AppTheme.sakuraPrimary.withValues(alpha: 0.22)
                        : AppTheme.bgDark,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: selected
                          ? AppTheme.sakuraPrimary
                          : AppTheme.surfaceBorder,
                    ),
                  ),
                  child: Text(
                    '$score',
                    style: TextStyle(
                      color: selected
                          ? AppTheme.sakuraPrimary
                          : AppTheme.textMuted,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ],
    );
  }
}
