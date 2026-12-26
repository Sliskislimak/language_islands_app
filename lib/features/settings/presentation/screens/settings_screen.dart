import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:language_islands_app/core/models/app_language.dart';
import 'package:language_islands_app/core/models/app_settings.dart';
import 'package:language_islands_app/core/models/hvpt_voice_config.dart';
import 'package:language_islands_app/core/models/local_api_keys.dart';
import 'package:language_islands_app/core/models/oracle_island_models.dart';
import 'package:language_islands_app/core/models/sentence_collection.dart';
import 'package:language_islands_app/core/models/tts_voice_profile.dart';
import 'package:language_islands_app/core/providers/app_providers.dart';
import 'package:language_islands_app/core/services/tts/elevenlabs_tts_provider.dart';
import 'package:language_islands_app/core/theme/app_theme.dart';
import 'package:language_islands_app/features/collections/providers/collections_controller.dart';
import 'package:language_islands_app/features/collections/providers/language_settings_controller.dart';
import 'package:language_islands_app/features/metrics/providers/metrics_controller.dart';
import 'package:language_islands_app/features/settings/providers/app_settings_controller.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  String _selectedTargetLangCode = 'ja';
  bool _initializedTargetLang = false;

  // Target voice profile form controllers
  late final TextEditingController _targetVoiceIdCtrl = TextEditingController();
  late final TextEditingController _targetModelIdCtrl = TextEditingController();
  late final TextEditingController _targetBaseUrlCtrl = TextEditingController();
  late final TextEditingController _targetInstructionsCtrl =
      TextEditingController();
  double _targetStability = 0.5;
  double _targetSimilarity = 0.75;
  TtsProviderType _targetProvider = TtsProviderType.edgeFree;

  // Translation voice profile form controllers
  late final TextEditingController _transVoiceIdCtrl = TextEditingController();
  late final TextEditingController _transModelIdCtrl = TextEditingController();
  late final TextEditingController _transBaseUrlCtrl = TextEditingController();
  TtsProviderType _transProvider = TtsProviderType.edgeFree;
  String _transLocale = 'pl-PL';

  // Local API keys & Oracle controllers
  late final TextEditingController _azureKeyCtrl = TextEditingController();
  late final TextEditingController _azureRegionCtrl = TextEditingController();
  late final TextEditingController _elevenLabsKeyCtrl = TextEditingController();
  late final TextEditingController _openAiKeyCtrl = TextEditingController();
  late final TextEditingController _oracleUrlCtrl = TextEditingController();
  late final TextEditingController _oracleTokenCtrl = TextEditingController();

  bool _keysHydrated = false;
  bool _settingsHydrated = false;

  bool _obscureAzure = true;
  bool _obscureElevenLabs = true;
  bool _obscureOpenAi = true;
  bool _obscureOracleToken = true;

  bool _isTestingTarget = false;
  bool _isTestingTranslation = false;
  bool _isFetchingVoices = false;
  bool _isTestingOracle = false;
  bool _isResettingFsrs = false;
  String? _oracleTestResult;
  bool _oracleTestSuccess = false;
  List<ElevenLabsVoice> _elevenLabsVoices = const [];

  @override
  void dispose() {
    _targetVoiceIdCtrl.dispose();
    _targetModelIdCtrl.dispose();
    _targetBaseUrlCtrl.dispose();
    _targetInstructionsCtrl.dispose();
    _transVoiceIdCtrl.dispose();
    _transModelIdCtrl.dispose();
    _transBaseUrlCtrl.dispose();
    _azureKeyCtrl.dispose();
    _azureRegionCtrl.dispose();
    _elevenLabsKeyCtrl.dispose();
    _openAiKeyCtrl.dispose();
    _oracleUrlCtrl.dispose();
    _oracleTokenCtrl.dispose();
    super.dispose();
  }

  void _hydrateSettingsIfNeeded(AppSettings settings) {
    if (_settingsHydrated) return;
    _settingsHydrated = true;
    _oracleUrlCtrl.text = settings.oracleServerUrl;
    _loadTargetProfileIntoForm(settings, _selectedTargetLangCode);
    _loadTranslationProfileIntoForm(settings.translationVoiceProfile);
  }

  void _hydrateKeysIfNeeded(LocalApiKeys keys) {
    if (_keysHydrated) return;
    _keysHydrated = true;
    _azureKeyCtrl.text = keys.azureKey;
    _azureRegionCtrl.text = keys.azureRegion;
    _elevenLabsKeyCtrl.text = keys.elevenLabsApiKey;
    _openAiKeyCtrl.text = keys.openAiCompatibleApiKey;
    _oracleTokenCtrl.text = keys.oracleAuthToken;
  }

  void _loadTargetProfileIntoForm(AppSettings settings, String langCode) {
    final profile = settings.targetVoiceProfileFor(langCode);
    _targetProvider = profile.providerType;
    _targetVoiceIdCtrl.text = profile.voiceId;
    _targetModelIdCtrl.text = profile.modelId ??
        (profile.providerType == TtsProviderType.elevenLabs
            ? TtsVoiceProfile.defaultElevenLabsModel
            : profile.providerType == TtsProviderType.openAiCompatible
                ? TtsVoiceProfile.defaultOpenAiModel
                : '');
    _targetBaseUrlCtrl.text = profile.baseUrl ??
        (profile.providerType == TtsProviderType.openAiCompatible
            ? TtsVoiceProfile.defaultOpenAiBaseUrl
            : '');
    _targetInstructionsCtrl.text = profile.instructions ?? '';
    _targetStability = profile.stability ?? 0.5;
    _targetSimilarity = profile.similarityBoost ?? 0.75;
  }

  void _loadTranslationProfileIntoForm(TtsVoiceProfile profile) {
    _transProvider = profile.providerType;
    _transLocale = profile.locale;
    _transVoiceIdCtrl.text = profile.voiceId;
    _transModelIdCtrl.text = profile.modelId ?? '';
    _transBaseUrlCtrl.text = profile.baseUrl ?? '';
  }

  TtsVoiceProfile _buildTargetProfileFromForm() {
    final lang =
        AppLanguage.fromCode(_selectedTargetLangCode) ?? AppLanguage.japanese;
    return TtsVoiceProfile(
      providerType: _targetProvider,
      voiceId: _targetVoiceIdCtrl.text.trim(),
      locale: lang.locale,
      modelId: _targetModelIdCtrl.text.trim().isEmpty
          ? null
          : _targetModelIdCtrl.text.trim(),
      baseUrl: _targetBaseUrlCtrl.text.trim().isEmpty
          ? null
          : _targetBaseUrlCtrl.text.trim(),
      stability: _targetStability,
      similarityBoost: _targetSimilarity,
      instructions: _targetInstructionsCtrl.text.trim().isEmpty
          ? null
          : _targetInstructionsCtrl.text.trim(),
    );
  }

  TtsVoiceProfile _buildTranslationProfileFromForm() {
    return TtsVoiceProfile(
      providerType: _transProvider,
      voiceId: _transVoiceIdCtrl.text.trim(),
      locale: _transLocale,
      modelId: _transModelIdCtrl.text.trim().isEmpty
          ? null
          : _transModelIdCtrl.text.trim(),
      baseUrl: _transBaseUrlCtrl.text.trim().isEmpty
          ? null
          : _transBaseUrlCtrl.text.trim(),
    );
  }

  LocalApiKeys _buildKeysFromForm() {
    return LocalApiKeys(
      azureKey: _azureKeyCtrl.text.trim(),
      azureRegion: _azureRegionCtrl.text.trim().isEmpty
          ? 'westeurope'
          : _azureRegionCtrl.text.trim(),
      elevenLabsApiKey: _elevenLabsKeyCtrl.text.trim(),
      openAiCompatibleApiKey: _openAiKeyCtrl.text.trim(),
      oracleAuthToken: _oracleTokenCtrl.text.trim(),
    );
  }

  Future<void> _saveTargetProfile() async {
    final profile = _buildTargetProfileFromForm();
    await ref
        .read(appSettingsProvider.notifier)
        .setTargetVoiceProfile(_selectedTargetLangCode, profile);
    if (mounted) {
      _showSnack('Zapisano profil TTS dla języka $_selectedTargetLangCode.');
    }
  }

  Future<void> _saveTranslationProfile() async {
    final profile = _buildTranslationProfileFromForm();
    await ref
        .read(appSettingsProvider.notifier)
        .setTranslationVoiceProfile(profile);
    if (mounted) {
      _showSnack('Zapisano profil lektora tłumaczeń.');
    }
  }

  Future<void> _saveApiKeys() async {
    await ref
        .read(localApiKeysProvider.notifier)
        .saveKeys(_buildKeysFromForm());
    if (mounted) {
      _showSnack('Klucze API zapisane lokalnie (api_keys.local.json).');
    }
  }

  Future<void> _saveOracleConfig() async {
    await ref
        .read(appSettingsProvider.notifier)
        .setOracleServerUrl(_oracleUrlCtrl.text.trim());
    await ref
        .read(localApiKeysProvider.notifier)
        .saveKeys(_buildKeysFromForm());
    if (mounted) {
      _showSnack('Zapisano konfigurację serwera Oracle Cloud.');
    }
  }

  Future<void> _testOracleConnection() async {
    setState(() {
      _isTestingOracle = true;
      _oracleTestResult = null;
    });
    try {
      final savedSettings = ref.read(appSettingsProvider).valueOrNull;
      final savedKeys = ref.read(localApiKeysProvider).valueOrNull;
      final url = _oracleUrlCtrl.text.trim().isNotEmpty
          ? _oracleUrlCtrl.text.trim()
          : (savedSettings?.oracleServerUrl ?? '');
      final token = _oracleTokenCtrl.text.trim().isNotEmpty
          ? _oracleTokenCtrl.text.trim()
          : (savedKeys?.oracleAuthToken ?? '');

      final health = await ref.read(oracleIslandServiceProvider).checkConnection(
            baseUrl: url,
            authToken: token,
          );
      if (!mounted) return;
      final ff = health.ffmpeg ? '✓' : '✗';
      final wh = health.whisper ? '✓' : '✗';
      final om = health.omnirouteConfigured ? '✓' : '✗';
      setState(() {
        _oracleTestSuccess = true;
        _oracleTestResult =
            'Połączono · Token OK · FFmpeg $ff · Whisper $wh · OmniRoute $om';
      });
    } on OracleApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _oracleTestSuccess = false;
        _oracleTestResult = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _oracleTestSuccess = false;
        _oracleTestResult =
            'Błąd połączenia. Sprawdź czy Tailscale jest włączony oraz adres URL ($e).';
      });
    } finally {
      if (mounted) setState(() => _isTestingOracle = false);
    }
  }

  Future<void> _testTargetVoice() async {
    setState(() => _isTestingTarget = true);
    try {
      final profile = _buildTargetProfileFromForm();
      final keys = _buildKeysFromForm();
      final tts = ref.read(azureTtsServiceProvider);
      final samplePath = await tts.synthesizeTestSample(
        languageCode: _selectedTargetLangCode,
        profile: profile,
        keys: keys,
      );
      await ref.read(audioPlaybackServiceProvider).playFile(samplePath);
    } catch (e) {
      if (mounted) {
        _showSnack('Błąd testu głosu: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isTestingTarget = false);
    }
  }

  Future<void> _testTranslationVoice() async {
    setState(() => _isTestingTranslation = true);
    try {
      final profile = _buildTranslationProfileFromForm();
      final keys = _buildKeysFromForm();
      final langCode = _transLocale.split('-').first.toLowerCase();
      final tts = ref.read(azureTtsServiceProvider);
      final samplePath = await tts.synthesizeTestSample(
        languageCode: langCode,
        profile: profile,
        keys: keys,
      );
      await ref.read(audioPlaybackServiceProvider).playFile(samplePath);
    } catch (e) {
      if (mounted) {
        _showSnack('Błąd testu głosu tłumaczenia: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isTestingTranslation = false);
    }
  }

  Future<void> _fetchElevenLabsVoices() async {
    final key = _elevenLabsKeyCtrl.text.trim();
    if (key.isEmpty) {
      _showSnack(
        'Najpierw wpisz klucz API ElevenLabs w sekcji 4 (Klucze API).',
        isError: true,
      );
      return;
    }

    setState(() => _isFetchingVoices = true);
    try {
      final voices =
          await ref.read(azureTtsServiceProvider).fetchElevenLabsVoices(key);
      if (!mounted) return;
      setState(() => _elevenLabsVoices = voices);
      _showSnack('Pobrano ${voices.length} głosów z konta ElevenLabs.');
    } catch (e) {
      if (mounted) {
        _showSnack('Błąd pobierania głosów: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isFetchingVoices = false);
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: TextStyle(
            color: isError ? Colors.white : AppTheme.textLight,
            fontSize: 13,
          ),
        ),
        backgroundColor:
            isError ? Colors.redAccent.shade700 : AppTheme.surfaceElevated,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(appSettingsProvider);
    final keysAsync = ref.watch(localApiKeysProvider);
    final unlockedLanguages = ref.watch(unlockedLanguagesProvider);
    final collections = ref.watch(collectionsControllerProvider).valueOrNull ??
        const <SentenceCollection>[];
    final defaultTarget =
        ref.watch(defaultTargetLanguageProvider).valueOrNull ?? 'ja';

    if (!_initializedTargetLang) {
      _initializedTargetLang = true;
      _selectedTargetLangCode = defaultTarget;
    }

    final settings = settingsAsync.valueOrNull;
    final keys = keysAsync.valueOrNull;

    if (settings != null) _hydrateSettingsIfNeeded(settings);
    if (keys != null) _hydrateKeysIfNeeded(keys);

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      appBar: AppBar(
        backgroundColor: AppTheme.bgDark,
        title: const Text(
          'Ustawienia',
          style: TextStyle(color: AppTheme.textLight, fontSize: 18),
        ),
      ),
      body: settings == null || keys == null
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.sakuraPrimary),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
              children: [
                _buildActiveLanguageSection(
                  activeLangCode: defaultTarget,
                  unlockedLanguages: unlockedLanguages,
                  settings: settings,
                ),
                const SizedBox(height: 16),
                _buildFeatureFlagsSection(settings),
                const SizedBox(height: 16),
                _buildTargetTtsSection(
                  settings,
                  unlockedLanguages,
                  collections,
                ),
                const SizedBox(height: 16),
                _buildHvptSection(settings),
                const SizedBox(height: 16),
                _buildTranslationTtsSection(unlockedLanguages),
                const SizedBox(height: 16),
                _buildApiKeysSection(),
                const SizedBox(height: 16),
                _buildOracleSection(),
                const SizedBox(height: 16),
                _buildLearningEngineSection(settings),
              ],
            ),
    );
  }

  Widget _buildHvptSection(AppSettings settings) {
    final lang =
        AppLanguage.fromCode(_selectedTargetLangCode) ?? AppLanguage.japanese;
    final hvpt = settings.hvptConfigFor(lang.code);
    final selectedVoiceIds = hvpt.voiceProfiles.map((p) => p.voiceId).toSet();

    return _SettingsCard(
      title: 'HVPT — Rotacja głosów (Percepcja · ${lang.code.toUpperCase()})',
      subtitle:
          'Działa wyłącznie w trybie osłuchu / Shadowingu (oddzielnie od stałego głosu Idola w Accent Lab i próbek native). Dla płatnych API (BYOK) odtwarza tylko zbuforowane warianty — zero ukrytych kosztów.',
      icon: Icons.surround_sound_rounded,
      children: [
        _FlagSwitchTile(
          title: 'Włącz rotację 2–4 głosów HVPT (${lang.name})',
          subtitle: hvpt.isEffectivelyEnabled
              ? 'Aktywna pula: ${hvpt.voiceProfiles.length} głosów (offline fallback → głos główny).'
              : 'Wybierz min. 2 głosy poniżej i włącz przełącznik.',
          value: hvpt.enabled,
          onChanged: (enabled) {
            var nextProfiles = hvpt.voiceProfiles;
            if (enabled && nextProfiles.length < HvptVoiceConfig.minPoolSize) {
              nextProfiles = HvptVoiceConfig.defaultForLanguage(
                lang.code,
                enabled: true,
              ).voiceProfiles;
            }
            ref.read(appSettingsProvider.notifier).setHvptConfig(
                  lang.code,
                  hvpt.copyWith(enabled: enabled, voiceProfiles: nextProfiles),
                );
          },
        ),
        const SizedBox(height: 10),
        const _FieldLabel('Pula głosów Edge Neural (2–4 głosy)'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: lang.allEdgeVoices.map((opt) {
            final isSelected = selectedVoiceIds.contains(opt.voiceName);
            return FilterChip(
              label: Text(opt.fullLabel),
              selected: isSelected,
              showCheckmark: false,
              selectedColor: AppTheme.greenMatcha.withValues(alpha: 0.2),
              backgroundColor: AppTheme.surfaceElevated,
              labelStyle: TextStyle(
                color: isSelected ? AppTheme.greenMatcha : AppTheme.textLight,
                fontSize: 12,
              ),
              side: BorderSide(
                color: isSelected
                    ? AppTheme.greenMatcha
                    : AppTheme.surfaceBorder,
              ),
              onSelected: (selected) {
                final updated = List<TtsVoiceProfile>.from(hvpt.voiceProfiles);
                if (selected) {
                  if (updated.length >= HvptVoiceConfig.maxPoolSize) {
                    _showSnack(
                      'Maksymalna pula HVPT to ${HvptVoiceConfig.maxPoolSize} głosy.',
                    );
                    return;
                  }
                  if (!updated.any((p) => p.voiceId == opt.voiceName)) {
                    updated.add(
                      TtsVoiceProfile(
                        providerType: TtsProviderType.edgeFree,
                        voiceId: opt.voiceName,
                        locale: lang.locale,
                      ),
                    );
                  }
                } else {
                  updated.removeWhere((p) => p.voiceId == opt.voiceName);
                }
                ref.read(appSettingsProvider.notifier).setHvptConfig(
                      lang.code,
                      hvpt.copyWith(voiceProfiles: updated),
                    );
              },
            );
          }).toList(),
        ),
      ],
    );
  }

  Future<void> _confirmAndResetLearningEngine() async {
    if (_isResettingFsrs) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppTheme.surfaceBorder),
        ),
        title: const Text(
          'Wyzerować oceny i zresetować FSRS?',
          style: TextStyle(
            color: AppTheme.textLight,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: const Text(
          'Operacja wyzeruje oceny gwiazdkowe (Shadowing i Recall) we wszystkich kolekcjach oraz zainicjalizuje czysty stan kart FSRS (State.learning, UTC).\n\n'
          'Zachowane zostaną wszystkie kolekcje, zdania, pliki audio, notatki, emoji oraz liczniki REPS.',
          style: TextStyle(
            color: AppTheme.textMuted,
            fontSize: 13,
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(
              'Anuluj',
              style: TextStyle(color: AppTheme.textMuted),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.sakuraPrimary,
              foregroundColor: AppTheme.bgDark,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Wyzeruj oceny i uruchom FSRS'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    setState(() => _isResettingFsrs = true);
    try {
      final result = await ref
          .read(learningEngineMigrationServiceProvider)
          .executeCleanMigration();
      ref.invalidate(collectionsControllerProvider);
      ref.invalidate(appSettingsProvider);
      ref.invalidate(metricsControllerProvider);
      if (mounted) {
        _showSnack(
          'Zresetowano FSRS (${result.resetRatingsCount} zdań wyzerowanych, REPS zachowane).',
        );
      }
    } catch (e) {
      if (mounted) {
        _showSnack('Błąd resetu FSRS: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isResettingFsrs = false);
      }
    }
  }

  Widget _buildLearningEngineSection(AppSettings settings) {
    final isMigrated = settings.learningEngineMigrationVersion >= 1;
    return _SettingsCard(
      title: '6. Silnik Pamięci (FSRS · ARTS)',
      subtitle:
          'Lokalny model pamięci DSR (FSRS-6, offline, UTC) oraz pomiar czasu reakcji dla trybu Active Recall.',
      icon: Icons.memory_rounded,
      children: [
        Text(
          isMigrated
              ? 'Status migracji: aktywna (v${settings.learningEngineMigrationVersion}).'
              : 'Status migracji: oczekuje na inicjalizację czystego stanu FSRS.',
          style: const TextStyle(
            color: AppTheme.textMuted,
            fontSize: 12.5,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const ValueKey('settings_reset_fsrs_button'),
            onPressed:
                _isResettingFsrs ? null : _confirmAndResetLearningEngine,
            icon: _isResettingFsrs
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppTheme.sakuraPrimary,
                    ),
                  )
                : const Icon(Icons.restart_alt_rounded, size: 18),
            label: const Text(
              'Wyzeruj oceny i zainicjalizuj FSRS od nowa (zachowaj REPS)',
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.sakuraPrimary,
              side: const BorderSide(color: AppTheme.sakuraPrimary),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Sekcja 0: Aktywny język nauki (Active Language Workspace)
  // ---------------------------------------------------------------------------

  Widget _buildActiveLanguageSection({
    required String activeLangCode,
    required List<AppLanguage> unlockedLanguages,
    required AppSettings settings,
  }) {
    final normalizedActive = activeLangCode.trim().toLowerCase();
    final languages = unlockedLanguages.isNotEmpty
        ? unlockedLanguages
        : AppLanguage.supportedLanguages;

    return _SettingsCard(
      title: 'Aktywny język nauki',
      subtitle:
          'Dostosowuje dolne zakładki, listy zdań, statystyki CEFR, dziennik dnia, Accent Lab i raporty AI Coacha do wybranego języka.',
      icon: Icons.school_rounded,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: languages.map((lang) {
            final isSelected = lang.code == normalizedActive;
            return ChoiceChip(
              key: ValueKey('settings_active_lang_${lang.code}'),
              label: Text('${lang.flagEmoji} ${lang.name}'),
              selected: isSelected,
              showCheckmark: false,
              selectedColor: AppTheme.sakuraPrimary.withValues(alpha: 0.2),
              backgroundColor: AppTheme.bgDark,
              side: BorderSide(
                color: isSelected
                    ? AppTheme.sakuraPrimary
                    : AppTheme.surfaceBorder,
              ),
              labelStyle: TextStyle(
                color: isSelected ? AppTheme.sakuraPrimary : AppTheme.textLight,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                fontSize: 13,
              ),
              onSelected: (selected) async {
                if (!selected || isSelected) return;
                await ref
                    .read(defaultTargetLanguageProvider.notifier)
                    .setLanguage(lang.code);
                if (!mounted) return;
                setState(() {
                  _selectedTargetLangCode = lang.code;
                  _loadTargetProfileIntoForm(settings, lang.code);
                });
              },
            );
          }).toList(),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Sekcja 1: Moduły opcjonalne (Feature Flags)
  // ---------------------------------------------------------------------------
  Widget _buildFeatureFlagsSection(AppSettings settings) {
    return _SettingsCard(
      title: '1. Moduły opcjonalne',
      subtitle: 'Włącz lub ukryj zaawansowane moduły v2.0.',
      icon: Icons.tune_rounded,
      children: [
        _FlagSwitchTile(
          title: 'Accent Lab (Idole i A/B)',
          subtitle: 'Klipowanie próbek native i porównywanie wymowy.',
          value: settings.enableAccentLab,
          onChanged: (v) => ref
              .read(appSettingsProvider.notifier)
              .setFeatureFlag(enableAccentLab: v),
        ),
        const Divider(height: 1),
        _FlagSwitchTile(
          title: 'Oracle Cloud / Second Brain Sync',
          subtitle: 'Dwukierunkowa synchronizacja z własnym serwerem.',
          value: settings.enableOracleSync,
          onChanged: (v) => ref
              .read(appSettingsProvider.notifier)
              .setFeatureFlag(enableOracleSync: v),
        ),
        const Divider(height: 1),
        _FlagSwitchTile(
          title: 'AI Coach (Raporty)',
          subtitle: 'Analiza słabych punktów i rekomendacje sesji.',
          value: settings.enableAiCoach,
          onChanged: (v) => ref
              .read(appSettingsProvider.notifier)
              .setFeatureFlag(enableAiCoach: v),
        ),
        const Divider(height: 1),
        _FlagSwitchTile(
          title: 'Adaptacyjny Plan Dnia (Zero-Tokenów)',
          subtitle:
              'Lokalna karta „Na teraz” (FSRS + konsolidacja snem) oraz 12-etapowy plan 90 dni.',
          value: settings.enableDailyPlan,
          onChanged: (v) => ref
              .read(appSettingsProvider.notifier)
              .setFeatureFlag(enableDailyPlan: v),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Sekcja 2: Silnik TTS (Język docelowy per język)
  // ---------------------------------------------------------------------------
  Widget _buildTargetTtsSection(
    AppSettings settings,
    List<AppLanguage> unlockedLanguages,
    List<SentenceCollection> collections,
  ) {
    final targetCodes = <String>{
      ...unlockedLanguages.map((l) => l.code),
      ...collections.map((c) => c.effectiveTargetLanguage),
      'ja',
      _selectedTargetLangCode,
    };
    final languages = AppLanguage.supportedLanguages
        .where((l) => targetCodes.contains(l.code))
        .toList();
    final currentLang = AppLanguage.fromCode(_selectedTargetLangCode) ??
        (languages.isNotEmpty ? languages.first : AppLanguage.japanese);

    return _SettingsCard(
      title: '2. Silnik TTS — Język docelowy',
      subtitle:
          'Osobny profil głosu dla każdego języka. Zmiana głosu nie kasuje starego cache.',
      icon: Icons.record_voice_over_rounded,
      children: [
        const _FieldLabel('Wybierz język docelowy'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: languages.map((lang) {
            final selected = lang.code == _selectedTargetLangCode;
            return ChoiceChip(
              label: Text('${lang.flagEmoji} ${lang.name} (${lang.code})'),
              selected: selected,
              selectedColor: AppTheme.sakuraPrimary.withValues(alpha: 0.22),
              backgroundColor: AppTheme.surfaceElevated,
              labelStyle: TextStyle(
                color: selected ? AppTheme.sakuraPrimary : AppTheme.textMuted,
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
              ),
              side: BorderSide(
                color:
                    selected ? AppTheme.sakuraPrimary : AppTheme.surfaceBorder,
              ),
              onSelected: (_) {
                setState(() {
                  _selectedTargetLangCode = lang.code;
                  _loadTargetProfileIntoForm(settings, lang.code);
                });
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        const _FieldLabel('Dostawca TTS'),
        const SizedBox(height: 6),
        DropdownButtonFormField<TtsProviderType>(
          initialValue: _targetProvider,
          dropdownColor: AppTheme.surfaceElevated,
          style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
          decoration: _inputDecoration(),
          items: [
            TtsProviderType.edgeFree,
            TtsProviderType.azure,
            TtsProviderType.elevenLabs,
            TtsProviderType.openAiCompatible,
          ]
              .map(
                (type) => DropdownMenuItem(
                  value: type,
                  child: Text(type.displayName),
                ),
              )
              .toList(),
          onChanged: (next) {
            if (next == null) return;
            setState(() {
              _targetProvider = next;
              final preset = TtsVoiceProfile.defaultForProvider(
                providerType: next,
                languageCode: _selectedTargetLangCode,
              );
              _targetVoiceIdCtrl.text = preset.voiceId;
              _targetModelIdCtrl.text = preset.modelId ?? '';
              _targetBaseUrlCtrl.text = preset.baseUrl ?? '';
              _targetInstructionsCtrl.text = '';
              _targetStability = preset.stability ?? 0.5;
              _targetSimilarity = preset.similarityBoost ?? 0.75;
            });
          },
        ),
        const SizedBox(height: 12),
        if (_targetProvider == TtsProviderType.edgeFree ||
            _targetProvider == TtsProviderType.azure) ...[
          const _FieldLabel('Wbudowane głosy Microsoft Neural'),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: currentLang.allEdgeVoices.map((opt) {
              final selected = _targetVoiceIdCtrl.text.trim() == opt.voiceName;
              return ChoiceChip(
                label: Text(opt.fullLabel),
                selected: selected,
                selectedColor: AppTheme.greenMatcha.withValues(alpha: 0.2),
                backgroundColor: AppTheme.surfaceElevated,
                labelStyle: TextStyle(
                  color: selected ? AppTheme.greenMatcha : AppTheme.textLight,
                  fontSize: 12,
                ),
                side: BorderSide(
                  color: selected
                      ? AppTheme.greenMatcha
                      : AppTheme.surfaceBorder,
                ),
                onSelected: (_) {
                  setState(() => _targetVoiceIdCtrl.text = opt.voiceName);
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _targetVoiceIdCtrl,
            style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
            decoration: _inputDecoration(
              label: 'Nazwa głosu (voiceId)',
              hint: currentLang.voiceName,
            ),
          ),
        ],
        if (_targetProvider == TtsProviderType.elevenLabs) ...[
          const _FieldLabel('Model ElevenLabs'),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: const [
              TtsVoiceProfile.defaultElevenLabsModel,
              TtsVoiceProfile.flashElevenLabsModel,
            ].map((m) {
              final selected = _targetModelIdCtrl.text.trim() == m;
              return ChoiceChip(
                label: Text(m),
                selected: selected,
                selectedColor: AppTheme.sakuraPrimary.withValues(alpha: 0.2),
                backgroundColor: AppTheme.surfaceElevated,
                labelStyle: TextStyle(
                  color: selected ? AppTheme.sakuraPrimary : AppTheme.textMuted,
                  fontSize: 11,
                ),
                side: BorderSide(
                  color: selected
                      ? AppTheme.sakuraPrimary
                      : AppTheme.surfaceBorder,
                ),
                onSelected: (_) => setState(() => _targetModelIdCtrl.text = m),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _targetModelIdCtrl,
            style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
            decoration: _inputDecoration(
              label: 'Model ID',
              hint: TtsVoiceProfile.defaultElevenLabsModel,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _targetVoiceIdCtrl,
            style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
            decoration: _inputDecoration(
              label: 'ElevenLabs Voice ID',
              hint: 'np. 21m00Tcm4TlvDq8ikWAM',
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _isFetchingVoices ? null : _fetchElevenLabsVoices,
            icon: _isFetchingVoices
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.cloud_download_outlined, size: 16),
            label: const Text('Pobierz moje głosy z konta'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.sakuraPrimary,
              side: const BorderSide(color: AppTheme.surfaceBorder),
            ),
          ),
          if (_elevenLabsVoices.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _elevenLabsVoices.map((v) {
                final selected = _targetVoiceIdCtrl.text.trim() == v.voiceId;
                return ChoiceChip(
                  label: Text(v.name),
                  selected: selected,
                  selectedColor: AppTheme.greenMatcha.withValues(alpha: 0.2),
                  backgroundColor: AppTheme.surfaceElevated,
                  labelStyle: TextStyle(
                    color: selected ? AppTheme.greenMatcha : AppTheme.textLight,
                    fontSize: 11,
                  ),
                  onSelected: (_) =>
                      setState(() => _targetVoiceIdCtrl.text = v.voiceId),
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 10),
          _MiniSliderRow(
            label: 'Stability',
            value: _targetStability,
            onChanged: (v) => setState(() => _targetStability = v),
          ),
          _MiniSliderRow(
            label: 'Similarity Boost',
            value: _targetSimilarity,
            onChanged: (v) => setState(() => _targetSimilarity = v),
          ),
        ],
        if (_targetProvider == TtsProviderType.openAiCompatible) ...[
          TextField(
            controller: _targetBaseUrlCtrl,
            style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
            decoration: _inputDecoration(
              label: 'Base URL',
              hint: TtsVoiceProfile.defaultOpenAiBaseUrl,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _targetModelIdCtrl,
            style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
            decoration: _inputDecoration(
              label: 'Model',
              hint: TtsVoiceProfile.defaultOpenAiModel,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _targetVoiceIdCtrl,
            style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
            decoration: _inputDecoration(
              label: 'Voice',
              hint: 'alloy / coral / onyx / shimmer',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _targetInstructionsCtrl,
            style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
            decoration: _inputDecoration(
              label: 'Instrukcje wymowy (opcjonalne)',
              hint: 'np. Speak clearly and naturally at moderate pace',
            ),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _saveTargetProfile,
                icon: const Icon(Icons.save_outlined, size: 16),
                label: const Text('Zapisz profil'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.sakuraPrimary,
                  foregroundColor: AppTheme.bgDark,
                ),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: _isTestingTarget ? null : _testTargetVoice,
              icon: _isTestingTarget
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.volume_up_rounded, size: 16),
              label: const Text('Testuj głos'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.greenMatcha,
                side: const BorderSide(color: AppTheme.surfaceBorder),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Sekcja 3: Silnik TTS (Tłumaczenie / Podpowiedź)
  // ---------------------------------------------------------------------------
  Widget _buildTranslationTtsSection(List<AppLanguage> unlockedLanguages) {
    final selectedTransLangCode =
        _transLocale.split('-').first.trim().toLowerCase();
    final transLangCodes = <String>{
      'pl',
      'en',
      ...unlockedLanguages.map((l) => l.code),
      if (selectedTransLangCode.isNotEmpty) selectedTransLangCode,
    };
    final transLanguages = AppLanguage.supportedLanguages
        .where((l) => transLangCodes.contains(l.code))
        .toList();
    final selectedTransLang = AppLanguage.fromCode(selectedTransLangCode) ??
        AppLanguage.polish;
    final transVoicesForLang = selectedTransLang.allEdgeVoices;

    return _SettingsCard(
      title: '3. Silnik TTS — Tłumaczenie / Podpowiedź',
      subtitle:
          'Niezależny od języka docelowego (domyślnie darmowy Edge, bez zużycia płatnych znaków).',
      icon: Icons.translate_rounded,
      children: [
        DropdownButtonFormField<TtsProviderType>(
          initialValue: _transProvider,
          dropdownColor: AppTheme.surfaceElevated,
          style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
          decoration: _inputDecoration(label: 'Dostawca tłumaczenia'),
          items: TtsProviderType.values
              .map(
                (type) => DropdownMenuItem(
                  value: type,
                  child: Text(type.displayName),
                ),
              )
              .toList(),
          onChanged: (next) {
            if (next == null) return;
            setState(() {
              _transProvider = next;
              if (next == TtsProviderType.edgeFree &&
                  _transVoiceIdCtrl.text.trim().isEmpty) {
                _transVoiceIdCtrl.text = selectedTransLang.voiceName;
                _transLocale = selectedTransLang.locale;
              }
            });
          },
        ),
        if (_transProvider != TtsProviderType.disabled) ...[
          const SizedBox(height: 10),
          if (_transProvider == TtsProviderType.edgeFree ||
              _transProvider == TtsProviderType.azure) ...[
            const _FieldLabel('Język tłumaczenia'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: transLanguages.map((lang) {
                final selected = lang.code == selectedTransLang.code;
                return ChoiceChip(
                  key: ValueKey('settings_trans_lang_${lang.code}'),
                  label: Text('${lang.flagEmoji} ${lang.name} (${lang.code})'),
                  selected: selected,
                  selectedColor: AppTheme.yellowPrompt.withValues(alpha: 0.2),
                  backgroundColor: AppTheme.surfaceElevated,
                  labelStyle: TextStyle(
                    color: selected ? AppTheme.yellowPrompt : AppTheme.textMuted,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                  ),
                  side: BorderSide(
                    color: selected
                        ? AppTheme.yellowPrompt
                        : AppTheme.surfaceBorder,
                  ),
                  onSelected: (_) {
                    setState(() {
                      _transLocale = lang.locale;
                      _transVoiceIdCtrl.text = lang.voiceName;
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            _FieldLabel('Głosy dla tłumaczenia (${selectedTransLang.name})'),
            const SizedBox(height: 6),
            Wrap(
              key: const ValueKey('settings_trans_voice_presets'),
              spacing: 6,
              runSpacing: 6,
              children: transVoicesForLang.map((opt) {
                final selected = _transVoiceIdCtrl.text.trim() == opt.voiceName;
                return ChoiceChip(
                  key: ValueKey('settings_trans_voice_${opt.voiceName}'),
                  label: Text(opt.fullLabel),
                  selected: selected,
                  selectedColor: AppTheme.yellowPrompt.withValues(alpha: 0.2),
                  backgroundColor: AppTheme.surfaceElevated,
                  labelStyle: TextStyle(
                    color: selected ? AppTheme.yellowPrompt : AppTheme.textLight,
                    fontSize: 12,
                  ),
                  side: BorderSide(
                    color: selected
                        ? AppTheme.yellowPrompt
                        : AppTheme.surfaceBorder,
                  ),
                  onSelected: (_) {
                    setState(() {
                      _transVoiceIdCtrl.text = opt.voiceName;
                      _transLocale = selectedTransLang.locale;
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: _transVoiceIdCtrl,
            style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
            decoration: _inputDecoration(
              label: 'Voice ID (tłumaczenie)',
              hint: selectedTransLang.voiceName,
            ),
          ),
          if (_transProvider == TtsProviderType.openAiCompatible) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _transBaseUrlCtrl,
              style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
              decoration: _inputDecoration(
                label: 'Base URL',
                hint: TtsVoiceProfile.defaultOpenAiBaseUrl,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _transModelIdCtrl,
              style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
              decoration: _inputDecoration(
                label: 'Model',
                hint: TtsVoiceProfile.defaultOpenAiModel,
              ),
            ),
          ],
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _saveTranslationProfile,
                icon: const Icon(Icons.save_outlined, size: 16),
                label: const Text('Zapisz lektora'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.sakuraPrimary,
                  foregroundColor: AppTheme.bgDark,
                ),
              ),
            ),
            if (_transProvider != TtsProviderType.disabled) ...[
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed:
                    _isTestingTranslation ? null : _testTranslationVoice,
                icon: _isTestingTranslation
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.volume_up_rounded, size: 16),
                label: const Text('Testuj głos'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.greenMatcha,
                  side: const BorderSide(color: AppTheme.surfaceBorder),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Sekcja 4: Klucze API (Lokalne BYOK)
  // ---------------------------------------------------------------------------
  Widget _buildApiKeysSection() {
    return _SettingsCard(
      title: '4. Klucze API (Lokalne BYOK)',
      subtitle:
          'Przechowywane wyłącznie lokalnie na urządzeniu (api_keys.local.json), nigdy nie trafiają na Gist ani do kolekcji.',
      icon: Icons.vpn_key_outlined,
      children: [
        _SecretField(
          controller: _elevenLabsKeyCtrl,
          label: 'ElevenLabs API Key',
          obscure: _obscureElevenLabs,
          onToggleObscure: () =>
              setState(() => _obscureElevenLabs = !_obscureElevenLabs),
        ),
        const SizedBox(height: 10),
        _SecretField(
          controller: _azureKeyCtrl,
          label: 'Azure Speech Key',
          obscure: _obscureAzure,
          onToggleObscure: () => setState(() => _obscureAzure = !_obscureAzure),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _azureRegionCtrl,
          style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
          decoration: _inputDecoration(
            label: 'Azure Region',
            hint: 'westeurope',
          ),
        ),
        const SizedBox(height: 10),
        _SecretField(
          controller: _openAiKeyCtrl,
          label: 'OpenAI-Compatible API Key (opcjonalny dla lokalnego serwera)',
          obscure: _obscureOpenAi,
          onToggleObscure: () =>
              setState(() => _obscureOpenAi = !_obscureOpenAi),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _saveApiKeys,
            icon: const Icon(Icons.lock_outline_rounded, size: 16),
            label: const Text('Zapisz klucze lokalnie'),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.greenMatcha,
              foregroundColor: AppTheme.bgDark,
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Sekcja 5: Serwer Oracle Cloud / Second Brain
  // ---------------------------------------------------------------------------
  static const String _defaultOracleUrl =
      'https://second-brain-hub.tailbdc6f9.ts.net:8449';

  Widget _buildOracleSection() {
    return _SettingsCard(
      title: '5. Serwer Oracle Cloud / Second Brain',
      subtitle:
          'Konfiguracja połączenia z Audio Island Workerem. Podczas synchronizacji wymagane jest aktywne połączenie Tailscale.',
      icon: Icons.dns_outlined,
      children: [
        TextField(
          key: const ValueKey('settings_oracle_url_field'),
          controller: _oracleUrlCtrl,
          style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
          decoration: _inputDecoration(
            label: 'Server Base URL',
            hint: _defaultOracleUrl,
          ),
        ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('settings_oracle_default_url_button'),
            onPressed: () {
              setState(() {
                _oracleUrlCtrl.text = _defaultOracleUrl;
              });
            },
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.sakuraPrimary,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.auto_fix_high_rounded, size: 14),
            label: const Text(
              'Wstaw domyślny URL',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _SecretField(
          controller: _oracleTokenCtrl,
          label: 'Auth Token (zapisywany wyłącznie lokalnie)',
          obscure: _obscureOracleToken,
          onToggleObscure: () =>
              setState(() => _obscureOracleToken = !_obscureOracleToken),
        ),
        if (_oracleTestResult != null) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.bgDark,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _oracleTestSuccess
                    ? AppTheme.greenMatcha
                    : Colors.redAccent,
              ),
            ),
            child: Text(
              _oracleTestResult!,
              style: TextStyle(
                color: _oracleTestSuccess
                    ? AppTheme.greenMatcha
                    : Colors.redAccent,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            FilledButton.icon(
              key: const ValueKey('settings_save_oracle_button'),
              onPressed: _saveOracleConfig,
              icon: const Icon(Icons.save_outlined, size: 16),
              label: const Text(
                'Zapisz',
                maxLines: 1,
                softWrap: false,
              ),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.sakuraPrimary,
                foregroundColor: AppTheme.bgDark,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('settings_test_oracle_button'),
                onPressed: _isTestingOracle ? null : _testOracleConnection,
                icon: _isTestingOracle
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_tethering_rounded, size: 16),
                label: const Text(
                  'Testuj połączenie',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.greenMatcha,
                  side: const BorderSide(color: AppTheme.surfaceBorder),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  InputDecoration _inputDecoration({String? label, String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
      hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
      filled: true,
      fillColor: AppTheme.bgDark,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: AppTheme.surfaceBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: AppTheme.surfaceBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: AppTheme.sakuraPrimary),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.children,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AppTheme.surfaceBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: AppTheme.sakuraPrimary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: AppTheme.textLight,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(
                color: AppTheme.textMuted,
                fontSize: 12,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _FlagSwitchTile extends StatelessWidget {
  const _FlagSwitchTile({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      activeThumbColor: AppTheme.sakuraPrimary,
      title: Text(
        title,
        style: const TextStyle(
          color: AppTheme.textLight,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(color: AppTheme.textMuted, fontSize: 11),
      ),
      value: value,
      onChanged: onChanged,
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: AppTheme.textMuted,
        fontSize: 11,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _MiniSliderRow extends StatelessWidget {
  const _MiniSliderRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 110,
          child: Text(
            '$label (${value.toStringAsFixed(2)})',
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 11),
          ),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(0.0, 1.0),
            min: 0.0,
            max: 1.0,
            divisions: 20,
            activeColor: AppTheme.sakuraPrimary,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _SecretField extends StatelessWidget {
  const _SecretField({
    required this.controller,
    required this.label,
    required this.obscure,
    required this.onToggleObscure,
  });

  final TextEditingController controller;
  final String label;
  final bool obscure;
  final VoidCallback onToggleObscure;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: false,
      style: const TextStyle(color: AppTheme.textLight, fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
        filled: true,
        fillColor: AppTheme.bgDark,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        suffixIcon: IconButton(
          icon: Icon(
            obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
            size: 18,
            color: AppTheme.textMuted,
          ),
          onPressed: onToggleObscure,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AppTheme.surfaceBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AppTheme.surfaceBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AppTheme.sakuraPrimary),
        ),
      ),
    );
  }
}
