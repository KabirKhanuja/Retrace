import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../model/signal.dart';
import '../../theme/tokens.dart';
import 'kit.dart';

/// A small game shown while an answer is on its way: signal bubbles float up
/// through the card, tap one to catch it and it drops onto the timeline line
/// at the bottom.
class MomentCatcher extends StatefulWidget {
  const MomentCatcher({super.key, this.height = 210, this.caption = 'Retracing your day…'});
  final double height;
  final String caption;

  @override
  State<MomentCatcher> createState() => _MomentCatcherState();
}

const _kinds = [
  SignalKind.photo,
  SignalKind.calendar,
  SignalKind.voice,
  SignalKind.location,
  SignalKind.message,
  SignalKind.screenshot,
  SignalKind.app,
];

class _Bubble {
  _Bubble(this.kind, this.x, this.y, this.speed, this.phase, this.r);
  final SignalKind kind;
  double x; // 0–1 across
  double y; // 0–1 down the play area
  final double speed; // fraction of height per second
  final double phase;
  final double r;
  double pop = -1; // ≥0 while popping (seconds)
}

class _Caught {
  _Caught(this.kind, this.from, this.slot);
  final SignalKind kind;
  final Offset from;
  final int slot;
  double t = 0; // 0–1 flight progress
}

class _MomentCatcherState extends State<MomentCatcher> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _rng = math.Random(7);
  final _bubbles = <_Bubble>[];
  final _caught = <_Caught>[];
  Duration _last = Duration.zero;
  double _time = 0;
  double _spawnIn = 0;
  Size _size = Size.zero;
  int _count = 0;

  @override
  void initState() {
    super.initState();
    for (var i = 0; i < 4; i++) {
      _bubbles.add(_newBubble(y: 0.35 + 0.17 * i));
    }
  }

  _Bubble _newBubble({double? y}) => _Bubble(
        _kinds[_rng.nextInt(_kinds.length)],
        0.12 + _rng.nextDouble() * 0.76,
        y ?? 1.1,
        0.07 + _rng.nextDouble() * 0.06,
        _rng.nextDouble() * math.pi * 2,
        19 + _rng.nextDouble() * 5,
      );

  void _tick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    _time += dt;
    for (final b in _bubbles) {
      if (b.pop >= 0) {
        b.pop += dt;
      } else {
        b.y -= b.speed * dt;
      }
    }
    _bubbles.removeWhere((b) => (b.pop < 0 && b.y < 0) || b.pop > 0.28);
    _spawnIn -= dt;
    if (_spawnIn <= 0 && _bubbles.where((b) => b.pop < 0).length < 6) {
      _bubbles.add(_newBubble());
      _spawnIn = 0.9 + _rng.nextDouble() * 0.8;
    }
    for (final c in _caught) {
      if (c.t < 1) c.t = math.min(1, c.t + dt * 2.6);
    }
    setState(() {});
  }

  Rect _play(Size s) => Rect.fromLTWH(0, 40, s.width, math.max(0, s.height - 40 - 44));

  Offset _pos(_Bubble b, Size s) {
    final p = _play(s);
    final wobble = math.sin(_time * 1.6 + b.phase) * 10;
    return Offset(p.left + b.x * p.width + wobble, p.top + b.y * p.height);
  }

  Offset _slot(int i, Size s) {
    final y = s.height - 22;
    const step = 14.0;
    final perRow = math.max(1, ((s.width - 48) / step).floor());
    return Offset(24 + (i % perRow) * step, y);
  }

  void _tap(Offset at) {
    if (_size.isEmpty) return;
    _Bubble? hit;
    var best = double.infinity;
    for (final b in _bubbles) {
      if (b.pop >= 0) continue;
      final d = (_pos(b, _size) - at).distance;
      if (d < b.r + 14 && d < best) {
        best = d;
        hit = b;
      }
    }
    if (hit == null) return;
    HapticFeedback.selectionClick();
    hit.pop = 0;
    _caught.add(_Caught(hit.kind, _pos(hit, _size), _count));
    _count++;
    if (_caught.length > 40) _caught.removeAt(0);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final still = MediaQuery.of(context).disableAnimations;
    if (still && _ticker.isActive) _ticker.stop();
    if (!still && !_ticker.isActive) _ticker.start();
    final dots = still ? '…' : '...'.substring(0, 1 + (_time * 2.5).floor() % 3);
    final caption = widget.caption.endsWith('…') ? widget.caption.substring(0, widget.caption.length - 1) : widget.caption;

    return SizedBox(
      height: widget.height,
      child: CustomPaint(
        painter: _Glow(turn: _time * 0.35, line: h.line, animate: !still),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Radii.card - 2),
            child: ColoredBox(
              color: h.surface,
              child: LayoutBuilder(builder: (context, box) {
                _size = Size(box.maxWidth.isFinite ? box.maxWidth : 0, box.maxHeight.isFinite ? box.maxHeight : 0);
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: still ? null : (d) => _tap(d.localPosition),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _Field(
                            bubbles: _bubbles,
                            caught: _caught,
                            pos: (b) => _pos(b, _size),
                            slot: (i) => _slot(i, _size),
                            line: h.line,
                            surface: h.surface,
                          ),
                        ),
                      ),
                      Positioned(
                        left: Space.x3,
                        right: Space.x3,
                        top: Space.x3 - 4,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text('$caption$dots', style: Txt.body(c: h.ink), maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                            Text(
                              _count == 0 ? 'Tap to catch' : '$_count ${_count == 1 ? 'moment' : 'moments'} caught',
                              style: Txt.micro(c: h.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bubbles, the pop burst, caught moments flying down, and the timeline line.
class _Field extends CustomPainter {
  _Field({required this.bubbles, required this.caught, required this.pos, required this.slot, required this.line, required this.surface});
  final List<_Bubble> bubbles;
  final List<_Caught> caught;
  final Offset Function(_Bubble) pos;
  final Offset Function(int) slot;
  final Color line;
  final Color surface;

  void _icon(Canvas canvas, IconData icon, Offset c, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(fontSize: size, fontFamily: icon.fontFamily, package: icon.fontPackage, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size s) {
    if (s.width < 40 || s.height < 60) return;
    // Timeline line at the bottom.
    final y = s.height - 22;
    canvas.drawLine(Offset(16, y), Offset(s.width - 16, y), Paint()
      ..color = line
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round);

    for (final b in bubbles) {
      final k = kindStyle(b.kind);
      final c = pos(b);
      if (b.pop >= 0) {
        final t = (b.pop / 0.28).clamp(0.0, 1.0);
        final ring = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 * (1 - t)
          ..color = k.color.withValues(alpha: 1 - t);
        canvas.drawCircle(c, b.r * (1 + t * 0.9), ring);
        for (var i = 0; i < 6; i++) {
          final a = i / 6 * math.pi * 2;
          canvas.drawCircle(c + Offset(math.cos(a), math.sin(a)) * b.r * (1 + t * 1.2), 2.4 * (1 - t), Paint()..color = k.color);
        }
        continue;
      }
      // Fade in at the bottom and out before reaching the caption.
      final a = math.min(((1.1 - b.y) / 0.2).clamp(0.0, 1.0), (b.y / 0.18).clamp(0.0, 1.0));
      if (a <= 0) continue;
      canvas.drawCircle(c, b.r, Paint()..color = k.color.withValues(alpha: 0.13 * a));
      canvas.drawCircle(
        c,
        b.r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = k.color.withValues(alpha: 0.45 * a),
      );
      // Small highlight for a bubble feel.
      canvas.drawCircle(c + Offset(-b.r * 0.38, -b.r * 0.42), b.r * 0.16, Paint()..color = Colors.white.withValues(alpha: 0.55 * a));
      _icon(canvas, k.icon, c, b.r * 0.95, k.color.withValues(alpha: a));
    }

    for (final m in caught) {
      final k = kindStyle(m.kind);
      final to = slot(m.slot);
      final t = Curves.easeInOutCubic.transform(m.t);
      final mid = Offset((m.from.dx + to.dx) / 2, math.min(m.from.dy, to.dy) - 30);
      // Quadratic arc from where it was caught down to its slot.
      final p = Offset(
        (1 - t) * (1 - t) * m.from.dx + 2 * (1 - t) * t * mid.dx + t * t * to.dx,
        (1 - t) * (1 - t) * m.from.dy + 2 * (1 - t) * t * mid.dy + t * t * to.dy,
      );
      final r = 10 - 5 * t;
      canvas.drawCircle(p, r + 1.5, Paint()..color = surface);
      canvas.drawCircle(p, r, Paint()..color = k.color);
    }
  }

  @override
  bool shouldRepaint(_Field o) => true;
}

/// A slowly turning brand-coloured border while the answer is on its way.
class _Glow extends CustomPainter {
  _Glow({required this.turn, required this.line, required this.animate});
  final double turn;
  final Color line;
  final bool animate;

  @override
  void paint(Canvas canvas, Size s) {
    if (s.isEmpty) return;
    final rr = RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(Radii.card)).deflate(1);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    if (!animate) {
      canvas.drawRRect(rr, p..color = line);
      return;
    }
    p.shader = SweepGradient(
      colors: const [Brand.indigo, Brand.orange, Brand.yellow, Brand.indigo],
      transform: GradientRotation(turn * math.pi * 2),
    ).createShader(Offset.zero & s);
    canvas.drawRRect(rr, p);
  }

  @override
  bool shouldRepaint(_Glow o) => o.turn != turn || o.animate != animate || o.line != line;
}
