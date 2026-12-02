import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:mesh_gradient/mesh_gradient.dart';
import 'package:siri_wave/siri_wave.dart';

import '../../theme/tokens.dart';

enum BlobMode { idle, listening, thinking }

/// The assistant orb. A crisp, slowly morphing shape filled with a fluid mesh
/// gradient (GPU shader) in the brand colours, with a glossy highlight. While
/// listening, a Siri-style waveform reacts to the microphone level.
class AgentBlob extends StatefulWidget {
  const AgentBlob({
    super.key,
    required this.mode,
    this.level = 0,
    this.size = 220,
    this.onTap,
  });
  final BlobMode mode;
  final double level;
  final double size;
  final VoidCallback? onTap;

  @override
  State<AgentBlob> createState() => _AgentBlobState();
}

class _AgentBlobState extends State<AgentBlob>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _t = ValueNotifier<double>(0);
  double _energy = 0.15;
  Duration _last = Duration.zero;
  late final _wave = IOS9SiriWaveformController(
    amplitude: 0.2,
    speed: 0.12,
    color1: Brand.orange,
    color2: Brand.yellow,
    color3: Brand.indigo,
  );

  static Future<ui.FragmentProgram?>? _loading;
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    _ticker.start();
    _loading ??= ui.FragmentProgram.fromAsset(
      'shaders/orb.frag',
    ).then<ui.FragmentProgram?>((p) => p).catchError((_) => null);
    _loading!.then((p) {
      if (p != null && mounted) setState(() => _shader = p.fragmentShader());
    });
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    final target = switch (widget.mode) {
      BlobMode.idle => 0.15,
      BlobMode.listening => 0.35 + widget.level.clamp(0, 1) * 0.5,
      BlobMode.thinking => 0.6,
    };
    _energy += (target - _energy) * math.min(1, dt * 5);
    _t.value += dt * (0.5 + _energy * 1.5);
    _wave.amplitude = widget.mode == BlobMode.listening
        ? 0.15 + widget.level.clamp(0, 1) * 0.85
        : 0.0;
  }

  @override
  void dispose() {
    _shader?.dispose();
    _ticker.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    if (still && _ticker.isActive) _ticker.stop();
    if (!still && !_ticker.isActive) _ticker.start();

    final colors = [
      Brand.indigo,
      Brand.orange,
      Brand.yellow,
      const Color(0xFF8A84F0),
    ];
    final Widget fill = still
        ? const DecoratedBox(
            decoration: BoxDecoration(
              gradient: SweepGradient(
                colors: [
                  Brand.indigo,
                  Color(0xFF8A84F0),
                  Brand.yellow,
                  Brand.orange,
                  Brand.indigo,
                ],
              ),
            ),
          )
        : AnimatedMeshGradient(
            colors: colors,
            options: AnimatedMeshGradientOptions(
              speed: widget.mode == BlobMode.thinking
                  ? 6
                  : (widget.mode == BlobMode.listening ? 4 : 2),
              frequency: 4,
              amplitude: 24,
            ),
          );

    return Semantics(
      button: true,
      label: switch (widget.mode) {
        BlobMode.idle => 'Talk to Retrace',
        BlobMode.listening => 'Listening. Tap to stop',
        BlobMode.thinking => 'Retracing',
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: SizedBox.square(
          dimension: widget.size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (_shader != null && !still)
                CustomPaint(
                  size: Size.square(widget.size),
                  painter: _OrbPainter(
                    shader: _shader!,
                    time: _t,
                    energy: () => _energy,
                    dark: Theme.of(context).brightness == Brightness.dark,
                  ),
                )
              else
                ClipPath(
                  clipper: _BlobClipper(_t),
                  child: SizedBox.square(
                    dimension: widget.size,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        fill,
                        // Glossy highlight for depth.
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: Alignment(-0.45, -0.55),
                              radius: 0.8,
                              colors: [Color(0x40FFFFFF), Color(0x00FFFFFF)],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (widget.mode == BlobMode.listening && !still)
                IgnorePointer(
                  child: SiriWaveform.ios9(
                    controller: _wave,
                    options: IOS9SiriWaveformOptions(
                      height: widget.size * 0.5,
                      width: widget.size,
                      showSupportBar: false,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Smooth closed shape: 7 control points on a circle, each radius slowly
/// modulated, joined with Catmull-Rom curves so the edge stays crisp.
class _BlobClipper extends CustomClipper<Path> {
  _BlobClipper(this.t) : super(reclip: t);
  final ValueNotifier<double> t;

  @override
  Path getClip(Size s) {
    final time = t.value;
    final c = s.center(Offset.zero);
    final base = s.width * 0.40;
    const n = 7;
    final pts = <Offset>[
      for (var i = 0; i < n; i++)
        () {
          final a = i / n * 2 * math.pi;
          final r =
              base *
              (1 +
                  0.07 * math.sin(time * 1.1 + i * 1.7) +
                  0.05 * math.sin(time * 0.7 + i * 2.9) +
                  0.03 * math.cos(time * 1.9 + i));
          return c + Offset(math.cos(a), math.sin(a)) * r;
        }(),
    ];
    final path = Path()..moveTo(pts[0].dx, pts[0].dy);
    for (var i = 0; i < n; i++) {
      final p0 = pts[(i - 1 + n) % n],
          p1 = pts[i],
          p2 = pts[(i + 1) % n],
          p3 = pts[(i + 2) % n];
      final c1 = p1 + (p2 - p0) / 6, c2 = p2 - (p3 - p1) / 6;
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    return path..close();
  }

  @override
  bool shouldReclip(_BlobClipper o) => false;
}

/// Draws the raymarched liquid-glass orb (shaders/orb.frag).
class _OrbPainter extends CustomPainter {
  _OrbPainter({
    required this.shader,
    required this.time,
    required this.energy,
    required this.dark,
  }) : super(repaint: time);
  final ui.FragmentShader shader;
  final ValueNotifier<double> time;
  final double Function() energy;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, time.value)
      ..setFloat(3, energy())
      ..setFloat(4, dark ? 1 : 0);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_OrbPainter o) => o.dark != dark || o.shader != shader;
}
