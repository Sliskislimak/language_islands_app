import 'package:language_islands_app/core/models/app_settings.dart';

/// Active execution backend mode for remote media and AI capabilities.
enum BackendMode {
  offlineOnly,
  selfHosted,
  managedCloudPro;

  String toValue() => switch (this) {
        BackendMode.offlineOnly => 'offline_only',
        BackendMode.selfHosted => 'self_hosted',
        BackendMode.managedCloudPro => 'managed_cloud_pro',
      };

  static BackendMode? fromString(String? raw) {
    if (raw == null) return null;
    return switch (raw.trim().toLowerCase()) {
      'offline_only' || 'offlineonly' => BackendMode.offlineOnly,
      'self_hosted' || 'selfhosted' => BackendMode.selfHosted,
      'managed_cloud_pro' || 'managedcloudpro' => BackendMode.managedCloudPro,
      _ => null,
    };
  }
}

/// Resolution status for a gated application capability.
enum FeatureAccessStatus {
  available,
  requiresSelfHostedConfig,
  requiresProPlan,
  disabledByFlag,
}

/// Immutable policy decision returned by [FeatureAccessPolicy].
class FeatureAccessDecision {
  const FeatureAccessDecision({
    required this.status,
    required this.reason,
  });

  final FeatureAccessStatus status;
  final String reason;

  bool get isAllowed => status == FeatureAccessStatus.available;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FeatureAccessDecision &&
          runtimeType == other.runtimeType &&
          status == other.status &&
          reason == other.reason;

  @override
  int get hashCode => Object.hash(status, reason);

  @override
  String toString() => 'FeatureAccessDecision(status: $status, reason: $reason)';
}

/// Port (Hexagonal Architecture) separating domain feature availability from
/// the concrete entitlement source (local flags, self-hosted config, or future
/// SaaS subscription provider such as StoreKit / RevenueCat).
abstract class FeatureAccessPolicy {
  BackendMode get activeBackendMode;

  /// Offline Native Vault (`native_vault.json`) read/write/export access.
  FeatureAccessDecision get offlineNativeVaultAccess;

  /// Remote STT transcription jobs (`/api/transcripts/jobs`).
  FeatureAccessDecision get cloudTranscriptionAccess;

  /// Remote on-demand FFmpeg slicing (`/api/transcripts/{id}/slice`).
  FeatureAccessDecision get cloudAudioSlicingAccess;

  /// Remote ready-islands listing and offline download (`/api/islands/*`).
  FeatureAccessDecision get cloudIslandsSyncAccess;

  /// Remote AI Coach endpoint access.
  FeatureAccessDecision get cloudAiCoachAccess;
}

/// Default local implementation backed by [AppSettings] feature flags,
/// self-hosted server credentials, and an extensible Pro subscription stub.
class LocalFeatureFlagEntitlements implements FeatureAccessPolicy {
  const LocalFeatureFlagEntitlements({
    required this.settings,
    required this.hasSelfHostedAuthToken,
    this.hasActiveProSubscription = false,
  });

  final AppSettings settings;
  final bool hasSelfHostedAuthToken;
  final bool hasActiveProSubscription;

  bool get _hasSelfHostedServerConfig =>
      settings.oracleServerUrl.trim().isNotEmpty && hasSelfHostedAuthToken;

  @override
  BackendMode get activeBackendMode => settings.effectiveBackendMode;

  /// Native Vault is strictly offline-first local storage and remains available
  /// regardless of remote backend mode or network connectivity.
  @override
  FeatureAccessDecision get offlineNativeVaultAccess =>
      const FeatureAccessDecision(
        status: FeatureAccessStatus.available,
        reason: 'Skarbiec Native działa w 100% lokalnie (offline-first).',
      );

  @override
  FeatureAccessDecision get cloudTranscriptionAccess => _evaluateCloudMedia(
        featureLabel: 'Transkrypcja audio w chmurze',
        flagEnabled: settings.enableOracleSync,
      );

  @override
  FeatureAccessDecision get cloudAudioSlicingAccess => _evaluateCloudMedia(
        featureLabel: 'Cięcie klipów audio na serwerze',
        flagEnabled: settings.enableOracleSync,
      );

  @override
  FeatureAccessDecision get cloudIslandsSyncAccess => _evaluateCloudMedia(
        featureLabel: 'Synchronizacja wysp z serwerem mediów',
        flagEnabled: settings.enableOracleSync,
      );

  @override
  FeatureAccessDecision get cloudAiCoachAccess => _evaluateCloudMedia(
        featureLabel: 'Zdalny AI Coach',
        flagEnabled: settings.enableAiCoach,
      );

  FeatureAccessDecision _evaluateCloudMedia({
    required String featureLabel,
    required bool flagEnabled,
  }) {
    return switch (activeBackendMode) {
      BackendMode.offlineOnly => FeatureAccessDecision(
          status: FeatureAccessStatus.disabledByFlag,
          reason: '$featureLabel jest wyłączona w trybie Offline-Only.',
        ),
      BackendMode.selfHosted => !flagEnabled
          ? FeatureAccessDecision(
              status: FeatureAccessStatus.disabledByFlag,
              reason: '$featureLabel jest wyłączona w ustawieniach funkcji.',
            )
          : !_hasSelfHostedServerConfig
              ? FeatureAccessDecision(
                  status: FeatureAccessStatus.requiresSelfHostedConfig,
                  reason:
                      '$featureLabel wymaga skonfigurowania adresu URL oraz tokena serwera.',
                )
              : FeatureAccessDecision(
                  status: FeatureAccessStatus.available,
                  reason: '$featureLabel jest dostępna przez serwer self-hosted.',
                ),
      BackendMode.managedCloudPro => !hasActiveProSubscription
          ? FeatureAccessDecision(
              status: FeatureAccessStatus.requiresProPlan,
              reason: '$featureLabel wymaga aktywnego planu Cloud Pro.',
            )
          : !flagEnabled
              ? FeatureAccessDecision(
                  status: FeatureAccessStatus.disabledByFlag,
                  reason: '$featureLabel jest wyłączona w ustawieniach funkcji.',
                )
              : FeatureAccessDecision(
                  status: FeatureAccessStatus.available,
                  reason: '$featureLabel jest dostępna w ramach planu Cloud Pro.',
                ),
    };
  }
}
