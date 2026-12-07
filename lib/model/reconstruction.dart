import 'signal.dart';

/// How a timeline entry is known.
///  * [evidence]  – read directly from a signal on the device.
///  * [scheduled] – a plan (calendar). Not proof that it happened.
///  * [inferred]  – derived by the engine to fill a gap. Never shown as fact.
enum EntryBasis { evidence, scheduled, inferred }

class TimelineEntry {
  TimelineEntry({
    required this.id,
    required this.time,
    required this.label,
    required this.basis,
    required this.confidence,
    required this.rationale,
    required this.signalIds,
    this.end,
    this.detail,
    this.kind,
    this.timeQualifier,
  });

  final String id;
  final DateTime time;
  final DateTime? end;
  final String label;
  final String? detail;
  final EntryBasis basis;

  /// 0–1. Evidence starts at its clock's reliability; inference is capped below it.
  double confidence;

  /// Plain-language reason for this entry and its confidence.
  String rationale;
  final List<String> signalIds;
  final SignalKind? kind;

  /// e.g. "no later than", "around", shown before the time for inferences.
  final String? timeQualifier;
  bool contested = false;
}

enum ContradictionKind { clock, location, travel }

class Contradiction {
  Contradiction({
    required this.id,
    required this.kind,
    required this.time,
    required this.title,
    required this.headline,
    required this.explanation,
    required this.resolution,
    required this.signalIds,
  });

  final String id;
  final ContradictionKind kind;
  final DateTime time;
  final String title;

  /// One line for a story card, e.g. "Calendar said Northgate College. GPS said Market Road."
  final String headline;
  final String explanation;
  final String resolution;
  final List<String> signalIds;
}

/// A run of signals close together in time and space: one "event".
class EventCluster {
  EventCluster({
    required this.id,
    required this.start,
    required this.end,
    required this.label,
    required this.signalIds,
    this.place,
    this.centroid,
    this.calendarTitle,
  });

  final String id;
  final DateTime start;
  final DateTime end;
  final String label;
  final String? place;
  final GeoPoint? centroid;
  final String? calendarTitle;
  final List<String> signalIds;
}

/// A stretch with no signals at all. Shown, never filled with guesses.
class Gap {
  const Gap(this.start, this.end);
  final DateTime start;
  final DateTime end;
  Duration get length => end.difference(start);
}

class Reconstruction {
  Reconstruction({
    required this.query,
    required this.from,
    required this.to,
    required this.clusters,
    required this.entries,
    required this.contradictions,
    required this.gaps,
    required this.signals,
    this.focusTitle,
  });

  final String query;
  final DateTime from;
  final DateTime to;
  final List<EventCluster> clusters;
  final List<TimelineEntry> entries;
  final List<Contradiction> contradictions;
  final List<Gap> gaps;

  /// The signals in the window, after clock correction.
  final Map<String, Signal> signals;

  /// Calendar event the question was matched to, if any.
  final String? focusTitle;

  int count(EntryBasis b) => entries.where((e) => e.basis == b).length;
  bool get isEmpty => entries.isEmpty;
}
