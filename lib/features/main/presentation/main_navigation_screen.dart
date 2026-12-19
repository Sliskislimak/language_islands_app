import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/accent_lab/presentation/screens/accent_lab_screen.dart';
import 'package:language_islands_app/features/accent_lab/providers/accent_looper_controller.dart';
import 'package:language_islands_app/features/ai_coach/presentation/screens/ai_coach_screen.dart';
import 'package:language_islands_app/features/collections/presentation/collections_screen.dart';
import 'package:language_islands_app/features/cyrillic/presentation/screens/cyrillic_screen.dart';
import 'package:language_islands_app/features/hiragana/presentation/screens/hiragana_screen.dart';
import 'package:language_islands_app/features/kanji/presentation/screens/kanji_screen.dart';
import 'package:language_islands_app/features/settings/providers/app_settings_controller.dart';

class MainNavigationScreen extends ConsumerStatefulWidget {
  const MainNavigationScreen({super.key, this.initialIndex = 0});

  final int initialIndex;

  @override
  ConsumerState<MainNavigationScreen> createState() =>
      _MainNavigationScreenState();
}

enum _MainNavTab {
  shadowing,
  hiragana,
  cyrillic,
  kanji,
  accentLab,
  aiCoach,
}

class _MainNavigationScreenState extends ConsumerState<MainNavigationScreen> {
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider).valueOrNull;
    final enableAccentLab = settings?.enableAccentLab ?? true;
    final enableAiCoach = settings?.enableAiCoach ?? false;

    final tabs = <_MainNavTab>[
      _MainNavTab.shadowing,
      _MainNavTab.hiragana,
      _MainNavTab.cyrillic,
      _MainNavTab.kanji,
      if (enableAccentLab) _MainNavTab.accentLab,
      if (enableAiCoach) _MainNavTab.aiCoach,
    ];

    final items = tabs.map((tab) {
      return switch (tab) {
        _MainNavTab.shadowing => const BottomNavigationBarItem(
            icon: Icon(Icons.waves_rounded),
            label: 'Shadowing',
          ),
        _MainNavTab.hiragana => const BottomNavigationBarItem(
            icon: Icon(Icons.translate_rounded),
            label: 'Hiragana',
          ),
        _MainNavTab.cyrillic => const BottomNavigationBarItem(
            icon: Icon(Icons.abc_rounded),
            label: 'Cyrylica',
          ),
        _MainNavTab.kanji => const BottomNavigationBarItem(
            icon: Icon(Icons.auto_stories_rounded),
            label: 'Kanji',
          ),
        _MainNavTab.accentLab => const BottomNavigationBarItem(
            icon: Icon(Icons.graphic_eq_rounded),
            label: 'Akcent',
          ),
        _MainNavTab.aiCoach => const BottomNavigationBarItem(
            icon: Icon(Icons.analytics_rounded),
            label: 'Coach',
          ),
      };
    }).toList();

    final safeIndex = _currentIndex.clamp(0, tabs.length - 1);
    if (safeIndex != _currentIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _currentIndex = safeIndex;
        });
      });
    }

    final activeTab = tabs[safeIndex];

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: switch (activeTab) {
        _MainNavTab.shadowing => const CollectionsScreen(),
        _MainNavTab.hiragana => const HiraganaScreen(),
        _MainNavTab.cyrillic => const CyrillicScreen(),
        _MainNavTab.kanji => const KanjiScreen(),
        _MainNavTab.accentLab => const AccentLabScreen(),
        _MainNavTab.aiCoach => const AiCoachScreen(),
      },
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(
            top: BorderSide(color: AppTheme.surfaceBorder, width: 1),
          ),
        ),
        child: BottomNavigationBar(
          currentIndex: safeIndex,
          type: BottomNavigationBarType.fixed,
          backgroundColor: AppTheme.surface,
          selectedItemColor: AppTheme.sakuraPrimary,
          unselectedItemColor: AppTheme.textMuted,
          selectedFontSize: 10.5,
          unselectedFontSize: 9.5,
          iconSize: 21,
          elevation: 0,
          onTap: (index) {
            final previousTab = tabs[safeIndex];
            final nextTab = tabs[index];
            if (previousTab == _MainNavTab.accentLab &&
                nextTab != _MainNavTab.accentLab) {
              unawaited(
                ref.read(accentLooperControllerProvider.notifier).stopAll(),
              );
            }
            setState(() {
              _currentIndex = index;
            });
          },
          items: items,
        ),
      ),
    );
  }
}
