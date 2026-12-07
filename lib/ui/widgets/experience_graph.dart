import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../model/reconstruction.dart';
import '../../model/signal.dart';
import '../../theme/tokens.dart';
import 'day_summary.dart';
import 'kit.dart';

// ------------------------------------------------------------------ model

enum NodeType { moment, signal, group, inferred, conflict }

/// How two nodes are related. Only [rests] is worked out; the rest are read
/// straight from the reconstruction and drawn solid.
enum LinkType { belongs, then, rests, conflict }

/// Legend buckets the viewer can toggle. Conflicts are always shown.
enum GraphFilter { moments, photos, voice, calendar, places, messages, files, apps, inferred }

extension GraphFilterX on GraphFilter {
  String get label => switch (this) {
        GraphFilter.moments => 'Moments',
        GraphFilter.photos => 'Photos',
        GraphFilter.voice => 'Voice',
        GraphFilter.calendar => 'Calendar',
        GraphFilter.places => 'Places',
        GraphFilter.messages => 'Messages',
        GraphFilter.files => 'Files',
        GraphFilter.apps => 'Apps',
        GraphFilter.inferred => 'Worked out',
      };

  static GraphFilter ofKind(SignalKind k) => switch (k) {
        SignalKind.photo || SignalKind.screenshot => GraphFilter.photos,
        SignalKind.voice => GraphFilter.voice,
        SignalKind.calendar => GraphFilter.calendar,
        SignalKind.location => GraphFilter.places,
        SignalKind.message => GraphFilter.messages,
        SignalKind.document => GraphFilter.files,
        SignalKind.app => GraphFilter.apps,
      };
}

class GraphNode {
  GraphNode({
    required this.id,
    required this.type,
    required this.label,
    required this.time,
    required this.radius,
    this.end,
    this.color,
    this.icon,
    this.kind,
    this.signal,
    this.entry,
    this.conflict,
    this.cluster,
    this.members = const [],
    this.anchor,
    this.part = 0,
    this.thumb,
  });

  final String id;
  final NodeType type;
  final String label;
  final DateTime time;
  final DateTime? end;
  final double radius;

  /// Fixed colour for moments, signals and groups; inferred and conflict
  /// nodes take theirs from [Hue] so they stay readable in both themes.
  final Color? color;
  final IconData? icon;
  final SignalKind? kind;
  final Signal? signal;
  final TimelineEntry? entry;
  final Contradiction? conflict;
  final EventCluster? cluster;

  /// Signals folded into a group node.
  final List<Signal> members;

  /// Index of the moment this node hangs off, used to seed its position.
  final int? anchor;

  /// Part of day (see [DaySummary.parts]) for moments.
  final int part;

  /// Local photo file for a round thumbnail, when present on this device.
  final String? thumb;

  /// Layout state, in world units around the origin.
  Offset pos = Offset.zero;
  Offset vel = Offset.zero;
  bool pinned = false;

  /// Where a moment wants to sit on the time axis.
  Offset target = Offset.zero;

  /// Moments repel harder so their satellites get room.
  double get weight => switch (type) {
        NodeType.moment => 2.6,
        NodeType.group => 1.4,
        _ => 1,
      };

  GraphFilter? get filter => switch (type) {
        NodeType.moment => GraphFilter.moments,
        NodeType.signal || NodeType.group => GraphFilterX.ofKind(kind!),
        NodeType.inferred => GraphFilter.inferred,
        NodeType.conflict => null,
      };

  int get count => type == NodeType.group ? members.length : 1;
}

class GraphLink {
  const GraphLink(this.a, this.b, this.type);
  final int a;
  final int b;
  final LinkType type;

  bool get dashed => type == LinkType.rests;

  /// Resting length of the spring.
  double get rest => switch (type) {
        LinkType.belongs => 74,
        LinkType.then => 230,
        LinkType.rests => 96,
        LinkType.conflict => 90,
      };

  double get stiffness => switch (type) {
        LinkType.belongs => 0.07,
        LinkType.then => 0.035,
        LinkType.rests => 0.025,
        LinkType.conflict => 0.03,
      };
}

/// A reconstruction as an experience graph: moments, the signals that place
/// them, what was worked out from those signals and where they disagree.
/// Also owns its force layout, so it can be settled headless in tests.
class ExperienceGraph {
  ExperienceGraph._(this.nodes, this.links) {
    neighbours = List.generate(nodes.length, (_) => <int>{});
    for (final l in links) {
      neighbours[l.a].add(l.b);
      neighbours[l.b].add(l.a);
    }
    _seed();
  }

  final List<GraphNode> nodes;
  final List<GraphLink> links;
  late final List<Set<int>> neighbours;

  /// Layout temperature: 1 when hot, settled below [_cold].
  double alpha = 1;
  static const _cold = 0.012;
  static const _decay = 0.955;
  bool get settled => alpha < _cold;

  int get momentCount => nodes.where((n) => n.type == NodeType.moment).length;

  /// Builds the graph, folding a moment's excess same-kind signals into one
  /// "+n" node so a busy day never turns into a hairball. [perKind] signals of
  /// each kind per moment stay individual; it shrinks until the whole graph
  /// fits in [maxNodes].
  factory ExperienceGraph.from(Reconstruction r, {int perKind = 6, int maxNodes = 220}) {
    final nodes = <GraphNode>[];
    final links = <GraphLink>[];
    final signals = r.signals.values.toList()..sort((a, b) => a.time.compareTo(b.time));

    // Moments: the engine's clusters, or one per part of day when there are none.
    final moments = <({DateTime start, DateTime end, String label, EventCluster? c})>[];
    final clusters = [...r.clusters]..sort((a, b) => a.start.compareTo(b.start));
    for (final c in clusters) {
      moments.add((start: c.start, end: c.end, label: c.place ?? c.label, c: c));
    }
    if (moments.isEmpty && signals.isNotEmpty) {
      final parts = <int, List<Signal>>{};
      for (final s in signals) {
        parts.putIfAbsent(DaySummary.partOf(s.time), () => []).add(s);
      }
      for (final e in (parts.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))) {
        moments.add((start: e.value.first.time, end: e.value.last.time, label: DaySummary.parts[e.key].$1, c: null));
      }
    }

    // Every signal belongs to exactly one moment: its cluster, else the nearest in time.
    final home = <String, int>{};
    for (var i = 0; i < moments.length; i++) {
      for (final id in moments[i].c?.signalIds ?? const <String>[]) {
        if (r.signals.containsKey(id)) home.putIfAbsent(id, () => i);
      }
    }
    for (final s in signals) {
      if (home.containsKey(s.id) || moments.isEmpty) continue;
      var best = 0;
      var bestGap = double.infinity;
      for (var i = 0; i < moments.length; i++) {
        final m = moments[i];
        final gap = s.time.isBefore(m.start)
            ? m.start.difference(s.time).inSeconds.toDouble()
            : s.time.isAfter(m.end)
                ? s.time.difference(m.end).inSeconds.toDouble()
                : 0.0;
        if (gap < bestGap) {
          bestGap = gap;
          best = i;
        }
      }
      home[s.id] = best;
    }

    // Signals that inferences or conflicts point at should stay visible on their own.
    final inferred = r.entries.where((e) => e.basis == EntryBasis.inferred).toList();
    final key = <String>{
      for (final e in inferred) ...e.signalIds,
      for (final x in r.contradictions) ...x.signalIds,
    };

    // Bucket by moment and kind, key signals first, then pick a cap that fits.
    final buckets = <(int, SignalKind), List<Signal>>{};
    for (final s in signals) {
      final m = home[s.id];
      if (m == null) continue;
      buckets.putIfAbsent((m, s.kind), () => []).add(s);
    }
    for (final b in buckets.values) {
      b.sort((x, y) {
        final k = (key.contains(y.id) ? 1 : 0) - (key.contains(x.id) ? 1 : 0);
        return k != 0 ? k : x.time.compareTo(y.time);
      });
    }
    int estimate(int cap) =>
        moments.length +
        inferred.length +
        r.contradictions.length +
        buckets.values.fold(0, (a, b) => a + (b.length <= cap ? b.length : cap));
    var cap = math.max(2, perKind);
    while (cap > 2 && estimate(cap) > maxNodes) {
      cap--;
    }

    for (var i = 0; i < moments.length; i++) {
      final m = moments[i];
      final n = m.c?.signalIds.length ?? signals.where((s) => home[s.id] == i).length;
      final part = DaySummary.partOf(m.start);
      nodes.add(GraphNode(
        id: 'm$i',
        type: NodeType.moment,
        label: m.label,
        time: m.start,
        end: m.end,
        radius: (17 + math.sqrt(n) * 2.6).clamp(19, 32).toDouble(),
        color: DaySummary.parts[part].$4,
        icon: DaySummary.parts[part].$5,
        cluster: m.c,
        part: part,
      ));
    }

    final nodeOf = <String, int>{};
    final ordered = buckets.entries.toList()
      ..sort((a, b) => a.key.$1 != b.key.$1 ? a.key.$1.compareTo(b.key.$1) : a.key.$2.index.compareTo(b.key.$2.index));
    for (final b in ordered) {
      final (m, kind) = b.key;
      final list = b.value;
      final solo = list.length <= cap ? list : list.take(cap - 1).toList();
      final style = kindStyle(kind);
      for (final s in solo) {
        final path = s.mediaPath;
        final hasThumb = (kind == SignalKind.photo || kind == SignalKind.screenshot) &&
            path != null &&
            !kIsWeb &&
            File(path).existsSync();
        nodeOf[s.id] = nodes.length;
        nodes.add(GraphNode(
          id: s.id,
          type: NodeType.signal,
          label: s.title,
          time: s.time,
          end: s.end,
          radius: hasThumb ? 13 : 11,
          color: style.color,
          icon: style.icon,
          kind: kind,
          signal: s,
          anchor: m,
          thumb: hasThumb ? path : null,
        ));
        links.add(GraphLink(nodes.length - 1, m, LinkType.belongs));
      }
      if (solo.length < list.length) {
        final rest = list.sublist(solo.length)..sort((a, b) => a.time.compareTo(b.time));
        for (final s in rest) {
          nodeOf[s.id] = nodes.length;
        }
        nodes.add(GraphNode(
          id: 'g$m${kind.name}',
          type: NodeType.group,
          label: '${rest.length} ${(rest.length == 1 ? kind.label : kind.plural).toLowerCase()}',
          time: rest.first.time,
          end: rest.last.time,
          radius: (13 + math.sqrt(rest.length) * 1.4).clamp(14, 22).toDouble(),
          color: style.color,
          icon: style.icon,
          kind: kind,
          members: rest,
          anchor: m,
        ));
        links.add(GraphLink(nodes.length - 1, m, LinkType.belongs));
      }
    }

    int nearestMoment(DateTime t) {
      var best = 0;
      for (var i = 1; i < moments.length; i++) {
        if (moments[i].start.difference(t).abs() < moments[best].start.difference(t).abs()) best = i;
      }
      return best;
    }

    void hang(int from, List<String> ids, LinkType type, DateTime t) {
      final to = {for (final id in ids) ?nodeOf[id]};
      if (to.isEmpty && moments.isNotEmpty) to.add(nearestMoment(t));
      for (final b in to) {
        links.add(GraphLink(from, b, type));
      }
    }

    for (final e in inferred) {
      nodes.add(GraphNode(
        id: e.id,
        type: NodeType.inferred,
        label: e.label,
        time: e.time,
        end: e.end,
        radius: 11,
        icon: Icons.auto_awesome_outlined,
        entry: e,
        anchor: moments.isEmpty ? null : nearestMoment(e.time),
      ));
      hang(nodes.length - 1, e.signalIds, LinkType.rests, e.time);
    }
    for (final x in r.contradictions) {
      nodes.add(GraphNode(
        id: x.id,
        type: NodeType.conflict,
        label: x.title,
        time: x.time,
        radius: 13,
        icon: Icons.bolt_rounded,
        conflict: x,
        anchor: moments.isEmpty ? null : nearestMoment(x.time),
      ));
      hang(nodes.length - 1, x.signalIds, LinkType.conflict, x.time);
    }

    for (var i = 0; i + 1 < moments.length; i++) {
      links.add(GraphLink(i, i + 1, LinkType.then));
    }
    return ExperienceGraph._(nodes, links);
  }

  // ---------------------------------------------------------------- layout

  /// Time runs left to right, or top to bottom on a tall screen.
  bool vertical = false;

  /// True when moments wrap into more than one lane.
  bool wrapped = false;

  /// Points the time axis down (tall screens) or across, and starts over.
  void orient({required bool vertical}) {
    if (vertical == this.vertical) return;
    this.vertical = vertical;
    alpha = 1;
    _seed();
  }

  /// Deterministic start: moments along a gentle wave in time order, every
  /// other node scattered around its moment.
  void _seed() {
    final rnd = math.Random(26);
    final m = momentCount;
    // Short days run in one line along the time axis. Longer days wrap into
    // a zigzag (left to right, then right to left) so the whole day fits on
    // one screen instead of a long scroll.
    final lanes = vertical ? (m <= 4 ? 1 : (m <= 9 ? 2 : 3)) : (m <= 8 ? 1 : (m <= 16 ? 2 : 3));
    final rows = (m / lanes).ceil();
    const along = 230.0, across = 280.0;
    for (var i = 0; i < m; i++) {
      final n = nodes[i];
      final row = i ~/ lanes;
      final col = row.isEven ? i % lanes : lanes - 1 - i % lanes;
      final a = (row - (rows - 1) / 2) * along;
      final c = lanes == 1 ? math.sin(i * 1.3) * 80 : (col - (lanes - 1) / 2) * across + math.sin(i * 1.3) * 30;
      n.target = vertical ? Offset(c, a) : Offset(a, c * 0.6);
      n.pos = n.target;
      n.vel = Offset.zero;
    }
    wrapped = lanes > 1;
    for (final n in nodes.skip(m)) {
      final a = n.anchor == null ? Offset.zero : nodes[n.anchor!].pos;
      final ang = rnd.nextDouble() * math.pi * 2;
      final d = 50 + rnd.nextDouble() * 60;
      n.pos = a + Offset(math.cos(ang) * d, math.sin(ang) * d);
      n.vel = Offset.zero;
    }
  }

  /// One step of the simulation: repulsion, springs, light centring and a
  /// pull that keeps moments flowing left to right by time.
  void step() {
    final n = nodes.length;
    final fx = List<double>.filled(n, 0);
    final fy = List<double>.filled(n, 0);

    for (var i = 0; i < n; i++) {
      final a = nodes[i];
      for (var j = i + 1; j < n; j++) {
        final b = nodes[j];
        var dx = b.pos.dx - a.pos.dx;
        var dy = b.pos.dy - a.pos.dy;
        var d2 = dx * dx + dy * dy;
        if (d2 > 160000) continue;
        if (d2 < 1) {
          // Coincident nodes: nudge apart deterministically.
          dx = (i - j).toDouble() * 0.1 + 0.3;
          dy = 0.2;
          d2 = dx * dx + dy * dy;
        }
        final d = math.sqrt(d2);
        final minGap = a.radius + b.radius + 10;
        var f = 5200 * a.weight * b.weight / d2;
        if (d < minGap) f += (minGap - d) * 0.5;
        final ux = dx / d, uy = dy / d;
        fx[i] -= ux * f;
        fy[i] -= uy * f;
        fx[j] += ux * f;
        fy[j] += uy * f;
      }
    }

    // Keep satellites off the label under each moment.
    for (var i = 0; i < n; i++) {
      final m = nodes[i];
      if (m.type != NodeType.moment) continue;
      final label = m.pos + Offset(0, m.radius + 20);
      for (var j = 0; j < n; j++) {
        final o = nodes[j];
        if (o.type == NodeType.moment) continue;
        final dx = (o.pos.dx - label.dx) / 70, dy = (o.pos.dy - label.dy) / 26;
        final d = math.sqrt(dx * dx + dy * dy);
        if (d >= 1) continue;
        final push = (1 - d) * 9;
        final ux = d < 0.01 ? 1.0 : dx / d, uy = d < 0.01 ? 0.0 : dy / d;
        fx[j] += ux * push;
        fy[j] += uy * push;
      }
    }

    for (final l in links) {
      final a = nodes[l.a], b = nodes[l.b];
      final dx = b.pos.dx - a.pos.dx;
      final dy = b.pos.dy - a.pos.dy;
      final d = math.max(1.0, math.sqrt(dx * dx + dy * dy));
      final f = (d - l.rest) * l.stiffness;
      final ux = dx / d, uy = dy / d;
      // Moments are heavy: satellites move to them more than they move.
      final wa = b.type == NodeType.moment ? 1.0 : (a.type == NodeType.moment ? 0.25 : 0.5);
      final wb = a.type == NodeType.moment ? 1.0 : (b.type == NodeType.moment ? 0.25 : 0.5);
      fx[l.a] += ux * f * wa * 2;
      fy[l.a] += uy * f * wa * 2;
      fx[l.b] -= ux * f * wb * 2;
      fy[l.b] -= uy * f * wb * 2;
    }

    for (var i = 0; i < n; i++) {
      final a = nodes[i];
      if (a.pinned) {
        a.vel = Offset.zero;
        continue;
      }
      // Light centring, firmer across the time axis than along it.
      fx[i] -= a.pos.dx * (vertical ? 0.012 : 0.004);
      fy[i] -= a.pos.dy * (vertical ? 0.004 : 0.012);
      if (a.type == NodeType.moment) {
        // Wrapped days hold their grid on both axes; one-line days only
        // along time, so moments can drift sideways a little.
        final across = wrapped ? 0.05 : 0.01;
        fx[i] += (a.target.dx - a.pos.dx) * (vertical ? across : 0.05);
        fy[i] += (a.target.dy - a.pos.dy) * (vertical ? 0.05 : across);
      }
      var v = (a.vel + Offset(fx[i], fy[i]) * alpha) * 0.62;
      final speed = v.distance;
      if (speed > 36) v = v * (36 / speed);
      a.vel = v;
      a.pos += v;
    }
    alpha *= _decay;
  }

  /// Runs the layout to rest; used when animations are off and in tests.
  void settle() {
    while (!settled) {
      step();
    }
  }

  /// Warms the layout again after a drag.
  void reheat([double to = 0.3]) => alpha = math.max(alpha, to);

  /// Bounds of the given nodes, padded for glow and moment labels.
  Rect bounds([bool Function(GraphNode)? include]) {
    Rect? r;
    for (final n in nodes) {
      if (include != null && !include(n)) continue;
      final b = Rect.fromCircle(center: n.pos, radius: n.radius + 14);
      final box = n.type == NodeType.moment ? b.expandToInclude(b.shift(const Offset(0, 34))) : b;
      r = r == null ? box : r.expandToInclude(box);
    }
    return r ?? Rect.fromCircle(center: Offset.zero, radius: 100);
  }

  int? hit(Offset p, bool Function(GraphNode) visible) {
    int? best;
    var bestD = double.infinity;
    for (var i = 0; i < nodes.length; i++) {
      final n = nodes[i];
      if (!visible(n)) continue;
      final d = (n.pos - p).distance;
      if (d <= n.radius + 10 && d < bestD) {
        best = i;
        bestD = d;
      }
    }
    return best;
  }
}

// ------------------------------------------------------------------ view

/// Pannable, zoomable graph with a settling force layout. Tap a node to
/// focus it, drag to move it, tap empty space to clear.
class ExperienceGraphView extends StatefulWidget {
  const ExperienceGraphView({
    super.key,
    required this.graph,
    required this.hidden,
    required this.focus,
    required this.onFocus,
    this.padding = EdgeInsets.zero,
  });

  final ExperienceGraph graph;
  final Set<GraphFilter> hidden;
  final int? focus;
  final ValueChanged<int?> onFocus;

  /// Space covered by overlays; the graph fits inside what is left.
  final EdgeInsets padding;

  @override
  State<ExperienceGraphView> createState() => _ExperienceGraphViewState();
}

class _ExperienceGraphViewState extends State<ExperienceGraphView> with TickerProviderStateMixin {
  static const _world = 6000.0;
  static const _origin = Offset(_world / 2, _world / 2);

  ExperienceGraph get g => widget.graph;
  late final Ticker _ticker = createTicker(_tick);
  late final AnimationController _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  late final AnimationController _fit = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  final _tc = TransformationController();
  final _frame = _Pulse();
  final _labels = _Labels();

  Size _viewport = Size.zero;
  bool _started = false;
  bool _userMoved = false;
  bool _calm = false;
  int? _drag;
  int _pointers = 0;
  bool _panEnabled = true;
  Matrix4Tween? _fitTween;

  @override
  void initState() {
    super.initState();
    _intro.addListener(_frame.ping);
    _fit.addListener(() {
      if (_fitTween != null) _tc.value = _fitTween!.evaluate(CurvedAnimation(parent: _fit, curve: Curves.easeInOutCubic));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _calm = MediaQuery.disableAnimationsOf(context);
    _labels.clear();
  }

  @override
  void didUpdateWidget(ExperienceGraphView old) {
    super.didUpdateWidget(old);
    if (old.focus != widget.focus || old.hidden != widget.hidden) _frame.ping();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _intro.dispose();
    _fit.dispose();
    _tc.dispose();
    _frame.dispose();
    super.dispose();
  }

  bool _visible(GraphNode n) {
    final f = n.filter;
    return f == null || !widget.hidden.contains(f);
  }

  /// First layout: settle at once when motion is off, else warm up a little so
  /// the opening frame is already shaped, then let the ticker finish it.
  void _start() {
    _started = true;
    g.orient(vertical: _viewport.height > _viewport.width * 1.2);
    if (_calm) {
      g.settle();
      _intro.value = 1;
    } else {
      for (var i = 0; i < 40; i++) {
        g.step();
      }
      _intro.forward();
      _ticker.start();
    }
    _tc.value = _fitMatrix();
  }

  void _tick(Duration _) {
    g.step();
    if (g.alpha > 0.5) g.step(); // catch up while hot
    _frame.ping();
    if (g.settled) {
      _ticker.stop();
      if (!_userMoved && _drag == null) _animateFit();
    }
  }

  void _reheat() {
    g.reheat();
    if (!_calm && !_ticker.isActive) _ticker.start();
    if (_calm) {
      _frame.ping();
    }
  }

  Matrix4 _fitMatrix() {
    final b = g.bounds(_visible);
    final p = widget.padding;
    final avail = Rect.fromLTRB(p.left + 16, p.top + 8, _viewport.width - p.right - 16, _viewport.height - p.bottom - 8);
    if (avail.width <= 0 || avail.height <= 0) return Matrix4.identity();
    final s = math.min(avail.width / b.width, avail.height / b.height).clamp(0.15, 1.5).toDouble();
    final c = _origin + b.center;
    return Matrix4.identity()
      ..translateByDouble(avail.center.dx, avail.center.dy, 0, 1)
      ..scaleByDouble(s, s, 1, 1)
      ..translateByDouble(-c.dx, -c.dy, 0, 1);
  }

  void _animateFit() {
    if (_calm) {
      _tc.value = _fitMatrix();
      return;
    }
    _fitTween = Matrix4Tween(begin: _tc.value.clone(), end: _fitMatrix());
    _fit.forward(from: 0);
  }

  void _down(PointerDownEvent e) {
    _pointers++;
    if (_pointers > 1) {
      _release();
      return;
    }
    final i = g.hit(e.localPosition - _origin, _visible);
    if (i == null) return;
    _fit.stop();
    _drag = i;
    g.nodes[i].pinned = true;
    setState(() => _panEnabled = false);
  }

  void _move(PointerMoveEvent e) {
    final i = _drag;
    if (i == null) return;
    final n = g.nodes[i];
    n.pos += e.localDelta;
    if (_calm) {
      // No simulation without motion: just move the node.
      _frame.ping();
    } else {
      _reheat();
    }
  }

  void _up(PointerEvent e) {
    _pointers = math.max(0, _pointers - 1);
    _release();
  }

  void _release() {
    final i = _drag;
    if (i == null) return;
    g.nodes[i].pinned = false;
    _drag = null;
    setState(() => _panEnabled = true);
  }

  void _tap(TapUpDetails d) {
    final i = g.hit(d.localPosition - _origin, _visible);
    widget.onFocus(i == widget.focus ? null : i);
  }

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(builder: (context, box) {
      final size = box.biggest;
      if (size != _viewport) {
        _viewport = size;
        if (!_started) {
          _start();
        } else if (!_userMoved) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _tc.value = _fitMatrix();
          });
        }
      }
      final thumbs = [for (var i = 0; i < g.nodes.length; i++) if (g.nodes[i].thumb != null) i];
      return InteractiveViewer(
        transformationController: _tc,
        constrained: false,
        boundaryMargin: const EdgeInsets.all(_world),
        minScale: 0.12,
        maxScale: 3.5,
        panEnabled: _panEnabled,
        onInteractionStart: (_) {
          _userMoved = true;
          _fit.stop();
        },
        child: Listener(
          onPointerDown: _down,
          onPointerMove: _move,
          onPointerUp: _up,
          onPointerCancel: _up,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: _tap,
            child: SizedBox.square(
              dimension: _world,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: RepaintBoundary(child: CustomPaint(painter: _DotGrid(h.line.withValues(alpha: dark ? 0.9 : 1)))),
                  ),
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _GraphPainter(
                          graph: g,
                          origin: _origin,
                          hue: h,
                          dark: dark,
                          focus: widget.focus,
                          visible: _visible,
                          intro: _intro,
                          labels: _labels,
                          repaint: _frame,
                        ),
                      ),
                    ),
                  ),
                  for (final i in thumbs)
                    ListenableBuilder(
                      listenable: _frame,
                      builder: (context, _) {
                        final n = g.nodes[i];
                        final s = _popIn(g, i, _intro.value);
                        final r = n.radius - 1.5;
                        final faded = widget.focus != null && widget.focus != i && !g.neighbours[widget.focus!].contains(i);
                        return Positioned(
                          left: _origin.dx + n.pos.dx - r,
                          top: _origin.dy + n.pos.dy - r,
                          child: IgnorePointer(
                            child: Visibility(
                              visible: _visible(n) && s > 0.05,
                              child: Opacity(
                                opacity: faded ? 0.18 : 1,
                                child: Transform.scale(
                                  scale: s,
                                  child: ClipOval(
                                    child: Image.file(File(n.thumb!), width: r * 2, height: r * 2, fit: BoxFit.cover, cacheWidth: 96),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// Staggered pop-in: moments first, then their satellites.
double _popIn(ExperienceGraph g, int i, double t) {
  if (t >= 1) return 1;
  final n = g.nodes.length;
  final delay = n <= 1 ? 0.0 : (i / (n - 1)) * 0.5;
  final local = ((t - delay) / 0.5).clamp(0.0, 1.0);
  return Curves.easeOutBack.transform(local);
}

// ------------------------------------------------------------------ painting

class _DotGrid extends CustomPainter {
  _DotGrid(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 28.0;
    final pts = <Offset>[
      for (var x = step / 2; x < size.width; x += step)
        for (var y = step / 2; y < size.height; y += step) Offset(x, y),
    ];
    canvas.drawPoints(
      PointMode.points,
      pts,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_DotGrid old) => old.color != color;
}

/// Caches laid-out text and icon glyphs between frames.
class _Labels {
  final _cache = <String, TextPainter>{};

  void clear() {
    for (final p in _cache.values) {
      p.dispose();
    }
    _cache.clear();
  }

  TextPainter text(String s, TextStyle style, {double maxWidth = 150}) => _cache.putIfAbsent(
        't$s${style.color?.toARGB32()}${style.fontSize}',
        () => TextPainter(
          text: TextSpan(text: s, style: style),
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: maxWidth),
      );

  TextPainter icon(IconData i, double size, Color c) => _cache.putIfAbsent(
        'i${i.codePoint}$size${c.toARGB32()}',
        () => TextPainter(
          text: TextSpan(
            text: String.fromCharCode(i.codePoint),
            style: TextStyle(fontFamily: i.fontFamily, package: i.fontPackage, fontSize: size, color: c, height: 1),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
      );
}

class _GraphPainter extends CustomPainter {
  _GraphPainter({
    required this.graph,
    required this.origin,
    required this.hue,
    required this.dark,
    required this.focus,
    required this.visible,
    required this.intro,
    required this.labels,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final ExperienceGraph graph;
  final Offset origin;
  final Hue hue;
  final bool dark;
  final int? focus;
  final bool Function(GraphNode) visible;
  final Animation<double> intro;
  final _Labels labels;

  Color colorOf(GraphNode n) => switch (n.type) {
        NodeType.inferred => hue.inferredInk,
        NodeType.conflict => hue.conflictInk,
        _ => dark && n.color == Brand.indigo ? hue.evidence : n.color!,
      };

  @override
  void paint(Canvas canvas, Size size) {
    final g = graph;
    final t = intro.value;
    final lit = focus == null ? null : {focus!, ...g.neighbours[focus!]};
    double fade(int i) => lit == null || lit.contains(i) ? 1 : 0.14;

    canvas.save();
    canvas.translate(origin.dx, origin.dy);

    // Edges.
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final l in g.links) {
      final a = g.nodes[l.a], b = g.nodes[l.b];
      if (!visible(a) || !visible(b)) continue;
      final appear = math.min(_popIn(g, l.a, t), _popIn(g, l.b, t)).clamp(0.0, 1.0);
      if (appear <= 0) continue;
      final on = lit == null || (lit.contains(l.a) && lit.contains(l.b) && (l.a == focus || l.b == focus));
      final k = appear * (on ? 1 : 0.12) * (lit != null && on ? 1.6 : 1);
      final (Color c, double w, double base) = switch (l.type) {
        LinkType.belongs => (colorOf(a.type == NodeType.moment ? b : a), 1.1, dark ? 0.42 : 0.38),
        LinkType.then => (hue.muted, 1.8, dark ? 0.38 : 0.32),
        LinkType.rests => (hue.inferredInk, 1.2, 0.75),
        LinkType.conflict => (hue.conflictInk, 1.3, 0.7),
      };
      stroke
        ..color = c.withValues(alpha: (base * k).clamp(0.0, 1.0))
        ..strokeWidth = w;
      final path = _curve(a.pos, b.pos, l.type == LinkType.then ? 0.18 : 0.1);
      if (l.dashed) {
        for (final m in path.computeMetrics()) {
          for (var d = 0.0; d < m.length; d += 9) {
            canvas.drawPath(m.extractPath(d, math.min(d + 5, m.length)), stroke);
          }
        }
      } else {
        canvas.drawPath(path, stroke);
      }
      if (l.type == LinkType.then) _chevron(canvas, path, stroke);
    }

    // Nodes, moments last so they sit on top.
    final order = [
      for (var i = 0; i < g.nodes.length; i++)
        if (g.nodes[i].type != NodeType.moment) i,
      for (var i = 0; i < g.nodes.length; i++)
        if (g.nodes[i].type == NodeType.moment) i,
    ];
    final fill = Paint();
    final ring = Paint()..style = PaintingStyle.stroke;
    for (final i in order) {
      final n = g.nodes[i];
      if (!visible(n)) continue;
      final s = _popIn(g, i, t);
      if (s <= 0.01) continue;
      final o = fade(i);
      final c = colorOf(n);
      final r = n.radius * s;
      final p = n.pos;

      // Glow on the nodes that matter most.
      if (n.type == NodeType.moment || n.type == NodeType.conflict || i == focus) {
        fill
          ..color = c.withValues(alpha: (dark ? 0.55 : 0.35) * o)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.7);
        canvas.drawCircle(p, r * 1.25, fill);
        fill.maskFilter = null;
      } else {
        fill.color = c.withValues(alpha: (dark ? 0.2 : 0.14) * o);
        canvas.drawCircle(p, r + 4 * s, fill);
      }

      switch (n.type) {
        case NodeType.inferred:
          fill.color = hue.bg.withValues(alpha: o);
          canvas.drawCircle(p, r, fill);
          ring
            ..color = c.withValues(alpha: o)
            ..strokeWidth = 1.8;
          _dashedCircle(canvas, p, r - 1, ring);
          fill.color = c.withValues(alpha: o);
          canvas.drawCircle(p, r * 0.32, fill);
        case NodeType.group:
          fill.color = Color.alphaBlend(c.withValues(alpha: dark ? 0.3 : 0.16), hue.bg).withValues(alpha: o);
          canvas.drawCircle(p, r, fill);
          ring
            ..color = c.withValues(alpha: 0.9 * o)
            ..strokeWidth = 1.6;
          canvas.drawCircle(p, r - 0.8, ring);
          if (s > 0.6) {
            final tp = labels.text('+${n.count}', Txt.s(11, w: 760, c: dark ? Colors.white : c));
            _drawAt(canvas, tp, p, o);
          }
        default:
          fill.color = c.withValues(alpha: o);
          canvas.drawCircle(p, r, fill);
          if (n.type == NodeType.moment) {
            ring
              ..color = Colors.white.withValues(alpha: 0.55 * o)
              ..strokeWidth = 1.5;
            canvas.drawCircle(p, r - 3, ring);
          }
          if (n.icon != null && n.thumb == null && s > 0.5) {
            final ic = labels.icon(n.icon!, (n.radius * (n.type == NodeType.moment ? 0.9 : 1.1)).roundToDouble(), Colors.white);
            _drawAt(canvas, ic, p, o);
          }
      }

      if (i == focus) {
        ring
          ..color = hue.ink.withValues(alpha: 0.85)
          ..strokeWidth = 2;
        canvas.drawCircle(p, r + 5, ring);
      }

      // Labels: moments always, plus the focused node.
      if (s > 0.85 && (n.type == NodeType.moment || i == focus)) {
        final tp = labels.text(
          n.label,
          Txt.s(n.type == NodeType.moment ? 12.5 : 11.5, w: n.type == NodeType.moment ? 700 : 620, c: hue.ink),
          maxWidth: n.type == NodeType.moment ? 150 : 170,
        );
        final tt = n.type == NodeType.moment ? labels.text(hm(n.time), Txt.s(10.5, w: 600, c: hue.muted)) : null;
        final tall = tp.height + (tt?.height ?? 0);
        final top = p.dy + n.radius + 7;
        _pill(canvas, Rect.fromCenter(center: Offset(p.dx, top + tall / 2 + 2), width: tp.width + 14, height: tall + 6), o);
        _drawAt(canvas, tp, Offset(p.dx, top + 3 + tp.height / 2), o);
        if (tt != null) _drawAt(canvas, tt, Offset(p.dx, top + 3 + tp.height + tt.height / 2), o);
      }
    }
    canvas.restore();
  }

  /// A soft backing behind labels so they stay readable over edges.
  void _pill(Canvas canvas, Rect rect, double o) => canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(9)),
        Paint()..color = hue.bg.withValues(alpha: 0.82 * o),
      );

  void _drawAt(Canvas canvas, TextPainter tp, Offset c, double o) {
    final at = c - Offset(tp.width / 2, tp.height / 2);
    if (o >= 0.99) {
      tp.paint(canvas, at);
    } else {
      canvas.saveLayer(Rect.fromCenter(center: c, width: tp.width + 2, height: tp.height + 2), Paint()..color = Color.fromRGBO(0, 0, 0, o));
      tp.paint(canvas, at);
      canvas.restore();
    }
  }

  static Path _curve(Offset a, Offset b, double bend) {
    final mid = (a + b) / 2;
    final d = b - a;
    final ctrl = mid + Offset(-d.dy, d.dx) * bend;
    return Path()
      ..moveTo(a.dx, a.dy)
      ..quadraticBezierTo(ctrl.dx, ctrl.dy, b.dx, b.dy);
  }

  static void _chevron(Canvas canvas, Path path, Paint p) {
    for (final m in path.computeMetrics()) {
      final tan = m.getTangentForOffset(m.length * 0.5);
      if (tan == null) return;
      final dir = tan.vector;
      final nrm = Offset(-dir.dy, dir.dx);
      final tip = tan.position + dir * 4;
      canvas.drawPath(
        Path()
          ..moveTo(tip.dx - dir.dx * 7 + nrm.dx * 5, tip.dy - dir.dy * 7 + nrm.dy * 5)
          ..lineTo(tip.dx, tip.dy)
          ..lineTo(tip.dx - dir.dx * 7 - nrm.dx * 5, tip.dy - dir.dy * 7 - nrm.dy * 5),
        p,
      );
    }
  }

  static void _dashedCircle(Canvas canvas, Offset c, double r, Paint p) {
    const dashes = 10;
    const sweep = math.pi * 2 / dashes;
    final rect = Rect.fromCircle(center: c, radius: r);
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect, i * sweep, sweep * 0.55, false, p);
    }
  }

  @override
  bool shouldRepaint(_GraphPainter old) =>
      old.focus != focus || old.hue != hue || old.dark != dark || old.visible != visible || old.graph != graph;
}

/// Repaint trigger for simulation frames.
class _Pulse extends ChangeNotifier {
  void ping() => notifyListeners();
}
