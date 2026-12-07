
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/engine/engine.dart';
import 'package:lifecache/engine/place_book.dart';
import 'package:lifecache/ingest/sample_day.dart';
import 'package:lifecache/model/reconstruction.dart';
import 'package:lifecache/model/signal.dart';
import 'package:lifecache/theme/app_theme.dart';
import 'package:lifecache/ui/graph_screen.dart';
import 'package:lifecache/ui/widgets/experience_graph.dart';

final now = DateTime(2026, 12, 2, 15);

Reconstruction sample() =>
    Engine(PlaceBook(List.of(SampleDay.places))).answer('What happened last Thursday?', SampleDay.build(now), now: now);

/// A day with far more photos than the graph should draw one by one.
Reconstruction busy() {
  final day = DateTime(2026, 11, 26);
  final signals = <String, Signal>{
    for (var i = 0; i < 400; i++)
      'p$i': Signal(
        id: 'p$i',
        kind: i.isEven ? SignalKind.photo : SignalKind.message,
        time: day.add(Duration(hours: 8 + i ~/ 50, minutes: i % 50)),
        title: 'Took a photo',
        timeSource: TimeSource.exifOriginal,
        origin: 'IMG_$i.jpg',
      ),
  };
  final clusters = [
    for (var c = 0; c < 8; c++)
      EventCluster(
        id: 'c$c',
        start: day.add(Duration(hours: 8 + c)),
        end: day.add(Duration(hours: 8 + c, minutes: 50)),
        label: 'Moment $c',
        signalIds: [for (var i = c * 50; i < c * 50 + 50; i++) 'p$i'],
      ),
  ];
  return Reconstruction(
    query: 'busy',
    from: day,
    to: day.add(const Duration(days: 1)),
    clusters: clusters,
    entries: const [],
    contradictions: const [],
    gaps: const [],
    signals: signals,
  );
}

/// Every signal is drawn on its own or folded into a group node.
Set<String> covered(ExperienceGraph g) => {
      for (final n in g.nodes) ...[
        if (n.signal != null) n.signal!.id,
        for (final s in n.members) s.id,
      ],
    };

void main() {

  group('model', () {
    test('sample day builds a sane graph', () {
      final r = sample();
      final g = ExperienceGraph.from(r);
      final moments = g.nodes.where((n) => n.type == NodeType.moment).toList();
      expect(moments.length, r.clusters.length);
      expect(covered(g), r.signals.keys.toSet());

      // Every signal and group node hangs off exactly one moment.
      for (var i = 0; i < g.nodes.length; i++) {
        final n = g.nodes[i];
        if (n.type != NodeType.signal && n.type != NodeType.group) continue;
        final up = g.links.where((l) => l.a == i && l.type == LinkType.belongs && g.nodes[l.b].type == NodeType.moment);
        expect(up.length, 1, reason: n.id);
      }

      final inferred = r.entries.where((e) => e.basis == EntryBasis.inferred).length;
      expect(g.nodes.where((n) => n.type == NodeType.inferred).length, inferred);
      if (inferred > 0) expect(g.links.where((l) => l.type == LinkType.rests), isNotEmpty);
      expect(g.nodes.where((n) => n.type == NodeType.conflict).length, r.contradictions.length);
      expect(g.links.where((l) => l.type == LinkType.then).length, moments.length - 1);
    });

    test('layout settles to finite, separated positions', () {
      final g = ExperienceGraph.from(sample())..settle();
      expect(g.settled, isTrue);
      for (final n in g.nodes) {
        expect(n.pos.dx.isFinite && n.pos.dy.isFinite, isTrue, reason: n.id);
      }
      // Moments flow left to right in time.
      final xs = [for (final n in g.nodes.where((n) => n.type == NodeType.moment)) n.pos.dx];
      for (var i = 1; i < xs.length; i++) {
        expect(xs[i], greaterThan(xs[i - 1]));
      }
      // Same seed, same picture.
      final again = ExperienceGraph.from(sample())..settle();
      expect(again.nodes.first.pos, g.nodes.first.pos);
    });

    test('busy days are capped by grouping', () {
      final r = busy();
      final g = ExperienceGraph.from(r)..settle();
      expect(g.nodes.length, lessThanOrEqualTo(220));
      expect(g.nodes.where((n) => n.type == NodeType.group), isNotEmpty);
      expect(covered(g), r.signals.keys.toSet());
    });
  });

  testWidgets('animated layout settles and stops ticking', (t) async {
    t.view.physicalSize = const Size(1200, 2670);
    t.view.devicePixelRatio = 1200 / 390;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: GraphScreen(r: sample(), places: PlaceBook(List.of(SampleDay.places))),
    ));
    // pumpAndSettle times out if the simulation keeps ticking.
    await t.pumpAndSettle(const Duration(milliseconds: 16), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
    expect(t.widget<ExperienceGraphView>(find.byType(ExperienceGraphView)).graph.settled, isTrue);
    expect(t.takeException(), isNull);
  });

  for (final b in Brightness.values) {
    testWidgets('graph screen ${b.name}', (t) async {
      t.view.physicalSize = const Size(1200, 2670);
      t.view.devicePixelRatio = 1200 / 390;
      addTearDown(t.view.reset);
      final r = sample();
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(b),
        builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: child!),
        home: GraphScreen(r: r, places: PlaceBook(List.of(SampleDay.places))),
      ));
      await t.pumpAndSettle();
      expect(find.text('Experience graph'), findsOneWidget);
      expect(find.text('Moments'), findsOneWidget);
      expect(t.takeException(), isNull);

      // Focus the first moment, then clear it by tapping empty space.
      final g = t.widget<ExperienceGraphView>(find.byType(ExperienceGraphView));
      final vt = t.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!.value;
      Offset onScreen(Offset world) => MatrixUtils.transformPoint(vt, world + const Offset(3000, 3000));
      await t.tapAt(onScreen(g.graph.nodes.first.pos));
      await t.pumpAndSettle();
      expect(find.text('Recorded'), findsOneWidget);
      expect(t.takeException(), isNull);
      final inv = Matrix4.inverted(vt);
      final empty = [
        for (var y = 200.0; y < 700; y += 40)
          for (var x = 20.0; x < 380; x += 40) Offset(x, y),
      ].firstWhere((p) => g.graph.hit(MatrixUtils.transformPoint(inv, p) - const Offset(3000, 3000), (_) => true) == null);
      await t.tapAt(empty);
      await t.pumpAndSettle();
      expect(find.text('Recorded'), findsNothing);

      // Toggle a legend chip and back.
      await t.tap(find.text('Moments'));
      await t.pumpAndSettle();
      await t.tap(find.text('Moments'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
