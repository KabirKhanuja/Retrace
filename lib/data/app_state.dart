import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode, Brightness;
import 'package:path_provider/path_provider.dart';

import '../ai/ai_config.dart';
import '../ai/answer_cache.dart';
import '../ai/answer.dart';
import '../ai/answerer.dart';
import '../engine/engine.dart';
import 'digest.dart';
import '../engine/place_book.dart';
import '../ingest/device.dart';
import '../ingest/sample_day.dart';
import '../model/reconstruction.dart';
import '../model/signal.dart';

class _Job {
  const _Job(this.question, this.signals, this.places, this.now);
  final String question;
  final List<Signal> signals;
  final List<NamedPlace> places;
  final DateTime now;
}

Reconstruction _reconstruct(_Job j) =>
    Engine(PlaceBook(List.of(j.places))).answer(j.question, j.signals, now: j.now);

/// Holds every ingested signal and the on-device place book.
/// Persists to a single JSON file in the app's private documents folder.
class AppState extends ChangeNotifier {
  AppState({this.persist = true});

  final bool persist;
  final List<Signal> signals = [];
  final PlaceBook places = PlaceBook();

  bool ready = false;

  /// Whether the Sources step-by-step guide was finished or skipped.
  bool guideSeen = false;

  /// Days whose phone data was brought in with a day scan (yyyy-mm-dd).
  final scannedDays = <String>{};

  static String dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> markScanned(DateTime day) async {
    scannedDays.add(dayKey(day));
    await _save();
  }

  /// Days the person said "Not now" to this session; their answer runs on
  /// what is already there.
  final dismissedDays = <String>{};

  /// The asked day, when its phone data hasn't been brought in yet: a single
  /// past day that was never scanned. Until it is brought in (or the person
  /// says not now), the AI answer waits, so it never answers from nothing.
  DateTime? dayToBringIn(Reconstruction r) {
    if (!persist || !Device.android) return null;
    final day = DateTime(r.from.year, r.from.month, r.from.day);
    if (r.to.difference(r.from) > const Duration(days: 2)) return null;
    if (day.isAfter(clock())) return null;
    if (scannedDays.contains(dayKey(day))) return null;
    return day;
  }

  /// "Not now": answer from what is already on file.
  Future<void> answerAnyway(DateTime day) async {
    dismissedDays.add(dayKey(day));
    final r = current, q = question;
    if (r == null || q == null || answer != null || answering) return;
    await _answer(q, r);
  }

  /// Language the voice orb listens in: en_IN, hi_IN or mr_IN.
  String voiceLocale = 'en_IN';

  Future<void> setVoiceLocale(String v) async {
    voiceLocale = v;
    notifyListeners();
    await _save();
  }

  Future<void> setGuideSeen(bool v) async {
    guideSeen = v;
    notifyListeners();
    await _save();
  }
  ThemeMode themeMode = ThemeMode.light;

  /// The last question and its reconstruction (shown on the Timeline tab).
  String? question;
  Reconstruction? current;
  bool reconstructing = false;
  Object? reconstructError;

  /// Recent questions, newest first.
  final List<String> history = [];

  /// Home-screen summary of recent days (moments, places, insights).
  Digest digest = Digest.empty;

  Future<void> refreshDigest() async {
    try {
      digest = await compute(buildDigest, DigestJob(List.of(signals), List.of(places.places), clock()));
    } catch (_) {
      digest = Digest.empty;
    }
    notifyListeners();
  }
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
        guideSeen = j['guideSeen'] == true;
        voiceLocale = j['voice'] as String? ?? 'en_IN';
        scannedDays.addAll([for (final d in (j['scanned'] as List? ?? const [])) d.toString()]);
        aiConfig = AiConfig.fromJson(j['ai'] as Map<String, dynamic>?);
        themeMode = ThemeMode.values.firstWhere((m) => m.name == j['theme'], orElse: () => ThemeMode.light);
        for (final p in (j['places'] as List? ?? const [])) {
          places.add(NamedPlace.fromJson(p as Map<String, dynamic>));
        }
      }
    } catch (e) {
      lastError = 'Saved data could not be read: $e';
    }
    ready = true;
    notifyListeners();
    await refreshDigest();
  }

  Future<void> _save() async {
    final f = await _file();
    if (f == null) return;
    await f.writeAsString(jsonEncode({
      'signals': [for (final s in signals) s.toJson()],
      'places': [for (final p in places.places) p.toJson()],
      'guideSeen': guideSeen,
      'voice': voiceLocale,
      'scanned': scannedDays.toList(),
      'theme': themeMode.name,
      'ai': aiConfig.toJson(),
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
    await refreshDigest();
    return added;
  }

  /// The Thursday the sample day was put on, once loaded.
  DateTime? sampleOn;

  /// Adds the sample day on the most recent Thursday that has none of the
  /// person's own signals, so it never mixes with a real day.
  Future<int> loadSampleDay() {
    SampleDay.places.forEach(places.add);
    var day = SampleDay.dayFor(clock());
    bool taken(DateTime d) => signals.any((s) =>
        !s.id.startsWith('demo-') && s.time.year == d.year && s.time.month == d.month && s.time.day == d.day);
    for (var i = 0; i < 12 && taken(day); i++) {
      day = day.subtract(const Duration(days: 7));
    }
    sampleOn = day;
    scannedDays.add(dayKey(day));
    // build() anchors to the Thursday before the given time.
    return add(SampleDay.build(day.add(const Duration(days: 1, hours: 12))));
  }

  bool get hasSampleDay => signals.any((s) => s.id.startsWith('demo-'));

  /// Takes the sample day out again, leaving the person's own data alone.
  Future<void> removeSampleDay() async {
    final days = {for (final s in signals.where((s) => s.id.startsWith('demo-'))) dayKey(s.time)};
    signals.removeWhere((s) => s.id.startsWith('demo-'));
    places.places.removeWhere((p) => SampleDay.places.any((x) => x.name == p.name));
    scannedDays.removeAll(days);
    sampleOn = null;
    if (current != null && current!.signals.keys.any((id) => id.startsWith('demo-'))) {
      current = null;
      question = null;
      answer = null;
    }
    await _save();
    notifyListeners();
    await refreshDigest();
  }

  /// Clock override for tests and screenshots.
  DateTime Function() clock = DateTime.now;

  Future<void> ask(String q) async {
    question = q;
    history
      ..remove(q)
      ..insert(0, q);
    if (history.length > 6) history.removeLast();
    reconstructing = true;
    reconstructError = null;
    notifyListeners();
    answer = null;
    try {
      current = await compute(_reconstruct, _Job(q, List.of(signals), List.of(places.places), clock()));
    } catch (e) {
      reconstructError = e;
      current = null;
    } finally {
      reconstructing = false;
      notifyListeners();
    }
    final r = current;
    if (r == null) return;
    // The day hasn't been brought in yet: wait for the person to bring it in
    // (or say not now) instead of answering from nothing.
    final day = dayToBringIn(r);
    if (day != null && !dismissedDays.contains(dayKey(day))) return;
    await _answer(q, r);
  }

  Future<void> _answer(String q, Reconstruction r) async {
    answering = true;
    notifyListeners();
    final a = await Answerer.answer(q, r, aiConfig, reading: Engine.interpret(q, now: clock()).dateReading);
    // A newer question may have been asked meanwhile.
    if (!identical(current, r)) return;
    answer = a;
    answering = false;
    notifyListeners();
  }

  /// The answer card for [current], and whether it is still being written.
  Answer? answer;
  bool answering = false;

  /// Which model answers questions. See [AiConfig].
  AiConfig aiConfig = const AiConfig();

  Future<void> setAiConfig(AiConfig c) async {
    aiConfig = c;
    notifyListeners();
    await _save();
  }

  Future<void> setTheme(ThemeMode m) async {
    themeMode = m;
    notifyListeners();
    await _save();
  }

  void cycleTheme(Brightness now) {
    themeMode = now == Brightness.dark ? ThemeMode.light : ThemeMode.dark;
    notifyListeners();
  }

  void dismissError() {
    lastError = null;
    notifyListeners();
  }

  Future<void> clear() async {
    signals.clear();
    places.places.clear();
    current = null;
    question = null;
    answer = null;
    answering = false;
    history.clear();
    digest = Digest.empty;
    scannedDays.clear();
    dismissedDays.clear();
    await AnswerCache.clear();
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
