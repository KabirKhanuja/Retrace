import 'dart:math' as math;

/// The kind of personal artefact a signal came from.
enum SignalKind { photo, screenshot, voice, calendar, location, document, message, app }

extension SignalKindX on SignalKind {
  String get label => switch (this) {
        SignalKind.photo => 'Photo',
        SignalKind.screenshot => 'Screenshot',
        SignalKind.voice => 'Voice note',
        SignalKind.calendar => 'Calendar',
        SignalKind.location => 'Location',
        SignalKind.document => 'Document',
        SignalKind.message => 'Message',
        SignalKind.app => 'App use',
      };

  String get short => switch (this) {
        SignalKind.photo => 'Photos',
        SignalKind.screenshot => 'Screens',
        SignalKind.voice => 'Voice',
        SignalKind.calendar => 'Calendar',
        SignalKind.location => 'Places',
        SignalKind.document => 'Files',
        SignalKind.message => 'Chats',
        SignalKind.app => 'Apps',
      };

  String get plural => switch (this) {
        SignalKind.photo => 'Photos',
        SignalKind.screenshot => 'Screenshots',
        SignalKind.voice => 'Voice notes',
        SignalKind.calendar => 'Calendar events',
        SignalKind.location => 'Location history',
        SignalKind.document => 'Documents',
        SignalKind.message => 'Messages',
        SignalKind.app => 'Screen time',
      };
}

/// Where a signal's timestamp came from. Different clocks deserve
/// different trust: a calendar entry is a plan, a recorder is a witness.
enum TimeSource {
  recorder,
  exifOriginal,
  mediaStore,
  filenameStamp,
  chatExport,
  usageStats,
  locationHistory,
  calendar,
  documentMeta,
  smsReceived,
  fileModified,
}

extension TimeSourceX on TimeSource {
  /// Probability that this timestamp marks when the thing actually happened.
  double get reliability => switch (this) {
        TimeSource.recorder => 0.98,
        TimeSource.exifOriginal => 0.95,
        TimeSource.mediaStore => 0.93,
        TimeSource.filenameStamp => 0.93,
        TimeSource.chatExport => 0.92,
        TimeSource.usageStats => 0.96,
        TimeSource.locationHistory => 0.9,
        TimeSource.calendar => 0.55,
        TimeSource.documentMeta => 0.7,
        TimeSource.smsReceived => 0.97,
        TimeSource.fileModified => 0.5,
      };

  String get label => switch (this) {
        TimeSource.recorder => 'Recorder clock',
        TimeSource.exifOriginal => 'EXIF DateTimeOriginal',
        TimeSource.mediaStore => 'Media library capture date',
        TimeSource.filenameStamp => 'Timestamp in file name',
        TimeSource.chatExport => 'Chat export timestamp',
        TimeSource.usageStats => 'Android screen time',
        TimeSource.locationHistory => 'Location history',
        TimeSource.calendar => 'Calendar (scheduled time)',
        TimeSource.documentMeta => 'Save time inside the document',
        TimeSource.smsReceived => 'Time the text arrived',
        TimeSource.fileModified => 'File modified date',
      };
}

class GeoPoint {
  const GeoPoint(this.lat, this.lng);

  final double lat;
  final double lng;

  /// Great-circle distance in metres.
  double distanceTo(GeoPoint o) {
    const r = 6371000.0;
    final dLat = _rad(o.lat - lat);
    final dLng = _rad(o.lng - lng);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(_rad(lat)) * math.cos(_rad(o.lat)) * math.pow(math.sin(dLng / 2), 2);
    return 2 * r * math.asin(math.min(1, math.sqrt(a)));
  }

  static double _rad(double d) => d * math.pi / 180;

  static GeoPoint centroid(Iterable<GeoPoint> pts) {
    var lat = 0.0, lng = 0.0, n = 0;
    for (final p in pts) {
      lat += p.lat;
      lng += p.lng;
      n++;
    }
    return GeoPoint(lat / n, lng / n);
  }

  Map<String, dynamic> toJson() => {'lat': lat, 'lng': lng};
  factory GeoPoint.fromJson(Map<String, dynamic> j) =>
      GeoPoint((j['lat'] as num).toDouble(), (j['lng'] as num).toDouble());

  @override
  String toString() => '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}';
}

/// One raw, timestamped fact pulled from the device. Signals are never
/// edited by the engine; corrections produce new values on the timeline.
class Signal {
  const Signal({
    required this.id,
    required this.kind,
    required this.time,
    required this.title,
    required this.timeSource,
    required this.origin,
    this.end,
    this.geo,
    this.place,
    this.detail,
    this.altTime,
    this.altTimeSource,
    this.mediaPath,
  });

  final String id;
  final SignalKind kind;

  /// Best-known start time (local).
  final DateTime time;

  /// End time for things that span an interval (calendar slots, location stays).
  final DateTime? end;
  final GeoPoint? geo;

  /// Free-text place, e.g. a calendar location or a visit's semantic label.
  final String? place;

  /// What happened, phrased as an action: "Took a photo", "Sent a message to Project Team".
  final String title;
  final String? detail;
  final TimeSource timeSource;

  /// A second clock for the same artefact, used to detect clock disagreements.
  final DateTime? altTime;
  final TimeSource? altTimeSource;

  /// File name or export the signal came from.
  final String origin;

  /// Local path to the photo/screenshot, for thumbnails. Never uploaded.
  final String? mediaPath;

  bool get isInterval => end != null;

  Signal copyWith({DateTime? time, DateTime? altTime}) => Signal(
        id: id,
        kind: kind,
        time: time ?? this.time,
        end: end,
        geo: geo,
        place: place,
        title: title,
        detail: detail,
        timeSource: timeSource,
        altTime: altTime ?? this.altTime,
        altTimeSource: altTimeSource,
        origin: origin,
        mediaPath: mediaPath,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'time': time.toIso8601String(),
        if (end != null) 'end': end!.toIso8601String(),
        if (geo != null) 'geo': geo!.toJson(),
        if (place != null) 'place': place,
        'title': title,
        if (detail != null) 'detail': detail,
        'timeSource': timeSource.name,
        if (altTime != null) 'altTime': altTime!.toIso8601String(),
        if (altTimeSource != null) 'altTimeSource': altTimeSource!.name,
        'origin': origin,
        if (mediaPath != null) 'mediaPath': mediaPath,
      };

  factory Signal.fromJson(Map<String, dynamic> j) => Signal(
        id: j['id'] as String,
        kind: SignalKind.values.byName(j['kind'] as String),
        time: DateTime.parse(j['time'] as String),
        end: j['end'] == null ? null : DateTime.parse(j['end'] as String),
        geo: j['geo'] == null ? null : GeoPoint.fromJson(j['geo'] as Map<String, dynamic>),
        place: j['place'] as String?,
        title: j['title'] as String,
        detail: j['detail'] as String?,
        timeSource: TimeSource.values.byName(j['timeSource'] as String),
        altTime: j['altTime'] == null ? null : DateTime.parse(j['altTime'] as String),
        altTimeSource: j['altTimeSource'] == null
            ? null
            : TimeSource.values.byName(j['altTimeSource'] as String),
        origin: j['origin'] as String,
        mediaPath: j['mediaPath'] as String?,
      );
}
