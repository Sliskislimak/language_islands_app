import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/accent_idol.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';

final accentIdolsControllerProvider =
    AsyncNotifierProvider<AccentIdolsController, List<AccentIdol>>(
  AccentIdolsController.new,
);

class AccentIdolsController extends AsyncNotifier<List<AccentIdol>> {
  @override
  Future<List<AccentIdol>> build() async {
    return ref.read(accentIdolRepositoryProvider).loadAll();
  }

  Future<void> saveIdol(AccentIdol idol) async {
    final updated = await ref.read(accentIdolRepositoryProvider).saveIdol(idol);
    state = AsyncData(updated);
  }

  Future<void> setActiveForLanguage(String idolId) async {
    final updated = await ref
        .read(accentIdolRepositoryProvider)
        .setActiveForLanguage(idolId);
    state = AsyncData(updated);
  }

  Future<void> deleteIdol(String idolId) async {
    final updated =
        await ref.read(accentIdolRepositoryProvider).deleteIdol(idolId);
    state = AsyncData(updated);
  }

  Future<void> addBookmarkToIdol(
    String idolId,
    AccentClipBookmark bookmark,
  ) async {
    final list = state.valueOrNull ?? await future;
    final idx = list.indexWhere((e) => e.id == idolId);
    if (idx < 0) return;
    final idol = list[idx];
    final nextBookmarks = List<AccentClipBookmark>.from(idol.clipBookmarks)
      ..add(bookmark);
    await saveIdol(idol.copyWith(clipBookmarks: nextBookmarks));
  }

  Future<void> removeBookmarkFromIdol(String idolId, String bookmarkId) async {
    final list = state.valueOrNull ?? await future;
    final idx = list.indexWhere((e) => e.id == idolId);
    if (idx < 0) return;
    final idol = list[idx];
    final nextBookmarks =
        idol.clipBookmarks.where((b) => b.id != bookmarkId).toList();
    await saveIdol(idol.copyWith(clipBookmarks: nextBookmarks));
  }

  Future<void> addExternalLink(String idolId, AccentExternalLink link) async {
    final list = state.valueOrNull ?? await future;
    final idx = list.indexWhere((e) => e.id == idolId);
    if (idx < 0) return;
    final idol = list[idx];
    final nextLinks = List<AccentExternalLink>.from(idol.externalLinks)
      ..add(link);
    await saveIdol(idol.copyWith(externalLinks: nextLinks));
  }

  Future<void> removeExternalLink(String idolId, String linkId) async {
    final list = state.valueOrNull ?? await future;
    final idx = list.indexWhere((e) => e.id == idolId);
    if (idx < 0) return;
    final idol = list[idx];
    final nextLinks = idol.externalLinks.where((l) => l.id != linkId).toList();
    await saveIdol(idol.copyWith(externalLinks: nextLinks));
  }

  Future<String> importLocalClipFile(
    String sourceFilePath, {
    String? preferredName,
  }) async {
    final rel = await ref
        .read(accentIdolRepositoryProvider)
        .importLocalClipFile(sourceFilePath, preferredName: preferredName);
    ref.invalidate(availableAccentClipsProvider);
    return rel;
  }
}

final availableAccentClipsProvider = FutureProvider<List<String>>((ref) async {
  final collections =
      ref.watch(collectionsControllerProvider).valueOrNull ?? const [];
  return ref
      .read(accentIdolRepositoryProvider)
      .listAvailableAccentClips(collections);
});
