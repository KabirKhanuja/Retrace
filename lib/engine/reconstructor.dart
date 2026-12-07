import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../model/reconstruction.dart';
import '../model/signal.dart';
import 'place_book.dart';

class ReconstructionConfig {
  const ReconstructionConfig({
    this.clusterGap = const Duration(minutes: 30),
    this.clusterRadiusM = 500,
    this.silentGap = const Duration(minutes: 60),
    this.maxSpeedKmh = 120,
    this.clockTolerance = const Duration(minutes: 10),
    this.minAppSession = const Duration(minutes: 5),
  });

  /// A longer pause than this starts a new event, unless a location stay bridges it.
  final Duration clusterGap;

  /// Moving further than this from the previous geotagged signal starts a new event.
  final double clusterRadiusM;

  /// Silences longer than this are surfaced as gaps.
  final Duration silentGap;
  final double maxSpeedKmh;
  final Duration clockTolerance;

  /// App-use sessions shorter than this are ignored.
  final Duration minAppSession;
}

/// Rebuilds a timeline from raw signals in five deterministic passes:
/// clock reconciliation → windowing → clustering → evidence/inference →
/// contradiction checks. Pure Dart, no network, so it runs on-device.
class Reconstructor {
  Reconstructor(this.places, [this.cfg = const ReconstructionConfig()]);

  final PlaceBook places;
  final ReconstructionConfig cfg;

  static final _hmFmt = DateFormat('HH:mm');
  static String hm(DateTime t) => _hmFmt.format(t);

  Reconstruction run({
    required List<Signal> signals,
    required DateTime from,
    required DateTime to,
    String query = '',
    String? focusTitle,
  }) {
    final contradictions = <Contradiction>[];
    final penalty = <String, double>{};
    final contested = <String>{};
    var nextId = 0;
    String id(String p) => '$p${nextId++}';

    // 1. Clock reconciliation.
    final corrected = [
      for (final s in signals) _reconcileClock(s, contradictions, penalty, contested, id),
    ];

    // 2. Window + dedupe.
    final windowed = corrected.where((s) {
      final e = s.end ?? s.time;
      return !e.isBefore(from) && s.time.isBefore(to);
    }).toList()
      ..sort((a, b) => a.time.compareTo(b.time));
    final inWindow = <Signal>[];
    for (final s in windowed) {
      // Short app sessions are noise (checking a notification); keep the
      // ones that say what the time was spent on.
      if (s.kind == SignalKind.app && (s.end ?? s.time).difference(s.time) < cfg.minAppSession) continue;
      final dup = inWindow.any((x) =>
          x.kind == s.kind &&
          x.title == s.title &&
          x.time.difference(s.time).abs() < const Duration(seconds: 2));
      if (!dup) inWindow.add(s);
    }
    final byId = {for (final s in inWindow) s.id: s};
    final calendars = inWindow.where((s) => s.kind == SignalKind.calendar && s.end != null).toList();
    final observed = inWindow.where((s) => s.kind != SignalKind.calendar).toList();
    final stays = observed.where((s) => s.kind == SignalKind.location && s.end != null).toList();

    // 3. Clustering.
    final clusters = _cluster(observed, stays, calendars, id);

    // 4a. Evidence entries.
    final entries = <TimelineEntry>[];
    for (final s in observed) {
      final base = s.timeSource.reliability * (penalty[s.id] ?? 1);
      final why = StringBuffer('${_clock(s, s.timeSource)}, from ${s.origin}.');
      if (s.geo != null && s.kind != SignalKind.location) {
        why.write(' Geotagged ${places.describe(s.geo!)}.');
      }
      if (s.kind == SignalKind.location && s.end != null) {
        final name = _placeName(s);
        if (!s.time.isBefore(from)) {
          entries.add(TimelineEntry(
            id: id('e'),
            time: s.time,
            label: 'Arrived at $name',
            basis: EntryBasis.evidence,
            confidence: base,
            rationale: 'Location history recorded a visit to $name starting ${hm(s.time)}.',
            signalIds: [s.id],
            kind: s.kind,
          ));
        }
        if (s.end!.isBefore(to)) {
          entries.add(TimelineEntry(
            id: id('e'),
            time: s.end!,
            label: 'Left $name',
            basis: EntryBasis.evidence,
            confidence: base,
            rationale: 'Location history recorded the visit to $name ending ${hm(s.end!)}.',
            signalIds: [s.id],
            kind: s.kind,
          ));
        }
      } else {
        entries.add(TimelineEntry(
          id: id('e'),
          time: s.time,
          label: s.kind == SignalKind.location && s.geo != null
              ? 'Location fix ${places.describe(s.geo!)}'
              : s.title,
          end: s.kind == SignalKind.app ? s.end : null,
          detail: s.detail,
          basis: EntryBasis.evidence,
          confidence: base,
          rationale: why.toString(),
          signalIds: [s.id],
          kind: s.kind,
        )..contested = contested.contains(s.id));
      }
    }

    // 4b. Calendar slots: plans, weighted by what else happened inside them.
    for (final c in calendars) {
      final support = observed.where((s) => _overlaps(s, c.time, c.end!, const Duration(minutes: 10))).toList();
      final e = TimelineEntry(
        id: id('e'),
        time: c.time,
        end: c.end,
        label: c.title,
        detail: c.place,
        basis: EntryBasis.scheduled,
        confidence: support.isEmpty ? 0.3 : math.min(0.85, 0.55 + 0.1 * support.length),
        rationale: support.isEmpty
            ? 'On your calendar, but no photo, recording, message or location confirms you were there.'
            : 'Planned ${hm(c.time)}–${hm(c.end!)}. ${support.length} other signal${support.length == 1 ? '' : 's'} fall inside the slot, so it probably took place.',
        signalIds: [c.id, ...support.map((s) => s.id)],
        kind: SignalKind.calendar,
      );
      entries.add(e);

      // Did it start when planned? Anchor on the first non-location signal near the start.
      final starters = support
          .where((s) =>
              s.kind != SignalKind.location &&
              !s.time.isBefore(c.time.subtract(const Duration(minutes: 5))) &&
              !s.time.isAfter(c.time.add(const Duration(minutes: 15))))
          .toList();
      if (starters.isNotEmpty) {
        final s0 = starters.first;
        final late = s0.time.difference(c.time).inMinutes;
        entries.add(TimelineEntry(
          id: id('i'),
          time: s0.time,
          label: '"${c.title}" began',
          basis: EntryBasis.inferred,
          confidence: 0.7,
          timeQualifier: 'around',
          rationale: late >= 0
              ? '${s0.kind.label} at ${hm(s0.time)}, $late min after the scheduled start. Nothing records the exact start.'
              : '${s0.kind.label} at ${hm(s0.time)}, just before the scheduled start.',
          signalIds: [c.id, s0.id],
        ));
      }

      // 5a. Calendar vs location.
      final place = places.mentionedIn(c.place);
      if (place != null) {
        for (final s in observed.where((s) => s.geo != null && _overlaps(s, c.time, c.end!, Duration.zero))) {
          final d = s.geo!.distanceTo(place.center);
          if (d <= place.radiusM + 300) continue;
          final at = s.time.isBefore(c.time) ? c.time : s.time;
          contradictions.add(Contradiction(
            id: id('x'),
            kind: ContradictionKind.location,
            time: at,
            title: 'Calendar and location disagree',
            headline: 'Calendar said ${place.name}. Location said ${places.describe(s.geo!)}.',
            explanation:
                '"${c.title}" was planned at ${c.place}, ${hm(c.time)}–${hm(c.end!)}. ${s.kind.label} at ${hm(at)} puts you ${_km(d)} away, ${places.describe(s.geo!)}.',
            resolution:
                'Kept the location evidence. A calendar records a plan, not attendance: you probably missed it, left early or joined remotely.',
            signalIds: [c.id, s.id],
          ));
          e
            ..contested = true
            ..confidence *= 0.4;
          break;
        }
      }
    }

    // 4c. Inference between events: departures, travel, arrivals.
    for (var i = 0; i < clusters.length; i++) {
      final c = clusters[i];
      if (c.place == null || c.centroid == null) continue;
      final prev = i > 0 ? clusters[i - 1] : null;
      final arrivalKnown = stays.any((st) =>
          c.signalIds.contains(st.id) && st.time.difference(c.start).abs() < const Duration(minutes: 5));

      if (prev == null || prev.centroid == null) {
        if (!arrivalKnown) {
          entries.add(TimelineEntry(
            id: id('i'),
            time: c.start,
            label: 'At ${c.place}',
            basis: EntryBasis.inferred,
            confidence: 0.7,
            timeQualifier: 'no later than',
            rationale:
                'Earliest signal at ${c.place} is at ${hm(c.start)}. When you actually arrived is not recorded.',
            signalIds: [c.signalIds.first],
          ));
        }
        continue;
      }

      final dist = prev.centroid!.distanceTo(c.centroid!);
      if (dist <= cfg.clusterRadiusM) continue;
      final mins = c.start.difference(prev.end).inMinutes;
      final kmh = mins <= 0 ? double.infinity : (dist / 1000) / (mins / 60);

      if (kmh > cfg.maxSpeedKmh) {
        contradictions.add(Contradiction(
          id: id('x'),
          kind: ContradictionKind.travel,
          time: c.start,
          title: 'Impossible travel',
          headline: '${_km(dist)} in $mins min does not add up.',
          explanation:
              'Signals at ${hm(prev.end)} (${prev.place}) and ${hm(c.start)} (${c.place}) are ${_km(dist)} apart, $mins min. That needs ${kmh.isFinite ? kmh.round() : '∞'} km/h.',
          resolution: 'One of these clocks is probably wrong. Both are kept and marked contested.',
          signalIds: [prev.signalIds.last, c.signalIds.first],
        ));
        for (final e in entries) {
          if (e.basis != EntryBasis.evidence) continue;
          if (e.signalIds.contains(prev.signalIds.last) || e.signalIds.contains(c.signalIds.first)) {
            e
              ..contested = true
              ..confidence *= 0.6;
          }
        }
        continue;
      }

      final departureKnown = stays.any((st) =>
          prev.signalIds.contains(st.id) &&
          st.end!.isBefore(to) &&
          st.end!.difference(prev.end).abs() < const Duration(minutes: 5));
      if (!departureKnown) {
        entries.add(TimelineEntry(
          id: id('i'),
          time: prev.end,
          label: 'Left ${prev.place}',
          basis: EntryBasis.inferred,
          confidence: 0.65,
          timeQualifier: 'after',
          rationale:
              'Last signal at ${prev.place} was at ${hm(prev.end)}; the next one is ${_km(dist)} away at ${hm(c.start)}.',
          signalIds: [prev.signalIds.last, c.signalIds.first],
        ));
      }
      entries.add(TimelineEntry(
        id: id('i'),
        time: prev.end,
        end: c.start,
        label: 'Travelled to ${c.place}',
        basis: EntryBasis.inferred,
        confidence: mins < 120 ? 0.75 : 0.5,
        timeQualifier: 'between',
        rationale:
            '${_km(dist)} in $mins min (~${kmh.round()} km/h), consistent with ${_mode(kmh)}. No route was recorded.',
        signalIds: [prev.signalIds.last, c.signalIds.first],
      ));
      if (!arrivalKnown) {
        entries.add(TimelineEntry(
          id: id('i'),
          time: c.start,
          label: 'Arrived at ${c.place}',
          basis: EntryBasis.inferred,
          confidence: 0.7,
          timeQualifier: 'no later than',
          rationale: 'First signal at ${c.place} is at ${hm(c.start)}.',
          signalIds: [c.signalIds.first],
        ));
      }
    }

    // 4d. Silences.
    final gaps = _gaps(observed, stays, from, to);

    entries.sort((a, b) {
      final t = a.time.compareTo(b.time);
      return t != 0 ? t : a.basis.index.compareTo(b.basis.index);
    });
    contradictions.sort((a, b) => a.time.compareTo(b.time));

    return Reconstruction(
      query: query,
      from: from,
      to: to,
      clusters: clusters,
      entries: entries,
      contradictions: contradictions
          .where((x) => x.signalIds.any(byId.containsKey))
          .toList(),
      gaps: gaps,
      signals: byId,
      focusTitle: focusTitle,
    );
  }

  /// Clock name for rationale text. An imported document can carry two
  /// file dates (the save time inside it and the phone's file date) under
  /// the same source, so those two are named apart.
  static String _clock(Signal s, TimeSource src, {bool alt = false}) {
    if (s.kind == SignalKind.document && src == TimeSource.fileModified && s.timeSource == TimeSource.documentMeta) {
      return 'File date on this phone';
    }
    return src.label;
  }

  Signal _reconcileClock(
    Signal s,
    List<Contradiction> out,
    Map<String, double> penalty,
    Set<String> contested,
    String Function(String) id,
  ) {
    final alt = s.altTime;
    if (alt == null) return s;
    final abs = s.time.difference(alt).abs();
    if (abs <= cfg.clockTolerance) return s;
    final altSrc = s.altTimeSource ?? TimeSource.fileModified;
    final mins = abs.inMinutes;
    // A document's two dates are a save and a copy, not two camera clocks.
    final zoneLike = s.kind != SignalKind.document && mins >= 60 && mins <= 14 * 60 && (mins % 15 <= 1 || mins % 15 >= 14);

    if (zoneLike) {
      out.add(Contradiction(
        id: id('x'),
        kind: ContradictionKind.clock,
        time: alt,
        title: 'Two clocks disagree',
        headline: 'A camera clock was ${_dur(abs)} off. Fixed.',
        explanation:
            '${s.origin}: ${s.timeSource.label} says ${hm(s.time)}, ${altSrc.label} says ${hm(alt)}. The difference is exactly ${_dur(abs)}, which is a time-zone offset.',
        resolution:
            'Read the ${s.timeSource.label} as a different time zone and placed it at ${hm(alt)}. Confidence lowered.',
        signalIds: [s.id],
      ));
      penalty[s.id] = 0.8;
      return s.copyWith(time: alt, altTime: s.time);
    }

    final keepPrimary = s.timeSource.reliability >= altSrc.reliability;
    final kept = keepPrimary ? s.timeSource : altSrc;
    out.add(Contradiction(
      id: id('x'),
      kind: ContradictionKind.clock,
      time: keepPrimary ? s.time : alt,
      title: 'Two clocks disagree',
      headline: 'Two clocks on ${s.origin} disagree by ${_dur(abs)}.',
      explanation:
          '${s.origin}: ${_clock(s, s.timeSource)} says ${hm(s.time)}, ${_clock(s, altSrc, alt: true)} says ${hm(alt)} (${_dur(abs)} apart).',
      resolution:
          'Kept the ${_clock(s, kept, alt: !keepPrimary)}, the more reliable clock. File dates change when files are copied or edited.',
      signalIds: [s.id],
    ));
    penalty[s.id] = 0.6;
    contested.add(s.id);
    return keepPrimary ? s : s.copyWith(time: alt, altTime: s.time);
  }

  List<EventCluster> _cluster(
    List<Signal> observed,
    List<Signal> stays,
    List<Signal> calendars,
    String Function(String) id,
  ) {
    final items = <({DateTime t, GeoPoint? g, String id})>[
      for (final s in observed) (t: s.time, g: s.geo, id: s.id),
      for (final s in stays) (t: s.end!, g: s.geo, id: s.id),
    ]..sort((a, b) => a.t.compareTo(b.t));

    final groups = <List<({DateTime t, GeoPoint? g, String id})>>[];
    GeoPoint? lastGeo;
    for (final it in items) {
      if (groups.isEmpty) {
        groups.add([it]);
        lastGeo = it.g;
        continue;
      }
      final cur = groups.last;
      final prevT = cur.last.t;
      final gap = it.t.difference(prevT);
      final bridged = stays.any((st) => !st.time.isAfter(prevT) && !st.end!.isBefore(it.t));
      final far = it.g != null && lastGeo != null && it.g!.distanceTo(lastGeo) > cfg.clusterRadiusM;
      if ((gap > cfg.clusterGap && !bridged) || far) {
        groups.add([it]);
      } else {
        cur.add(it);
      }
      if (it.g != null) lastGeo = it.g;
    }

    final byId = {for (final s in observed) s.id: s};
    return [
      for (final g in groups)
        () {
          final ids = <String>[];
          for (final it in g) {
            if (!ids.contains(it.id)) ids.add(it.id);
          }
          final geos = g.map((x) => x.g).whereType<GeoPoint>().toList();
          final centroid = geos.isEmpty ? null : GeoPoint.centroid(geos);
          final stayPlace = ids
              .map((i) => byId[i])
              .where((s) => s != null && s.kind == SignalKind.location && s.place != null)
              .map((s) => s!.place)
              .firstOrNull;
          final place = places.at(centroid)?.name ??
              stayPlace ??
              (centroid == null ? null : places.describe(centroid));
          final start = g.first.t, end = g.last.t;
          Signal? cal;
          var best = Duration.zero;
          for (final c in calendars) {
            final s = c.time.isAfter(start) ? c.time : start;
            final e = c.end!.isBefore(end) ? c.end! : end;
            final ov = e.difference(s);
            if (ov > best) {
              best = ov;
              cal = c;
            }
          }
          return EventCluster(
            id: id('c'),
            start: start,
            end: end,
            label: place ??
                cal?.title ??
                (ids.every((i) => byId[i]?.kind == SignalKind.app) ? 'On your phone' : _partOfDay(start)),
            place: place,
            centroid: centroid,
            calendarTitle: cal?.title,
            signalIds: ids,
          );
        }(),
    ];
  }

  List<Gap> _gaps(List<Signal> observed, List<Signal> stays, DateTime from, DateTime to) {
    final times = <DateTime>[
      for (final s in observed)
        if (!s.time.isBefore(from)) s.time,
      for (final s in stays)
        if (s.end!.isBefore(to)) s.end!,
    ]..sort();
    final out = <Gap>[];
    for (var i = 1; i < times.length; i++) {
      final a = times[i - 1], b = times[i];
      if (b.difference(a) <= cfg.silentGap) continue;
      final covered = stays.any((st) => !st.time.isAfter(a) && !st.end!.isBefore(b));
      if (!covered) out.add(Gap(a, b));
    }
    return out;
  }

  bool _overlaps(Signal s, DateTime a, DateTime b, Duration slack) {
    final s0 = s.time, s1 = s.end ?? s.time;
    return !s1.isBefore(a.subtract(slack)) && !s0.isAfter(b.add(slack));
  }

  String _placeName(Signal s) =>
      places.at(s.geo)?.name ?? s.place ?? (s.geo == null ? 'a place' : places.describe(s.geo!));

  static String _km(double m) =>
      m < 1000 ? '${(m / 10).round() * 10} m' : '${(m / 1000).toStringAsFixed(1)} km';

  static String _dur(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60;
    return h == 0 ? '$m min' : (m == 0 ? '${h}h' : '${h}h ${m}m');
  }

  static String _mode(double kmh) => kmh < 6
      ? 'walking, or a stop on the way'
      : kmh < 30
          ? 'a city ride in traffic'
          : 'driving';
}

/// Name for a stretch with no known place, from when it began.
String _partOfDay(DateTime t) => switch (t.hour) {
      < 5 => 'Late night',
      < 12 => 'Morning',
      < 17 => 'Afternoon',
      < 21 => 'Evening',
      _ => 'Night',
    };
