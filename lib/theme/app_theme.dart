import 'package:flutter/material.dart';

import 'tokens.dart';

ThemeData buildTheme(Brightness b) {
  final l = b == Brightness.light ? Ledger.light : Ledger.dark;
  final onAccent = b == Brightness.light ? Colors.white : const Color(0xFF0B0F24);

  final scheme = ColorScheme(
    brightness: b,
    primary: l.cobalt,
    onPrimary: onAccent,
    secondary: l.ochre,
    onSecondary: onAccent,
    error: l.conflict,
    onError: onAccent,
    surface: l.paper,
    onSurface: l.ink,
    onSurfaceVariant: l.muted,
    surfaceContainerLowest: l.paper,
    surfaceContainerLow: l.paper2,
    surfaceContainer: l.paper2,
    surfaceContainerHigh: l.paper2,
    surfaceContainerHighest: l.paper2,
    outline: l.line,
    outlineVariant: l.line,
    inverseSurface: l.ink,
    onInverseSurface: l.paper,
  );

  final text = TextTheme(
    displaySmall: Fonts.serif(40, weight: 480, height: 1.08).copyWith(color: l.ink),
    headlineMedium: Fonts.serif(28, weight: 500, height: 1.15).copyWith(color: l.ink),
    headlineSmall: Fonts.serif(22, weight: 520, height: 1.2).copyWith(color: l.ink),
    titleLarge: Fonts.serif(22, weight: 520).copyWith(color: l.ink),
    titleMedium: Fonts.sans(16, weight: 560).copyWith(color: l.ink),
    titleSmall: Fonts.sans(14, weight: 560).copyWith(color: l.ink),
    bodyLarge: Fonts.sans(16).copyWith(color: l.ink),
    bodyMedium: Fonts.sans(15).copyWith(color: l.ink),
    bodySmall: Fonts.sans(13).copyWith(color: l.muted),
    labelLarge: Fonts.sans(15, weight: 560),
    labelMedium: Fonts.label().copyWith(color: l.muted),
    labelSmall: Fonts.mono(11).copyWith(color: l.muted),
  );

  final radius = BorderRadius.circular(12);

  return ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: scheme,
    scaffoldBackgroundColor: l.paper,
    canvasColor: l.paper,
    textTheme: text,
    extensions: [l],
    splashFactory: InkSparkle.splashFactory,
    dividerTheme: DividerThemeData(color: l.line, thickness: 0.6, space: 0.6),
    appBarTheme: AppBarTheme(
      backgroundColor: l.paper,
      surfaceTintColor: Colors.transparent,
      foregroundColor: l.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: Space.x4),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: Fonts.sans(15, weight: 560),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: Space.x4),
        foregroundColor: l.ink,
        side: BorderSide(color: l.line),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: Fonts.sans(15, weight: 560),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 44),
        foregroundColor: l.cobalt,
        textStyle: Fonts.sans(15, weight: 560),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: l.paper2,
      hintStyle: Fonts.sans(17).copyWith(color: l.muted),
      contentPadding: const EdgeInsets.fromLTRB(Space.x3, Space.x3, Space.x2, Space.x3),
      border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: l.cobalt, width: 1.5)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: l.paper,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: l.line,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: l.ink,
      contentTextStyle: Fonts.sans(14).copyWith(color: l.paper),
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: l.cobalt, linearTrackColor: l.line),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    }),
  );
}
