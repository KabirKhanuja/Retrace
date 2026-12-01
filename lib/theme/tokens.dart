import 'package:flutter/material.dart';

/// 8 px rhythm.
abstract final class Space {
  static const double x1 = 4;
  static const double x2 = 8;
  static const double x3 = 16;
  static const double x4 = 24;
  static const double x5 = 32;
  static const double x6 = 48;
  static const double x7 = 64;
  static const double page = 20;

  /// Bottom padding so content clears the floating tab bar.
  static const double tabClearance = 112;
}

abstract final class Radii {
  static const double card = 28;
  static const double tile = 16;
  static const double row = 20;
}

/// Brand palette (colorhunt 16115e-3730aa-ff653f-ffc85c), with fixed meanings:
/// indigo = evidence and actions, yellow = inference, orange = conflict,
/// navy = ink and the night surface.
abstract final class Brand {
  static const navy = Color(0xFF16115E);
  static const indigo = Color(0xFF3730AA);
  static const orange = Color(0xFFFF653F);
  static const yellow = Color(0xFFFFC85C);
}

@immutable
class Hue extends ThemeExtension<Hue> {
  const Hue({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.ink,
    required this.muted,
    required this.line,
    required this.evidence,
    required this.inferredInk,
    required this.conflictInk,
    required this.tabBar,
  });

  final Color bg;
  final Color surface;
  final Color surface2;
  final Color ink;
  final Color muted;
  final Color line;

  /// Evidence colour for marks and text (indigo, lifted in dark mode).
  final Color evidence;

  /// Readable text colours for inference and conflict on [surface].
  final Color inferredInk;
  final Color conflictInk;
  final Color tabBar;

  static const light = Hue(
    bg: Color(0xFFF5F4FA),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFECEBF5),
    ink: Brand.navy,
    muted: Color(0xFF6B6790),
    line: Color(0xFFE3E1EE),
    evidence: Brand.indigo,
    inferredInk: Color(0xFF9A6200),
    conflictInk: Color(0xFFD9481F),
    tabBar: Color(0xFFFFFFFF),
  );

  static const dark = Hue(
    bg: Color(0xFF0C0A26),
    surface: Color(0xFF17143D),
    surface2: Color(0xFF221E52),
    ink: Color(0xFFF2F1FA),
    muted: Color(0xFFA6A3C8),
    line: Color(0xFF2B275C),
    evidence: Color(0xFF9590F5),
    inferredInk: Brand.yellow,
    conflictInk: Color(0xFFFF8A6B),
    tabBar: Color(0xFF221E52),
  );

  static Hue of(BuildContext c) => Theme.of(c).extension<Hue>()!;

  @override
  Hue copyWith() => this;

  @override
  Hue lerp(Hue? o, double t) => o == null
      ? this
      : Hue(
          bg: Color.lerp(bg, o.bg, t)!,
          surface: Color.lerp(surface, o.surface, t)!,
          surface2: Color.lerp(surface2, o.surface2, t)!,
          ink: Color.lerp(ink, o.ink, t)!,
          muted: Color.lerp(muted, o.muted, t)!,
          line: Color.lerp(line, o.line, t)!,
          evidence: Color.lerp(evidence, o.evidence, t)!,
          inferredInk: Color.lerp(inferredInk, o.inferredInk, t)!,
          conflictInk: Color.lerp(conflictInk, o.conflictInk, t)!,
          tabBar: Color.lerp(tabBar, o.tabBar, t)!,
        );
}

/// One family, Plus Jakarta Sans (variable). Hierarchy comes from size and
/// weight, not from mixing typefaces. Numbers are tabular everywhere.
abstract final class Txt {
  static TextStyle s(double size, {double w = 500, double h = 1.35, double ls = 0, Color? c}) => TextStyle(
        fontFamily: 'Jakarta',
        fontSize: size,
        height: h,
        letterSpacing: ls,
        color: c,
        fontWeight: FontWeight.normal,
        fontVariations: [FontVariation('wght', w)],
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle display({Color? c}) => s(34, w: 760, h: 1.08, ls: -1.0, c: c);
  static TextStyle title({Color? c}) => s(24, w: 740, h: 1.12, ls: -0.6, c: c);
  static TextStyle headline({Color? c}) => s(19, w: 700, h: 1.2, ls: -0.3, c: c);
  static TextStyle body({Color? c}) => s(15, w: 560, h: 1.4, c: c);
  static TextStyle bodyRegular({Color? c}) => s(15, w: 460, h: 1.45, c: c);
  static TextStyle caption({Color? c}) => s(13, w: 540, h: 1.35, c: c);
  static TextStyle micro({Color? c}) => s(11.5, w: 640, h: 1.2, ls: 0.2, c: c);
}
