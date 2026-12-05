import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../model/reconstruction.dart';
import '../../model/signal.dart';
import '../../theme/tokens.dart';
import 'kit.dart';

/// The day in short: one headline sentence, then a beat for each part of
/// the day with what happened in it, then export.
class DaySummary extends StatelessWidget {
  const DaySummary({
    super.key,
    required this.r,
    required this.onExport,
    this.exporting = false,
    this.cloudText,
    this.cloudLoading = false,
    this.cloudError,
    this.onCloud,
  });
  final Reconstruction r;
  final VoidCallback onExport;
  final bool exporting;
  final String? cloudText;
  final bool cloudLoading;
  final String? cloudError;
  final VoidCallback? onCloud;

  static const parts = [
    ('Morning', 5, 12, Color(0xFFFFB547), Icons.wb_twilight_rounded),
    ('Afternoon', 12, 17, Brand.orange, Icons.wb_sunny_outlined),
    ('Evening', 17, 21, Brand.indigo, Icons.nights_stay_outlined),
    ('Night', 21, 29, Color(0xFF5B54D6), Icons.bedtime_outlined),
  ];

  static int partOf(DateTime t) {
    final h = t.hour < 5 ? t.hour + 24 : t.hour;
    for (var i = 0; i < parts.length; i++) {
      if (h >= parts[i].$2 && h < parts[i].$3) return i;
    }
    return 3;
  }

  static String _plural(int n, String one, [String? many]) => '$n ${n == 1 ? one : (many ?? '${one}s')}';

  /// What a stretch of the day was made of, in a few words.
  static String describe(List<Signal> sigs, List<EventCluster> clusters) {
    final bits = <String>[];
    final places = clusters.map((c) => c.place).whereType<String>().toSet().toList();
    final events = sigs.where((s) => s.kind == SignalKind.calendar).map((s) => s.title).toSet().toList();
    final photos = sigs.where((s) => s.kind == SignalKind.photo).length;
    final shots = sigs.where((s) => s.kind == SignalKind.screenshot).length;
    final voice = sigs.where((s) => s.kind == SignalKind.voice).length;
    final msgs = sigs.where((s) => s.kind == SignalKind.message).length;
    final apps = <String, Duration>{};
    for (final s in sigs.where((s) => s.kind == SignalKind.app)) {
      final name = s.title.split(' for ').first;
      apps[name] = (apps[name] ?? Duration.zero) + (s.end ?? s.time).difference(s.time);
    }
    if (events.isNotEmpty) bits.add(events.take(2).join(' and '));
    if (places.isNotEmpty) bits.add('at ${places.take(2).join(' then ')}');
    if (photos > 0) bits.add(_plural(photos, 'photo'));
    if (shots > 0) bits.add(_plural(shots, 'screenshot'));
    if (voice > 0) bits.add(_plural(voice, 'voice note'));
    if (msgs > 0) bits.add(_plural(msgs, 'message'));
    if (apps.isNotEmpty) {
      final top = apps.entries.reduce((a, b) => a.value >= b.value ? a : b);
      bits.add('${top.key} for ${durationLabel(top.value)}');
    }
    if (bits.isEmpty) return _plural(sigs.length, 'signal');
    final s = bits.join(', ');
    return s[0].toUpperCase() + s.substring(1);
  }

  static String headline(Reconstruction r, List<Signal> sigs, List<int> counts) {
    if (sigs.isEmpty) return 'A quiet stretch with nothing on file.';
    final first = sigs.first.time, last = sigs.last.time;
    var busiest = 0;
    for (var i = 1; i < counts.length; i++) {
      if (counts[i] > counts[busiest]) busiest = i;
    }
    final day = DateFormat('EEEE').format(r.from);
    final places = r.clusters.map((c) => c.place).whereType<String>().toSet().length;
    final where = places > 1 ? ' across $places places' : (places == 1 ? ' in one place' : '');
    if (r.focusTitle != null) {
      return '${r.focusTitle}, from ${hm(first)} to ${hm(last)}$where.';
    }
    return '$day ran from ${hm(first)} to ${hm(last)}$where, busiest in the ${parts[busiest].$1.toLowerCase()}.';
  }

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final sigs = [...r.signals.values]..sort((a, b) => a.time.compareTo(b.time));
    final byPart = List.generate(parts.length, (_) => <Signal>[]);
    for (final s in sigs) {
      byPart[partOf(s.time)].add(s);
    }
    final counts = byPart.map((l) => l.length).toList();
    final inferred = r.count(EntryBasis.inferred);

    return Group(
      padding: const EdgeInsets.fromLTRB(Space.x3, Space.x3, Space.x3, Space.x2),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(cloudText != null ? Icons.auto_awesome_outlined : Icons.phone_iphone_rounded, size: 16, color: h.muted),
              const SizedBox(width: 6),
              Text(cloudText != null ? 'The day in short, by Gemini' : 'The day in short', style: Txt.caption(c: h.muted)),
            ]),
            const SizedBox(height: Space.x2),
            Text(cloudText ?? headline(r, sigs, counts), style: Txt.headline(c: h.ink)),
            const SizedBox(height: Space.x3),
            // Beats: one per part of the day that has anything in it.
            for (var i = 0; i < parts.length; i++)
              if (byPart[i].isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.x2 + 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(color: parts[i].$4.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(11)),
                        child: Icon(parts[i].$5, size: 18, color: parts[i].$4),
                      ),
                      const SizedBox(width: Space.x3 - 4),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Text(parts[i].$1, style: Txt.body(c: h.ink)),
                              const SizedBox(width: Space.x2),
                              Text('${hm(byPart[i].first.time)} – ${hm(byPart[i].last.time)}', style: Txt.micro(c: h.muted)),
                            ]),
                            const SizedBox(height: 2),
                            Text(
                              describe(
                                byPart[i],
                                r.clusters.where((c) => partOf(c.start) == i).toList(),
                              ),
                              style: Txt.caption(c: h.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            if (r.contradictions.isNotEmpty || inferred > 0 || r.gaps.isNotEmpty) ...[
              Wrap(
                spacing: Space.x3,
                runSpacing: Space.x1,
                children: [
                  if (r.contradictions.isNotEmpty) _fact(Icons.call_split_rounded, '${_plural(r.contradictions.length, 'conflict')} resolved', h.conflictInk),
                  if (inferred > 0) _fact(Icons.lightbulb_outline_rounded, '$inferred worked out', h.inferredInk),
                  if (r.gaps.isNotEmpty) _fact(Icons.hourglass_empty_rounded, _plural(r.gaps.length, 'silent stretch', 'silent stretches'), h.muted),
                ],
              ),
              const SizedBox(height: Space.x2),
            ],
            if (cloudLoading) ...[
              const LinearProgressIndicator(minHeight: 3),
              const SizedBox(height: Space.x1),
              Text('Sending the timeline as text. Photos and audio stay here.', style: Txt.caption(c: h.muted)),
            ],
            if (cloudError != null) Text(cloudError!, style: Txt.caption(c: h.conflictInk)),
            const SizedBox(height: Space.x1),
            Row(children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Brand.orange, foregroundColor: Colors.white),
                onPressed: exporting ? null : onExport,
                icon: exporting
                    ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('Export report'),
              ),
              const Spacer(),
              if (onCloud != null && !cloudLoading)
                TextButton.icon(
                  onPressed: onCloud,
                  icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                  label: const Text('Rewrite with Gemini'),
                ),
            ]),
          ],
        ),
      ],
    );
  }

  Widget _fact(IconData i, String t, Color c) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(i, size: 15, color: c),
        const SizedBox(width: 4),
        Text(t, style: Txt.micro(c: c)),
      ]);
}

/// Which apps took the time, from Android screen time. Without that data it
/// offers to connect it.
class PhoneUseCard extends StatelessWidget {
  const PhoneUseCard({super.key, required this.r, required this.onConnect, this.busy = false});
  final Reconstruction r;
  final VoidCallback onConnect;
  final bool busy;

  static const _tones = [Color(0xFFE0457B), Brand.indigo, Brand.orange, Color(0xFF1F9E7A), Color(0xFFE0A21F)];

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final apps = <String, Duration>{};
    for (final s in r.signals.values.where((s) => s.kind == SignalKind.app)) {
      final name = s.title.split(' for ').first;
      apps[name] = (apps[name] ?? Duration.zero) + (s.end ?? s.time).difference(s.time);
    }
    final top = apps.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final total = apps.values.fold(Duration.zero, (a, b) => a + b);

    return Group(
      padding: const EdgeInsets.all(Space.x3),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Text('Phone use', style: Txt.caption(c: h.muted)),
              const Spacer(),
              if (top.isNotEmpty) Text(durationLabel(total), style: Txt.body(c: h.ink)),
            ]),
            const SizedBox(height: Space.x2),
            if (top.isEmpty) ...[
              Text('See which apps took your time, and when.', style: Txt.body(c: h.ink)),
              const SizedBox(height: 2),
              Text('Reads Android screen time once you allow usage access. Stays on this phone.', style: Txt.caption(c: h.muted)),
              const SizedBox(height: Space.x2),
              OutlinedButton.icon(
                onPressed: busy ? null : onConnect,
                icon: const Icon(Icons.phone_android_rounded, size: 18),
                label: const Text('Connect screen time'),
              ),
            ] else
              for (var i = 0; i < top.length && i < 5; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.x2),
                  child: Row(children: [
                    SizedBox(width: 96, child: Text(top[i].key, style: Txt.caption(c: h.ink), maxLines: 1, overflow: TextOverflow.ellipsis)),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: LinearProgressIndicator(
                          value: top[i].value.inSeconds / top.first.value.inSeconds,
                          minHeight: 10,
                          color: _tones[i % _tones.length],
                          backgroundColor: h.surface2,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 64,
                      child: Text(durationLabel(top[i].value), textAlign: TextAlign.right, style: Txt.micro(c: h.muted)),
                    ),
                  ]),
                ),
          ],
        ),
      ],
    );
  }
}
