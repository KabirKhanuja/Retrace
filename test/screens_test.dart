// Renders real screens to PNG for visual review:
//   flutter test test/screens_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/data/app_state.dart';
import 'package:lifecache/main.dart';
import 'package:lifecache/theme/app_theme.dart';
import 'package:lifecache/ui/shell.dart';

final now = DateTime(2026, 12, 2, 15);
const question = 'What happened during my college presentation last Thursday?';

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

Future<void> loadFonts() async {
  await _font('Jakarta', ['assets/fonts/PlusJakartaSans.ttf']);
  final root = Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/develop/flutter';
  await _font('MaterialIcons', ['$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
}

Widget app(AppState s, Brightness b, {int tab = 0}) => AppScope(
      state: s,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(b),
        builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: child!),
        home: AppShell(initialTab: tab),
      ),
    );

void setSize(WidgetTester t, double h) {
  t.view.physicalSize = Size(390 * 3, h * 3);
  t.view.devicePixelRatio = 3;
}

Future<AppState> state(WidgetTester t, {bool sample = true, bool ask = false}) async {
  final s = AppState(persist: false)
    ..ready = true
    ..clock = () => now;
  if (sample) await t.runAsync(s.loadSampleDay);
  if (ask) await t.runAsync(() => s.ask(question));
  return s;
}

void main() {
  setUpAll(loadFonts);

  for (final b in Brightness.values) {
    testWidgets('ask empty ${b.name}', (t) async {
      setSize(t, 844);
      await t.pumpWidget(app(await state(t, sample: false), b));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/ask_empty_${b.name}.png'));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('ask loaded ${b.name}', (t) async {
      setSize(t, 2500);
      await t.pumpWidget(app(await state(t), b));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/ask_${b.name}.png'));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('timeline ${b.name}', (t) async {
      setSize(t, 844);
      await t.pumpWidget(app(await state(t, ask: true), b, tab: 1));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/timeline_${b.name}.png'));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('timeline long ${b.name}', (t) async {
      setSize(t, 4200);
      await t.pumpWidget(app(await state(t, ask: true), b, tab: 1));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/timeline_long_${b.name}.png'));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('sources ${b.name}', (t) async {
      setSize(t, 844);
      await t.pumpWidget(app(await state(t), b, tab: 2));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/sources_${b.name}.png'));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('timeline empty', (t) async {
    setSize(t, 1500);
    await t.pumpWidget(app(await state(t, sample: false), Brightness.light, tab: 1));
    await t.pump(const Duration(milliseconds: 800));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/timeline_empty.png'));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
  });

  testWidgets('entry sheet', (t) async {
    setSize(t, 844);
    await t.pumpWidget(app(await state(t, ask: true), Brightness.light, tab: 1));
    await t.pumpAndSettle();
    final target = find.text("Received a photo from a friend's camera");
    await t.scrollUntilVisible(target, 300,
        scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first);
    await t.tap(target);
    await t.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/sheet.png'));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
  });
}
