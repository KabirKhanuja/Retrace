import 'package:flutter/material.dart';

import '../../model/reconstruction.dart';
import '../../theme/tokens.dart';
import 'kit.dart';

/// The whole window as one bar: places as solid blocks, inferred travel as
/// dashed yellow, silences as faint hatching, conflicts as orange diamonds.
/// Drag across it to scrub; the caption shows what was happening then.
class DayStrip extends StatefulWidget {
  const DayStrip({super.key, required this.r});
  final Reconstruction r;

  @override
  State<DayStrip> createState() => _DayStripState();
}

class _DayStripState extends State<DayStrip> {
  double? x; // 0–1 scrub position
  bool touched = false;

  /// Start on the first thing that happened, so the pointer is visible
  /// before the strip is ever touched.
  double? _first() {
    final r = widget.r;
    if (r.entries.isEmpty) return null;
    final t = r.entries.map((e) => e.time).reduce((a, b) => a.isBefore(b) ? a : b);
    final span = r.to.difference(r.from).inSeconds;
    return span <= 0 ? null : (t.difference(r.from).inSeconds / span).clamp(0.0, 1.0);
  }

  @override
  void initState() {
    super.initState();
    x = _first();
  }

  @override
  void didUpdateWidget(DayStrip old) {
    super.didUpdateWidget(old);
    if (!identical(old.r, widget.r)) {
      x = _first();
      touched = false;
    }
  }

  DateTime _at(double f) {
    final r = widget.r;
    final span = r.to.difference(r.from).inSeconds;
    return r.from.add(Duration(seconds: (span * f).round()));
  }

  TimelineEntry? _nearest(DateTime t) {
    TimelineEntry? best;
    var d = const Duration(days: 1);
    for (final e in widget.r.entries) {
      final x = e.time.difference(t).abs();
      if (x < d) {
        d = x;
        best = e;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final r = widget.r;
    final t = x == null ? null : _at(x!);
    final e = t == null ? null : _nearest(t);
    final place = t == null
        ? null
        : r.clusters.where((c) => !t.isBefore(c.start) && !t.isAfter(c.end)).map((c) => c.place ?? c.label).firstOrNull;

    void scrub(double dx, double w) => setState(() {
          touched = true;
          x = (dx / w).clamp(0.0, 1.0);
        });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 44,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 150),
            child: t == null
                ? Align(
                    key: const ValueKey('hint'),
                    alignment: Alignment.centerLeft,
                    child: Text('Drag across the day to scrub', style: Txt.caption(c: h.muted)),
                  )
                : Row(
                    key: ValueKey(e?.id ?? 'none'),
                    children: [
                      Text(hm(t), style: Txt.headline(c: h.ink)),
                      const SizedBox(width: Space.x2 + 2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(place ?? 'Between places', style: Txt.caption(c: h.muted), maxLines: 1),
                            if (e != null)
                              Text(
                                e.label,
                                style: Txt.body(c: e.basis == EntryBasis.inferred ? h.inferredInk : h.ink),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 200),
                        opacity: touched ? 0 : 1,
                        child: Row(children: [
                          Icon(Icons.swipe_rounded, size: 18, color: Brand.orange),
                          const SizedBox(width: 4),
                          Text('Drag', style: Txt.micro(c: Brand.orange)),
                        ]),
                      ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: Space.x2),
        LayoutBuilder(
          builder: (context, box) => Semantics(
            label: 'Day strip from ${hm(r.from)} to ${hm(r.to)}. ${r.clusters.length} places.',
            child: GestureDetector(
              onTapDown: (d) => scrub(d.localPosition.dx, box.maxWidth),
              onHorizontalDragStart: (d) => scrub(d.localPosition.dx, box.maxWidth),
              onHorizontalDragUpdate: (d) => scrub(d.localPosition.dx, box.maxWidth),
              child: CustomPaint(
                size: Size(box.maxWidth, 52),
                painter: _StripPainter(r: r, h: h, x: x),
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.x1),
        Row(children: [
          Text(hm(r.from), style: Txt.micro(c: h.muted)),
          const Spacer(),
          Text(hm(r.to.subtract(const Duration(minutes: 1))), style: Txt.micro(c: h.muted)),
        ]),
      ],
    );
  }
}

class _StripPainter extends CustomPainter {
  _StripPainter({required this.r, required this.h, this.x});
  final Reconstruction r;
  final Hue h;
  final double? x;

  @override
  void paint(Canvas canvas, Size s) {
    final total = r.to.difference(r.from).inSeconds.toDouble();
    double fx(DateTime t) => (t.difference(r.from).inSeconds / total).clamp(0.0, 1.0) * s.width;
    const top = 14.0, bar = 26.0;
    final track = RRect.fromRectAndRadius(Rect.fromLTWH(0, top, s.width, bar), const Radius.circular(10));
    canvas.drawRRect(track, Paint()..color = h.surface2);

    // Silences.
    final hatch = Paint()
      ..color = h.muted.withValues(alpha: 0.25)
      ..strokeWidth = 1;
    for (final g in r.gaps) {
      final a = fx(g.start), b = fx(g.end);
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(a, top, b, top + bar));
      for (var xx = a - bar; xx < b; xx += 6) {
        canvas.drawLine(Offset(xx, top + bar), Offset(xx + bar, top), hatch);
      }
      canvas.restore();
    }

    // Inferred travel.
    final dash = Paint()
      ..color = Brand.yellow
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (final e in r.entries.where((e) => e.basis == EntryBasis.inferred && e.end != null)) {
      final a = fx(e.time), b = fx(e.end!);
      for (var xx = a + 3; xx < b - 3; xx += 9) {
        canvas.drawLine(Offset(xx, top + bar / 2), Offset((xx + 4).clamp(a, b), top + bar / 2), dash);
      }
    }

    // Places.
    for (var i = 0; i < r.clusters.length; i++) {
      final c = r.clusters[i];
      final a = fx(c.start), b = fx(c.end);
      final focus = c.calendarTitle != null && c.calendarTitle == r.focusTitle;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(a, top, (b - a) < 8 ? a + 8 : b, top + bar), const Radius.circular(9)),
        Paint()..color = focus ? Brand.indigo : Brand.indigo.withValues(alpha: 0.55),
      );
    }

    // Evidence ticks.
    final tick = Paint()..color = Colors.white.withValues(alpha: 0.85);
    for (final e in r.entries.where((e) => e.basis == EntryBasis.evidence)) {
      canvas.drawCircle(Offset(fx(e.time), top + bar / 2), 2, tick);
    }

    // Conflicts.
    for (final xx in r.contradictions) {
      final p = Offset(fx(xx.time), top - 7);
      final path = Path()
        ..moveTo(p.dx, p.dy - 5)
        ..lineTo(p.dx + 5, p.dy)
        ..lineTo(p.dx, p.dy + 5)
        ..lineTo(p.dx - 5, p.dy)
        ..close();
      canvas.drawPath(path, Paint()..color = Brand.orange);
    }

    // Scrubber.
    if (x != null) {
      final px = x! * s.width;
      canvas.drawLine(Offset(px, 2), Offset(px, s.height), Paint()
        ..color = h.ink
        ..strokeWidth = 2);
      canvas.drawCircle(Offset(px, top + bar / 2), 6, Paint()..color = h.ink);
      canvas.drawCircle(Offset(px, top + bar / 2), 3, Paint()..color = h.surface);
    }
  }

  @override
  bool shouldRepaint(_StripPainter o) => o.x != x || o.r != r || o.h != h;
}
