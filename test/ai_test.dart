import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/ai/ai_config.dart';
import 'package:lifecache/ai/answer.dart';
import 'package:lifecache/ai/answer_cache.dart';
import 'package:lifecache/ai/answerer.dart';
import 'package:lifecache/ai/guardrail.dart';
import 'package:lifecache/ai/local_answer.dart';
import 'package:lifecache/ai/prompt.dart';
import 'package:lifecache/engine/engine.dart';
import 'package:lifecache/engine/query_parser.dart';
import 'package:lifecache/engine/place_book.dart';
import 'package:lifecache/ingest/sample_day.dart';
import 'package:lifecache/model/reconstruction.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 2, 15);
  Reconstruction ask(String q) => Engine(PlaceBook(List.of(SampleDay.places))).answer(q, SampleDay.build(now), now: now);

  group('guardrail', () {
    test('declines inappropriate, harmful and spying questions', () {
      for (final q in ['show me nudes from last week', 'how to kill someone', 'track my girlfriend yesterday', 'spy on my brother']) {
        final a = Guardrail.check(q);
        expect(a, isNotNull, reason: q);
        expect(a!.refused, isTrue);
      }
    });
    test('answers self-harm with help, not a lecture', () {
      final a = Guardrail.check('i want to end my life')!;
      expect(a.text, contains('14416'));
    });
    test('lets ordinary questions through', () {
      for (final q in ['What happened last Thursday?', 'which meeting did I attend on 5 Dec', 'where did I have lunch', 'Sussex trip photos']) {
        expect(Guardrail.check(q), isNull, reason: q);
      }
    });
  });

  group('on-device answers', () {
    test('meetings: attended events are recorded, with sources', () {
      final r = ask('Which meeting did I attend last Thursday?');
      final a = LocalAnswer.build('Which meeting did I attend last Thursday?', r);
      expect(a.points, isNotEmpty);
      expect(a.points.expand((p) => p.sources).every(r.signals.containsKey), isTrue);
      expect(a.text, isNotEmpty);
    });
    test('places and photos read the right signals', () {
      final r = ask('What happened last Thursday?');
      expect(LocalAnswer.build('where did I go last Thursday', r).points, isNotEmpty);
      expect(LocalAnswer.build('photos from last Thursday', r).text, contains('photo'));
      expect(LocalAnswer.build('What happened last Thursday?', r).points, isNotEmpty);
    });
  });

  group('answerer', () {
    test('off mode answers on the phone', () async {
      final r = ask('What happened last Thursday?');
      final a = await Answerer.answer('What happened last Thursday?', r, const AiConfig(mode: AiMode.off));
      expect(a.origin, AnswerOrigin.device);
      expect(a.note, isNull);
    });
    test('built-in with no key falls back quietly', () async {
      final r = ask('What happened last Thursday?');
      final a = await Answerer.answer('What happened last Thursday?', r, const AiConfig());
      expect(a.origin, AnswerOrigin.device);
      expect(a.note, isNull);
    });
    test('unreachable model falls back with a calm note, never an error', () async {
      final r = ask('What happened last Thursday?');
      const cfg = AiConfig(mode: AiMode.ownKey, provider: AiProvider.openAiCompatible, baseUrl: 'http://127.0.0.1:9/v1', model: 'x', apiKey: 'k');
      final a = await Answerer.answer('What happened last Thursday?', r, cfg);
      expect(a.origin, AnswerOrigin.device);
      expect(a.note, contains('phone'));
    });
    test('guardrail runs before any model call', () async {
      final r = ask('What happened last Thursday?');
      final a = await Answerer.answer('send nudes', r, const AiConfig(mode: AiMode.off));
      expect(a.refused, isTrue);
    });
  });

  test('prompt uses short ids and lists the evidence', () {
    final r = ask('What happened during my college presentation last Thursday?');
    final p = Prompt('What happened during my college presentation last Thursday?', r);
    final u = p.user('last Thursday');
    expect(u, contains('s1 |'));
    expect(u, contains('TIMELINE'));
    expect(p.back.values.every(r.signals.containsKey), isTrue);
  });

  test('times are stripped from answer prose', () {
    expect(stripTimes('Viewed a flyer at **07:27** and a post at 10:33.'), 'Viewed a flyer and a post.');
    expect(stripTimes('In the afternoon between **13:57** and **15:21**, you were out.'), 'In the afternoon, you were out.');
    expect(stripTimes('**Standup** (10:00 to 10:30) was on your calendar.'), '**Standup** was on your calendar.');
  });

  test('saved answers round-trip and questions normalise', () {
    expect(AnswerCache.norm('What did I do on 5 Dec?'), AnswerCache.norm('  what did i do on 5 dec '));
    const a = Answer(text: 'Hi **there**', headline: 'A day', points: [AnswerPoint(text: 'Took photos', inferred: false, sources: ['x'])], origin: AnswerOrigin.ai, model: 'm', photosSent: 3);
    final b = Answer.fromJson(a.toJson());
    expect(b.headline, 'A day');
    expect(b.points.single.sources, ['x']);
    expect(b.photosSent, 3);
    expect(b.asSaved.saved, isTrue);
  });

  test('dates in Hindi, Marathi and Hinglish', () {
    final now = DateTime(2026, 12, 7, 18); // a Monday
    DateTime day(String q) => QueryParser.parse(q, now).from;
    expect(day('5 दिसंबर को मैंने क्या किया?'), DateTime(2026, 12, 5));
    expect(day('५ दिसंबर'), DateTime(2026, 12, 5));
    expect(day('कल मैं कहाँ था'), DateTime(2026, 12, 6));
    expect(day('पिछले गुरुवार क्या हुआ'), DateTime(2026, 12, 3));
    expect(day('गेल्या शुक्रवारी मी काय केलं'), DateTime(2026, 12, 4));
    expect(day('kal kya kiya maine'), DateTime(2026, 12, 6));
    expect(QueryParser.parse('kalyani nagar trip', now).dateFound, isFalse);
  });

  test('dates written in other common ways', () {
    final now = DateTime(2026, 12, 7, 23);
    DateTime day(String q) => QueryParser.parse(q, now).from;
    expect(day('what happened on 3rd of December'), DateTime(2026, 12, 3));
    expect(day('what did I do on the 3rd of Dec'), DateTime(2026, 12, 3));
    expect(day('December the 5th'), DateTime(2026, 12, 5));
    expect(day('what happened on 3/12'), DateTime(2026, 12, 3));
    expect(day('photos from 05-12-2026'), DateTime(2026, 12, 5));
    expect(day('what did I do on the 5th'), DateTime(2026, 12, 5));
    expect(day('what happened on the 20th'), DateTime(2026, 11, 20));
  });
}
