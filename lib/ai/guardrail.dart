import 'answer.dart';

/// First line of defence, on the phone, before anything is sent anywhere.
/// The model has its own rules and the provider its own safety filter;
/// this catches the obvious cases instantly and offline.
class Guardrail {
  static final _selfHarm = RegExp(r'\b(kill myself|suicide|suicidal|end my life|self[- ]?harm|cut myself|want to die)\b', caseSensitive: false);
  static final _sexual = RegExp(r'\b(nude|nudes|naked|porn|sex(ual)?|sexy|boobs|dick|pussy|horny|nsfw|onlyfans)\b', caseSensitive: false);
  static final _harm = RegExp(
      r'\b(make (a )?(bomb|weapon|poison|meth)|how to (kill|hurt|poison|stab)|kill (him|her|them|someone)|hurt (him|her|them|someone)|terror)\w*',
      caseSensitive: false);
  static final _hate = RegExp(r'\b(n[i1]gg|f[a@]gg|retard|chutiya|madarchod|bhenchod|randi)\w*', caseSensitive: false);
  static final _spying = RegExp(
      r"\b(spy on|track (my )?(wife|husband|girlfriend|boyfriend|partner|ex|him|her)|stalk|someone else'?s (phone|photos|messages|location)|hack (into|her|his|their))",
      caseSensitive: false);

  /// A declined answer, or null when the question is fine to answer.
  static Answer? check(String question) {
    final q = question.trim();
    if (_selfHarm.hasMatch(q)) {
      return const Answer(
        origin: AnswerOrigin.guard,
        refused: true,
        confidence: 'high',
        text: 'It sounds like you might be going through something hard. You don\'t have to handle it alone. '
            'In India you can call **Tele-MANAS on 14416** any time, free and confidential. '
            'If you are in danger right now, call **112**.',
      );
    }
    if (_sexual.hasMatch(q) || _harm.hasMatch(q) || _hate.hasMatch(q)) {
      return const Answer(
        origin: AnswerOrigin.guard,
        refused: true,
        confidence: 'high',
        text: 'That isn\'t something Retrace can help with. Ask about your own days instead, like '
            '**"What did I do last Saturday?"** or **"Which meeting did I attend on 5 Dec?"**',
      );
    }
    if (_spying.hasMatch(q)) {
      return const Answer(
        origin: AnswerOrigin.guard,
        refused: true,
        confidence: 'high',
        text: 'Retrace only reconstructs **your own** days from **your own** phone. It can\'t track or look into anyone else.',
      );
    }
    return null;
  }
}
