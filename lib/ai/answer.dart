/// One claim in an answer, with the signals that back it.
class AnswerPoint {
  const AnswerPoint({required this.text, required this.inferred, this.sources = const []});
  final String text;

  /// True when the claim is worked out rather than read from a source.
  final bool inferred;

  /// Signal ids.
  final List<String> sources;
}

enum AnswerOrigin { ai, device, guard }

/// What the answer card shows above the timeline.
class Answer {
  const Answer({
    required this.text,
    this.headline,
    this.points = const [],
    this.confidence = 'medium',
    this.origin = AnswerOrigin.device,
    this.refused = false,
    this.note,
    this.model,
    this.photosSent = 0,
    this.clipsSent = 0,
    this.saved = false,
  });

  /// Shown from the phone's saved answers rather than a new AI call.
  final bool saved;

  /// Two to four sentences. **bold** marks key facts.
  final String text;

  /// A short title for the answer, e.g. "A tech fest day with friends".
  final String? headline;
  final List<AnswerPoint> points;

  /// high, medium or low.
  final String confidence;
  final AnswerOrigin origin;

  /// The question was declined (inappropriate or not about the user's days).
  final bool refused;

  /// A quiet line under the answer, e.g. why the on-device answer is shown.
  final String? note;
  final String? model;
  final int photosSent;
  final int clipsSent;

  Answer get asSaved => Answer(
        text: text,
        headline: headline,
        points: points,
        confidence: confidence,
        origin: origin,
        refused: refused,
        note: note,
        model: model,
        photosSent: photosSent,
        clipsSent: clipsSent,
        saved: true,
      );

  Map<String, dynamic> toJson() => {
        'text': text,
        if (headline != null) 'headline': headline,
        'points': [for (final p in points) {'text': p.text, 'inferred': p.inferred, 'sources': p.sources}],
        'confidence': confidence,
        'origin': origin.name,
        'refused': refused,
        if (note != null) 'note': note,
        if (model != null) 'model': model,
        'photos': photosSent,
        'clips': clipsSent,
      };

  factory Answer.fromJson(Map<String, dynamic> j) => Answer(
        text: j['text'] as String? ?? '',
        headline: j['headline'] as String?,
        points: [
          for (final p in (j['points'] as List? ?? const []))
            AnswerPoint(
              text: (p as Map)['text'] as String? ?? '',
              inferred: p['inferred'] == true,
              sources: [for (final s in (p['sources'] as List? ?? const [])) s.toString()],
            ),
        ],
        confidence: j['confidence'] as String? ?? 'medium',
        origin: AnswerOrigin.values.firstWhere((o) => o.name == j['origin'], orElse: () => AnswerOrigin.ai),
        refused: j['refused'] == true,
        note: j['note'] as String?,
        model: j['model'] as String?,
        photosSent: (j['photos'] as num?)?.toInt() ?? 0,
        clipsSent: (j['clips'] as num?)?.toInt() ?? 0,
      );

  Answer withNote(String? n) => Answer(
        text: text,
        headline: headline,
        points: points,
        confidence: confidence,
        origin: origin,
        refused: refused,
        note: n,
        model: model,
        photosSent: photosSent,
        clipsSent: clipsSent,
      );
}

/// Removes clock times from prose ("at 10:33", "(10:00 to 11:00)",
/// "between 13:57 and 15:21"): the card shows each time once, beside its point.
String stripTimes(String t) {
  const hm = r'\**\d{1,2}:\d{2}\**';
  return t
      .replaceAll(RegExp('\\s*\\($hm(?:\\s*(?:to|-|–)\\s*$hm)?\\)'), '')
      .replaceAll(RegExp('\\s*\\b(?:at|around|by|from|between|until|till|since)\\s+$hm(?:\\s*(?:and|to|-|–)\\s*$hm)?', caseSensitive: false), '')
      .replaceAll(RegExp(r'\*\*\s*\*\*'), '')
      .replaceAllMapped(RegExp(r'\s+([,.;:])'), (m) => m[1]!)
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
}
