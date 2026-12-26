class EdgeVoiceOption {
  const EdgeVoiceOption({
    required this.voiceName,
    required this.displayName,
    this.genderLabel,
  });

  final String voiceName;
  final String displayName;
  final String? genderLabel;

  String get fullLabel =>
      genderLabel != null ? '$displayName ($genderLabel)' : displayName;
}

class AppLanguage {
  const AppLanguage({
    required this.code,
    required this.name,
    required this.nativeName,
    required this.flagEmoji,
    required this.voiceName,
    required this.locale,
    required this.voiceDisplayName,
    this.alternativeVoices = const [],
  });

  final String code;
  final String name;
  final String nativeName;
  final String flagEmoji;
  final String voiceName;
  final String locale;
  final String voiceDisplayName;
  final List<EdgeVoiceOption> alternativeVoices;

  List<EdgeVoiceOption> get allEdgeVoices => [
        EdgeVoiceOption(voiceName: voiceName, displayName: voiceDisplayName),
        ...alternativeVoices,
      ];

  String get labelWithFlag => '$flagEmoji $name';

  String get fullDisplayName => '$flagEmoji $name ($voiceDisplayName)';

  static const List<AppLanguage> supportedLanguages = [
    AppLanguage(
      code: 'en',
      name: 'Angielski',
      nativeName: 'English',
      flagEmoji: '🇬🇧',
      voiceName: 'en-US-JennyNeural',
      locale: 'en-US',
      voiceDisplayName: 'Jenny',
      alternativeVoices: [
        EdgeVoiceOption(
          voiceName: 'en-US-GuyNeural',
          displayName: 'Guy',
          genderLabel: 'męski',
        ),
        EdgeVoiceOption(
          voiceName: 'en-GB-SoniaNeural',
          displayName: 'Sonia (UK)',
          genderLabel: 'kobiecy',
        ),
        EdgeVoiceOption(
          voiceName: 'en-GB-RyanNeural',
          displayName: 'Ryan (UK)',
          genderLabel: 'męski',
        ),
      ],
    ),
    AppLanguage(
      code: 'pl',
      name: 'Polski',
      nativeName: 'Polski',
      flagEmoji: '🇵🇱',
      voiceName: 'pl-PL-MarekNeural',
      locale: 'pl-PL',
      voiceDisplayName: 'Marek',
      alternativeVoices: [
        EdgeVoiceOption(
          voiceName: 'pl-PL-ZofiaNeural',
          displayName: 'Zofia',
          genderLabel: 'kobiecy',
        ),
      ],
    ),
    AppLanguage(
      code: 'ja',
      name: 'Japoński',
      nativeName: '日本語',
      flagEmoji: '🇯🇵',
      voiceName: 'ja-JP-NanamiNeural',
      locale: 'ja-JP',
      voiceDisplayName: 'Nanami',
      alternativeVoices: [
        EdgeVoiceOption(
          voiceName: 'ja-JP-KeitaNeural',
          displayName: 'Keita',
          genderLabel: 'męski',
        ),
        EdgeVoiceOption(
          voiceName: 'ja-JP-AoiNeural',
          displayName: 'Aoi',
          genderLabel: 'kobiecy',
        ),
        EdgeVoiceOption(
          voiceName: 'ja-JP-DaichiNeural',
          displayName: 'Daichi',
          genderLabel: 'męski',
        ),
      ],
    ),
    AppLanguage(
      code: 'de',
      name: 'Niemiecki',
      nativeName: 'Deutsch',
      flagEmoji: '🇩🇪',
      voiceName: 'de-DE-KillianNeural',
      locale: 'de-DE',
      voiceDisplayName: 'Killian',
      alternativeVoices: [
        EdgeVoiceOption(
          voiceName: 'de-DE-KatjaNeural',
          displayName: 'Katja',
          genderLabel: 'kobiecy',
        ),
        EdgeVoiceOption(
          voiceName: 'de-DE-ConradNeural',
          displayName: 'Conrad',
          genderLabel: 'męski',
        ),
      ],
    ),
    AppLanguage(
      code: 'es',
      name: 'Hiszpański',
      nativeName: 'Español',
      flagEmoji: '🇪🇸',
      voiceName: 'es-ES-AlvaroNeural',
      locale: 'es-ES',
      voiceDisplayName: 'Alvaro',
      alternativeVoices: [
        EdgeVoiceOption(
          voiceName: 'es-ES-ElviraNeural',
          displayName: 'Elvira',
          genderLabel: 'kobiecy',
        ),
        EdgeVoiceOption(
          voiceName: 'es-MX-DaliaNeural',
          displayName: 'Dalia (MX)',
          genderLabel: 'kobiecy',
        ),
      ],
    ),
    AppLanguage(
      code: 'fr',
      name: 'Francuski',
      nativeName: 'Français',
      flagEmoji: '🇫🇷',
      voiceName: 'fr-FR-DeniseNeural',
      locale: 'fr-FR',
      voiceDisplayName: 'Denise',
      alternativeVoices: [
        EdgeVoiceOption(
          voiceName: 'fr-FR-HenriNeural',
          displayName: 'Henri',
          genderLabel: 'męski',
        ),
        EdgeVoiceOption(
          voiceName: 'fr-FR-EloiseNeural',
          displayName: 'Eloise',
          genderLabel: 'kobiecy',
        ),
      ],
    ),
    AppLanguage(
      code: 'it',
      name: 'Włoski',
      nativeName: 'Italiano',
      flagEmoji: '🇮🇹',
      voiceName: 'it-IT-DiegoNeural',
      locale: 'it-IT',
      voiceDisplayName: 'Diego',
      alternativeVoices: [
        EdgeVoiceOption(
          voiceName: 'it-IT-ElsaNeural',
          displayName: 'Elsa',
          genderLabel: 'kobiecy',
        ),
        EdgeVoiceOption(
          voiceName: 'it-IT-IsabellaNeural',
          displayName: 'Isabella',
          genderLabel: 'kobiecy',
        ),
      ],
    ),
    AppLanguage(
      code: 'uk',
      name: 'Ukraiński',
      nativeName: 'Українська',
      flagEmoji: '🇺🇦',
      voiceName: 'uk-UA-PolinaNeural',
      locale: 'uk-UA',
      voiceDisplayName: 'Polina',
      alternativeVoices: [
        EdgeVoiceOption(
          voiceName: 'uk-UA-OstapNeural',
          displayName: 'Ostap',
          genderLabel: 'męski',
        ),
      ],
    ),
    AppLanguage(
      code: 'ru',
      name: 'Rosyjski',
      nativeName: 'Русский',
      flagEmoji: '🇷🇺',
      voiceName: 'ru-RU-SvetlanaNeural',
      locale: 'ru-RU',
      voiceDisplayName: 'Svetlana',
      alternativeVoices: [
        EdgeVoiceOption(
          voiceName: 'ru-RU-DmitryNeural',
          displayName: 'Dmitry',
          genderLabel: 'męski',
        ),
        EdgeVoiceOption(
          voiceName: 'ru-RU-DariyaNeural',
          displayName: 'Dariya',
          genderLabel: 'kobiecy',
        ),
      ],
    ),
    AppLanguage(
      code: 'zh',
      name: 'Chiński',
      nativeName: '中文',
      flagEmoji: '🇨🇳',
      voiceName: 'zh-CN-XiaoxiaoNeural',
      locale: 'zh-CN',
      voiceDisplayName: 'Xiaoxiao',
      alternativeVoices: [
        EdgeVoiceOption(
          voiceName: 'zh-CN-YunxiNeural',
          displayName: 'Yunxi',
          genderLabel: 'męski',
        ),
        EdgeVoiceOption(
          voiceName: 'zh-CN-YunyangNeural',
          displayName: 'Yunyang',
          genderLabel: 'męski',
        ),
      ],
    ),
    AppLanguage(
      code: 'ko',
      name: 'Koreański',
      nativeName: '한국어',
      flagEmoji: '🇰🇷',
      voiceName: 'ko-KR-SunHiNeural',
      locale: 'ko-KR',
      voiceDisplayName: 'SunHi',
      alternativeVoices: [
        EdgeVoiceOption(
          voiceName: 'ko-KR-InJoonNeural',
          displayName: 'InJoon',
          genderLabel: 'męski',
        ),
        EdgeVoiceOption(
          voiceName: 'ko-KR-HyunsuNeural',
          displayName: 'Hyunsu',
          genderLabel: 'męski',
        ),
      ],
    ),
  ];

  static const List<String> defaultUnlockedCodes = ['en', 'pl', 'ja', 'ru'];

  static AppLanguage? fromCode(String? code) {
    if (code == null || code.trim().isEmpty) return null;
    final normalized = code.trim().toLowerCase();
    for (final lang in supportedLanguages) {
      if (lang.code.toLowerCase() == normalized) {
        return lang;
      }
    }
    return null;
  }

  static AppLanguage? find(String? code) => fromCode(code);

  static AppLanguage defaultLanguage = supportedLanguages.first;
  static AppLanguage get polish => fromCode('pl')!;
  static AppLanguage get japanese => fromCode('ja')!;
  static AppLanguage get english => fromCode('en')!;
  static AppLanguage get russian => fromCode('ru')!;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppLanguage &&
          runtimeType == other.runtimeType &&
          code == other.code;

  @override
  int get hashCode => code.hashCode;
}
