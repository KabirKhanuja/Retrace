import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../model/reconstruction.dart';
import '../../model/signal.dart';
import '../../theme/tokens.dart';

/// Kind → colour + icon. Used for source tiles, sheet headers and thumbnails.
({Color color, IconData icon}) kindStyle(SignalKind k) => switch (k) {
      SignalKind.photo => (color: Brand.indigo, icon: Icons.photo_outlined),
      SignalKind.screenshot => (color: const Color(0xFF6A63D8), icon: Icons.screenshot_outlined),
      SignalKind.voice => (color: Brand.orange, icon: Icons.mic_none_rounded),
      SignalKind.calendar => (color: const Color(0xFFE0A21F), icon: Icons.event_outlined),
      SignalKind.location => (color: const Color(0xFF2E7DD1), icon: Icons.place_outlined),
      SignalKind.message => (color: const Color(0xFF1F9E7A), icon: Icons.chat_bubble_outline_rounded),
      SignalKind.document => (color: const Color(0xFF8A57C7), icon: Icons.description_outlined),
      SignalKind.app => (color: const Color(0xFFE0457B), icon: Icons.phone_android_rounded),
    };

class KindTile extends StatelessWidget {
  const KindTile(this.kind, {super.key, this.size = 44});
  final SignalKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final k = kindStyle(kind);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: k.color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(k.icon, color: k.color, size: size * 0.5),
    );
  }
}

class CircleBtn extends StatelessWidget {
  const CircleBtn({super.key, required this.icon, required this.onTap, required this.tooltip, this.size = 44});
  final IconData icon;
  final VoidCallback? onTap;
  final String tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: h.surface,
        shape: CircleBorder(side: BorderSide(color: h.line)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(dimension: size, child: Icon(icon, size: 20, color: h.ink)),
        ),
      ),
    );
  }
}

/// iOS-style segmented control with counts.
class Segmented<T> extends StatelessWidget {
  const Segmented({super.key, required this.items, required this.value, required this.onChanged});
  final List<({T value, String label, int? count, Color? tone})> items;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: h.surface2, borderRadius: BorderRadius.circular(18)),
      child: Row(
        children: [
          for (final it in items)
            Expanded(
              child: Semantics(
                button: true,
                selected: it.value == value,
                label: it.count == null ? it.label : '${it.label}, ${it.count}',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(it.value),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: it.value == value ? h.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: it.value == value
                          ? [BoxShadow(color: Brand.navy.withValues(alpha: 0.08), blurRadius: 8, offset: const Offset(0, 2))]
                          : null,
                    ),
                    child: Column(
                      children: [
                        if (it.count != null) Text('${it.count}', style: Txt.s(17, w: 740, c: it.tone ?? h.ink)),
                        Text(it.label,
                            style: it.count == null
                                ? Txt.caption(c: it.value == value ? h.ink : h.muted)
                                : Txt.micro(c: it.value == value ? h.ink : h.muted)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Rail marker. Shape encodes basis, so meaning survives without colour.
class Marker extends StatelessWidget {
  const Marker({super.key, required this.basis, this.contested = false});
  final EntryBasis? basis; // null = conflict
  final bool contested;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return CustomPaint(size: const Size.square(18), painter: _MarkerPainter(basis, contested, h));
  }
}

class _MarkerPainter extends CustomPainter {
  _MarkerPainter(this.basis, this.contested, this.h);
  final EntryBasis? basis;
  final bool contested;
  final Hue h;

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    canvas.drawCircle(c, 9, Paint()..color = h.bg);
    switch (basis) {
      case EntryBasis.evidence:
        canvas.drawCircle(c, 5.5, Paint()..color = h.evidence);
      case EntryBasis.scheduled:
        final r = RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: 11, height: 11), const Radius.circular(3));
        canvas.drawRRect(
            r,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = h.ink);
      case EntryBasis.inferred:
        canvas.drawCircle(
            c,
            5,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.4
              ..color = Brand.yellow);
      case null:
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(math.pi / 4);
        canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 10, height: 10), const Radius.circular(2)),
            Paint()..color = Brand.orange);
        canvas.restore();
    }
    if (contested && basis != null) {
      canvas.drawCircle(
          c,
          8.5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = Brand.orange);
    }
  }

  @override
  bool shouldRepaint(_MarkerPainter o) => o.basis != basis || o.contested != contested || o.h != h;
}

/// Photo thumbnail from the device, or a kind-coloured tile when the file
/// isn't available (sample data, web).
class PhotoThumb extends StatelessWidget {
  const PhotoThumb(this.signal, {super.key, this.size = 48, this.radius = 12, this.border});
  final Signal signal;
  final double size;
  final double radius;
  final Color? border;

  @override
  Widget build(BuildContext context) {
    final path = signal.mediaPath;
    final k = kindStyle(signal.kind);
    Widget child;
    if (path != null && !kIsWeb && File(path).existsSync()) {
      child = Image.file(File(path), fit: BoxFit.cover, cacheWidth: (size * 3).round(), semanticLabel: signal.title);
    } else {
      final seed = signal.id.codeUnits.fold<int>(0, (a, b) => a + b);
      final tones = [
        [const Color(0xFF8E7A68), const Color(0xFF3B3129)],
        [const Color(0xFFB59272), const Color(0xFF5A4231)],
        [const Color(0xFF6E7FA3), const Color(0xFF2B3350)],
      ][seed % 3];
      child = DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: tones),
        ),
        child: Icon(k.icon, color: Colors.white.withValues(alpha: 0.7), size: size * 0.38),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: border == null ? null : Border.all(color: border!, width: 2),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// Inset grouped container (iOS Settings style).
class Group extends StatelessWidget {
  const Group({super.key, required this.children, this.padding = EdgeInsets.zero});
  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: h.surface,
        borderRadius: BorderRadius.circular(Radii.row),
        border: Border.all(color: h.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(indent: Space.x3, endIndent: Space.x3, color: h.line),
            children[i],
          ],
        ],
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return Semantics(
      header: true,
      child: Row(
        children: [
          Expanded(child: Text(text, style: Txt.headline(c: h.ink))),
          ?trailing,
        ],
      ),
    );
  }
}

/// Counts up from 0 on first build. Linear-out, no overshoot.
class CountUp extends StatelessWidget {
  const CountUp(this.value, {super.key, required this.style});
  final int value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return Text('$value', style: style);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (_, v, _) => Text('${v.round()}', style: style),
    );
  }
}

String hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String durationLabel(Duration d) {
  final m = d.inMinutes;
  if (m < 60) return '$m min';
  final rest = m % 60;
  return rest == 0 ? '${m ~/ 60} h' : '${m ~/ 60} h $rest min';
}
