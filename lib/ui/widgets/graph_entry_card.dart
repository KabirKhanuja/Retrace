import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../model/reconstruction.dart';
import '../../theme/tokens.dart';

/// A card on the timeline that opens the experience graph, with a small
/// drawn network so it reads as a graph at a glance.
class GraphEntryCard extends StatelessWidget {
  const GraphEntryCard({super.key, required this.r, required this.onTap});
  final Reconstruction r;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final moments = r.clusters.length;
    final signals = r.signals.length;
    return Semantics(
      button: true,
      label: 'Explore your experience graph',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.card),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.card),
              gradient: const LinearGradient(
                colors: [Brand.navy, Color(0xFF2A2390)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            padding: const EdgeInsets.fromLTRB(Space.x2, Space.x2, Space.x3, Space.x2),
            child: Row(children: [
              const SizedBox(width: 96, height: 84, child: CustomPaint(painter: _MiniGraph())),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Explore your experience graph', style: Txt.body(c: Colors.white)),
                  const SizedBox(height: 4),
                  Text(
                    '$moments moment${moments == 1 ? '' : 's'}, $signals signal${signals == 1 ? '' : 's'}, and how they connect',
                    style: Txt.caption(c: const Color(0xFFC9C6EE)),
                  ),
                ]),
              ),
              const SizedBox(width: Space.x2),
              Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(color: Brand.orange, shape: BoxShape.circle),
                child: const Icon(Icons.arrow_forward_rounded, size: 20, color: Colors.white),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A fixed little network: three moments and their evidence around them.
class _MiniGraph extends CustomPainter {
  const _MiniGraph();

  static const _moments = [Offset(0.22, 0.3), Offset(0.62, 0.55), Offset(0.3, 0.82)];
  static const _tones = [Color(0xFFFFB547), Brand.orange, Color(0xFF7C6CF0), Color(0xFF1F9E7A), Color(0xFF2F80ED), Color(0xFFE0457B)];

  @override
  void paint(Canvas canvas, Size size) {
    Offset at(Offset f) => Offset(f.dx * size.width, f.dy * size.height);
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.28)
      ..strokeWidth = 1.4;
    final rnd = math.Random(7);
    final leaves = <(Offset, Offset, Color)>[];
    for (var i = 0; i < _moments.length; i++) {
      final m = at(_moments[i]);
      for (var k = 0; k < 3; k++) {
        final a = rnd.nextDouble() * math.pi * 2;
        final d = 14 + rnd.nextDouble() * 8;
        leaves.add((m, m + Offset(math.cos(a) * d, math.sin(a) * d), _tones[(i * 3 + k) % _tones.length]));
      }
    }
    for (var i = 0; i < _moments.length - 1; i++) {
      canvas.drawLine(at(_moments[i]), at(_moments[i + 1]), line);
    }
    for (final (m, p, _) in leaves) {
      canvas.drawLine(m, p, line);
    }
    for (final (_, p, c) in leaves) {
      canvas.drawCircle(p, 3.6, Paint()..color = c);
    }
    for (var i = 0; i < _moments.length; i++) {
      final c = at(_moments[i]);
      final tone = i == 1 ? Brand.orange : Brand.yellow;
      canvas.drawCircle(c, 13, Paint()..color = tone.withValues(alpha: 0.25));
      canvas.drawCircle(c, 8, Paint()..color = tone);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
