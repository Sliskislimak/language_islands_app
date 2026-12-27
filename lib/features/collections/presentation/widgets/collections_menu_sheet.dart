import 'package:flutter/material.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';

/// Opens the categorized dark bottom sheet menu for [CollectionsScreen].
Future<void> showCollectionsMenuSheet(
  BuildContext context, {
  required bool enableOracleSync,
  required VoidCallback onOpenDailyHistory,
  required VoidCallback onOpenMetrics,
  required VoidCallback onOpenStudyPlans,
  required VoidCallback onImportJson,
  VoidCallback? onOpenOracleIslands,
  required VoidCallback onAddSentenceForFriend,
  required VoidCallback onOpenSettings,
  required VoidCallback onSelectTargetLanguage,
  required VoidCallback onOpenRemoteSync,
  required VoidCallback onSelectTranslationVoice,
  required VoidCallback onManageLanguages,
  required VoidCallback onOpenPhilosophy,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => CollectionsMenuSheet(
      enableOracleSync: enableOracleSync,
      onOpenDailyHistory: onOpenDailyHistory,
      onOpenMetrics: onOpenMetrics,
      onOpenStudyPlans: onOpenStudyPlans,
      onImportJson: onImportJson,
      onOpenOracleIslands: onOpenOracleIslands,
      onAddSentenceForFriend: onAddSentenceForFriend,
      onOpenSettings: onOpenSettings,
      onSelectTargetLanguage: onSelectTargetLanguage,
      onOpenRemoteSync: onOpenRemoteSync,
      onSelectTranslationVoice: onSelectTranslationVoice,
      onManageLanguages: onManageLanguages,
      onOpenPhilosophy: onOpenPhilosophy,
    ),
  );
}

class CollectionsMenuSheet extends StatefulWidget {
  const CollectionsMenuSheet({
    super.key,
    required this.enableOracleSync,
    required this.onOpenDailyHistory,
    required this.onOpenMetrics,
    required this.onOpenStudyPlans,
    required this.onImportJson,
    this.onOpenOracleIslands,
    required this.onAddSentenceForFriend,
    required this.onOpenSettings,
    required this.onSelectTargetLanguage,
    required this.onOpenRemoteSync,
    required this.onSelectTranslationVoice,
    required this.onManageLanguages,
    required this.onOpenPhilosophy,
  });

  final bool enableOracleSync;
  final VoidCallback onOpenDailyHistory;
  final VoidCallback onOpenMetrics;
  final VoidCallback onOpenStudyPlans;
  final VoidCallback onImportJson;
  final VoidCallback? onOpenOracleIslands;
  final VoidCallback onAddSentenceForFriend;
  final VoidCallback onOpenSettings;
  final VoidCallback onSelectTargetLanguage;
  final VoidCallback onOpenRemoteSync;
  final VoidCallback onSelectTranslationVoice;
  final VoidCallback onManageLanguages;
  final VoidCallback onOpenPhilosophy;

  @override
  State<CollectionsMenuSheet> createState() => _CollectionsMenuSheetState();
}

class _CollectionsMenuSheetState extends State<CollectionsMenuSheet> {
  static const int _advancedItemCount = 5;

  bool _advancedExpanded = false;

  void _runAction(VoidCallback action) {
    Navigator.of(context).pop();
    action();
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Container(
        key: const ValueKey('collections_menu_sheet'),
        decoration: const BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          border: Border(
            top: BorderSide(color: AppTheme.surfaceBorder),
            left: BorderSide(color: AppTheme.surfaceBorder),
            right: BorderSide(color: AppTheme.surfaceBorder),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.surfaceBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // --- Sekcja 1: NA CO DZIEŃ ---
                    const _SectionHeader(
                      key: ValueKey('menu_section_daily'),
                      label: 'NA CO DZIEŃ',
                    ),
                    const SizedBox(height: 6),
                    _MenuActionTile(
                      key: const ValueKey('menu_item_daily_history'),
                      icon: Icons.auto_stories_rounded,
                      iconColor: AppTheme.sakuraPrimary,
                      title: 'Historia i dziennik dnia',
                      subtitle: 'Podsumowanie sesji i ocen',
                      onTap: () => _runAction(widget.onOpenDailyHistory),
                    ),
                    _MenuActionTile(
                      key: const ValueKey('menu_item_metrics'),
                      icon: Icons.insights_rounded,
                      iconColor: AppTheme.sakuraPrimary,
                      title: 'Biegłość i statystyki',
                      subtitle: 'Retencja, tempo i postęp',
                      onTap: () => _runAction(widget.onOpenMetrics),
                    ),
                    _MenuActionTile(
                      key: const ValueKey('menu_item_study_plans'),
                      icon: Icons.calendar_today_rounded,
                      iconColor: AppTheme.sakuraPrimary,
                      title: 'Twój plan i harmonogram dnia',
                      subtitle: 'Roadmap i etapy nauki',
                      onTap: () => _runAction(widget.onOpenStudyPlans),
                    ),

                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Divider(color: AppTheme.surfaceBorder, height: 16),
                    ),

                    // --- Sekcja 2: TREŚCI I WYSPY ---
                    const _SectionHeader(
                      key: ValueKey('menu_section_content'),
                      label: 'TREŚCI I WYSPY',
                    ),
                    const SizedBox(height: 6),
                    _MenuActionTile(
                      key: const ValueKey('menu_item_import_json'),
                      icon: Icons.upload_file_outlined,
                      iconColor: AppTheme.greenMatcha,
                      title: 'Import JSON',
                      subtitle: 'Dodaj nową wyspę z pliku lub schowka',
                      onTap: () => _runAction(widget.onImportJson),
                    ),
                    if (widget.enableOracleSync &&
                        widget.onOpenOracleIslands != null)
                      _MenuActionTile(
                        key: const ValueKey('menu_item_oracle_islands'),
                        icon: Icons.cloud_download_rounded,
                        iconColor: AppTheme.greenMatcha,
                        title: 'Wyspy z serwera',
                        subtitle: 'Gotowe zestawy z Oracle Cloud',
                        onTap: () => _runAction(widget.onOpenOracleIslands!),
                      ),
                    _MenuActionTile(
                      key: const ValueKey('menu_item_add_for_friend'),
                      icon: Icons.send_rounded,
                      iconColor: AppTheme.greenMatcha,
                      title: 'Dla Koharu / Wyślij zwrot',
                      subtitle: 'Udostępnij nowe zdanie',
                      onTap: () => _runAction(widget.onAddSentenceForFriend),
                    ),

                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Divider(color: AppTheme.surfaceBorder, height: 16),
                    ),

                    // --- Sekcja 3: USTAWIENIA + KONFIGURACJA ---
                    _MenuActionTile(
                      key: const ValueKey('menu_item_settings'),
                      icon: Icons.settings_rounded,
                      iconColor: AppTheme.textLight,
                      title: 'Ustawienia aplikacji',
                      subtitle: 'Języki, TTS, HVPT, Plan Dnia, FSRS',
                      onTap: () => _runAction(widget.onOpenSettings),
                    ),
                    const SizedBox(height: 4),
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: const ValueKey('menu_advanced_toggle'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          setState(() {
                            _advancedExpanded = !_advancedExpanded;
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.tune_rounded,
                                size: 16,
                                color: AppTheme.textMuted,
                              ),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'Konfiguracja zaawansowana i metoda ($_advancedItemCount)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    letterSpacing: 1.1,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.textMuted,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              AnimatedRotation(
                                turns: _advancedExpanded ? 0.5 : 0.0,
                                duration: const Duration(milliseconds: 180),
                                child: const Icon(
                                  Icons.expand_more_rounded,
                                  size: 18,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: _advancedExpanded
                          ? Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _MenuActionTile(
                                    key: const ValueKey(
                                      'menu_item_target_language',
                                    ),
                                    icon: Icons.school_rounded,
                                    iconColor: AppTheme.textMuted,
                                    title: 'Język nauki (docelowy)',
                                    onTap: () => _runAction(
                                      widget.onSelectTargetLanguage,
                                    ),
                                  ),
                                  _MenuActionTile(
                                    key: const ValueKey('menu_item_remote_sync'),
                                    icon: Icons.cloud_sync_rounded,
                                    iconColor: AppTheme.textMuted,
                                    title: 'Zdalna baza / Synchronizacja',
                                    onTap: () =>
                                        _runAction(widget.onOpenRemoteSync),
                                  ),
                                  _MenuActionTile(
                                    key: const ValueKey(
                                      'menu_item_translation_voice',
                                    ),
                                    icon: Icons.record_voice_over_rounded,
                                    iconColor: AppTheme.textMuted,
                                    title: 'Głos lektora tłumaczenia',
                                    onTap: () => _runAction(
                                      widget.onSelectTranslationVoice,
                                    ),
                                  ),
                                  _MenuActionTile(
                                    key: const ValueKey(
                                      'menu_item_language_management',
                                    ),
                                    icon: Icons.language_rounded,
                                    iconColor: AppTheme.textMuted,
                                    title: 'Odblokowane języki',
                                    onTap: () =>
                                        _runAction(widget.onManageLanguages),
                                  ),
                                  _MenuActionTile(
                                    key: const ValueKey('menu_item_philosophy'),
                                    icon: Icons.menu_book_rounded,
                                    iconColor: AppTheme.textMuted,
                                    title: 'Filozofia metody',
                                    onTap: () =>
                                        _runAction(widget.onOpenPhilosophy),
                                  ),
                                ],
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          letterSpacing: 1.1,
          fontWeight: FontWeight.w600,
          color: AppTheme.textMuted,
        ),
      ),
    );
  }
}

class _MenuActionTile extends StatelessWidget {
  const _MenuActionTile({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceElevated,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: AppTheme.surfaceBorder),
                  ),
                  child: Icon(icon, size: 18, color: iconColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w500,
                          color: AppTheme.textLight,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 1),
                        Text(
                          subtitle!,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.textMuted,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: AppTheme.textMuted.withValues(alpha: 0.6),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
