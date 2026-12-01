import 'dart:convert';

import 'package:exif/exif.dart';

import '../engine/place_book.dart';
import '../model/signal.dart';

/// Pure parsers for exported personal data. Each returns signals and never
/// touches the network. File I/O lives in `importers.dart`.
class Parsers {
  static int _seq = 0;
  static String _id(String p) => '$p-${DateTime.now().microsecondsSinceEpoch}-${_seq++}';

  // ---------------------------------------------------------------- Calendar
  /// RFC 5545 subset: VEVENT with DTSTART/DTEND/SUMMARY/LOCATION.
  /// All-day events are skipped: they carry no time-of-day evidence.
  static List<Signal> ics(String text, {String origin = 'calendar.ics'}) {
    final unfolded = text.replaceAll(RegExp(r'\r?\n[ \t]'), '');
    final out = <Signal>[];
    for (final block in RegExp(r'BEGIN:VEVENT(.*?)END:VEVENT', dotAll: true).allMatches(unfolded)) {
      final props = <String, String>{};
      for (final line in block.group(1)!.split(RegExp(r'\r?\n'))) {
        final i = line.indexOf(':');
        if (i <= 0) continue;
        final key = line.substring(0, i).split(';').first.toUpperCase();
        props.putIfAbsent(key, () => line.substring(i + 1).trim());
      }
      final start = _icsTime(props['DTSTART']);
      if (start == null) continue;
      final end = _icsTime(props['DTEND']) ?? start.add(const Duration(hours: 1));
      out.add(Signal(
        id: _id('ics'),
        kind: SignalKind.calendar,
        time: start,
        end: end,
        place: _icsText(props['LOCATION']),
        title: _icsText(props['SUMMARY']) ?? 'Untitled event',
        timeSource: TimeSource.calendar,
        origin: origin,
      ));
    }
    return out;
  }

  static DateTime? _icsTime(String? v) {
    if (v == null) return null;
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})(Z?)$').firstMatch(v.trim());
    if (m == null) return null; // date-only → all-day
    final p = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
    return m.group(7) == 'Z'
        ? DateTime.utc(p[0], p[1], p[2], p[3], p[4], p[5]).toLocal()
        : DateTime(p[0], p[1], p[2], p[3], p[4], p[5]);
  }

  static String? _icsText(String? v) {
    if (v == null || v.isEmpty) return null;
    return v.replaceAll(r'\,', ',').replaceAll(r'\;', ';').replaceAll(r'\n', ' ').trim();
  }

  // ---------------------------------------------------------------- WhatsApp
  /// "Export chat" text from Android (`26/11/26, 10:47 am - Name: text`)
  /// and iOS (`[26/11/26, 10:47:12 AM] Name: text`). Day-first dates.
  static List<Signal> whatsApp(String text, {required String origin, String? me}) {
    final chat = RegExp(r'WhatsApp Chat with (.+?)(\.txt)?$').firstMatch(origin)?.group(1) ?? 'a chat';
    final line = RegExp(
      r'^\[?(\d{1,2})[/.](\d{1,2})[/.](\d{2,4}),?\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([ap]\.?\s?m\.?)?\]?\s*(?:-\s*)?([^:]+?):\s(.*)$',
      caseSensitive: false,
    );
    final out = <Signal>[];
    for (final raw in const LineSplitter().convert(text)) {
      final m = line.firstMatch(raw.replaceAll(' ', ' ').replaceAll('‎', ''));
      if (m == null) continue;
      var year = int.parse(m.group(3)!);
      if (year < 100) year += 2000;
      var hour = int.parse(m.group(4)!);
      final ampm = m.group(7)?.toLowerCase().replaceAll(RegExp(r'[.\s]'), '');
      if (ampm == 'pm' && hour < 12) hour += 12;
      if (ampm == 'am' && hour == 12) hour = 0;
      final time = DateTime(year, int.parse(m.group(2)!), int.parse(m.group(1)!), hour,
          int.parse(m.group(5)!), int.parse(m.group(6) ?? '0'));
      final sender = m.group(8)!.trim();
      final body = m.group(9)!.trim();
      final mine = me != null && sender.toLowerCase() == me.toLowerCase();
      out.add(Signal(
        id: _id('wa'),
        kind: SignalKind.message,
        time: time,
        title: mine ? 'Sent a message in $chat' : 'Received a message in $chat',
        detail: mine ? '"${_clip(body)}"' : '$sender: "${_clip(body)}"',
        timeSource: TimeSource.chatExport,
        origin: origin,
      ));
    }
    return out;
  }

  // ------------------------------------------------------- Location history
  /// Google Maps Timeline on-device export (`semanticSegments`). Visits become
  /// interval signals and named places; path points become location fixes.
  static ({List<Signal> signals, List<NamedPlace> places}) timeline(String text,
      {String origin = 'Timeline.json'}) {
    final root = jsonDecode(text);
    final segs = root is Map ? (root['semanticSegments'] as List? ?? const []) : const [];
    final signals = <Signal>[];
    final places = <NamedPlace>[];
    for (final s in segs.cast<Map>()) {
      final start = DateTime.tryParse('${s['startTime']}')?.toLocal();
      final end = DateTime.tryParse('${s['endTime']}')?.toLocal();
      final visit = s['visit'] as Map?;
      if (visit != null && start != null && end != null) {
        final cand = visit['topCandidate'] as Map? ?? const {};
        final geo = _latLng((cand['placeLocation'] as Map?)?['latLng']);
        final type = '${cand['semanticType'] ?? ''}';
        final name = switch (type) {
          'HOME' || 'INFERRED_HOME' => 'Home',
          'WORK' || 'INFERRED_WORK' => 'Work',
          _ => null,
        };
        if (name != null && geo != null) places.add(NamedPlace(name, geo, radiusM: 200));
        signals.add(Signal(
          id: _id('loc'),
          kind: SignalKind.location,
          time: start,
          end: end,
          geo: geo,
          place: name,
          title: 'Visit',
          timeSource: TimeSource.locationHistory,
          origin: origin,
        ));
      }
      for (final p in (s['timelinePath'] as List? ?? const []).cast<Map>()) {
        final t = DateTime.tryParse('${p['time']}')?.toLocal();
        final g = _latLng(p['point']);
        if (t == null || g == null) continue;
        signals.add(Signal(
          id: _id('loc'),
          kind: SignalKind.location,
          time: t,
          geo: g,
          title: 'Location fix',
          timeSource: TimeSource.locationHistory,
          origin: origin,
        ));
      }
    }
    return (signals: signals, places: places);
  }

  /// "18.4636°, 73.8682°" → GeoPoint.
  static GeoPoint? _latLng(Object? v) {
    if (v == null) return null;
    final m = RegExp(r'(-?\d+(?:\.\d+)?)°?,\s*(-?\d+(?:\.\d+)?)°?').firstMatch('$v');
    if (m == null) return null;
    return GeoPoint(double.parse(m.group(1)!), double.parse(m.group(2)!));
  }

  // ----------------------------------------------------------- Photos/files
  /// `Screenshot_20261126-110214.png`, `PXL_20261126_102114.jpg`,
  /// `IMG_20261126_102114.jpg`, `Recording_20261126-100340.m4a`.
  static DateTime? stampInName(String name) {
    final m = RegExp(r'(20\d{2})(\d{2})(\d{2})[-_ ]?(\d{2})(\d{2})(\d{2})').firstMatch(name);
    if (m == null) return null;
    final p = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
    if (p[1] > 12 || p[2] > 31 || p[3] > 23) return null;
    return DateTime(p[0], p[1], p[2], p[3], p[4], p[5]);
  }

  static bool looksLikeScreenshot(String name, {String? folder}) {
    final n = '${folder ?? ''}/$name'.toLowerCase();
    return n.contains('screenshot') || n.contains('screen_shot') || n.contains('screen shot');
  }

  /// Builds a photo/screenshot signal from EXIF plus the media library's own
  /// capture date ([libraryTime]) so the two clocks can be cross-checked.
  static Future<Signal?> photo({
    required List<int> bytes,
    required String name,
    DateTime? libraryTime,
    GeoPoint? libraryGeo,
    String? folder,
    String? mediaPath,
  }) async {
    Map<String, IfdTag> tags = const {};
    try {
      tags = await readExifFromBytes(bytes);
    } catch (_) {
      // Unreadable EXIF is common (WhatsApp strips it); fall back to other clocks.
    }
    final exifTime = _exifTime(tags);
    final geo = _exifGeo(tags) ?? libraryGeo;
    final stamp = stampInName(name);
    final shot = looksLikeScreenshot(name, folder: folder);

    DateTime? time;
    TimeSource? src;
    if (exifTime != null) {
      time = exifTime;
      src = TimeSource.exifOriginal;
    } else if (stamp != null) {
      time = stamp;
      src = TimeSource.filenameStamp;
    } else if (libraryTime != null) {
      time = libraryTime;
      src = TimeSource.mediaStore;
    }
    if (time == null || src == null) return null;

    final make = tags['Image Model']?.printable.trim();
    return Signal(
      id: _id('img'),
      kind: shot ? SignalKind.screenshot : SignalKind.photo,
      time: time,
      geo: geo,
      title: shot ? 'Took a screenshot' : 'Took a photo',
      detail: make == null || make.isEmpty ? null : make,
      timeSource: src,
      altTime: src == TimeSource.mediaStore ? null : libraryTime,
      altTimeSource: src == TimeSource.mediaStore || libraryTime == null ? null : TimeSource.mediaStore,
      origin: name,
      mediaPath: mediaPath,
    );
  }

  static DateTime? _exifTime(Map<String, IfdTag> t) {
    final raw = (t['EXIF DateTimeOriginal'] ?? t['Image DateTime'])?.printable.trim();
    if (raw == null) return null;
    final m = RegExp(r'^(\d{4}):(\d{2}):(\d{2}) (\d{2}):(\d{2}):(\d{2})').firstMatch(raw);
    if (m == null) return null;
    final p = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
    if (p[0] < 1990) return null;
    final offset = t['EXIF OffsetTimeOriginal']?.printable.trim();
    final om = offset == null ? null : RegExp(r'^([+-])(\d{2}):(\d{2})$').firstMatch(offset);
    if (om == null) return DateTime(p[0], p[1], p[2], p[3], p[4], p[5]);
    final sign = om.group(1) == '-' ? -1 : 1;
    final off = Duration(hours: int.parse(om.group(2)!), minutes: int.parse(om.group(3)!)) * sign;
    return DateTime.utc(p[0], p[1], p[2], p[3], p[4], p[5]).subtract(off).toLocal();
  }

  static GeoPoint? _exifGeo(Map<String, IfdTag> t) {
    double? dms(String key, String refKey, String neg) {
      final v = t[key]?.values.toList();
      if (v == null || v.length < 3) return null;
      double n(Object? x) => x is Ratio ? x.toDouble() : (x is num ? x.toDouble() : 0);
      final deg = n(v[0]) + n(v[1]) / 60 + n(v[2]) / 3600;
      final ref = t[refKey]?.printable.trim().toUpperCase();
      return ref == neg ? -deg : deg;
    }

    final lat = dms('GPS GPSLatitude', 'GPS GPSLatitudeRef', 'S');
    final lng = dms('GPS GPSLongitude', 'GPS GPSLongitudeRef', 'W');
    if (lat == null || lng == null || (lat == 0 && lng == 0)) return null;
    return GeoPoint(lat, lng);
  }

  static String _clip(String s) => s.length <= 90 ? s : '${s.substring(0, 87)}…';
}
