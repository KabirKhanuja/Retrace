import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../engine/place_book.dart';
import '../../model/reconstruction.dart';
import '../../model/signal.dart';
import '../../theme/tokens.dart';
import 'kit.dart';

enum Filter { all, evidence, inferred, conflicts }

sealed class Item {
  const Item(this.time, this.order);
  final DateTime time;
  final int order;
}

class HeaderItem extends Item {
  HeaderItem(this.c) : super(c.start, 0);
  final EventCluster c;
}

class EntryItem extends Item {
  EntryItem(this.e) : super(e.time, 1 + e.basis.index);
  final TimelineEntry e;
}

class ConflictItem extends Item {
  ConflictItem(this.x) : super(x.time, 5);
  final Contradiction x;
}

class GapItem extends Item {
  GapItem(this.g) : super(g.start.add(const Duration(seconds: 1)), 6);
  final Gap g;
}

List<Item> buildItems(Reconstruction r, Filter f) {
  final items = <Item>[
    if (f == Filter.all) ...r.clusters.map(HeaderItem.new),
    for (final e in r.entries)
      if (f == Filter.all ||
          (f == Filter.evidence && e.basis == EntryBasis.evidence) ||
          (f == Filter.inferred && e.basis == EntryBasis.inferred) ||
          (f == Filter.conflicts && e.contested))
        EntryItem(e),
    if (f == Filter.all || f == Filter.conflicts) ...r.contradictions.map(ConflictItem.new),
    if (f == Filter.all) ...r.gaps.map(GapItem.new),
  ]..sort((a, b) {
      final t = a.time.compareTo(b.time);
      return t != 0 ? t : a.order.compareTo(b.order);
    });
  return items;
}

const double _timeW = 52;
const double _railW = 22;

class _Rail extends StatelessWidget {
  const _Rail({this.marker, this.dashed = false});
  final Widget? marker;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return SizedBox(
      width: _railW,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned.fill(child: CustomPaint(painter: _RailPainter(dashed ? Brand.yellow : h.line, dashed))),
          if (marker != null) Positioned(top: 3, child: marker!),
        ],
      ),
    );
  }
}

class _RailPainter extends CustomPainter {
  _RailPainter(this.color, this.dashed);
  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final x = s.width / 2;
    if (!dashed) {
      canvas.drawLine(Offset(x, 0), Offset(x, s.height), p);
      return;
    }
    for (var y = 2.0; y < s.height; y += 7) {
      canvas.drawLine(Offset(x, y), Offset(x, (y + 2.5).clamp(0, s.height)), p);
    }
  }

  @override
  bool shouldRepaint(_RailPainter o) => o.color != color || o.dashed != dashed;
}

class HeaderRow extends StatelessWidget {
  const HeaderRow(this.c, {super.key});
  final EventCluster c;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Space.x4, bottom: Space.x2),
      child: Semantics(
        header: true,
        child: Row(
          children: [
            Expanded(child: Text(c.place ?? c.label, style: Txt.headline(c: h.ink))),
            Text(c.start == c.end ? hm(c.start) : '${hm(c.start)} – ${hm(c.end)}', style: Txt.caption(c: h.muted)),
          ],
        ),
      ),
    );
  }
}

class EntryRow extends StatelessWidget {
  const EntryRow(this.e, {super.key, required this.r, required this.onTap});
  final TimelineEntry e;
  final Reconstruction r;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final inferred = e.basis == EntryBasis.inferred;
    final pct = (e.confidence * 100).round();
    final word = switch (e.basis) {
      EntryBasis.evidence => e.kind?.label ?? 'Evidence',
      EntryBasis.scheduled => 'Planned',
      EntryBasis.inferred => 'Inferred',
    };
    final photo = e.kind == SignalKind.photo || e.kind == SignalKind.screenshot
        ? r.signals[e.signalIds.first]
        : null;

    return Semantics(
      button: true,
      label: '$word, ${inferred ? 'around ' : ''}${hm(e.time)}, ${e.label}, $pct percent confident'
          '${e.contested ? ', contested' : ''}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Radii.tile),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: _timeW,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    inferred ? '~${hm(e.time)}' : hm(e.time),
                    style: Txt.caption(c: inferred ? h.inferredInk : h.ink).copyWith(fontVariations: const [FontVariation('wght', 650)]),
                  ),
                ),
              ),
              _Rail(marker: Marker(basis: e.basis, contested: e.contested), dashed: inferred),
              const SizedBox(width: Space.x2 + 2),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: Space.x3 + 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.label, style: Txt.body(c: inferred ? h.inferredInk : h.ink)),
                            const SizedBox(height: 3),
                            Text.rich(
                              TextSpan(children: [
                                TextSpan(text: '$word   '),
                                TextSpan(
                                  text: '$pct%',
                                  style: TextStyle(color: inferred ? h.inferredInk : h.evidence, fontVariations: const [FontVariation('wght', 700)]),
                                ),
                                if (e.contested)
                                  TextSpan(text: '   Contested', style: TextStyle(color: h.conflictInk, fontVariations: const [FontVariation('wght', 650)])),
                              ]),
                              style: Txt.caption(c: h.muted),
                            ),
                          ],
                        ),
                      ),
                      if (photo != null) ...[
                        const SizedBox(width: Space.x2),
                        PhotoThumb(photo, size: 44),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ConflictRow extends StatelessWidget {
  const ConflictRow(this.x, {super.key, required this.onTap});
  final Contradiction x;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: _timeW,
            child: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(hm(x.time), style: Txt.caption(c: h.conflictInk).copyWith(fontVariations: const [FontVariation('wght', 650)])),
            ),
          ),
          const _Rail(marker: Padding(padding: EdgeInsets.only(top: 11), child: Marker(basis: null))),
          const SizedBox(width: Space.x2 + 2),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: Space.x3 + 2),
              child: Material(
                color: Brand.orange.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(Radii.tile),
                child: InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(Radii.tile),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Conflict', style: Txt.micro(c: h.conflictInk)),
                              const SizedBox(height: 2),
                              Text(x.headline, style: Txt.body(c: h.ink)),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: h.conflictInk),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class GapRow extends StatelessWidget {
  const GapRow(this.g, {super.key});
  final Gap g;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: _timeW),
          const _Rail(dashed: true),
          const SizedBox(width: Space.x2 + 2),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.x2 + 2),
              child: Text('${durationLabel(g.length)} with no signals', style: Txt.caption(c: h.muted)),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ sheets

Future<void> showEntrySheet(BuildContext context, TimelineEntry e, Reconstruction r, PlaceBook places) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.66,
        maxChildSize: 0.95,
        builder: (context, scroll) => _EntrySheet(e: e, r: r, places: places, scroll: scroll),
      ),
    );

Future<void> showConflictSheet(BuildContext context, Contradiction x, Reconstruction r) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        final h = Hue.of(context);
        return Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.x5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Conflict at ${hm(x.time)}', style: Txt.caption(c: h.conflictInk)),
              const SizedBox(height: Space.x1),
              Text(x.title, style: Txt.title(c: h.ink)),
              const SizedBox(height: Space.x3),
              Group(padding: const EdgeInsets.all(Space.x3), children: [
                Text(x.explanation, style: Txt.bodyRegular(c: h.ink)),
              ]),
              const SizedBox(height: Space.x3),
              Text('How Retrace resolved it', style: Txt.caption(c: h.muted)),
              const SizedBox(height: Space.x1),
              Group(padding: const EdgeInsets.all(Space.x3), children: [
                Text(x.resolution, style: Txt.bodyRegular(c: h.ink)),
              ]),
            ],
          ),
        );
      },
    );

class _EntrySheet extends StatelessWidget {
  const _EntrySheet({required this.e, required this.r, required this.places, required this.scroll});
  final TimelineEntry e;
  final Reconstruction r;
  final PlaceBook places;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final (word, tone, note) = switch (e.basis) {
      EntryBasis.evidence => ('Evidence', h.evidence, 'Read directly from a file or record on this phone.'),
      EntryBasis.scheduled => ('Planned', h.ink, 'A calendar entry shows intent, not that it happened.'),
      EntryBasis.inferred => ('Inferred', h.inferredInk, 'Reasoning, not a record. Never scored above the evidence it rests on.'),
    };
    final sources = e.signalIds.map((id) => r.signals[id]).whereType<Signal>().toList();
    final when = DateFormat('HH:mm:ss, EEE d MMM');
    final photos = sources.where((s) => s.kind == SignalKind.photo || s.kind == SignalKind.screenshot).toList();

    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.x6),
      children: [
        Row(children: [
          if (e.kind != null) ...[KindTile(e.kind!, size: 36), const SizedBox(width: Space.x2 + 2)],
          Text(word, style: Txt.caption(c: tone).copyWith(fontVariations: const [FontVariation('wght', 700)])),
          if (e.contested) Text('   Contested', style: Txt.caption(c: h.conflictInk)),
        ]),
        const SizedBox(height: Space.x2 + 2),
        Text(e.label, style: Txt.title(c: h.ink)),
        const SizedBox(height: Space.x1),
        Text(
          '${e.timeQualifier != null ? '${_cap(e.timeQualifier!)} ' : ''}${when.format(e.time)}'
          '${e.end != null ? ' to ${hm(e.end!)}' : ''}',
          style: Txt.caption(c: h.muted),
        ),
        if (photos.isNotEmpty && photos.first.mediaPath != null) ...[
          const SizedBox(height: Space.x3),
          PhotoThumb(photos.first, size: MediaQuery.sizeOf(context).width - Space.page * 2, radius: Radii.row),
        ],
        const SizedBox(height: Space.x4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('${(e.confidence * 100).round()}%', style: Txt.s(40, w: 760, h: 1, ls: -1.2, c: tone)),
            const SizedBox(width: Space.x2),
            Text('confidence', style: Txt.caption(c: h.muted)),
          ],
        ),
        const SizedBox(height: Space.x1),
        Text(note, style: Txt.caption(c: h.muted)),
        const SizedBox(height: Space.x4),
        Text('Why', style: Txt.caption(c: h.muted)),
        const SizedBox(height: Space.x1),
        Group(padding: const EdgeInsets.all(Space.x3), children: [Text(e.rationale, style: Txt.bodyRegular(c: h.ink))]),
        for (final s in sources) ...[
          const SizedBox(height: Space.x4),
          Text('Source: ${s.kind.label}', style: Txt.caption(c: h.muted)),
          const SizedBox(height: Space.x1),
          Group(children: [
            for (final (k, v) in <(String, String)>[
              ('File', s.origin),
              ('Clock', '${s.timeSource.label} (trusted ${(s.timeSource.reliability * 100).round()}%)'),
              ('Time', when.format(s.time)),
              if (s.end != null) ('Until', when.format(s.end!)),
              if (s.altTime != null) ('Other clock', '${s.altTimeSource?.label ?? 'Unknown'}: ${when.format(s.altTime!)}'),
              if (s.geo != null) ('Location', places.describe(s.geo!)),
              if (s.detail != null) ('Content', s.detail!),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(k, style: Txt.micro(c: h.muted)),
                    const SizedBox(height: 2),
                    SelectableText(v, style: Txt.caption(c: h.ink)),
                  ],
                ),
              ),
          ]),
        ],
      ],
    );
  }

  static String _cap(String s) => s[0].toUpperCase() + s.substring(1);
}
