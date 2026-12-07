import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/data/app_state.dart';
import 'package:lifecache/ingest/device.dart';
import 'package:lifecache/main.dart';
import 'package:lifecache/theme/app_theme.dart';
import 'package:lifecache/ui/ai_settings_screen.dart';
import 'package:lifecache/ui/widgets/moment_catcher.dart';

Widget _host(Widget child, {bool still = false, Brightness b = Brightness.light}) => AppScope(
      state: AppState(persist: false)..ready = true,
      child: MaterialApp(
        theme: buildTheme(b),
        builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: still), child: w!),
        home: Scaffold(body: child),
      ),
    );

void main() {
  test('no Gemini key in tests', () async {
    expect(await Device.geminiKey(), '');
  });

  for (final still in [true, false]) {
    testWidgets('moment catcher builds (still: $still)', (t) async {
      await t.pumpWidget(_host(const Padding(padding: EdgeInsets.all(16), child: MomentCatcher()), still: still));
      await t.pump(const Duration(milliseconds: 500));
      await t.tapAt(t.getCenter(find.byType(MomentCatcher)));
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
      expect(find.textContaining('Retracing your day'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('moment catcher survives tiny constraints', (t) async {
    await t.pumpWidget(_host(const SizedBox(width: 30, child: MomentCatcher(height: 20))));
    await t.pump(const Duration(milliseconds: 200));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  for (final b in Brightness.values) {
    testWidgets('ai settings builds (${b.name})', (t) async {
      t.view.physicalSize = const Size(390 * 3, 1600 * 3);
      t.view.devicePixelRatio = 3;
      await t.pumpWidget(_host(const AiSettingsScreen(), b: b));
      await t.pumpAndSettle();
      expect(find.text('No key in this build'), findsOneWidget);
      await t.tap(find.text('Your own model'));
      await t.pumpAndSettle();
      expect(find.text('Model ID'), findsOneWidget);
      await t.tap(find.text('OpenRouter'));
      await t.pumpAndSettle();
      expect(find.text('Base URL'), findsOneWidget);
      await t.tap(find.text('On this phone only'));
      await t.pumpAndSettle();
      expect(find.text('Send photos and recordings'), findsNothing);
      expect(t.takeException(), isNull);
      t.view.resetPhysicalSize();
    });
  }
}
