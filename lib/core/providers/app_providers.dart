import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/config/learning_engine_config.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/services/ai_coach/ai_coach_service.dart';
import 'package:language_islands_app/core/services/audio_playback_service.dart';
import 'package:language_islands_app/core/services/azure_tts_service.dart';
import 'package:language_islands_app/core/services/daily_plan/daily_plan_engine.dart';
import 'package:language_islands_app/core/services/entitlements/feature_access_policy.dart';
import 'package:language_islands_app/core/services/learning_engine/fsrs_review_service.dart';
import 'package:language_islands_app/core/services/learning_engine/learning_engine_migration_service.dart';
import 'package:language_islands_app/core/services/media/media_processing_backend.dart';
import 'package:language_islands_app/core/services/media/offline_noop_media_backend.dart';
import 'package:language_islands_app/core/services/media/self_hosted_media_backend.dart';
import 'package:language_islands_app/core/services/oracle/oracle_island_service.dart';
import 'package:language_islands_app/core/services/pip_service.dart';
import 'package:language_islands_app/data/repositories/accent_idol_repository.dart';
import 'package:language_islands_app/data/repositories/ai_report_repository.dart';
import 'package:language_islands_app/data/repositories/app_settings_repository.dart';
import 'package:language_islands_app/data/repositories/collection_repository.dart';
import 'package:language_islands_app/data/repositories/daily_plan_override_repository.dart';
import 'package:language_islands_app/data/repositories/fsrs_state_repository.dart';
import 'package:language_islands_app/data/repositories/kanji_repository.dart';
import 'package:language_islands_app/data/repositories/language_settings_repository.dart';
import 'package:language_islands_app/data/repositories/native_vault_repository.dart';
import 'package:language_islands_app/data/repositories/plan_feedback_repository.dart';
import 'package:language_islands_app/data/repositories/rating_history_repository.dart';
import 'package:language_islands_app/data/repositories/remote_database_repository.dart';
import 'package:language_islands_app/data/repositories/roadmap_state_repository.dart';
import 'package:language_islands_app/data/repositories/schedule_repository.dart';
import 'package:language_islands_app/data/repositories/session_log_repository.dart';
import 'package:language_islands_app/data/repositories/user_metrics_repository.dart';
import 'package:language_islands_app/features/settings/providers/app_settings_controller.dart';

final learningEngineConfigProvider = Provider<LearningEngineConfig>((ref) {
  return const LearningEngineConfig();
});

final fsrsStateRepositoryProvider = Provider<FsrsStateRepository>((ref) {
  return FsrsStateRepository();
});

final fsrsReviewServiceProvider = Provider<FsrsReviewService>((ref) {
  final config = ref.watch(learningEngineConfigProvider);
  return FsrsReviewService(config: config);
});

final learningEngineMigrationServiceProvider =
    Provider<LearningEngineMigrationService>((ref) {
  return LearningEngineMigrationService(
    settingsRepository: ref.read(appSettingsRepositoryProvider),
    collectionRepository: ref.read(collectionRepositoryProvider),
    fsrsStateRepository: ref.read(fsrsStateRepositoryProvider),
  );
});

final remoteDatabaseRepositoryProvider = Provider<RemoteDatabaseRepository>((ref) {
  final repo = RemoteDatabaseRepository();
  ref.onDispose(repo.dispose);
  return repo;
});

final kanjiRepositoryProvider = Provider<KanjiRepository>((ref) {
  return KanjiRepository();
});

final languageSettingsRepositoryProvider =
    Provider<LanguageSettingsRepository>((ref) {
  return LanguageSettingsRepository();
});

final accentIdolRepositoryProvider = Provider<AccentIdolRepository>((ref) {
  return AccentIdolRepository();
});

final sessionLogRepositoryProvider = Provider<SessionLogRepository>((ref) {
  return SessionLogRepository();
});

final ratingHistoryRepositoryProvider =
    Provider<RatingHistoryRepository>((ref) {
  return RatingHistoryRepository();
});

final aiReportRepositoryProvider = Provider<AiReportRepository>((ref) {
  return AiReportRepository();
});

final aiCoachServiceProvider = Provider<AiCoachService>((ref) {
  final service = AiCoachService();
  ref.onDispose(service.dispose);
  return service;
});

final appSettingsRepositoryProvider = Provider<AppSettingsRepository>((ref) {
  return AppSettingsRepository();
});

final collectionRepositoryProvider = Provider<CollectionRepository>((ref) {
  return CollectionRepository();
});

final userMetricsRepositoryProvider = Provider<UserMetricsRepository>((ref) {
  return UserMetricsRepository();
});

final scheduleRepositoryProvider = Provider<ScheduleRepository>((ref) {
  return ScheduleRepository();
});

final oracleIslandServiceProvider = Provider<OracleIslandService>((ref) {
  final service = OracleIslandService();
  ref.onDispose(service.dispose);
  return service;
});

final azureTtsServiceProvider = Provider<AzureTtsService>((ref) {
  final service = AzureTtsService();
  ref.onDispose(service.dispose);
  return service;
});

final pipServiceProvider = Provider<PipService>((ref) {
  final service = PipService();
  ref.onDispose(service.stop);
  return service;
});

/// Whether the current platform can host the floating PiP bar (iOS 15+).
final pipSupportedProvider = FutureProvider<bool>((ref) {
  return ref.read(pipServiceProvider).isSupported();
});

final audioPlaybackServiceProvider = Provider<AudioPlaybackService>((ref) {
  final service = AudioPlaybackService();
  ref.onDispose(() async {
    await service.dispose();
  });
  return service;
});

final planFeedbackRepositoryProvider = Provider<PlanFeedbackRepository>((ref) {
  return PlanFeedbackRepository();
});

final roadmapStateRepositoryProvider = Provider<RoadmapStateRepository>((ref) {
  return RoadmapStateRepository();
});

final dailyPlanEngineProvider = Provider<DailyPlanEngine>((ref) {
  return DailyPlanEngine();
});

final dailyPlanOverrideRepositoryProvider =
    Provider<DailyPlanOverrideRepository>((ref) {
  return DailyPlanOverrideRepository();
});

final nativeVaultRepositoryProvider = Provider<NativeVaultRepository>((ref) {
  return NativeVaultRepository();
});

final featureAccessPolicyProvider = Provider<FeatureAccessPolicy>((ref) {
  final settings =
      ref.watch(appSettingsProvider).valueOrNull ?? const AppSettings();
  final apiKeys =
      ref.watch(localApiKeysProvider).valueOrNull ?? const LocalApiKeys();
  return LocalFeatureFlagEntitlements(
    settings: settings,
    hasSelfHostedAuthToken: apiKeys.hasOracleToken,
  );
});

final mediaProcessingBackendProvider = Provider<MediaProcessingBackend>((ref) {
  final policy = ref.watch(featureAccessPolicyProvider);
  if (policy.activeBackendMode != BackendMode.selfHosted) {
    return const OfflineNoopMediaBackend();
  }
  final settings =
      ref.watch(appSettingsProvider).valueOrNull ?? const AppSettings();
  final apiKeys =
      ref.watch(localApiKeysProvider).valueOrNull ?? const LocalApiKeys();
  final backend = SelfHostedMediaBackend(
    baseUrl: settings.oracleServerUrl,
    authToken: apiKeys.oracleAuthToken,
    islandService: ref.read(oracleIslandServiceProvider),
  );
  ref.onDispose(backend.dispose);
  return backend;
});
