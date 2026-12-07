import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../model/signal.dart';

/// Native bridge to the phone (Android): the calendar provider and whether a
/// Google Maps key was baked into the build. Falls back quietly elsewhere.
class Device {
  static const _ch = MethodChannel('retrace/device');
  static bool get android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool>? _maps;
  static Future<bool> hasMapsKey() => _maps ??= android
      ? _ch.invokeMethod<bool>('hasMapsKey').then((v) => v ?? false).catchError((_) => false)
      : Future.value(false);

  static Future<String>? _gemini;

  /// Gemini key baked into this build (GEMINI_API_KEY in local.properties),
  /// or empty. A --dart-define of the same name also works, e.g. on web.
  static Future<String> geminiKey() => _gemini ??= () async {
        const define = String.fromEnvironment('GEMINI_API_KEY');
        if (define.isNotEmpty) return define;
        if (!android) return '';
        try {
          return await _ch.invokeMethod<String>('geminiKey') ?? '';
        } catch (_) {
          return '';
        }
      }();

  /// Events from every calendar synced to the phone (Google, Outlook, local).
  static Future<List<Signal>> calendarEvents(DateTime from, DateTime to) async {
    final raw = await _ch.invokeListMethod<Map>('events', {
      'from': from.millisecondsSinceEpoch,
      'to': to.millisecondsSinceEpoch,
    });
    final out = <Signal>[];
    for (final e in raw ?? const <Map>[]) {
      if (e['allDay'] == true) continue; // all-day events carry no time of day
      final begin = DateTime.fromMillisecondsSinceEpoch((e['begin'] as num).toInt());
      final end = DateTime.fromMillisecondsSinceEpoch((e['end'] as num).toInt());
      final loc = (e['location'] as String?)?.trim();
      out.add(Signal(
        id: 'cal-${e['id']}',
        kind: SignalKind.calendar,
        time: begin,
        end: end.isAfter(begin) ? end : begin.add(const Duration(hours: 1)),
        place: loc == null || loc.isEmpty ? null : loc,
        title: ((e['title'] as String?)?.trim().isNotEmpty ?? false) ? (e['title'] as String).trim() : 'Untitled event',
        timeSource: TimeSource.calendar,
        origin: (e['calendar'] as String?) ?? 'Phone calendar',
      ));
    }
    return out;
  }

  /// Foreground app sessions from Android usage stats (screen time).
  /// Throws PlatformException(code: 'no_access') until usage access is granted.
  static Future<List<Signal>> appUsage(DateTime from, DateTime to) async {
    final raw = await _ch.invokeListMethod<Map>('usage', {
      'from': from.millisecondsSinceEpoch,
      'to': to.millisecondsSinceEpoch,
    });
    return [
      for (final e in raw ?? const <Map>[])
        () {
          final begin = DateTime.fromMillisecondsSinceEpoch((e['begin'] as num).toInt());
          final end = DateTime.fromMillisecondsSinceEpoch((e['end'] as num).toInt());
          final app = (e['app'] as String?) ?? 'An app';
          return Signal(
            id: 'app-${e['package']}-${begin.millisecondsSinceEpoch}',
            kind: SignalKind.app,
            time: begin,
            end: end,
            title: '$app for ${_mins(end.difference(begin))}',
            detail: e['package'] as String?,
            timeSource: TimeSource.usageStats,
            origin: 'Screen time',
          );
        }(),
    ];
  }

  static String _mins(Duration d) {
    final m = d.inMinutes;
    if (m < 60) return '$m min';
    return m % 60 == 0 ? '${m ~/ 60} h' : '${m ~/ 60} h ${m % 60} min';
  }

  /// Opens the system page where the user grants usage access to Retrace.
  static Future<void> openUsageSettings() async {
    try {
      await _ch.invokeMethod('openUsageSettings');
    } catch (_) {}
  }
}
