import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/accent/level_up_plan_importer.dart';
import 'package:language_islands_app/core/services/daily_plan/level_up_detector.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/accent_lab/presentation/screens/accent_lab_screen.dart';
import 'package:language_islands_app/features/collections/providers/level_up_controller.dart';

/// Calm, non-gamified SDT banner shown in `CollectionsScreen` only when the
/// learner reaches a higher CEFR band and dormant sentences wait in the Native
/// Vault.
class LevelUpVaultBanner extends ConsumerWidget {
  const LevelUpVaultBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opp = ref.watch(levelUpOpportunityProvider);
    if (opp == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: Container(
        key: const ValueKey('level_up_vault_banner'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.surfaceBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.layers_outlined,
                    size: 18,
                    color: AppTheme.greenMatcha,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Gotowość na poziom ${opp.targetCefrLevel} · W Skarbcu Native czeka ${opp.vaultedCountForTargetLevel} zdań',
                        style: const TextStyle(
                          color: AppTheme.textLight,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        opp.triggerReason,
                        style: const TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton(
                  onPressed: () => _copyPrompt(context, ref, opp),
                  style: _compactButtonStyle(highlighted: true),
                  child: Text('Kopiuj prompt ${opp.targetCefrLevel}'),
                ),
                OutlinedButton(
                  onPressed: () => _openImportPlanDialog(context, ref, opp),
                  style: _compactButtonStyle(),
                  child: Text('Wklej plan ${opp.targetCefrLevel}'),
                ),
                OutlinedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AccentLabScreen(
                          initialTabIndex: 2,
                          initialLanguageCode: opp.languageCode,
                        ),
                      ),
                    );
                  },
                  style: _compactButtonStyle(),
                  child: const Text('Otwórz Skarbiec'),
                ),
                TextButton(
                  onPressed: () => unawaited(
                    ref
                        .read(levelUpControllerProvider)
                        .dismissCurrentOpportunity(),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.textMuted,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  child: const Text('Później'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  ButtonStyle _compactButtonStyle({bool highlighted = false}) {
    return OutlinedButton.styleFrom(
      foregroundColor: highlighted ? AppTheme.greenMatcha : AppTheme.textLight,
      side: BorderSide(
        color: highlighted ? AppTheme.greenMatcha : AppTheme.surfaceBorder,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      minimumSize: const Size(0, 32),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
    );
  }

  Future<void> _copyPrompt(
    BuildContext context,
    WidgetRef ref,
    LevelUpOpportunity opp,
  ) async {
    final prompt = await ref
        .read(levelUpControllerProvider)
        .buildLevelUpPromptForActiveLanguage();
    if (prompt == null) return;
    await Clipboard.setData(ClipboardData(text: prompt));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Skopiowano 3-blokowy prompt przejścia na poziom ${opp.targetCefrLevel}.',
        ),
      ),
    );
  }

  Future<void> _openImportPlanDialog(
    BuildContext context,
    WidgetRef ref,
    LevelUpOpportunity opp,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _LevelUpPlanDialog(
        opportunity: opp,
        hostContext: context,
      ),
    );
  }
}

class _LevelUpPlanDialog extends ConsumerStatefulWidget {
  const _LevelUpPlanDialog({
    required this.opportunity,
    required this.hostContext,
  });

  final LevelUpOpportunity opportunity;
  final BuildContext hostContext;

  @override
  ConsumerState<_LevelUpPlanDialog> createState() => _LevelUpPlanDialogState();
}

class _LevelUpPlanDialogState extends ConsumerState<_LevelUpPlanDialog> {
  final TextEditingController _jsonCtrl = TextEditingController();
  LevelUpPlanImportResult? _parsedPlan;
  String? _errorMsg;
  bool _isWorking = false;

  @override
  void dispose() {
    _jsonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opp = widget.opportunity;
    final policy = ref.watch(featureAccessPolicyProvider);
    final canSlice = policy.cloudAudioSlicingAccess.isAllowed;

    return AlertDialog(
      backgroundColor: AppTheme.surfaceElevated,
      title: Text(
        'Plan przejścia na ${opp.targetCefrLevel}',
        style: const TextStyle(color: AppTheme.textLight, fontSize: 16),
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Wklej odpowiedź JSON w formacie level_up_plan_v1 (vaultPackages + ttsCollections).',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  if (data?.text != null && mounted) {
                    _jsonCtrl.text = data!.text!;
                    setState(() {
                      _errorMsg = null;
                      _parsedPlan = null;
                    });
                  }
                },
                icon: const Icon(Icons.paste_rounded, size: 16),
                label: const Text('Wklej ze schowka'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _jsonCtrl,
                maxLines: 7,
                style: const TextStyle(
                  color: AppTheme.textLight,
                  fontSize: 12,
                  fontFamily: 'monospace',
                ),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: AppTheme.bgDark,
                  hintText: '{ "schemaVersion": "level_up_plan_v1", ... }',
                  hintStyle: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 11,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: AppTheme.surfaceBorder),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _isWorking
                    ? null
                    : () async {
                        try {
                          final parsed = await ref
                              .read(levelUpControllerProvider)
                              .parseLevelUpPlan(_jsonCtrl.text);
                          if (!mounted) return;
                          setState(() {
                            _parsedPlan = parsed;
                            _errorMsg = null;
                          });
                        } on FormatException catch (e) {
                          if (!mounted) return;
                          setState(() {
                            _parsedPlan = null;
                            _errorMsg = e.message;
                          });
                        } catch (e) {
                          if (!mounted) return;
                          setState(() {
                            _parsedPlan = null;
                            _errorMsg = e.toString();
                          });
                        }
                      },
                child: const Text('Analizuj plan'),
              ),
              if (_errorMsg != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorMsg!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ],
              if (_parsedPlan != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.bgDark,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.surfaceBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Wykryto: ${_parsedPlan!.ttsCollections.length} kolekcji TTS · ${_parsedPlan!.vaultPackages.length} paczek Native',
                        style: const TextStyle(
                          color: AppTheme.textLight,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (_parsedPlan!.ttsCollections.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        ElevatedButton(
                          onPressed: _isWorking
                              ? null
                              : () async {
                                  setState(() => _isWorking = true);
                                  final count = await ref
                                      .read(levelUpControllerProvider)
                                      .importTtsCollections(
                                        _parsedPlan!.ttsCollections,
                                      );
                                  if (!context.mounted) return;
                                  Navigator.of(context).pop();
                                  if (!widget.hostContext.mounted) return;
                                  ScaffoldMessenger.of(widget.hostContext)
                                      .showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Zapisano $count nowych kolekcji TTS (${_parsedPlan!.targetCefrLevel}) offline.',
                                      ),
                                    ),
                                  );
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.greenMatcha,
                            foregroundColor: Colors.black,
                          ),
                          child: Text(
                            'Zapisz kolekcje TTS offline (${_parsedPlan!.ttsCollections.length})',
                          ),
                        ),
                      ],
                      if (_parsedPlan!.vaultPackages.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        if (canSlice)
                          OutlinedButton(
                            onPressed: _isWorking
                                ? null
                                : () async {
                                    setState(() => _isWorking = true);
                                    var totalCols = 0;
                                    for (final pkg
                                        in _parsedPlan!.vaultPackages) {
                                      final sliced = await ref
                                          .read(levelUpControllerProvider)
                                          .sliceVaultPackage(
                                            pkg,
                                            cefrLevel:
                                                _parsedPlan!.targetCefrLevel,
                                          );
                                      totalCols += sliced.length;
                                    }
                                    if (!context.mounted) return;
                                    Navigator.of(context).pop();
                                    if (!widget.hostContext.mounted) return;
                                    ScaffoldMessenger.of(widget.hostContext)
                                        .showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Wycięto i pobrano $totalCols paczek Native.',
                                        ),
                                      ),
                                    );
                                  },
                            child: Text(
                              'Wytnij paczki na serwerze (${_parsedPlan!.vaultPackages.length})',
                            ),
                          )
                        else
                          Text(
                            'Tryb offline: paczki Native (${_parsedPlan!.vaultPackages.length}) czekają w Skarbcu do późniejszego pocięcia.',
                            style: const TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 11,
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Zamknij'),
        ),
      ],
    );
  }
}
