import 'package:flutter/material.dart';

import '../../engine/reconstructor.dart';
import '../../model/reconstruction.dart';
import '../../model/signal.dart';
import '../../theme/tokens.dart';
import 'common.dart';

enum TimelineFilter { all, evidence, inferred, conflicts }

/// One row in the rendered timeline.
sealed class TimelineItem {
  const TimelineItem(this.time, this.order);
  final DateTime time;
  final int order; // tie-break at equal times
}

class ClusterHeaderItem extends TimelineItem {
  ClusterHeaderItem(this.cluster) : super(cluster.start, 0);
  final EventCluster cluster;
}

class EntryItem extends TimelineItem {
  EntryItem(this.entry) : super(entry.time, 1 + entry.basis.index);
  final TimelineEntry entry;
}

class ConflictItem extends TimelineItem {
  ConflictItem(this.conflict) : super(conflict.time, 5);
  final Contradiction conflict;
}

class GapItem extends TimelineItem {
  GapItem(this.gap) : super(gap.start.add(const Duration(seconds: 1)), 6);
  final Gap gap;
}

List<TimelineItem> buildItems(Reconstruction r, TimelineFilter f) {
  final items = <TimelineItem>[
    if (f == TimelineFilter.all) ...r.clusters.map(ClusterHeaderItem.new),
    for (final e in r.entries)
      if (f == TimelineFilter.all ||
          (f == TimelineFilter.evidence && e.basis == EntryBasis.evidence) ||
          (f == TimelineFilter.inferred && e.basis == EntryBasis.inferred) ||
          (f == TimelineFilter.conflicts && e.contested))
        EntryItem(e),
    if (f == TimelineFilter.all || f == TimelineFilter.conflicts) ...r.contradictions.map(ConflictItem.new),
    if (f == TimelineFilter.all) ...r.gaps.map(GapItem.new),
  ];
  items.sort((a, b) {
    final t = a.time.compareTo(b.time);
    return t != 0 ? t : a.order.compareTo(b.order);
  });
  return items;
}

const double _timeCol = 56;
const double _railCol = 28;

/// Three-column grid shared by every row: time | rail | content.
class _Grid extends StatelessWidget {
  const _Grid({required this.time, required this.rail, required this.child, this.top = Space.x2, this.bottom = Space.x3});
  final Widget time;
  final Widget rail;
  final Widget child;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: _timeCol,
            child: Padding(padding: EdgeInsets.only(top: top + 2), child: time),
          ),
          SizedBox(width: _railCol, child: rail),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: top, bottom: bottom, left: Space.x2),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

/// Vertical rail with an optional marker. Dashed where the line is a guess.
class _Rail extends StatelessWidget {
  const _Rail({this.marker, this.dashed = false});
  final Widget? marker;
  final bool dashed;
  static const double markerTop = Space.x2 + 2;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        Positioned.fill(
            child: CustomPaint(painter: _RailPainter(color: dashed ? l.ochre.withValues(alpha: 0.7) : l.line, dashed: dashed)),
          ),
        if (marker != null) Positioned(top: markerTop, child: marker!),
      ],
    );
  }
}

class _RailPainter extends CustomPainter {
  _RailPainter({required this.color, required this.dashed});
  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size s) {
    final x = s.width / 2;
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    if (!dashed) {
      canvas.drawLine(Offset(x, 0), Offset(x, s.height), p);
      return;
    }
    for (var y = 0.0; y < s.height; y += 7) {
      canvas.drawLine(Offset(x, y), Offset(x, (y + 3.5).clamp(0, s.height)), p);
    }
  }

  @override
  bool shouldRepaint(_RailPainter o) => o.color != color || o.dashed != dashed;
}

String _hm(DateTime t) => Reconstructor.hm(t);

class ClusterHeaderRow extends StatelessWidget {
  const ClusterHeaderRow(this.c, {super.key});
  final EventCluster c;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    final t = Theme.of(context).textTheme;
    final sameTime = c.start == c.end;
    return Padding(
      padding: const EdgeInsets.only(top: Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(color: l.ink.withValues(alpha: 0.85), thickness: 1, height: 1),
          _Grid(
            top: Space.x2,
            bottom: Space.x2,
            time: Text(sameTime ? _hm(c.start) : '${_hm(c.start)}\n${_hm(c.end)}',
                style: Fonts.mono(12, weight: FontWeight.w500).copyWith(color: l.ink)),
            rail: const _Rail(),
            child: Semantics(
              header: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.place ?? c.label, style: t.headlineSmall),
                  if (c.calendarTitle != null && c.calendarTitle != c.label) ...[
                    const SizedBox(height: Space.x1),
                    Text('Overlaps "${c.calendarTitle}"', style: t.bodySmall),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class EntryRow extends StatelessWidget {
  const EntryRow(this.e, {super.key, required this.onTap});
  final TimelineEntry e;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    final t = Theme.of(context).textTheme;
    final inferred = e.basis == EntryBasis.inferred;
    final tone = inferred ? l.ochre : l.ink;
    final basisWord = switch (e.basis) {
      EntryBasis.evidence => 'Evidence',
      EntryBasis.scheduled => 'Planned',
      EntryBasis.inferred => 'Inferred',
    };
    final source = e.kind?.label;
    final timeText = e.end != null ? '${_hm(e.time)}\n${_hm(e.end!)}' : _hm(e.time);

    return Semantics(
      button: true,
      label: '$basisWord, ${e.timeQualifier ?? ''} ${_hm(e.time)}, ${e.label}'
          '${e.contested ? ', contested' : ''}, confidence ${(e.confidence * 100).round()} percent',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: _Grid(
          time: Text(timeText,
              style: Fonts.mono(13, weight: FontWeight.w500).copyWith(color: inferred ? l.ochre : l.ink)),
          rail: _Rail(marker: BasisMarker(basis: e.basis, contested: e.contested), dashed: inferred),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                e.label,
                style: inferred
                    ? Fonts.serif(17, weight: 440, italic: true, height: 1.3).copyWith(color: l.ink)
                    : t.titleMedium,
              ),
              if (e.detail != null) ...[
                const SizedBox(height: 2),
                Text(e.detail!, style: t.bodySmall, maxLines: 3, overflow: TextOverflow.ellipsis),
              ],
              const SizedBox(height: Space.x2),
              Wrap(
                spacing: Space.x3,
                runSpacing: Space.x1,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    [
                      basisWord.toUpperCase(),
                      if (e.timeQualifier != null) e.timeQualifier!.toUpperCase(),
                      if (source != null && !inferred) source.toUpperCase(),
                    ].join('   '),
                    style: Fonts.label().copyWith(color: inferred ? l.ochre : l.muted),
                  ),
                  ConfidenceMeter(e.confidence, color: tone),
                  if (e.contested)
                    Text('CONTESTED', style: Fonts.label().copyWith(color: l.conflict)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ConflictRow extends StatelessWidget {
  const ConflictRow(this.x, {super.key});
  final Contradiction x;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    final kind = switch (x.kind) {
      ContradictionKind.clock => 'Clock',
      ContradictionKind.location => 'Location',
      ContradictionKind.travel => 'Travel',
    };
    return Semantics(
      container: true,
      label: 'Conflict at ${_hm(x.time)}. ${x.title}. ${x.explanation} Resolution: ${x.resolution}',
      excludeSemantics: true,
      child: _Grid(
        time: Text(_hm(x.time), style: Fonts.mono(13, weight: FontWeight.w500).copyWith(color: l.conflict)),
        rail: const _Rail(marker: BasisMarker(basis: null)),
        child: Container(
          padding: const EdgeInsets.fromLTRB(Space.x3, Space.x2, Space.x3, Space.x3),
          decoration: BoxDecoration(
            color: l.conflict.withValues(alpha: 0.06),
            border: Border(left: BorderSide(color: l.conflict, width: 2)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('CONFLICT   ${kind.toUpperCase()}', style: Fonts.label().copyWith(color: l.conflict)),
              const SizedBox(height: Space.x1),
              Text(x.title, style: Fonts.sans(15, weight: 600).copyWith(color: l.ink)),
              const SizedBox(height: Space.x1),
              Text(x.explanation, style: Fonts.sans(14).copyWith(color: l.ink)),
              const SizedBox(height: Space.x2),
              Text('RESOLUTION', style: Fonts.label().copyWith(color: l.muted)),
              const SizedBox(height: 2),
              Text(x.resolution, style: Fonts.sans(14).copyWith(color: l.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

class GapRow extends StatelessWidget {
  const GapRow(this.g, {super.key});
  final Gap g;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    final m = g.length.inMinutes;
    final len = m < 60 ? '$m min' : '${m ~/ 60} h${m % 60 == 0 ? '' : ' ${m % 60} min'}';
    return _Grid(
      top: Space.x3,
      bottom: Space.x4,
      time: const SizedBox.shrink(),
      rail: const _Rail(dashed: true),
      child: Text(
        'No signals for $len, ${_hm(g.start)} to ${_hm(g.end)}. Nothing is guessed here.',
        style: Fonts.sans(14).copyWith(color: l.muted),
      ),
    );
  }
}

/// Stagger-in reveal used on first paint. Plain fade + 8px rise, no overshoot.
class Reveal extends StatelessWidget {
  const Reveal({super.key, required this.animation, required this.index, required this.child});
  final Animation<double> animation;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final start = (index * 0.035).clamp(0.0, 0.6);
    final a = CurvedAnimation(parent: animation, curve: Interval(start, (start + 0.4).clamp(0, 1), curve: Curves.easeOutCubic));
    return AnimatedBuilder(
      animation: a,
      builder: (_, c) => Opacity(
        opacity: a.value,
        child: Transform.translate(offset: Offset(0, 8 * (1 - a.value)), child: c),
      ),
      child: child,
    );
  }
}

/// The key, in the same glyphs as the rail.
class BasisKey extends StatelessWidget {
  const BasisKey({super.key});

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    Widget item(EntryBasis? b, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
          BasisMarker(basis: b, size: 10),
          const SizedBox(width: Space.x1),
          Text(text, style: Fonts.sans(13).copyWith(color: l.muted)),
        ]);
    return Wrap(
      spacing: Space.x3,
      runSpacing: Space.x1,
      children: [
        item(EntryBasis.evidence, 'Recorded on device'),
        item(EntryBasis.scheduled, 'Planned'),
        item(EntryBasis.inferred, 'Inferred'),
        item(null, 'Conflict'),
      ],
    );
  }
}
