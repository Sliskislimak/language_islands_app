import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/accent_lab/presentation/screens/accent_lab_screen.dart';
import 'package:language_islands_app/features/accent_lab/providers/accent_looper_controller.dart';
import 'package:language_islands_app/features/ai_coach/presentation/screens/ai_coach_screen.dart';
import 'package:language_islands_app/features/collections/presentation/collections_screen.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';
import 'package:language_islands_app/features/cyrillic/presentation/screens/cyrillic_screen.dart';
import 'package:language_islands_app/features/hiragana/presentation/screens/hiragana_screen.dart';
import 'package:language_islands_app/features/kanji/presentation/screens/kanji_screen.dart';
import 'package:language_islands_app/features/settings/providers/app_settings_controller.dart';

enum MainTab {
  collections,
  kana,
  cyrillic,
  kanji,
  accent,
  coach,
}

class MainNavigationScreen extends ConsumerStatefulWidget {
  const MainNavigationScreen({
    super.key,
    this.initialIndex = 0,
    this.initialTab,
  });

  final int initialIndex;
  final MainTab? initialTab;

  @override
  ConsumerState<MainNavigationScreen> createState() =>
      _MainNavigationScreenState();
}

class _MainNavigationScreenState extends ConsumerState<MainNavigationScreen> {
  MainTab? _activeTab;
  bool _appliedInitialIndex = false;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
    if (widget.initialTab != null) {
      _appliedInitialIndex = true;
    }
  }

  void _stopActiveAudio() {
    try {
      unawaited(ref.read(accentLooperControllerProvider.notifier).stopAll());
    } catch (_) {}
    try {
      unawaited(ref.read(audioPlaybackServiceProvider).stop());
    } catch (_) {}
  }

  List<MainTab> _buildTabs({
    required String activeLang,
    required bool enableAccentLab,
    required bool enableAiCoach,
  }) {
    return <MainTab>[
      MainTab.collections,
      if (activeLang == 'ja') ...[
        MainTab.kana,
        MainTab.kanji,
      ] else if (activeLang == 'ru') ...[
        MainTab.cyrillic,
      ],
      if (enableAccentLab) MainTab.accent,
      if (enableAiCoach) MainTab.coach,
    ];
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<String>>(defaultTargetLanguageProvider, (prev, next) {
      final prevLang = prev?.valueOrNull?.trim().toLowerCase();
      final nextLang = next.valueOrNull?.trim().toLowerCase();
      if (prevLang != null && nextLang != null && prevLang != nextLang) {
        _stopActiveAudio();
      }
    });

    final settings = ref.watch(appSettingsProvider).valueOrNull;
    final enableAccentLab = settings?.enableAccentLab ?? true;
    final enableAiCoach = settings?.enableAiCoach ?? false;

    final rawActiveLang = ref.watch(defaultTargetLanguageProvider).valueOrNull ??
        ref
            .read(languageSettingsRepositoryProvider)
            .currentDefaultTargetLanguage;
    final activeLang = rawActiveLang.trim().toLowerCase().isEmpty
        ? 'ja'
        : rawActiveLang.trim().toLowerCase();

    final tabs = _buildTabs(
      activeLang: activeLang,
      enableAccentLab: enableAccentLab,
      enableAiCoach: enableAiCoach,
    );

    MainTab resolvedTab;
    if (!_appliedInitialIndex) {
      _appliedInitialIndex = true;
      final clampedIndex = widget.initialIndex.clamp(0, tabs.length - 1);
      resolvedTab = tabs[clampedIndex];
      _activeTab = resolvedTab;
    } else if (_activeTab != null && tabs.contains(_activeTab)) {
      resolvedTab = _activeTab!;
    } else {
      resolvedTab = MainTab.collections;
      if (_activeTab != resolvedTab) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            _activeTab = MainTab.collections;
          });
        });
      }
    }

    final currentIndex = tabs.indexOf(resolvedTab).clamp(0, tabs.length - 1);

    final items = tabs.map((tab) {
      return switch (tab) {
        MainTab.collections => const BottomNavigationBarItem(
            icon: Icon(Icons.waves_rounded),
            label: 'Listy',
          ),
        MainTab.kana => const BottomNavigationBarItem(
            icon: Icon(Icons.translate_rounded),
            label: 'Kana',
          ),
        MainTab.cyrillic => const BottomNavigationBarItem(
            icon: Icon(Icons.abc_rounded),
            label: 'Cyrylica',
          ),
        MainTab.kanji => const BottomNavigationBarItem(
            icon: Icon(Icons.auto_stories_rounded),
            label: 'Kanji',
          ),
        MainTab.accent => const BottomNavigationBarItem(
            icon: Icon(Icons.graphic_eq_rounded),
            label: 'Akcent',
          ),
        MainTab.coach => const BottomNavigationBarItem(
            icon: Icon(Icons.analytics_rounded),
            label: 'Coach',
          ),
      };
    }).toList();

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: switch (resolvedTab) {
        MainTab.collections => const CollectionsScreen(),
        MainTab.kana => const KanaScreen(),
        MainTab.cyrillic => const CyrillicScreen(),
        MainTab.kanji => const KanjiScreen(),
        MainTab.accent => const AccentLabScreen(),
        MainTab.coach => const AiCoachScreen(),
      },
      bottomNavigationBar: tabs.length < 2
          ? null
          : Container(
              decoration: const BoxDecoration(
                border: Border(
                  top: BorderSide(color: AppTheme.surfaceBorder, width: 1),
                ),
              ),
              child: BottomNavigationBar(
                currentIndex: currentIndex,
                type: BottomNavigationBarType.fixed,
                backgroundColor: AppTheme.surface,
                selectedItemColor: AppTheme.sakuraPrimary,
                unselectedItemColor: AppTheme.textMuted,
                selectedFontSize: 10.5,
                unselectedFontSize: 9.5,
                iconSize: 21,
                elevation: 0,
                onTap: (index) {
                  if (index < 0 || index >= tabs.length) return;
                  final nextTab = tabs[index];
                  if (nextTab != resolvedTab) {
                    _stopActiveAudio();
                    setState(() {
                      _activeTab = nextTab;
                    });
                  }
                },
                items: items,
              ),
            ),
    );
  }
}
