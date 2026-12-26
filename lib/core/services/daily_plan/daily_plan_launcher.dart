import 'package:language_islands_app/core/models/ai_coach_models.dart';
import 'package:language_islands_app/core/models/daily_plan_models.dart';
import 'package:language_islands_app/core/models/sentence.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/features/practice/session_preset.dart';

/// Wynik rozwiązania celu uruchomienia sesji treningowej (jednokolekcyjnej
/// lub przekrojowej z mapą właścicieli `sentenceOwnerCollectionIds`).
class CoachLaunchTarget {
  const CoachLaunchTarget({
    required this.collection,
    required this.focusSentenceIds,
    required this.sentenceOwnerCollectionIds,
    required this.preset,
  });

  final SentenceCollection collection;
  final List<String> focusSentenceIds;
  final Map<String, String> sentenceOwnerCollectionIds;
  final SessionPreset preset;
}

/// Współdzielony Smart Session Launcher używany zarówno przez `DailyPlanController`,
/// jak i przez `AiCoachController.resolveLaunchTarget` (bez duplikacji logiki).
class DailyPlanLauncher {
  const DailyPlanLauncher._();

  static CoachLaunchTarget resolveFromNextSessionPlan(
    NextSessionPlan plan,
    List<SentenceCollection> collections,
  ) {
    return resolve(
      focusSentenceIds: plan.focusSentenceIds,
      collections: collections,
      preset: plan.toSessionPreset(),
      preferredCollectionId: plan.collectionId,
      warmupClipRelativePath: plan.warmupClipRelativePath,
      syntheticTitlePrefix: 'Sesja AI Coach',
      syntheticTag: 'ai-coach',
    );
  }

  static CoachLaunchTarget resolveFromRecommendation(
    DailyRecommendation recommendation,
    List<SentenceCollection> collections,
  ) {
    return resolve(
      focusSentenceIds: recommendation.focusSentenceIds,
      collections: collections,
      preset: recommendation.preset,
      preferredCollectionId: recommendation.collectionId,
      explicitOwnerMap: recommendation.sentenceOwnerCollectionIds,
      warmupClipRelativePath: recommendation.preset.warmupClipRelativePath,
      syntheticTitlePrefix: 'Plan Dnia',
      syntheticTag: 'daily-plan',
    );
  }

  static CoachLaunchTarget resolve({
    required List<String> focusSentenceIds,
    required List<SentenceCollection> collections,
    required SessionPreset preset,
    String? preferredCollectionId,
    Map<String, String> explicitOwnerMap = const {},
    String? warmupClipRelativePath,
    String syntheticTitlePrefix = 'Sesja treningowa',
    String syntheticTag = 'daily-plan',
  }) {
    final collectionById = {for (final c in collections) c.id: c};
    final preferredCol = preferredCollectionId != null
        ? collectionById[preferredCollectionId]
        : null;

    final matchedSentences = <Sentence>[];
    final ownerMap = <String, String>{};
    final ownerIdsOrder = <String>{};
    final seenSentenceIds = <String>{};

    for (final rawId in focusSentenceIds) {
      final id = rawId.trim();
      if (id.isEmpty || !seenSentenceIds.add(id)) continue;

      Sentence? found;
      String? ownerId;

      final explicitOwnerId = explicitOwnerMap[id];
      final explicitCol =
          explicitOwnerId != null ? collectionById[explicitOwnerId] : null;
      if (explicitCol != null) {
        for (final s in explicitCol.sentences) {
          if (s.id == id) {
            found = s;
            ownerId = explicitCol.id;
            break;
          }
        }
      }

      if (found == null && preferredCol != null) {
        for (final s in preferredCol.sentences) {
          if (s.id == id) {
            found = s;
            ownerId = preferredCol.id;
            break;
          }
        }
      }

      if (found == null) {
        for (final col in collections) {
          for (final s in col.sentences) {
            if (s.id == id) {
              found = s;
              ownerId = col.id;
              break;
            }
          }
          if (found != null) break;
        }
      }

      if (found != null && ownerId != null) {
        matchedSentences.add(found);
        ownerMap[found.id] = ownerId;
        ownerIdsOrder.add(ownerId);
      }
    }

    if (matchedSentences.isNotEmpty) {
      if (ownerIdsOrder.length == 1) {
        final singleOwner = collectionById[ownerIdsOrder.first]!;
        return CoachLaunchTarget(
          collection: singleOwner,
          focusSentenceIds: matchedSentences.map((s) => s.id).toList(),
          sentenceOwnerCollectionIds: ownerMap,
          preset: preset,
        );
      }

      final firstOwner = collectionById[ownerIdsOrder.first]!;
      final synthetic = SentenceCollection(
        id: 'coach_cross_${DateTime.now().microsecondsSinceEpoch}',
        title: '$syntheticTitlePrefix (${ownerIdsOrder.length} wyspy)',
        cefrLevel: firstOwner.cefrLevel,
        tags: [syntheticTag],
        isCustomIsland: true,
        targetLanguage: firstOwner.targetLanguage,
        translationLanguage: firstOwner.translationLanguage,
        warmupAudioPath: warmupClipRelativePath,
        sentences: matchedSentences,
      );
      return CoachLaunchTarget(
        collection: synthetic,
        focusSentenceIds: matchedSentences.map((s) => s.id).toList(),
        sentenceOwnerCollectionIds: ownerMap,
        preset: preset,
      );
    }

    if (preferredCol != null && preferredCol.sentences.isNotEmpty) {
      return CoachLaunchTarget(
        collection: preferredCol,
        focusSentenceIds: const [],
        sentenceOwnerCollectionIds: const {},
        preset: preset,
      );
    }

    throw StateError(
      'Żadne ze wskazanych zdań ani kolekcji w planie nie istnieje lokalnie.',
    );
  }
}
