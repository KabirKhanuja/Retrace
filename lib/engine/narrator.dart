import 'dart:convert';

import 'package:http/http.dart' as http;

import '../model/reconstruction.dart';
import '../model/signal.dart';
import 'reconstructor.dart';

/// Writes the plain-language summary above the timeline.
abstract class Narrator {
  Future<String> summarize(Reconstruction r);
}

/// Template-based summary. Runs on-device, states only what the timeline holds.
class LocalNarrator implements Narrator {
  const LocalNarrator();

  @override
  Future<String> summarize(Reconstruction r) async => describe(r);

  static String describe(Reconstruction r) {
    if (r.isEmpty) return '';
    final hm = Reconstructor.hm;
    final kinds = <SignalKind>{for (final s in r.signals.values) s.kind};
    final b = StringBuffer(
        'Rebuilt from ${r.signals.length} signals across ${kinds.length} source${kinds.length == 1 ? '' : 's'}. ');

    for (final c in r.clusters) {
      final span = c.start == c.end ? 'at ${hm(c.start)}' : '${hm(c.start)}–${hm(c.end)}';
      b.write('${c.place ?? c.label}, $span');
      if (c.calendarTitle != null && c.calendarTitle != c.label) {
        b.write(', overlapping "${c.calendarTitle}"');
      }
      b.write('. ');
    }

    final inferred = r.count(EntryBasis.inferred);
    if (inferred > 0) {
      b.write('$inferred step${inferred == 1 ? ' is' : 's are'} inferred, not recorded. ');
    }
    if (r.contradictions.isNotEmpty) {
      final n = r.contradictions.length;
      b.write('$n conflict${n == 1 ? '' : 's'} between sources ${n == 1 ? 'was' : 'were'} found and resolved below. ');
    }
    if (r.gaps.isNotEmpty) {
      final g = r.gaps.first;
      b.write('Nothing was recorded between ${hm(g.start)} and ${hm(g.end)}.');
    }
    return b.toString().trim();
  }
}

/// Optional cloud summary. Sends the derived timeline as text — never photos,
/// audio or files — and instructs the model not to add facts.
class GeminiNarrator implements Narrator {
  GeminiNarrator({required this.apiKey, this.model = 'gemini-2.5-flash', http.Client? client})
      : _client = client ?? http.Client();

  final String apiKey;
  final String model;
  final http.Client _client;

  static String timelineAsText(Reconstruction r) {
    final hm = Reconstructor.hm;
    final lines = <String>[
      for (final e in r.entries)
        '${hm(e.time)}${e.end != null ? '–${hm(e.end!)}' : ''} [${e.basis.name.toUpperCase()} ${(e.confidence * 100).round()}%${e.contested ? ' CONTESTED' : ''}] ${e.label}${e.detail != null ? ' — ${e.detail}' : ''}',
      for (final x in r.contradictions) 'CONFLICT ${hm(x.time)}: ${x.explanation} Resolution: ${x.resolution}',
      for (final g in r.gaps) 'NO SIGNALS ${hm(g.start)}–${hm(g.end)}',
    ];
    return lines.join('\n');
  }

  @override
  Future<String> summarize(Reconstruction r) async {
    final prompt = '''
You summarise a reconstructed personal timeline for its owner.
Question: "${r.query}"
Rules:
- Use only the lines below. Do not add places, people or events that are not listed.
- Say "probably" for INFERRED or SCHEDULED items. State EVIDENCE plainly.
- Mention conflicts and silent gaps if present.
- 3 to 5 sentences, second person, no headings, no lists.

${timelineAsText(r)}
''';
    final res = await _client
        .post(
          Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent'),
          headers: {'content-type': 'application/json', 'x-goog-api-key': apiKey},
          body: jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': prompt}
                ]
              }
            ],
            'generationConfig': {'temperature': 0.2},
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw NarratorException('Gemini returned ${res.statusCode}');
    }
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final text = (((j['candidates'] as List?)?.firstOrNull as Map?)?['content'] as Map?)?['parts'];
    final out = (text is List ? text.map((p) => (p as Map)['text'] ?? '').join() : '').trim();
    if (out.isEmpty) throw NarratorException('Gemini returned no text');
    return out;
  }
}

class NarratorException implements Exception {
  NarratorException(this.message);
  final String message;
  @override
  String toString() => message;
}
