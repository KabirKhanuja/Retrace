import 'package:flutter/material.dart';

import 'tokens.dart';

ThemeData buildTheme(Brightness b) {
  final h = b == Brightness.light ? Hue.light : Hue.dark;
  final scheme = ColorScheme(
    brightness: b,
    primary: Brand.indigo,
    onPrimary: Colors.white,
    secondary: Brand.orange,
    onSecondary: Colors.white,
    tertiary: Brand.yellow,
    onTertiary: Brand.navy,
    error: h.conflictInk,
    onError: Colors.white,
    surface: h.surface,
    onSurface: h.ink,
    onSurfaceVariant: h.muted,
    surfaceContainerLowest: h.bg,
    surfaceContainerLow: h.surface,
    surfaceContainer: h.surface,
    surfaceContainerHigh: h.surface2,
    surfaceContainerHighest: h.surface2,
    outline: h.line,
    outlineVariant: h.line,
    inverseSurface: h.ink,
    onInverseSurface: h.bg,
  );

  const pill = StadiumBorder();

  return ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: scheme,
    scaffoldBackgroundColor: h.bg,
    canvasColor: h.bg,
    fontFamily: 'Jakarta',
    extensions: [h],
    splashFactory: InkSparkle.splashFactory,
    textTheme: TextTheme(
      displaySmall: Txt.display(c: h.ink),
      headlineMedium: Txt.title(c: h.ink),
      headlineSmall: Txt.headline(c: h.ink),
      titleLarge: Txt.headline(c: h.ink),
      titleMedium: Txt.body(c: h.ink),
      bodyLarge: Txt.bodyRegular(c: h.ink),
      bodyMedium: Txt.bodyRegular(c: h.ink),
      bodySmall: Txt.caption(c: h.muted),
      labelLarge: Txt.body(),
      labelMedium: Txt.caption(c: h.muted),
      labelSmall: Txt.micro(c: h.muted),
    ),
    dividerTheme: DividerThemeData(color: h.line, thickness: 0.8, space: 0.8),
    appBarTheme: AppBarTheme(
      backgroundColor: h.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: h.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(52, 52),
        padding: const EdgeInsets.symmetric(horizontal: Space.x4),
        shape: pill,
        textStyle: Txt.body(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(52, 52),
        foregroundColor: h.ink,
        side: BorderSide(color: h.line),
        shape: pill,
        textStyle: Txt.body(),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 44),
        foregroundColor: h.evidence,
        textStyle: Txt.body(),
        shape: pill,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: h.surface,
      hintStyle: Txt.bodyRegular(c: h.muted),
      contentPadding: const EdgeInsets.fromLTRB(Space.page, 18, Space.x2, 18),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.row), borderSide: BorderSide(color: h.line)),
      enabledBorder:
          OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.row), borderSide: BorderSide(color: h.line)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.row), borderSide: const BorderSide(color: Brand.indigo, width: 1.6)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: h.bg,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: h.line,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.card))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: h.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: h.ink,
      contentTextStyle: Txt.caption(c: h.bg),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.tile)),
      insetPadding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, 104),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: Brand.indigo, linearTrackColor: h.surface2),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    }),
  );
}
