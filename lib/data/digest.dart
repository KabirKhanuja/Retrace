import '../engine/place_book.dart';
import '../engine/reconstructor.dart';
import '../model/reconstruction.dart';
import '../model/signal.dart';

/// One detected event, for the Moments carousel.
class Moment {
  const Moment({required this.day, required this.cluster, required this.photos, required this.signalCount});
  final DateTime day;
  final EventCluster cluster;
  final List<Signal> photos;
  final int signalCount;
}

class PlaceVisit {
  const PlaceVisit({required this.name, required this.visits, required this.last, required this.minutes});
  final String name;
  final int visits;
  final DateTime last;
  final int minutes;
}

/// Everything the home screen shows about recent days, computed on-device by
/// reconstructing each day that has signals.
class Digest {
  const Digest({
    required this.days,
    required this.moments,
    required this.places,
    required this.clockFixes,
    required this.conflicts,
    required this.inferred,
    required this.evidence,
    required this.longestGap,
    required this.busiestHour,
  });

  final List<Reconstruction> days;
  final List<Moment> moments;
  final List<PlaceVisit> places;
  final int clockFixes;
  final int conflicts;
  final int inferred;
  final int evidence;
  final Gap? longestGap;
  final int? busiestHour;

  static const empty = Digest(
    days: [],
    moments: [],
    places: [],
    clockFixes: 0,
    conflicts: 0,
    inferred: 0,
    evidence: 0,
    longestGap: null,
    busiestHour: null,
  );

  bool get isEmpty => days.isEmpty;
}

class DigestJob {
  const DigestJob(this.signals, this.places, this.now);
  final List<Signal> signals;
  final List<NamedPlace> places;
  final DateTime now;
}

Digest buildDigest(DigestJob j) {
  if (j.signals.isEmpty) return Digest.empty;
  final book = PlaceBook(List.of(j.places));
  final today = DateTime(j.now.year, j.now.month, j.now.day);
  final dayKeys = <DateTime>{
    for (final s in j.signals)
      if (!s.time.isBefore(today.subtract(const Duration(days: 30))) && !s.time.isAfter(j.now))
        DateTime(s.time.year, s.time.month, s.time.day),
  }.toList()
    ..sort((a, b) => b.compareTo(a));

  final days = <Reconstruction>[];
  final moments = <Moment>[];
  final visits = <String, ({int n, DateTime last, int minutes})>{};
  var clock = 0, conflicts = 0, inferred = 0, evidence = 0;
  Gap? longest;
  final hours = List<int>.filled(24, 0);

  for (final d in dayKeys) {
    final r = Reconstructor(book).run(signals: j.signals, from: d, to: d.add(const Duration(days: 1)), query: 'day');
    if (r.isEmpty) continue;
    days.add(r);
    clock += r.contradictions.where((x) => x.kind == ContradictionKind.clock).length;
    conflicts += r.contradictions.length;
    inferred += r.count(EntryBasis.inferred);
    evidence += r.count(EntryBasis.evidence);
    for (final g in r.gaps) {
      if (longest == null || g.length > longest.length) longest = g;
    }
    for (final s in r.signals.values) {
      if (s.kind != SignalKind.calendar) hours[s.time.hour]++;
    }
    for (final c in r.clusters.reversed) {
      final sigs = c.signalIds.map((id) => r.signals[id]).whereType<Signal>().toList();
      moments.add(Moment(
        day: d,
        cluster: c,
        photos: sigs.where((s) => s.kind == SignalKind.photo || s.kind == SignalKind.screenshot).toList(),
        signalCount: sigs.length,
      ));
      final name = c.place;
      if (name != null && !name.contains(' from ') && !RegExp(r'^\d').hasMatch(name)) {
        final v = visits[name];
        final mins = c.end.difference(c.start).inMinutes;
        visits[name] = (
          n: (v?.n ?? 0) + 1,
          last: v == null || c.end.isAfter(v.last) ? c.end : v.last,
          minutes: (v?.minutes ?? 0) + mins,
        );
      }
    }
  }

  var busiest = -1, peak = 0;
  for (var hr = 0; hr < 24; hr++) {
    if (hours[hr] > peak) {
      peak = hours[hr];
      busiest = hr;
    }
  }

  final places = [
    for (final e in visits.entries) PlaceVisit(name: e.key, visits: e.value.n, last: e.value.last, minutes: e.value.minutes),
  ]..sort((a, b) => b.minutes.compareTo(a.minutes));

  return Digest(
    days: days,
    moments: moments,
    places: places,
    clockFixes: clock,
    conflicts: conflicts,
    inferred: inferred,
    evidence: evidence,
    longestGap: longest,
    busiestHour: busiest < 0 ? null : busiest,
  );
}
