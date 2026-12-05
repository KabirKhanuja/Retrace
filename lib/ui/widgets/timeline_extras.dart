import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../engine/place_book.dart';
import '../../model/reconstruction.dart';
import '../../model/signal.dart';
import '../../theme/tokens.dart';
import 'kit.dart';
import 'photo_gallery.dart';
import 'route_map.dart';
import '../../ingest/device.dart';

/// Four headline numbers for the moment.
class GlanceRow extends StatelessWidget {
  const GlanceRow({super.key, required this.r});
  final Reconstruction r;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    var km = 0.0;
    for (var i = 1; i < r.clusters.length; i++) {
      final a = r.clusters[i - 1].centroid, b = r.clusters[i].centroid;
      if (a != null && b != null) km += a.distanceTo(b) / 1000;
    }
    final photos = r.signals.values
        .where(
          (s) => s.kind == SignalKind.photo || s.kind == SignalKind.screenshot,
        )
        .length;
    final covered = r.clusters.fold<int>(
      0,
      (m, c) => m + c.end.difference(c.start).inMinutes,
    );
    final tiles = [
      (Icons.place_rounded, Brand.indigo, '${r.clusters.length}', 'places'),
      (
        Icons.route_rounded,
        Brand.orange,
        km < 1 ? '${(km * 1000).round()} m' : '${km.toStringAsFixed(1)} km',
        'travelled',
      ),
      (Icons.photo_outlined, const Color(0xFF8A57C7), '$photos', 'photos'),
      (
        Icons.timelapse_rounded,
        const Color(0xFF1F9E7A),
        durationLabel(Duration(minutes: covered)),
        'covered',
      ),
    ];
    return Row(
      children: [
        for (var i = 0; i < tiles.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
              decoration: BoxDecoration(
                color: h.surface,
                borderRadius: BorderRadius.circular(Radii.tile + 2),
                border: Border.all(color: h.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(tiles[i].$1, size: 18, color: tiles[i].$2),
                  const SizedBox(height: Space.x2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      tiles[i].$3,
                      style: Txt.s(18, w: 740, c: h.ink),
                    ),
                  ),
                  Text(
                    tiles[i].$4,
                    style: Txt.micro(c: h.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The day's route drawn from place coordinates, no map tiles needed.
/// Tap a stop to see when you were there.
class RouteCard extends StatefulWidget {
  const RouteCard({super.key, required this.r});
  final Reconstruction r;

  @override
  State<RouteCard> createState() => _RouteCardState();
}

class _RouteCardState extends State<RouteCard> {
  int? picked;
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final stops = widget.r.clusters.where((c) => c.centroid != null).toList();
    if (stops.length < 2) return const SizedBox.shrink();
    final sel = picked ?? stops.length - 1;
    final c = stops[sel];
    return Group(
      padding: const EdgeInsets.all(Space.x3),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Route', style: Txt.caption(c: h.muted)),
                const Spacer(),
                _legend(h, Brand.indigo, 'recorded stop'),
                const SizedBox(width: Space.x3 - 4),
                _legend(h, Brand.yellow, 'inferred leg'),
              ],
            ),
            const SizedBox(height: Space.x2),
            FutureBuilder<bool>(
              future: Device.hasMapsKey(),
              builder: (context, snap) {
                if (snap.data != true) return _painted(context, stops, sel, h);
                // One native map, expanded in place. Opening a second map on
                // a new page breaks rendering on some Android GPUs.
                return ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.tile),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    height: expanded ? 460 : 210,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: RouteMap(
                            stops: stops,
                            selected: sel,
                            interactive: expanded,
                            onSelect: (i) => setState(() => picked = i),
                            onTap: expanded
                                ? null
                                : () => setState(() => expanded = true),
                          ),
                        ),
                        Positioned(
                          right: 8,
                          top: 8,
                          child: CircleBtn(
                            icon: expanded
                                ? Icons.close_fullscreen_rounded
                                : Icons.open_in_full_rounded,
                            tooltip: expanded ? 'Shrink map' : 'Expand map',
                            size: 38,
                            onTap: () => setState(() => expanded = !expanded),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: Space.x2),
            Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Brand.indigo,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${sel + 1}',
                    style: Txt.caption(c: Colors.white),
                  ),
                ),
                const SizedBox(width: Space.x2 + 2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.place ?? c.label, style: Txt.body(c: h.ink)),
                      Text(
                        c.start == c.end
                            ? 'at ${hm(c.start)}'
                            : '${hm(c.start)} – ${hm(c.end)}, ${durationLabel(c.end.difference(c.start))}',
                        style: Txt.caption(c: h.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _painted(
    BuildContext context,
    List<EventCluster> stops,
    int sel,
    Hue h,
  ) => LayoutBuilder(
    builder: (context, box) {
      final size = Size(box.maxWidth, 170);
      final pts = _project(stops, size);
      return GestureDetector(
        onTapDown: (d) {
          var best = 0;
          var bd = double.infinity;
          for (var i = 0; i < pts.length; i++) {
            final dd = (pts[i] - d.localPosition).distance;
            if (dd < bd) {
              bd = dd;
              best = i;
            }
          }
          setState(() => picked = best);
        },
        child: CustomPaint(
          size: size,
          painter: _RoutePainter(
            pts,
            sel,
            h,
            stops.map((c) => c.place ?? c.label).toList(),
          ),
        ),
      );
    },
  );

  Widget _legend(Hue h, Color c, String t) => Row(
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
      ),
      const SizedBox(width: 4),
      Text(t, style: Txt.micro(c: h.muted)),
    ],
  );

  static List<Offset> _project(List<EventCluster> stops, Size s) {
    final lats = stops.map((c) => c.centroid!.lat),
        lngs = stops.map((c) => c.centroid!.lng);
    final minLat = lats.reduce(math.min), maxLat = lats.reduce(math.max);
    final minLng = lngs.reduce(math.min), maxLng = lngs.reduce(math.max);
    final span = math.max(math.max(maxLat - minLat, maxLng - minLng), 1e-4);
    const pad = 28.0;
    final w = s.width - pad * 2, hgt = s.height - pad * 2;
    final scale = math.min(w, hgt) / span;
    final ox = pad + (w - (maxLng - minLng) * scale) / 2,
        oy = pad + (hgt - (maxLat - minLat) * scale) / 2;
    return [
      for (final c in stops)
        Offset(
          ox + (c.centroid!.lng - minLng) * scale,
          oy + (maxLat - c.centroid!.lat) * scale,
        ),
    ];
  }
}

class _RoutePainter extends CustomPainter {
  _RoutePainter(this.pts, this.sel, this.h, this.names);
  final List<Offset> pts;
  final int sel;
  final Hue h;
  final List<String> names;

  @override
  void paint(Canvas canvas, Size s) {
    // Faint grid, like a blank map.
    final grid = Paint()
      ..color = h.line.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (var x = 0.0; x < s.width; x += 24) {
      canvas.drawLine(Offset(x, 0), Offset(x, s.height), grid);
    }
    for (var y = 0.0; y < s.height; y += 24) {
      canvas.drawLine(Offset(0, y), Offset(s.width, y), grid);
    }
    final dash = Paint()
      ..color = Brand.yellow
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1], b = pts[i];
      final d = (b - a).distance;
      for (var t = 0.0; t < d; t += 10) {
        canvas.drawLine(
          a + (b - a) * (t / d),
          a + (b - a) * ((t + 5).clamp(0, d) / d),
          dash,
        );
      }
    }
    for (var i = 0; i < pts.length; i++) {
      final on = i == sel;
      canvas.drawCircle(
        pts[i],
        on ? 13 : 10,
        Paint()..color = on ? Brand.indigo : h.surface,
      );
      canvas.drawCircle(
        pts[i],
        on ? 13 : 10,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Brand.indigo,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: Txt.micro(c: on ? Colors.white : Brand.indigo),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pts[i] - Offset(tp.width / 2, tp.height / 2));
      final label = TextPainter(
        text: TextSpan(
          text: names[i],
          style: Txt.micro(c: h.muted),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 110);
      var lp = pts[i] + Offset(-label.width / 2, 16);
      lp = Offset(
        lp.dx.clamp(0, s.width - label.width),
        lp.dy.clamp(0, s.height - label.height),
      );
      label.paint(canvas, lp);
    }
  }

  @override
  bool shouldRepaint(_RoutePainter o) =>
      o.sel != sel || o.pts != pts || o.h != h;
}

/// Which sources the reconstruction leaned on. Tap a segment to read it.
class SourceMix extends StatefulWidget {
  const SourceMix({super.key, required this.r});
  final Reconstruction r;

  @override
  State<SourceMix> createState() => _SourceMixState();
}

class _SourceMixState extends State<SourceMix> {
  SignalKind? picked;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final counts = <SignalKind, int>{};
    for (final s in widget.r.signals.values) {
      counts[s.kind] = (counts[s.kind] ?? 0) + 1;
    }
    final kinds = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    final total = counts.values.fold<int>(0, (a, b) => a + b);
    final sel = picked ?? kinds.first;
    final photos = [
      for (final s in widget.r.signals.values)
        if (s.kind == SignalKind.photo || s.kind == SignalKind.screenshot) s,
    ]..sort((a, b) => a.time.compareTo(b.time));
    final title = photos.isEmpty
        ? ''
        : DateFormat('EEEE d MMMM').format(photos.first.time);
    return Group(
      padding: const EdgeInsets.all(Space.x3),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Built from', style: Txt.caption(c: h.muted)),
            const SizedBox(height: Space.x2),
            Row(
              children: [
                Text(
                  '${counts[sel]}',
                  style: Txt.s(
                    30,
                    w: 760,
                    h: 1.1,
                    ls: -0.8,
                    c: kindStyle(sel).color,
                  ),
                ),
                const SizedBox(width: Space.x2),
                Expanded(
                  child: Text(
                    '${sel.plural.toLowerCase()}, ${(counts[sel]! * 100 / total).round()}% of signals',
                    style: Txt.caption(c: h.muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.x2 + 2),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                height: 22,
                child: Row(
                  children: [
                    for (var i = 0; i < kinds.length; i++) ...[
                      if (i > 0) const SizedBox(width: 3),
                      Expanded(
                        flex: counts[kinds[i]]!,
                        child: GestureDetector(
                          onTap: () => setState(() => picked = kinds[i]),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            color: kindStyle(kinds[i]).color.withValues(
                              alpha: kinds[i] == sel ? 1 : 0.35,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: Space.x2 + 2),
            Wrap(
              spacing: Space.x3 - 4,
              runSpacing: 6,
              children: [
                for (final k in kinds)
                  GestureDetector(
                    onTap: () => setState(() => picked = k),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          kindStyle(k).icon,
                          size: 14,
                          color: kindStyle(k).color,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${k.short} ${counts[k]}',
                          style: Txt.micro(c: k == sel ? h.ink : h.muted),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            if (photos.isNotEmpty) ...[
              const SizedBox(height: Space.x3),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => showPhotoGallery(context, photos, title: title),
                child: Row(
                  children: [
                    for (var i = 0; i < math.min(4, photos.length); i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: PhotoThumb(photos[i], size: 48, radius: 10),
                      ),
                    const Spacer(),
                    Text(
                      photos.length > 4 ? '+${photos.length - 4} more' : 'Open',
                      style: Txt.caption(c: Brand.indigo),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Brand.indigo,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Confidence of every entry across the window, as dots on a time axis.
/// Indigo = recorded, yellow = inferred, outlined = planned. Tap to read one.
class ConfidenceChart extends StatefulWidget {
  const ConfidenceChart({super.key, required this.r, required this.places});
  final Reconstruction r;
  final PlaceBook places;

  @override
  State<ConfidenceChart> createState() => _ConfidenceChartState();
}

class _ConfidenceChartState extends State<ConfidenceChart> {
  TimelineEntry? picked;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final r = widget.r;
    final avg = r.entries.isEmpty
        ? 0
        : r.entries.map((e) => e.confidence).reduce((a, b) => a + b) /
              r.entries.length;
    final e = picked;
    return Group(
      padding: const EdgeInsets.all(Space.x3),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('How sure Retrace is', style: Txt.caption(c: h.muted)),
                const Spacer(),
                Text(
                  'avg ${(avg * 100).round()}%',
                  style: Txt.caption(c: h.ink),
                ),
              ],
            ),
            const SizedBox(height: Space.x2),
            LayoutBuilder(
              builder: (context, box) {
                final size = Size(box.maxWidth, 120);
                Offset at(TimelineEntry x) {
                  final f =
                      x.time.difference(r.from).inSeconds /
                      r.to.difference(r.from).inSeconds;
                  return Offset(
                    8 + f.clamp(0, 1) * (size.width - 16),
                    8 + (1 - x.confidence) * (size.height - 16),
                  );
                }

                return GestureDetector(
                  onTapDown: (d) {
                    TimelineEntry? best;
                    var bd = double.infinity;
                    for (final x in r.entries) {
                      final dd = (at(x) - d.localPosition).distance;
                      if (dd < bd) {
                        bd = dd;
                        best = x;
                      }
                    }
                    setState(() => picked = best);
                  },
                  child: CustomPaint(
                    size: size,
                    painter: _ConfPainter(r, h, at, picked),
                  ),
                );
              },
            ),
            const SizedBox(height: Space.x2),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              child: e == null
                  ? Text(
                      'Tap a dot to see what it is',
                      key: const ValueKey('h'),
                      style: Txt.caption(c: h.muted),
                    )
                  : Row(
                      key: ValueKey(e.id),
                      children: [
                        Text(
                          '${(e.confidence * 100).round()}%',
                          style: Txt.body(
                            c: e.basis == EntryBasis.inferred
                                ? h.inferredInk
                                : h.evidence,
                          ),
                        ),
                        const SizedBox(width: Space.x2),
                        Expanded(
                          child: Text(
                            '${hm(e.time)}  ${e.label}',
                            style: Txt.caption(c: h.ink),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ConfPainter extends CustomPainter {
  _ConfPainter(this.r, this.h, this.at, this.picked);
  final Reconstruction r;
  final Hue h;
  final Offset Function(TimelineEntry) at;
  final TimelineEntry? picked;

  @override
  void paint(Canvas canvas, Size s) {
    final guide = Paint()
      ..color = h.line
      ..strokeWidth = 1;
    for (final f in [0.0, 0.5, 1.0]) {
      final y = 8 + f * (s.height - 16);
      canvas.drawLine(Offset(0, y), Offset(s.width, y), guide);
    }
    final ev = r.entries.where((e) => e.basis == EntryBasis.evidence).toList()
      ..sort((a, b) => a.time.compareTo(b.time));
    if (ev.length > 1) {
      final path = Path()..moveTo(at(ev.first).dx, at(ev.first).dy);
      for (final e in ev.skip(1)) {
        path.lineTo(at(e).dx, at(e).dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Brand.indigo.withValues(alpha: 0.35),
      );
    }
    for (final e in r.entries) {
      final p = at(e);
      final on = identical(e, picked);
      final rad = on ? 7.0 : 5.0;
      switch (e.basis) {
        case EntryBasis.evidence:
          canvas.drawCircle(p, rad, Paint()..color = h.evidence);
        case EntryBasis.inferred:
          canvas.drawCircle(p, rad, Paint()..color = Brand.yellow);
        case EntryBasis.scheduled:
          canvas.drawCircle(
            p,
            rad,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = h.ink,
          );
      }
      if (e.contested) {
        canvas.drawCircle(
          p,
          rad + 3,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = Brand.orange,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ConfPainter o) =>
      !identical(o.picked, picked) || o.r != r || o.h != h;
}

/// Shown before anything has been retraced: a quiet, shimmering preview of
/// the timeline's parts, so the page shows what it will hold.
class TimelinePreview extends StatelessWidget {
  const TimelinePreview({super.key});

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    Widget bar(double w, {double hgt = 10, Color? c}) => Container(
      width: w,
      height: hgt,
      decoration: BoxDecoration(
        color: c ?? h.surface2,
        borderRadius: BorderRadius.circular(6),
      ),
    );

    Widget shimmer(Widget w) => w
        .animate(onPlay: (c) => c.repeat())
        .shimmer(
          duration: 1600.ms,
          delay: 400.ms,
          color: h.surface.withValues(alpha: 0.7),
        );

    final glance = [
      (Icons.place_rounded, Brand.indigo, 'places'),
      (Icons.route_rounded, Brand.orange, 'travelled'),
      (Icons.photo_outlined, const Color(0xFF8A57C7), 'photos'),
      (Icons.timelapse_rounded, const Color(0xFF1F9E7A), 'covered'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Ghost story card.
        shimmer(
          Container(
            height: 168,
            padding: const EdgeInsets.all(Space.page),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.card),
              gradient: LinearGradient(
                colors: [
                  Brand.navy.withValues(alpha: 0.10),
                  Brand.indigo.withValues(alpha: 0.16),
                ],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bar(90, c: Brand.indigo.withValues(alpha: 0.18)),
                const SizedBox(height: Space.x3),
                bar(170, hgt: 22, c: Brand.indigo.withValues(alpha: 0.22)),
                const SizedBox(height: Space.x2),
                bar(120, hgt: 14, c: Brand.indigo.withValues(alpha: 0.16)),
                const Spacer(),
                Text(
                  'Story cards: one for each place and each conflict',
                  style: Txt.caption(c: h.muted),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.x3),
        Row(
          children: [
            for (var i = 0; i < glance.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: h.surface,
                    borderRadius: BorderRadius.circular(Radii.tile + 2),
                    border: Border.all(color: h.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        glance[i].$1,
                        size: 18,
                        color: glance[i].$2.withValues(alpha: 0.5),
                      ),
                      const SizedBox(height: Space.x2),
                      Text('–', style: Txt.s(18, w: 740, c: h.muted)),
                      Text(glance[i].$3, style: Txt.micro(c: h.muted)),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: Space.x3),
        Group(
          padding: const EdgeInsets.all(Space.x3),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Your day as one strip', style: Txt.caption(c: h.muted)),
                const SizedBox(height: Space.x3 - 4),
                shimmer(
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      height: 26,
                      child: Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: Container(
                              color: Brand.indigo.withValues(alpha: 0.18),
                            ),
                          ),
                          Expanded(
                            flex: 1,
                            child: Container(color: h.surface2),
                          ),
                          Expanded(
                            flex: 4,
                            child: Container(
                              color: Brand.indigo.withValues(alpha: 0.28),
                            ),
                          ),
                          Expanded(
                            flex: 1,
                            child: Container(
                              color: Brand.yellow.withValues(alpha: 0.35),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Container(
                              color: Brand.indigo.withValues(alpha: 0.18),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: Space.x4),
        for (final (tone, w1, w2) in [
          (h.evidence, 180.0, 90.0),
          (Brand.yellow, 150.0, 70.0),
          (h.evidence, 200.0, 80.0),
          (Brand.orange, 160.0, 110.0),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: Space.x3 + 2),
            child: shimmer(
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bar(40, hgt: 12),
                  const SizedBox(width: Space.x3),
                  Container(
                    width: 11,
                    height: 11,
                    margin: const EdgeInsets.only(top: 1),
                    decoration: BoxDecoration(
                      color: tone.withValues(alpha: 0.45),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: Space.x3),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      bar(w1, hgt: 13),
                      const SizedBox(height: 7),
                      bar(w2, hgt: 10),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
