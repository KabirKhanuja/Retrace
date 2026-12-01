
import 'package:flutter/material.dart';

/// 8 px rhythm. Use these, never raw numbers, for padding and gaps.
abstract final class Space {
  static const double x1 = 4;
  static const double x2 = 8;
  static const double x3 = 16;
  static const double x4 = 24;
  static const double x5 = 32;
  static const double x6 = 48;
  static const double x7 = 64;

  /// Reading measure for body copy (~60–70 characters at 15 px).
  static const double measure = 640;

  static double gutter(double width) => width >= 600 ? x5 : x3;
}

/// Ledger palette: one paper surface, one secondary surface, one ink, and
/// two accents with a fixed meaning: cobalt = action/evidence focus,
/// ochre = inference. Red is reserved for conflicts.
@immutable
class Ledger extends ThemeExtension<Ledger> {
  const Ledger({
    required this.paper,
    required this.paper2,
    required this.ink,
    required this.muted,
    required this.line,
    required this.cobalt,
    required this.ochre,
    required this.conflict,
  });

  final Color paper;
  final Color paper2;
  final Color ink;
  final Color muted;
  final Color line;
  final Color cobalt;
  final Color ochre;
  final Color conflict;

  static const light = Ledger(
    paper: Color(0xFFF7F5F0),
    paper2: Color(0xFFEDEAE2),
    ink: Color(0xFF161614),
    muted: Color(0xFF5C5952),
    line: Color(0xFFD6D2C7),
    cobalt: Color(0xFF2443C4),
    ochre: Color(0xFF9A4F12),
    conflict: Color(0xFFB3261E),
  );

  static const dark = Ledger(
    paper: Color(0xFF121210),
    paper2: Color(0xFF1D1C19),
    ink: Color(0xFFEDEAE3),
    muted: Color(0xFFA6A297),
    line: Color(0xFF34322D),
    cobalt: Color(0xFF9DB0FF),
    ochre: Color(0xFFE6A066),
    conflict: Color(0xFFF2877A),
  );

  static Ledger of(BuildContext c) => Theme.of(c).extension<Ledger>()!;

  @override
  Ledger copyWith({
    Color? paper,
    Color? paper2,
    Color? ink,
    Color? muted,
    Color? line,
    Color? cobalt,
    Color? ochre,
    Color? conflict,
  }) =>
      Ledger(
        paper: paper ?? this.paper,
        paper2: paper2 ?? this.paper2,
        ink: ink ?? this.ink,
        muted: muted ?? this.muted,
        line: line ?? this.line,
        cobalt: cobalt ?? this.cobalt,
        ochre: ochre ?? this.ochre,
        conflict: conflict ?? this.conflict,
      );

  @override
  Ledger lerp(Ledger? o, double t) => o == null
      ? this
      : Ledger(
          paper: Color.lerp(paper, o.paper, t)!,
          paper2: Color.lerp(paper2, o.paper2, t)!,
          ink: Color.lerp(ink, o.ink, t)!,
          muted: Color.lerp(muted, o.muted, t)!,
          line: Color.lerp(line, o.line, t)!,
          cobalt: Color.lerp(cobalt, o.cobalt, t)!,
          ochre: Color.lerp(ochre, o.ochre, t)!,
          conflict: Color.lerp(conflict, o.conflict, t)!,
        );
}

/// Type: Newsreader (editorial serif) for what the person reads as a story,
/// IBM Plex Sans for interface text, Plex Mono for timestamps and provenance.
abstract final class Fonts {
  static TextStyle serif(double size, {double weight = 460, double height = 1.2, bool italic = false}) =>
      TextStyle(
        fontFamily: 'Newsreader',
        fontSize: size,
        height: height,
        fontWeight: FontWeight.normal,
        fontStyle: italic ? FontStyle.italic : FontStyle.normal,
        letterSpacing: size >= 28 ? -0.4 : 0,
        fontVariations: [FontVariation('wght', weight), FontVariation('opsz', size.clamp(6, 72))],
      );

  static TextStyle sans(double size, {double weight = 400, double height = 1.45}) => TextStyle(
        fontFamily: 'Plex',
        fontSize: size,
        height: height,
        fontWeight: FontWeight.normal,
        fontVariations: [FontVariation('wght', weight)],
      );

  static TextStyle mono(double size, {FontWeight weight = FontWeight.w400, double spacing = 0}) => TextStyle(
        fontFamily: 'PlexMono',
        fontSize: size,
        height: 1.35,
        fontWeight: weight,
        letterSpacing: spacing,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// Small caps-style label: "SOURCES", "SUMMARY".
  static TextStyle label() => mono(11, weight: FontWeight.w500, spacing: 0.9);
}
