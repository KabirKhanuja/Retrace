import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';

import '../model/reconstruction.dart';
import '../model/signal.dart';
import '../ui/widgets/day_summary.dart';
import 'llm_client.dart';

/// Builds what the model sees: strict instructions, the reconstruction as
/// compact text with short ids, and a small, spread-out sample of media.
class Prompt {
  Prompt(this.question, this.r) {
    final sigs = [...r.signals.values]..sort((a, b) => a.time.compareTo(b.time));
    for (var i = 0; i < sigs.length; i++) {
      alias[sigs[i].id] = 's${i + 1}';
      back['s${i + 1}'] = sigs[i].id;
    }
    signals = sigs;
  }

  final String question;
  final Reconstruction r;
  late final List<Signal> signals;

  /// Real signal id -> short id used in the prompt, and back.
  final alias = <String, String>{};
  final back = <String, String>{};

  static final _hm = DateFormat('HH:mm');

  static const system = '''
You are Retrace, an assistant that answers questions about the user's OWN past days, using ONLY the evidence provided: signals from their phone (photos, screenshots, recordings, calendar events, locations, messages, documents, app use) and a reconstructed timeline.

Rules:
1. Answer only from the provided evidence. Never invent places, people, events or times. If the evidence does not answer the question, say so plainly and say what is missing.
2. Separate evidence from inference. A point is "recorded" only if a signal directly shows it. Anything you work out (for example, that the user attended a meeting because photos were taken at that time) is "inferred".
3. Every point must cite the short signal ids (like "s12") it rests on. Use only ids that appear in the evidence.
4. A calendar event is a plan, not proof of attendance. Confirm attendance only with other signals at that time.
5. Use the photos and recordings to say what was happening, but describe only what is visible or audible. Do not identify strangers by name or guess anyone's identity, ethnicity, health or other sensitive traits.
6. Reply in the same language and script as the question, including the headline and points: Hindi in Devanagari, Marathi in Devanagari, Hinglish (Hindi in Latin letters) in Hinglish, English in English. Keep names of events, places and apps as they appear in the evidence.
7. Refuse (set "refused": true and explain briefly and kindly) if the question is sexual, hateful, violent, about harming anyone, about spying on or tracking another person, or not about the user's own days (for example trivia, coding or essay writing).
8. Be warm, personal and easy to read. "headline": 3 to 7 words naming the day or moment (no times). "answer": 2 or 3 short sentences telling it as a story, with **bold** on the 2 to 4 key things (events, places, people). Do NOT write clock times or signal ids in "headline", "answer" or point text: the app shows each point's time from its sources. Up to 5 points, each 4 to 12 words, in natural word order for the language (in English, start with a verb).

Return ONLY a JSON object:
{"refused": false, "headline": "...", "answer": "...", "points": [{"text": "...", "basis": "recorded" | "inferred", "sources": ["s3", "s7"]}], "confidence": "high" | "medium" | "low"}''';

  String user(String windowReading) {
    final b = StringBuffer()
      ..writeln('QUESTION: $question')
      ..writeln()
      ..writeln('WINDOW: ${DateFormat('EEEE d MMMM yyyy').format(r.from)}, ${_hm.format(r.from)} to ${_hm.format(r.to)} (read as $windowReading)');
    if (r.focusTitle != null) b.writeln('MATCHED CALENDAR EVENT: ${r.focusTitle}');
    b
      ..writeln()
      ..writeln('SIGNALS (id | time | kind | what | detail | place | how reliable its clock is):');
    for (final s in signals.take(160)) {
      final detail = (s.detail ?? '').replaceAll('\n', ' ');
      b.writeln('${alias[s.id]} | ${_hm.format(s.time)}${s.end != null ? '-${_hm.format(s.end!)}' : ''} | ${s.kind.short} | ${s.title} | '
          '${detail.length > 140 ? '${detail.substring(0, 140)}…' : detail} | ${s.place ?? ''} | ${(s.timeSource.reliability * 100).round()}%');
    }
    if (signals.length > 160) b.writeln('(${signals.length - 160} more signals not listed)');
    b
      ..writeln()
      ..writeln('TIMELINE (time | basis | confidence | entry | why | signals):');
    for (final e in [...r.entries]..sort((a, c) => a.time.compareTo(c.time))) {
      b.writeln('${e.timeQualifier != null ? '${e.timeQualifier} ' : ''}${_hm.format(e.time)} | ${e.basis.name} | ${(e.confidence * 100).round()}% | ${e.label} | '
          '${e.rationale} | ${e.signalIds.map((i) => alias[i]).whereType<String>().join(',')}');
    }
    if (r.clusters.isNotEmpty) {
      b
        ..writeln()
        ..writeln('MOMENTS:');
      for (final c in r.clusters) {
        b.writeln('${_hm.format(c.start)}-${_hm.format(c.end)} ${c.place ?? c.label}${c.calendarTitle != null ? ' (calendar: ${c.calendarTitle})' : ''}');
      }
    }
    if (r.contradictions.isNotEmpty) {
      b
        ..writeln()
        ..writeln('CONFLICTS FOUND AND RESOLVED:');
      for (final x in r.contradictions) {
        b.writeln('${_hm.format(x.time)} ${x.headline} Resolution: ${x.resolution} (${x.signalIds.map((i) => alias[i]).whereType<String>().join(',')})');
      }
    }
    if (r.gaps.isNotEmpty) {
      b
        ..writeln()
        ..writeln('SILENT STRETCHES (nothing recorded; do not fill these in): ${r.gaps.map((g) => '${_hm.format(g.start)}-${_hm.format(g.end)}').join(', ')}');
    }
    return b.toString();
  }

  /// Up to [maxPhotos] photos spread across the parts of the day the window
  /// covers (about two per part), and up to [maxClips] short recordings.
  Future<List<MediaPart>> media({int maxPhotos = 10, int maxClips = 2, bool audio = true}) async {
    if (kIsWeb) return const [];
    final out = <MediaPart>[];
    final photos = signals.where((s) => (s.kind == SignalKind.photo || s.kind == SignalKind.screenshot) && s.mediaPath != null).toList();
    final byPart = <int, List<Signal>>{};
    for (final p in photos) {
      byPart.putIfAbsent(DaySummary.partOf(p.time), () => []).add(p);
    }
    if (byPart.isNotEmpty) {
      final per = (maxPhotos / byPart.length).floor().clamp(2, maxPhotos);
      final picks = <Signal>[];
      for (final list in byPart.values) {
        final n = list.length < per ? list.length : per;
        for (var i = 0; i < n; i++) {
          picks.add(list[(i * list.length / n).floor()]);
        }
      }
      picks.sort((a, b) => a.time.compareTo(b.time));
      for (final s in picks.take(maxPhotos)) {
        final bytes = await _shrink(s.mediaPath!);
        if (bytes == null) continue;
        out.add(MediaPart(
          label: '${s.kind == SignalKind.screenshot ? 'Screenshot' : 'Photo'} ${alias[s.id]} taken ${_hm.format(s.time)}${s.place != null ? ' at ${s.place}' : ''}:',
          mime: 'image/jpeg',
          bytes: bytes,
        ));
      }
    }
    if (audio) {
      final clips = signals.where((s) => s.kind == SignalKind.voice && s.mediaPath != null).toList();
      for (final s in clips) {
        if (out.where((m) => !m.isImage).length >= maxClips) break;
        final f = File(s.mediaPath!);
        if (!f.existsSync() || f.lengthSync() > 4 * 1024 * 1024) continue;
        final mime = _audioMime(s.mediaPath!);
        if (mime == null) continue;
        out.add(MediaPart(label: 'Recording ${alias[s.id]} from ${_hm.format(s.time)}:', mime: mime, bytes: await f.readAsBytes()));
      }
    }
    return out;
  }

  static String? _audioMime(String path) {
    final ext = path.split('.').last.toLowerCase();
    return switch (ext) {
      'm4a' || 'aac' || 'mp4' => 'audio/aac',
      'mp3' => 'audio/mp3',
      'wav' => 'audio/wav',
      'ogg' || 'opus' => 'audio/ogg',
      'flac' => 'audio/flac',
      _ => null,
    };
  }

  /// A small JPEG (longest side about 640 px) of a photo on the phone.
  static Future<Uint8List?> _shrink(String path) async {
    try {
      final f = File(path);
      if (!f.existsSync()) return null;
      final codec = await ui.instantiateImageCodec(await f.readAsBytes(), targetWidth: 640);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final w = image.width, h = image.height;
      image.dispose();
      if (data == null) return null;
      return compute(_jpeg, (data.buffer.asUint8List(), w, h));
    } catch (_) {
      return null;
    }
  }

  static Uint8List _jpeg((Uint8List, int, int) a) {
    final im = img.Image.fromBytes(width: a.$2, height: a.$3, bytes: a.$1.buffer, numChannels: 4, order: img.ChannelOrder.rgba);
    return img.encodeJpg(im, quality: 72);
  }
}
