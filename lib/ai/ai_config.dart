/// Which model answers questions, and how to reach it.
///
/// - [AiMode.builtIn]: Gemini with the key baked into this build
///   (GEMINI_API_KEY in android/local.properties). Works out of the box.
/// - [AiMode.ownKey]: the user's own key, either Gemini or any
///   OpenAI-compatible endpoint (OpenRouter, Groq, OpenAI, Ollama…).
/// - [AiMode.off]: everything stays on the phone; answers are written
///   on-device from the timeline.
enum AiMode { builtIn, ownKey, off }

enum AiProvider { gemini, openAiCompatible }

class AiPreset {
  const AiPreset(this.label, this.provider, this.baseUrl, this.model, {this.needsKey = true, this.seesMedia = false});
  final String label;
  final AiProvider provider;
  final String baseUrl;
  final String model;
  final bool needsKey;

  /// Whether this preset can be sent photos (and, for Gemini, audio).
  final bool seesMedia;

  static const all = <AiPreset>[
    AiPreset('Gemini', AiProvider.gemini, 'https://generativelanguage.googleapis.com/v1beta', 'gemini-3.5-flash', seesMedia: true),
    AiPreset('OpenRouter', AiProvider.openAiCompatible, 'https://openrouter.ai/api/v1', 'openai/gpt-4o-mini', seesMedia: true),
    AiPreset('OpenAI', AiProvider.openAiCompatible, 'https://api.openai.com/v1', 'gpt-4o-mini', seesMedia: true),
    AiPreset('Groq', AiProvider.openAiCompatible, 'https://api.groq.com/openai/v1', 'llama-3.3-70b-versatile'),
    AiPreset('Ollama (local)', AiProvider.openAiCompatible, 'http://localhost:11434/v1', 'llama3.2', needsKey: false),
  ];
}

class AiConfig {
  const AiConfig({
    this.mode = AiMode.builtIn,
    this.provider = AiProvider.gemini,
    this.baseUrl = 'https://generativelanguage.googleapis.com/v1beta',
    this.model = 'gemini-3.5-flash',
    this.apiKey = '',
    this.sendMedia = true,
  });

  final AiMode mode;
  final AiProvider provider;
  final String baseUrl;
  final String model;

  /// Only used for [AiMode.ownKey]. Stored in the app's private storage.
  final String apiKey;

  /// Whether sampled photos and recordings may be sent with a question.
  final bool sendMedia;

  AiConfig copyWith({AiMode? mode, AiProvider? provider, String? baseUrl, String? model, String? apiKey, bool? sendMedia}) => AiConfig(
        mode: mode ?? this.mode,
        provider: provider ?? this.provider,
        baseUrl: baseUrl ?? this.baseUrl,
        model: model ?? this.model,
        apiKey: apiKey ?? this.apiKey,
        sendMedia: sendMedia ?? this.sendMedia,
      );

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'provider': provider.name,
        'baseUrl': baseUrl,
        'model': model,
        'apiKey': apiKey,
        'sendMedia': sendMedia,
      };

  factory AiConfig.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const AiConfig();
    return AiConfig(
      mode: AiMode.values.firstWhere((m) => m.name == j['mode'], orElse: () => AiMode.builtIn),
      provider: AiProvider.values.firstWhere((p) => p.name == j['provider'], orElse: () => AiProvider.gemini),
      baseUrl: (j['baseUrl'] as String?) ?? 'https://generativelanguage.googleapis.com/v1beta',
      model: (j['model'] as String?) ?? 'gemini-3.5-flash',
      apiKey: (j['apiKey'] as String?) ?? '',
      sendMedia: j['sendMedia'] != false,
    );
  }
}
