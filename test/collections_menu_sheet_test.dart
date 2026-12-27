import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/collections/presentation/collections_screen.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';

class _FakeCollectionsController extends CollectionsController {
  @override
  Future<List<SentenceCollection>> build() async => const [];
}

class _FakeDefaultTargetLanguageController
    extends DefaultTargetLanguageController {
  @override
  Future<String> build() async => 'ja';
}

class _FakeDefaultTranslationLanguageController
    extends DefaultTranslationLanguageController {
  @override
  Future<String> build() async => 'en';
}

void main() {
  testWidgets(
    'CollectionsMenuSheet opens on 375x812 without overflow and collapses advanced items by default',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            collectionsControllerProvider.overrideWith(
              _FakeCollectionsController.new,
            ),
            defaultTargetLanguageProvider.overrideWith(
              _FakeDefaultTargetLanguageController.new,
            ),
            defaultTranslationLanguageProvider.overrideWith(
              _FakeDefaultTranslationLanguageController.new,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.japaneseDarkTheme,
            home: const CollectionsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap the 3-dots menu button in AppBar
      final menuButton = find.byKey(const ValueKey('appbar_more_menu_button'));
      expect(menuButton, findsOneWidget);
      await tester.tap(menuButton);
      await tester.pumpAndSettle();

      // Sheet is open with no overflow
      final sheet = find.byKey(const ValueKey('collections_menu_sheet'));
      expect(sheet, findsOneWidget);
      expect(tester.takeException(), isNull);

      // Primary sections are immediately visible inside the sheet
      expect(
        find.descendant(of: sheet, matching: find.text('NA CO DZIEŃ')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('TREŚCI I WYSPY')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('Historia i dziennik dnia'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('Biegłość i statystyki'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('Twój plan i harmonogram dnia'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Import JSON')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Wyspy z serwera')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('Dla Koharu / Wyślij zwrot'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Ustawienia aplikacji')),
        findsOneWidget,
      );

      // Advanced items are hidden while collapsed
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('Zdalna baza / Synchronizacja'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('Głos lektora tłumaczenia'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Odblokowane języki')),
        findsNothing,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Filozofia metody')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('Język nauki (docelowy)'),
        ),
        findsNothing,
      );

      // Expand advanced section
      final toggle = find.byKey(const ValueKey('menu_advanced_toggle'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      // All advanced items are now visible with no overflow
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('Język nauki (docelowy)'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('Zdalna baza / Synchronizacja'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('Głos lektora tłumaczenia'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Odblokowane języki')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Filozofia metody')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
