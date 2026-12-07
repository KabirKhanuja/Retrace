import 'dart:convert';

import '../ingest/device.dart';
import '../model/reconstruction.dart';
import 'ai_config.dart';
import 'answer_cache.dart';
import 'answer.dart';
import 'guardrail.dart';
import 'llm_client.dart';
import 'local_answer.dart';
import 'prompt.dart';

/// Answers a question about a reconstruction.
///
/// Order: the on-phone guardrail, then the configured model (with a small
/// sample of photos and recordings), then, on any failure, the on-device
/// answer with a quiet note. It never surfaces a raw error.
class Answerer {

  /// The fallback when the main Gemini model's free limit runs out.
  static const liteModel = 'gemini-3.5-flash-lite';

  /// Builds the answer. [reading] is how the question's date was read, e.g.
  /// "last Thursday".
  static Future<Answer> answer(String question, Reconstruction r, AiConfig config, {String reading = 'the asked day'}) async {
    final guard = Guardrail.check(question);
    if (guard != null) return guard;

    final local = LocalAnswer.build(question, r);
    if (config.mode == AiMode.off || r.isEmpty) return local;

    final builtIn = config.mode == AiMode.builtIn;
    var cfg = builtIn ? const AiConfig() : config;
    final key = builtIn ? await Device.geminiKey() : config.apiKey;
    final needsKey = cfg.provider == AiProvider.gemini || !cfg.baseUrl.contains('localhost');
    if (key.isEmpty && needsKey) {
      return builtIn ? local : local.withNote('Add your API key in Settings, Answers to get AI answers. This one was written on your phone.');
    }

    final cacheKey = '${cfg.provider.name}|${cfg.model}|${AnswerCache.norm(question)}|${r.from}|${r.to}|${r.signals.length}';
    final hit = await AnswerCache.get(cacheKey);
    if (hit != null) return hit.asSaved;

    final prompt = Prompt(question, r);
    final canSee = cfg.provider == AiProvider.gemini || AiPreset.all.any((p) => p.model == cfg.model && p.seesMedia);
    var media = config.sendMedia && canSee ? await prompt.media(audio: cfg.provider == AiProvider.gemini) : const <MediaPart>[];
    var client = LlmClient(cfg, key: key);
    var switched = false;

    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final raw = await client.generate(system: Prompt.system, user: prompt.user(reading), media: media, json: true);
        final a = _parse(raw, prompt, cfg, media);
        await AnswerCache.put(cacheKey, a);
        return a;
      } on AiError catch (e) {
        if (e.blocked) {
          return const Answer(
            origin: AnswerOrigin.guard,
            refused: true,
            confidence: 'high',
            text: 'That isn\'t something Retrace can help with. Ask about your own days instead.',
          );
        }
        // Gemini's free limits are per model: when one is used up (or the
        // built-in model is retired), try the lighter model once.
        if ((e.quota || (builtIn && e.setup && media.isEmpty)) && !switched && cfg.provider == AiProvider.gemini && cfg.model != liteModel) {
          switched = true;
          cfg = cfg.copyWith(model: liteModel);
          client = LlmClient(cfg, key: key);
          continue;
        }
        if (e.quota) {
          return local.withNote('The AI limit is reached for now, so this answer was written on your phone. It resets daily.');
        }
        // A model that cannot take media rejects it with a 400: retry once as text only.
        if (e.setup && media.isNotEmpty) {
          media = const [];
          continue;
        }
        if (e.setup) {
          return local.withNote(builtIn
              ? 'The built-in AI is unavailable right now, so this answer was written on your phone.'
              : 'Your AI key or model was not accepted (${e.message}) so this answer was written on your phone. Check Settings, Answers.');
        }
        return local.withNote('Offline right now, so this answer was written on your phone from your timeline.');
      }
    }
    return local;
  }

  static Answer _parse(String raw, Prompt p, AiConfig cfg, List<MediaPart> media) {
    Map<String, dynamic>? j;
    final start = raw.indexOf('{'), end = raw.lastIndexOf('}');
    if (start >= 0 && end > start) {
      try {
        j = jsonDecode(raw.substring(start, end + 1)) as Map<String, dynamic>;
      } catch (_) {}
    }
    final photos = media.where((m) => m.isImage).length, clips = media.length - photos;
    if (j == null) {
      return Answer(text: raw.trim(), origin: AnswerOrigin.ai, model: cfg.model, photosSent: photos, clipsSent: clips);
    }
    List<String> ids(Object? v) => [
          for (final s in (v is List ? v : const []))
            if (p.back[s.toString()] != null) p.back[s.toString()]!,
        ];
    final points = <AnswerPoint>[
      for (final pt in (j['points'] is List ? j['points'] as List : const []))
        if (pt is Map && (pt['text'] ?? '').toString().trim().isNotEmpty)
          AnswerPoint(
            text: stripTimes(pt['text'].toString().replaceAllMapped(RegExp(r'\bs(\d+)\b'), (m) => p.back['s${m[1]}'] != null ? '' : m[0]!)),
            inferred: pt['basis']?.toString() != 'recorded',
            sources: ids(pt['sources']),
          ),
    ];
    final conf = j['confidence']?.toString();
    return Answer(
      text: stripTimes((j['answer'] ?? '').toString()),
      headline: (j['headline'] ?? '').toString().trim().isEmpty ? null : stripTimes(j['headline'].toString()).replaceAll('**', ''),
      points: points.take(5).toList(),
      confidence: const ['high', 'medium', 'low'].contains(conf) ? conf! : 'medium',
      origin: AnswerOrigin.ai,
      refused: j['refused'] == true,
      model: cfg.model,
      photosSent: photos,
      clipsSent: clips,
    );
  }
}
