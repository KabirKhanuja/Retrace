import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'ai_config.dart';

/// A photo or audio clip sent with a question.
class MediaPart {
  const MediaPart({required this.label, required this.mime, required this.bytes});

  /// Text placed just before the media so the model can cite it,
  /// e.g. "Photo s12 taken 14:14 at Northgate College".
  final String label;
  final String mime;
  final List<int> bytes;
  bool get isImage => mime.startsWith('image/');
}

/// Why a call failed. [offline] covers no network, timeouts and server
/// errors: the app quietly falls back to its on-device answer. [setup]
/// means the key, model or URL is wrong, which Settings can explain.
class AiError implements Exception {
  const AiError(this.message, {this.offline = false, this.setup = false, this.blocked = false, this.quota = false});
  final String message;

  /// The provider's rate or daily limit was hit (HTTP 429).
  final bool quota;
  final bool offline;
  final bool setup;

  /// The provider's safety filter refused the request.
  final bool blocked;
  @override
  String toString() => message;
}

/// Talks to Gemini (native API, sees photos and audio) or to any
/// OpenAI-compatible chat endpoint (sees photos when the model can).
class LlmClient {
  LlmClient(this.config, {required this.key, http.Client? client}) : _http = client ?? http.Client();
  final AiConfig config;
  final String key;
  final http.Client _http;

  static const timeout = Duration(seconds: 28);

  /// Returns the model's text reply. When [json] is true the model is asked
  /// for a JSON object.
  Future<String> generate({required String system, required String user, List<MediaPart> media = const [], bool json = false}) async {
    try {
      return config.provider == AiProvider.gemini
          ? await _gemini(system, user, media, json)
          : await _openAi(system, user, media, json);
    } on AiError {
      rethrow;
    } on SocketException {
      throw const AiError('No internet connection.', offline: true);
    } on TimeoutException {
      throw const AiError('The AI took too long to answer.', offline: true);
    } on http.ClientException {
      throw const AiError('Could not reach the AI service.', offline: true);
    } on HandshakeException {
      throw const AiError('Could not reach the AI service securely.', offline: true);
    } on FormatException {
      throw const AiError('The AI sent back something unreadable.', offline: true);
    }
  }

  /// One tiny request to check the URL, key and model.
  Future<void> test() async {
    final r = await generate(system: 'Reply with exactly: OK', user: 'ping');
    if (r.trim().isEmpty) throw const AiError('The model replied with nothing.', setup: true);
  }

  Future<String> _gemini(String system, String user, List<MediaPart> media, bool json) async {
    final base = config.baseUrl.endsWith('/') ? config.baseUrl.substring(0, config.baseUrl.length - 1) : config.baseUrl;
    final uri = Uri.parse('$base/models/${config.model}:generateContent');
    final parts = <Map<String, dynamic>>[
      for (final m in media) ...[
        {'text': m.label},
        {
          'inline_data': {'mime_type': m.mime, 'data': base64Encode(m.bytes)},
        },
      ],
      {'text': user},
    ];
    final body = {
      'system_instruction': {
        'parts': [
          {'text': system},
        ],
      },
      'contents': [
        {'role': 'user', 'parts': parts},
      ],
      'generationConfig': {
        'temperature': 0.3,
        if (json) 'responseMimeType': 'application/json',
      },
      'safetySettings': [
        for (final c in ['HARM_CATEGORY_HARASSMENT', 'HARM_CATEGORY_HATE_SPEECH', 'HARM_CATEGORY_SEXUALLY_EXPLICIT', 'HARM_CATEGORY_DANGEROUS_CONTENT'])
          {'category': c, 'threshold': 'BLOCK_MEDIUM_AND_ABOVE'},
      ],
    };
    final res = await _http
        .post(uri, headers: {'Content-Type': 'application/json', 'x-goog-api-key': key}, body: jsonEncode(body))
        .timeout(timeout);
    final data = _decode(res);
    final feedback = data['promptFeedback'];
    if (feedback is Map && feedback['blockReason'] != null) {
      throw const AiError('This question was blocked by the safety filter.', blocked: true);
    }
    final cands = data['candidates'];
    if (cands is! List || cands.isEmpty) throw const AiError('The AI returned no answer.', offline: true);
    final c = cands.first as Map;
    if (c['finishReason'] == 'SAFETY' || c['finishReason'] == 'PROHIBITED_CONTENT') {
      throw const AiError('The answer was blocked by the safety filter.', blocked: true);
    }
    final text = ((c['content']?['parts'] as List?) ?? const [])
        .map((p) => (p as Map)['text'])
        .whereType<String>()
        .join();
    if (text.trim().isEmpty) throw const AiError('The AI returned an empty answer.', offline: true);
    return text;
  }

  Future<String> _openAi(String system, String user, List<MediaPart> media, bool json) async {
    final base = config.baseUrl.endsWith('/') ? config.baseUrl.substring(0, config.baseUrl.length - 1) : config.baseUrl;
    final images = media.where((m) => m.isImage).toList();
    final body = {
      'model': config.model,
      'temperature': 0.3,
      'messages': [
        {'role': 'system', 'content': system},
        {
          'role': 'user',
          'content': images.isEmpty
              ? user
              : [
                  for (final m in images) ...[
                    {'type': 'text', 'text': m.label},
                    {
                      'type': 'image_url',
                      'image_url': {'url': 'data:${m.mime};base64,${base64Encode(m.bytes)}'},
                    },
                  ],
                  {'type': 'text', 'text': user},
                ],
        },
      ],
    };
    final res = await _http
        .post(
          Uri.parse('$base/chat/completions'),
          headers: {'Content-Type': 'application/json', if (key.isNotEmpty) 'Authorization': 'Bearer $key'},
          body: jsonEncode(body),
        )
        .timeout(timeout);
    final data = _decode(res);
    final text = data['choices']?[0]?['message']?['content'];
    if (text is! String || text.trim().isEmpty) throw const AiError('The AI returned an empty answer.', offline: true);
    return text;
  }

  Map<String, dynamic> _decode(http.Response res) {
    Map<String, dynamic>? data;
    try {
      data = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {}
    if (res.statusCode >= 200 && res.statusCode < 300 && data != null) return data;
    final msg = (data?['error'] is Map ? data!['error']['message'] : null)?.toString();
    switch (res.statusCode) {
      case 400:
      case 404:
        throw AiError('Model or request not accepted${msg != null ? ': $msg' : ''}.', setup: true);
      case 401:
      case 403:
        throw const AiError('The API key was not accepted.', setup: true);
      case 402:
        throw const AiError('The AI account is out of credit or quota.', setup: true);
      case 429:
        throw const AiError('The AI limit was reached for now.', offline: true, quota: true);
      default:
        throw AiError('The AI service had a problem (${res.statusCode}).', offline: true);
    }
  }
}
