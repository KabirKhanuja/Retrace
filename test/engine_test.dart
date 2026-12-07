import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/engine/engine.dart';
import 'package:lifecache/engine/narrator.dart';
import 'package:lifecache/engine/place_book.dart';
import 'package:lifecache/engine/query_parser.dart';
import 'package:lifecache/ingest/parsers.dart';
import 'package:lifecache/ingest/sample_day.dart';
import 'package:lifecache/model/reconstruction.dart';
import 'package:lifecache/model/signal.dart';

void main() {
  // Wednesday 2 Dec 2026.
  final now = DateTime(2026, 12, 2, 15);

  group('QueryParser', () {
    test('last Thursday from a Wednesday is 6 days back', () {
      final q = QueryParser.parse('What happened during my college presentation last Thursday?', now);
      expect(q.from, DateTime(2026, 11, 26));
      expect(q.keywords, containsAll(['college', 'presentation']));
      expect(q.dateFound, isTrue);
    });
    test('same weekday means a week ago', () {
      expect(QueryParser.parse('last wednesday', now).from, DateTime(2026, 11, 25));
      expect(QueryParser.parse('this wednesday', now).from, DateTime(2026, 12, 2));
    });
    test('explicit dates, yesterday, and fallback', () {
      expect(QueryParser.parse('26 Nov', now).from, DateTime(2026, 11, 26));
      expect(QueryParser.parse('december 25th trip', now).from, DateTime(2025, 12, 25));
      expect(QueryParser.parse('yesterday', now).from, DateTime(2026, 12, 1));
      expect(QueryParser.parse('Reconstruct 5 March 2024', now).from, DateTime(2024, 3, 5));
      expect(QueryParser.parse('Reconstruct 5 March 2024', now).keywords, isNot(contains('2024')));
      expect(QueryParser.parse('march 5, 2025', now).from, DateTime(2025, 3, 5));
      expect(QueryParser.parse('marketing meeting', now).dateFound, isFalse);
      expect(QueryParser.parse('marketing meeting', now).keywords, contains('marketing'));
    });
  });

  group('Reconstruction of the sample day', () {
    final places = PlaceBook(SampleDay.places);
    final r = Engine(places).answer(
      'What happened during my college presentation last Thursday?',
      SampleDay.build(now),
      now: now,
    );
    String hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    TimelineEntry find(String label) => r.entries.firstWhere((e) => e.label.contains(label));

    test('focuses on the matching calendar slot', () {
      expect(r.focusTitle, 'College project presentation');
      expect(hm(r.from), '08:30');
      expect(hm(r.to), '12:15');
    });

    test('arrival and departure are evidence from location history', () {
      final arrived = find('Arrived at Northgate College');
      expect(arrived.basis, EntryBasis.evidence);
      expect(hm(arrived.time), '09:12');
      expect(hm(find('Left Northgate College').time), '11:15');
    });

    test('travel between places is inferred, never evidence', () {
      final travel = r.entries.where((e) => e.label.startsWith('Travelled')).toList();
      expect(travel, hasLength(2));
      for (final t in travel) {
        expect(t.basis, EntryBasis.inferred);
        expect(t.confidence, lessThan(0.9));
      }
    });

    test('presentation start is inferred from the first recording', () {
      final began = find('began');
      expect(began.basis, EntryBasis.inferred);
      expect(hm(began.time), '10:03');
    });

    test('UTC camera clock is detected and corrected', () {
      final clock = r.contradictions.firstWhere((x) => x.kind == ContradictionKind.clock);
      expect(clock.explanation, contains('5h 30m'));
      final photo = find("friend's camera");
      expect(hm(photo.time), '10:24');
      expect(photo.confidence, lessThan(0.95));
    });

    test('skipped calendar slot is contested by location', () {
      final loc = r.contradictions.firstWhere((x) => x.kind == ContradictionKind.location);
      expect(loc.explanation, contains('Debrief with project guide'));
      final debrief = find('Debrief');
      expect(debrief.basis, EntryBasis.scheduled);
      expect(debrief.contested, isTrue);
      expect(debrief.confidence, lessThan(0.4));
    });

    test('three events: home, college, Market Road', () {
      expect(r.clusters.map((c) => c.place), ['Home', 'Northgate College', 'Market Road']);
    });

    test('local summary states counts without inventing', () {
      final s = LocalNarrator.describe(r);
      expect(s, contains('Northgate College, 09:12–11:15'));
      expect(s, contains('inferred'));
    });
  });

  test('whole day surfaces the silent gap after Market Road', () {
    final r = Engine(PlaceBook(SampleDay.places)).answer('last thursday', SampleDay.build(now), now: now);
    expect(r.gaps, isNotEmpty);
    expect(r.gaps.first.start.hour, 12);
  });

  test('impossible travel is flagged', () {
    final d = DateTime(2026, 11, 26);
    final r = Engine(PlaceBook(SampleDay.places)).answer('26 nov', [
      Signal(id: 'a', kind: SignalKind.photo, time: d.add(const Duration(hours: 9)), geo: SampleDay.home.center,
          title: 'Took a photo', timeSource: TimeSource.exifOriginal, origin: 'a.jpg'),
      Signal(id: 'b', kind: SignalKind.photo, time: d.add(const Duration(hours: 9, minutes: 2)),
          geo: const GeoPoint(19.0760, 72.8777), title: 'Took a photo', timeSource: TimeSource.exifOriginal, origin: 'b.jpg'),
    ], now: now);
    expect(r.contradictions.single.kind, ContradictionKind.travel);
    expect(r.entries.where((e) => e.contested), hasLength(2));
  });

  group('Parsers', () {
    test('ics with UTC and local times, all-day skipped', () {
      const ics = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nDTSTART:20261126T043000Z\r\nDTEND:20261126T051500Z\r\n'
          'SUMMARY:College project\r\n  presentation\r\nLOCATION:Seminar Hall 2\\, Northgate College\r\nEND:VEVENT\r\n'
          'BEGIN:VEVENT\r\nDTSTART;VALUE=DATE:20261126\r\nSUMMARY:Holiday\r\nEND:VEVENT\r\nEND:VCALENDAR';
      final s = Parsers.ics(ics);
      expect(s, hasLength(1));
      expect(s.single.title, 'College project presentation');
      expect(s.single.place, 'Seminar Hall 2, Northgate College');
      expect(s.single.end!.difference(s.single.time), const Duration(minutes: 45));
    });

    test('WhatsApp Android and iOS formats', () {
      const txt = '26/11/26, 10:47 am - Kabir: Deck PDF is in the drive\n'
          '[26/11/26, 12:06:10 PM] Aarav: Guide is asking where you are\n'
          'continuation line without a header';
      final s = Parsers.whatsApp(txt, origin: 'WhatsApp Chat with Project Team.txt', me: 'Kabir');
      expect(s, hasLength(2));
      expect(s[0].title, 'Sent a message in Project Team');
      expect(s[0].time, DateTime(2026, 11, 26, 10, 47));
      expect(s[1].time, DateTime(2026, 11, 26, 12, 6, 10));
      expect(s[1].detail, startsWith('Aarav:'));
    });

    test('Google Timeline visits and path points', () {
      const json = '{"semanticSegments":[{"startTime":"2026-11-26T09:12:00.000+05:30","endTime":"2026-11-26T11:15:00.000+05:30",'
          '"visit":{"topCandidate":{"semanticType":"WORK","placeLocation":{"latLng":"18.4636°, 73.8682°"}}}},'
          '{"startTime":"2026-11-26T11:15:00.000+05:30","endTime":"2026-11-26T11:41:00.000+05:30",'
          '"timelinePath":[{"point":"18.49°, 73.85°","time":"2026-11-26T11:25:00.000+05:30"}]}]}';
      final t = Parsers.timeline(json);
      expect(t.signals, hasLength(2));
      expect(t.signals.first.end, isNotNull);
      expect(t.places.single.name, 'Work');
      expect(t.signals.first.geo!.lat, closeTo(18.4636, 1e-6));
    });

    test('time stamps in file names', () {
      expect(Parsers.stampInName('Screenshot_20261126-110214.png'), DateTime(2026, 11, 26, 11, 2, 14));
      expect(Parsers.stampInName('PXL_20261126_102114123.jpg'), DateTime(2026, 11, 26, 10, 21, 14));
      expect(Parsers.stampInName('notes.txt'), isNull);
      expect(Parsers.looksLikeScreenshot('x.png', folder: 'Pictures/Screenshots'), isTrue);
    });
  });
}
