import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../engine/place_book.dart';
import '../model/reconstruction.dart';
import '../model/signal.dart';
import '../theme/tokens.dart';
import 'widgets/experience_graph.dart';
import 'widgets/kit.dart';
import 'widgets/timeline_list.dart';

/// The day as an experience graph: moments, the signals behind them, what was
/// worked out and where sources disagree.
class GraphScreen extends StatefulWidget {
  const GraphScreen({super.key, required this.r, required this.places});
  final Reconstruction r;
  final PlaceBook places;

  static Future<void> open(BuildContext context, Reconstruction r, PlaceBook places) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => GraphScreen(r: r, places: places)));

  @override
  State<GraphScreen> createState() => _GraphScreenState();
}

class _GraphScreenState extends State<GraphScreen> {
  late final ExperienceGraph graph = ExperienceGraph.from(widget.r);
  Set<GraphFilter> hidden = {};
  int? focus;

  late final List<GraphFilter> filters = [
    for (final f in GraphFilter.values)
      if (graph.nodes.any((n) => n.filter == f)) f,
  ];

  void _toggle(GraphFilter f) => setState(() {
        hidden = {...hidden};
        if (!hidden.remove(f)) hidden.add(f);
        if (focus != null && graph.nodes[focus!].filter == f) focus = null;
      });

  static String _n(int n, String one) => '$n ${n == 1 ? one : '${one}s'}';

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final mq = MediaQuery.of(context);
    final r = widget.r;
    final top = mq.padding.top + 76;

    return Scaffold(
      backgroundColor: h.bg,
      body: Stack(
        children: [
          Positioned.fill(
            child: ExperienceGraphView(
              graph: graph,
              hidden: hidden,
              focus: focus,
              padding: EdgeInsets.only(top: top, bottom: mq.padding.bottom + 64),
              onFocus: (i) => setState(() => focus = i),
            ),
          ),
          // Top bar over a soft fade so the graph can drift under it.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: IgnorePointer(
              child: Container(
                height: top + 12,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [h.bg, h.bg.withValues(alpha: 0.85), h.bg.withValues(alpha: 0)],
                    stops: const [0, 0.6, 1],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.page - 4, Space.x2, Space.page, 0),
                child: Row(
                  children: [
                    CircleBtn(icon: Icons.arrow_back_rounded, tooltip: 'Back', onTap: () => Navigator.of(context).maybePop()),
                    const SizedBox(width: Space.x3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Experience graph', style: Txt.headline(c: h.ink), maxLines: 1, overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 2),
                          Text(
                            '${DateFormat('EEE d MMM').format(r.from)}, ${_n(graph.momentCount, 'moment')}, ${_n(r.signals.length, 'signal')}',
                            style: Txt.caption(c: h.muted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _maybeAnimatedSize(
                    animate: !mq.disableAnimations,
                    child: focus == null
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(Space.page - 4, 0, Space.page - 4, Space.x2),
                            child: _FocusCard(node: graph.nodes[focus!], r: r, places: widget.places),
                          ),
                  ),
                  SizedBox(
                    height: 48,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(Space.page - 4, 4, Space.page - 4, 8),
                      children: [
                        for (final f in filters)
                          Padding(
                            padding: const EdgeInsets.only(right: Space.x2),
                            child: _Chip(filter: f, on: !hidden.contains(f), onTap: () => _toggle(f)),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.x1),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Grows the card area smoothly, or snaps when motion is off.
Widget _maybeAnimatedSize({required bool animate, required Widget child}) => animate
    ? AnimatedSize(duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic, child: child)
    : child;

/// Swatch colour for a legend chip.
Color _filterColor(GraphFilter f, Hue h) => switch (f) {
      GraphFilter.moments => Brand.orange,
      GraphFilter.photos => h.evidence,
      GraphFilter.voice => kindStyle(SignalKind.voice).color,
      GraphFilter.calendar => kindStyle(SignalKind.calendar).color,
      GraphFilter.places => kindStyle(SignalKind.location).color,
      GraphFilter.messages => kindStyle(SignalKind.message).color,
      GraphFilter.files => kindStyle(SignalKind.document).color,
      GraphFilter.apps => kindStyle(SignalKind.app).color,
      GraphFilter.inferred => h.inferredInk,
    };

class _Chip extends StatelessWidget {
  const _Chip({required this.filter, required this.on, required this.onTap});
  final GraphFilter filter;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final c = _filterColor(filter, h);
    return Semantics(
      button: true,
      toggled: on,
      child: Material(
        color: on ? h.surface : h.surface.withValues(alpha: 0.5),
        shape: StadiumBorder(side: BorderSide(color: on ? h.line : h.line.withValues(alpha: 0.5))),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: filter == GraphFilter.inferred
                      ? BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? c : h.muted, width: 1.6))
                      : BoxDecoration(shape: BoxShape.circle, color: on ? c : h.muted.withValues(alpha: 0.4)),
                ),
                const SizedBox(width: 6),
                Text(filter.label, style: Txt.micro(c: on ? h.ink : h.muted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What the focused node is, with a way into its evidence.
class _FocusCard extends StatelessWidget {
  const _FocusCard({required this.node, required this.r, required this.places});
  final GraphNode node;
  final Reconstruction r;
  final PlaceBook places;

  /// The timeline entry that carries this signal, for the evidence sheet.
  TimelineEntry? get _entry {
    if (node.entry != null) return node.entry;
    final s = node.signal;
    if (s == null) return null;
    TimelineEntry? any;
    for (final e in r.entries) {
      if (!e.signalIds.contains(s.id)) continue;
      if (e.basis != EntryBasis.inferred) return e;
      any ??= e;
    }
    return any;
  }

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (Color color, String tag, Color tagColor) = switch (node.type) {
      NodeType.inferred => (h.inferredInk, 'Worked out', h.inferredInk),
      NodeType.conflict => (h.conflictInk, 'Conflict', h.conflictInk),
      _ when node.kind == SignalKind.calendar => (node.color!, 'Planned', h.muted),
      _ => (dark && node.color == Brand.indigo ? h.evidence : node.color!, 'Recorded', h.evidence),
    };
    final time = node.end != null && node.end!.difference(node.time).inMinutes >= 1
        ? '${hm(node.time)} to ${hm(node.end!)}'
        : hm(node.time);
    final extra = switch (node.type) {
      NodeType.moment => '${node.cluster?.signalIds.length ?? 0} signals',
      _ => null,
    };
    final entry = _entry;
    final VoidCallback? open = switch (node.type) {
      NodeType.conflict => () => showConflictSheet(context, node.conflict!, r),
      _ when entry != null => () => showEntrySheet(context, entry, r, places),
      _ => null,
    };
    final title = node.type == NodeType.group ? node.label[0].toUpperCase() + node.label.substring(1) : node.label;

    return Container(
      padding: const EdgeInsets.fromLTRB(Space.x3, 12, 12, 12),
      decoration: BoxDecoration(
        color: h.surface,
        borderRadius: BorderRadius.circular(Radii.row),
        border: Border.all(color: h.line),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.35 : 0.08), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              shape: BoxShape.circle,
              border: node.type == NodeType.inferred ? Border.all(color: color, width: 1.4) : null,
            ),
            child: Icon(node.icon ?? Icons.circle_outlined, size: 20, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: Txt.body(c: h.ink), maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Wrap(
                  spacing: Space.x2,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(time, style: Txt.caption(c: h.muted)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: tagColor.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
                      child: Text(tag, style: Txt.micro(c: tagColor)),
                    ),
                    if (extra != null) Text(extra, style: Txt.caption(c: h.muted)),
                  ],
                ),
              ],
            ),
          ),
          if (open != null) ...[
            const SizedBox(width: Space.x2),
            TextButton(
              onPressed: open,
              style: TextButton.styleFrom(foregroundColor: h.evidence, textStyle: Txt.caption()),
              child: const Text('Evidence'),
            ),
          ],
        ],
      ),
    );
  }
}
