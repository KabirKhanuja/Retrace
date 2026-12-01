import '../model/reconstruction.dart';
import '../model/signal.dart';
import 'place_book.dart';
import 'query_parser.dart';
import 'reconstructor.dart';

/// Question in, reconstruction out. Matches the question to a calendar slot
/// when it names one, then rebuilds the window around it.
class Engine {
  Engine(this.places);
  final PlaceBook places;

  static const focusPadding = Duration(minutes: 90);

  Reconstruction answer(String question, List<Signal> signals, {DateTime? now}) {
    final q = QueryParser.parse(question, now ?? DateTime.now());
    var from = q.from, to = q.to;
    String? focus;

    if (q.keywords.isNotEmpty) {
      Signal? best;
      var bestScore = 0;
      for (final s in signals) {
        if (s.kind != SignalKind.calendar || s.end == null) continue;
        if (s.time.isBefore(q.from) || !s.time.isBefore(q.to)) continue;
        final score = QueryParser.score(q.keywords, s.title);
        if (score > bestScore) {
          best = s;
          bestScore = score;
        }
      }
      if (best != null) {
        focus = best.title;
        final a = best.time.subtract(focusPadding), b = best.end!.add(focusPadding);
        from = a.isAfter(q.from) ? a : q.from;
        to = b.isBefore(q.to) ? b : q.to;
      }
    }

    return Reconstructor(places).run(
      signals: signals,
      from: from,
      to: to,
      query: question,
      focusTitle: focus,
    );
  }

  static ParsedQuery interpret(String question, {DateTime? now}) =>
      QueryParser.parse(question, now ?? DateTime.now());
}
