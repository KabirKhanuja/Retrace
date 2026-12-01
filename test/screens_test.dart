// Renders real screens to PNG for visual review:
//   flutter test test/screens_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/data/app_state.dart';
import 'package:lifecache/main.dart';
import 'package:lifecache/theme/app_theme.dart';
import 'package:lifecache/ui/home_screen.dart';
import 'package:lifecache/ui/reconstruction_screen.dart';

final now = DateTime(2026, 12, 2, 15);

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

Future<void> loadFonts() async {
  await _font('Newsreader', ['assets/fonts/Newsreader.ttf', 'assets/fonts/Newsreader-Italic.ttf']);
  await _font('Plex', ['assets/fonts/IBMPlexSans.ttf']);
  await _font('PlexMono', [
    'assets/fonts/IBMPlexMono-Regular.ttf',
    'assets/fonts/IBMPlexMono-Medium.ttf',
    'assets/fonts/IBMPlexMono-SemiBold.ttf',
  ]);
  final root = Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/develop/flutter';
  await _font('MaterialIcons', ['$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
}

Widget app(AppState s, Widget home, Brightness b) => AppScope(
      state: s,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(b),
        home: home,
      ),
    );

void setSize(WidgetTester t, double h) {
  t.view.physicalSize = Size(390 * 3, h * 3);
  t.view.devicePixelRatio = 3;
}

void main() {
  setUpAll(loadFonts);

  for (final b in Brightness.values) {
    testWidgets('home empty ${b.name}', (t) async {
      setSize(t, 1000);
      final s = AppState(persist: false)..ready = true;
      await t.pumpWidget(app(s, HomeScreen(now: now), b));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/home_empty_${b.name}.png'));
    });

    testWidgets('home loaded ${b.name}', (t) async {
      setSize(t, 1100);
      final s = AppState(persist: false)..ready = true;
      await t.runAsync(s.loadSampleDay);
      await t.pumpWidget(app(s, HomeScreen(now: now), b));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/home_loaded_${b.name}.png'));
    });

    testWidgets('reconstruction ${b.name}', (t) async {
      setSize(t, 3600);
      final s = AppState(persist: false)..ready = true;
      await t.runAsync(s.loadSampleDay);
      await t.pumpWidget(app(
        s,
        ReconstructionScreen(question: 'What happened during my college presentation last Thursday?', now: now),
        b,
      ));
      await t.pump();
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 600)));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/reconstruction_${b.name}.png'));
    });
  }

  testWidgets('provenance sheet', (t) async {
    setSize(t, 844);
    final s = AppState(persist: false)..ready = true;
    await t.runAsync(s.loadSampleDay);
    await t.pumpWidget(app(
      s,
      ReconstructionScreen(question: 'What happened during my college presentation last Thursday?', now: now),
      Brightness.light,
    ));
    await t.pump();
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 600)));
    await t.pumpAndSettle();
    final target = find.text("Received a photo from a friend's camera");
    await t.scrollUntilVisible(target, 300);
    await t.tap(target);
    await t.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/provenance.png'));
  });
}
