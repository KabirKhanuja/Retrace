import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../engine/place_book.dart';
import '../ingest/sample_day.dart';
import '../model/signal.dart';

/// Holds every ingested signal and the on-device place book.
/// Persists to a single JSON file in the app's private documents folder.
class AppState extends ChangeNotifier {
  AppState({this.persist = true});

  final bool persist;
  final List<Signal> signals = [];
  final PlaceBook places = PlaceBook();

  bool ready = false;
  String? busy; // what is being imported right now
  String? lastError;

  Map<SignalKind, List<Signal>> get byKind {
    final m = <SignalKind, List<Signal>>{for (final k in SignalKind.values) k: []};
    for (final s in signals) {
      m[s.kind]!.add(s);
    }
    return m;
  }

  Future<File?> _file() async {
    if (!persist || kIsWeb) return null;
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/lifecache.json');
    } catch (_) {
      return null;
    }
  }

  Future<void> load() async {
    try {
      final f = await _file();
      if (f != null && await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        signals
          ..clear()
          ..addAll((j['signals'] as List).map((e) => Signal.fromJson(e as Map<String, dynamic>)));
        for (final p in (j['places'] as List? ?? const [])) {
          places.add(NamedPlace.fromJson(p as Map<String, dynamic>));
        }
      }
    } catch (e) {
      lastError = 'Saved data could not be read: $e';
    }
    ready = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final f = await _file();
    if (f == null) return;
    await f.writeAsString(jsonEncode({
      'signals': [for (final s in signals) s.toJson()],
      'places': [for (final p in places.places) p.toJson()],
    }));
  }

  /// Adds signals, skipping exact duplicates (same kind, origin and time).
  Future<int> add(Iterable<Signal> incoming, {Iterable<NamedPlace> newPlaces = const []}) async {
    final seen = {for (final s in signals) '${s.kind.name}|${s.origin}|${s.time.toIso8601String()}|${s.title}'};
    var added = 0;
    for (final s in incoming) {
      if (seen.add('${s.kind.name}|${s.origin}|${s.time.toIso8601String()}|${s.title}')) {
        signals.add(s);
        added++;
      }
    }
    newPlaces.forEach(places.add);
    signals.sort((a, b) => a.time.compareTo(b.time));
    await _save();
    notifyListeners();
    return added;
  }

  Future<int> loadSampleDay() {
    SampleDay.places.forEach(places.add);
    return add(SampleDay.build(DateTime.now()));
  }

  void dismissError() {
    lastError = null;
    notifyListeners();
  }

  Future<void> clear() async {
    signals.clear();
    places.places.clear();
    await _save();
    notifyListeners();
  }

  /// Runs an import with a visible busy label and a readable error.
  Future<int?> run(String label, Future<int> Function() job) async {
    busy = label;
    lastError = null;
    notifyListeners();
    try {
      return await job();
    } catch (e) {
      lastError = '$label failed: $e';
      return null;
    } finally {
      busy = null;
      notifyListeners();
    }
  }
}
