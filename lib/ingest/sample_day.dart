import 'package:intl/intl.dart';

import '../engine/place_book.dart';
import '../model/signal.dart';

/// A realistic day of signals for demos and tests, anchored to the most
/// recent Thursday before [now]. Includes two deliberate conflicts:
/// a friend's camera stored UTC, and a calendar slot the person skipped.
class SampleDay {
  static const home = NamedPlace('Home, Kothrud', GeoPoint(18.5074, 73.8077), radiusM: 200, aliases: ['home']);
  static const campus = NamedPlace('VIT Pune campus', GeoPoint(18.4636, 73.8682),
      radiusM: 450, aliases: ['vit pune', 'seminar hall', 'campus']);
  static const fcRoad = NamedPlace('FC Road', GeoPoint(18.5205, 73.8412), radiusM: 250, aliases: ['fc road']);

  static List<NamedPlace> get places => const [home, campus, fcRoad];

  static DateTime dayFor(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    var delta = (today.weekday - DateTime.thursday) % 7;
    if (delta == 0) delta = 7;
    return today.subtract(Duration(days: delta));
  }

  static List<Signal> build(DateTime now) {
    final d = dayFor(now);
    DateTime t(int h, int m, [int s = 0]) => DateTime(d.year, d.month, d.day, h, m, s);
    final ymd = DateFormat('yyyyMMdd').format(d);
    const seminar = GeoPoint(18.4641, 73.8688);
    const cafe = GeoPoint(18.5208, 73.8409);

    return [
      Signal(
        id: 'demo-01',
        kind: SignalKind.location,
        time: t(7, 40),
        end: t(8, 41),
        geo: home.center,
        place: home.name,
        title: 'Visit',
        timeSource: TimeSource.locationHistory,
        origin: 'Timeline.json',
      ),
      Signal(
        id: 'demo-02',
        kind: SignalKind.location,
        time: t(9, 12),
        end: t(11, 15),
        geo: campus.center,
        place: campus.name,
        title: 'Visit',
        timeSource: TimeSource.locationHistory,
        origin: 'Timeline.json',
      ),
      Signal(
        id: 'demo-16',
        kind: SignalKind.app,
        time: t(9, 40),
        end: t(9, 58),
        title: 'Opened a presentation in Google Slides',
        detail: '18 min',
        timeSource: TimeSource.usageStats,
        origin: 'Screen time',
      ),
      Signal(
        id: 'demo-03',
        kind: SignalKind.document,
        time: t(9, 52, 8),
        title: 'Presentation: Retrace, rebuilding a day from your phone (14 slides)',
        detail: 'Final-year project review · Why your phone forgets your day · How Retrace works · Live demo',
        timeSource: TimeSource.fileModified,
        origin: 'FYP_Final_v7.pptx',
      ),
      Signal(
        id: 'demo-04',
        kind: SignalKind.calendar,
        time: t(10, 0),
        end: t(10, 45),
        place: 'Seminar Hall 2, VIT Pune',
        title: 'Final-year project presentation',
        timeSource: TimeSource.calendar,
        origin: 'calendar.ics',
      ),
      Signal(
        id: 'demo-05',
        kind: SignalKind.voice,
        time: t(10, 3, 40),
        title: 'Recorded a voice note',
        detail: '"Okay, recording now. Slide one: why your phone forgets your day…" (31 min)',
        timeSource: TimeSource.recorder,
        origin: 'Recording_$ymd-100340.m4a',
      ),
      Signal(
        id: 'demo-06',
        kind: SignalKind.photo,
        time: t(10, 21, 14),
        geo: seminar,
        title: 'Took a photo',
        detail: 'Pixel 8, 4080 × 3072',
        timeSource: TimeSource.exifOriginal,
        altTime: t(10, 21, 14),
        altTimeSource: TimeSource.mediaStore,
        origin: 'PXL_${ymd}_102114.jpg',
      ),
      Signal(
        id: 'demo-07',
        kind: SignalKind.photo,
        time: t(4, 54, 2),
        title: "Received a photo from a friend's camera",
        detail: 'Sony ILCE-6400, shared over Quick Share',
        timeSource: TimeSource.exifOriginal,
        altTime: t(10, 24, 2),
        altTimeSource: TimeSource.mediaStore,
        origin: 'DSC04412.JPG',
      ),
      Signal(
        id: 'demo-08',
        kind: SignalKind.message,
        time: t(10, 47),
        title: 'Sent a message in FYP Team',
        detail: '"Deck PDF is in the drive. Thanks everyone"',
        timeSource: TimeSource.chatExport,
        origin: 'WhatsApp Chat with FYP Team.txt',
      ),
      Signal(
        id: 'demo-09',
        kind: SignalKind.screenshot,
        time: t(11, 2, 14),
        title: 'Took a screenshot',
        detail: 'Feedback form, Seminar Hall 2',
        timeSource: TimeSource.filenameStamp,
        origin: 'Screenshot_$ymd-110214.png',
      ),
      Signal(
        id: 'demo-10',
        kind: SignalKind.calendar,
        time: t(11, 30),
        end: t(12, 0),
        place: 'Seminar Hall 2, VIT Pune',
        title: 'Debrief with project guide',
        timeSource: TimeSource.calendar,
        origin: 'calendar.ics',
      ),
      Signal(
        id: 'demo-11',
        kind: SignalKind.location,
        time: t(11, 41),
        end: t(12, 20),
        geo: fcRoad.center,
        place: fcRoad.name,
        title: 'Visit',
        timeSource: TimeSource.locationHistory,
        origin: 'Timeline.json',
      ),
      Signal(
        id: 'demo-12',
        kind: SignalKind.photo,
        time: t(11, 58, 30),
        geo: cafe,
        title: 'Took a photo',
        detail: 'Pixel 8, 4080 × 3072',
        timeSource: TimeSource.exifOriginal,
        origin: 'PXL_${ymd}_115830.jpg',
      ),
      Signal(
        id: 'demo-13',
        kind: SignalKind.message,
        time: t(12, 6),
        title: 'Received a message in FYP Team',
        detail: 'Aarav: "Guide is asking where you are"',
        timeSource: TimeSource.chatExport,
        origin: 'WhatsApp Chat with FYP Team.txt',
      ),
      Signal(
        id: 'demo-17',
        kind: SignalKind.message,
        time: t(11, 52),
        title: 'Paid ₹180 to Cafe Goodluck',
        detail: 'HDFC Bank UPI',
        timeSource: TimeSource.smsReceived,
        origin: 'SMS',
      ),
      Signal(
        id: 'demo-18',
        kind: SignalKind.message,
        time: t(13, 58),
        title: 'Finished a ride on Uber',
        detail: 'Uber: fare ₹212',
        timeSource: TimeSource.smsReceived,
        origin: 'SMS',
      ),
      Signal(
        id: 'demo-14',
        kind: SignalKind.location,
        time: t(14, 5),
        end: t(22, 30),
        geo: home.center,
        place: home.name,
        title: 'Visit',
        timeSource: TimeSource.locationHistory,
        origin: 'Timeline.json',
      ),
      Signal(
        id: 'demo-15',
        kind: SignalKind.voice,
        time: t(19, 12),
        title: 'Recorded a voice note',
        detail: '"Note to self: send the guide the final PDF tomorrow morning."',
        timeSource: TimeSource.recorder,
        origin: 'Recording_$ymd-191200.m4a',
      ),
    ];
  }
}
