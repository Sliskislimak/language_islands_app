import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/app_language.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/collections/presentation/language_management_dialog.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';
import 'package:language_islands_app/features/practice/providers/practice_session_notifier.dart';

Future<void> showSelectTargetLanguageDialog(
  BuildContext context, {
  SentenceCollection? collection,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => SelectTargetLanguageDialog(collection: collection),
  );
}

class SelectTargetLanguageDialog extends ConsumerWidget {
  const SelectTargetLanguageDialog({super.key, this.collection});

  final SentenceCollection? collection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final defaultTargetAsync = ref.watch(defaultTargetLanguageProvider);
    final defaultCode = defaultTargetAsync.valueOrNull ?? 'ja';

    final session = ref.watch(practiceSessionProvider);
    final currentCode = collection?.effectiveTargetLanguage ??
        (session != null && session.collection.id == collection?.id
            ? session.targetLanguage
            : (session?.targetLanguage ?? defaultCode));

    return Dialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.sakuraPrimary.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.school_rounded,
                      color: AppTheme.sakuraPrimary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          collection != null
                              ? 'Zmień język tej wyspy'
                              : 'Język nauki (docelowy)',
                          style: const TextStyle(
                            color: AppTheme.textLight,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          collection != null
                              ? 'Zmienia język wyłącznie wyspy „${collection!.title}”'
                              : 'Przełącza aktywną przestrzeń roboczą (nie zmienia istniejących wysp)',
                          style: const TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: AppTheme.textMuted),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(color: AppTheme.surfaceBorder, height: 1),
            Flexible(
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shrinkWrap: true,
                itemCount: AppLanguage.supportedLanguages.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final lang = AppLanguage.supportedLanguages[index];
                  final isSelected = lang.code == currentCode;

                  return Material(
                    color: isSelected
                        ? AppTheme.sakuraPrimary.withValues(alpha: 0.14)
                        : AppTheme.bgDark,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () async {
                        await _selectTargetLanguage(context, ref, lang);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected
                                ? AppTheme.sakuraPrimary
                                : AppTheme.surfaceBorder,
                            width: isSelected ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Text(
                              lang.flagEmoji,
                              style: const TextStyle(fontSize: 24),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        lang.name,
                                        style: TextStyle(
                                          color: isSelected
                                              ? AppTheme.sakuraPrimary
                                              : AppTheme.textLight,
                                          fontSize: 15,
                                          fontWeight: isSelected
                                              ? FontWeight.bold
                                              : FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        '(${lang.nativeName})',
                                        style: const TextStyle(
                                          color: AppTheme.textMuted,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Lektor docelowy: ${lang.voiceDisplayName} · ${lang.voiceName}',
                                    style: TextStyle(
                                      color: isSelected
                                          ? AppTheme.textLight.withValues(alpha: 0.85)
                                          : AppTheme.textMuted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (isSelected)
                              const Icon(
                                Icons.check_circle_rounded,
                                color: AppTheme.sakuraPrimary,
                                size: 22,
                              )
                            else
                              const Icon(
                                Icons.radio_button_unchecked_rounded,
                                color: AppTheme.textMuted,
                                size: 20,
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const Divider(color: AppTheme.surfaceBorder, height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: TextButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        showLanguageManagementDialog(context);
                      },
                      icon: const Icon(
                        Icons.settings_outlined,
                        size: 16,
                        color: AppTheme.textMuted,
                      ),
                      label: const Text(
                        'Odblokowane języki',
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 12,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text(
                      'Zamknij',
                      style: TextStyle(color: AppTheme.sakuraPrimary),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectTargetLanguage(
    BuildContext context,
    WidgetRef ref,
    AppLanguage lang,
  ) async {
    if (collection != null) {
      // Zmiana języka wyłącznie dla tej jednej wyspy (nigdy nie nadpisuje innych ani globalnego workspace)
      await ref
          .read(collectionsControllerProvider.notifier)
          .setTargetLanguageForCollection(collection!.id, lang.code);

      final session = ref.read(practiceSessionProvider);
      if (session != null && session.collection.id == collection!.id) {
        await ref
            .read(practiceSessionProvider.notifier)
            .setTargetLanguage(lang.code);
      }
    } else {
      // Globalny przełącznik aktywnej przestrzeni roboczej — NIGDY nie zmienia istniejących wysp
      await ref
          .read(defaultTargetLanguageProvider.notifier)
          .setLanguage(lang.code);
    }

    if (!context.mounted) return;
    Navigator.of(context).pop();

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          collection != null
              ? 'Zmieniono język wyspy „${collection!.title}” na ${lang.flagEmoji} ${lang.name}'
              : 'Aktywny język przestrzeni: ${lang.flagEmoji} ${lang.name}',
        ),
        backgroundColor: AppTheme.surfaceElevated,
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
