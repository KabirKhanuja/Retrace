import 'package:flutter/material.dart';

import '../../model/reconstruction.dart';
import '../../theme/tokens.dart';

/// Centers content on wide screens and applies the page gutter.
class Measure extends StatelessWidget {
  const Measure({super.key, required this.child, this.max = Space.measure});
  final Widget child;
  final double max;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: max + Space.gutter(w) * 2),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: Space.gutter(w)),
          child: child,
        ),
      ),
    );
  }
}

/// Mono, letter-spaced section label: "SOURCES", "WHY".
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing, this.color});
  final String text;
  final String? trailing;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    return Semantics(
      header: true,
      child: Row(
        children: [
          Text(text.toUpperCase(), style: Fonts.label().copyWith(color: color ?? l.muted)),
          const Spacer(),
          if (trailing != null) Text(trailing!, style: Fonts.mono(12).copyWith(color: l.muted)),
        ],
      ),
    );
  }
}

/// The glyph that encodes how an entry is known. Shape carries the meaning,
/// so it survives colour-blindness and greyscale printing.
class BasisMarker extends StatelessWidget {
  const BasisMarker({super.key, required this.basis, this.contested = false, this.size = 12});
  final EntryBasis? basis; // null = conflict
  final bool contested;
  final double size;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    return CustomPaint(
      size: Size.square(size + 6),
      painter: _MarkerPainter(basis: basis, contested: contested, l: l, size: size),
    );
  }
}

class _MarkerPainter extends CustomPainter {
  _MarkerPainter({required this.basis, required this.contested, required this.l, required this.size});
  final EntryBasis? basis;
  final bool contested;
  final Ledger l;
  final double size;

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final r = size / 2;
    // Knock out the rail behind the marker.
    canvas.drawCircle(c, r + 2, Paint()..color = l.paper);
    switch (basis) {
      case EntryBasis.evidence:
        canvas.drawCircle(c, r - 1, Paint()..color = l.ink);
      case EntryBasis.scheduled:
        final rect = Rect.fromCenter(center: c, width: size - 2, height: size - 2);
        canvas.drawRect(rect, Paint()..color = l.paper);
        canvas.drawRect(
            rect,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6
              ..color = l.ink);
      case EntryBasis.inferred:
        final p = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = l.ochre;
        const n = 8;
        for (var i = 0; i < n; i++) {
          final a = i * 2 * 3.14159 / n;
          canvas.drawArc(Rect.fromCircle(center: c, radius: r - 1), a, 3.14159 / n, false, p);
        }
      case null:
        final path = Path()
          ..moveTo(c.dx, c.dy - r)
          ..lineTo(c.dx + r, c.dy)
          ..lineTo(c.dx, c.dy + r)
          ..lineTo(c.dx - r, c.dy)
          ..close();
        canvas.drawPath(path, Paint()..color = l.conflict);
    }
    if (contested && basis != null) {
      canvas.drawCircle(
          c,
          r + 2,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = l.conflict);
    }
  }

  @override
  bool shouldRepaint(_MarkerPainter o) => o.basis != basis || o.contested != contested || o.l != l;
}

/// Thin confidence meter with its number. 0–1.
class ConfidenceMeter extends StatelessWidget {
  const ConfidenceMeter(this.value, {super.key, this.color, this.width = 48});
  final double value;
  final Color? color;
  final double width;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    final pct = (value * 100).round();
    return Semantics(
      label: 'Confidence $pct percent',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: width,
            height: 3,
            child: Stack(children: [
              Container(color: l.line),
              FractionallySizedBox(widthFactor: value.clamp(0, 1), child: Container(color: color ?? l.ink)),
            ]),
          ),
          const SizedBox(width: Space.x2),
          Text('$pct%', style: Fonts.mono(11, weight: FontWeight.w500).copyWith(color: color ?? l.ink)),
        ],
      ),
    );
  }
}

/// Inline notice with a coloured rule. Used for errors and import status.
class Notice extends StatelessWidget {
  const Notice({super.key, required this.message, this.tone, this.onDismiss, this.action});
  final String message;
  final Color? tone;
  final VoidCallback? onDismiss;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(Space.x3, Space.x2, Space.x1, Space.x2),
        decoration: BoxDecoration(
          color: l.paper2,
          border: Border(left: BorderSide(color: tone ?? l.conflict, width: 2)),
        ),
        child: Row(
          children: [
            Expanded(child: Text(message, style: Fonts.sans(14).copyWith(color: l.ink))),
            ?action,
            if (onDismiss != null)
              IconButton(
                tooltip: 'Dismiss',
                onPressed: onDismiss,
                icon: Icon(Icons.close_rounded, size: 18, color: l.muted),
              ),
          ],
        ),
      ),
    );
  }
}
