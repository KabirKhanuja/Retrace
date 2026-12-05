import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../model/reconstruction.dart';
import '../../model/signal.dart';
import '../../theme/tokens.dart';
import 'kit.dart';
import 'story_viewer.dart';

sealed class Story {
  const Story(this.time);
  final DateTime time;
}

class OverviewStory extends Story {
  OverviewStory(this.r) : super(r.from);
  final Reconstruction r;
}

class PlaceStory extends Story {
  PlaceStory(this.clusters, this.signals, {required this.focus})
    : super(clusters.first.start);

  /// Neighbouring clusters with the same name are shown as one card.
  final List<EventCluster> clusters;
  final List<Signal> signals;
  final bool focus;

  EventCluster get c => clusters.first;
  DateTime get start => clusters.first.start;
  DateTime get end => clusters.last.end;
  String get name => c.place ?? c.label;
  String? get calendarTitle =>
      clusters.map((c) => c.calendarTitle).whereType<String>().firstOrNull;
  List<Signal> get photos => signals
      .where(
        (s) => s.kind == SignalKind.photo || s.kind == SignalKind.screenshot,
      )
      .toList();
  int get signalCount => signals.length;
}

class ConflictStory extends Story {
  ConflictStory(this.x) : super(x.time);
  final Contradiction x;
}

class SilenceStory extends Story {
  SilenceStory(this.g) : super(g.start);
  final Gap g;
}

/// One idea per card: the overview, each place, each conflict, the longest silence.
List<Story> buildStories(Reconstruction r) {
  final out = <Story>[OverviewStory(r)];
  final rest = <Story>[];
  final groups = <List<EventCluster>>[];
  for (final c in r.clusters) {
    final last = groups.isEmpty ? null : groups.last.last;
    if (last != null && (last.place ?? last.label) == (c.place ?? c.label)) {
      groups.last.add(c);
    } else {
      groups.add([c]);
    }
  }
  for (final g in groups) {
    final sigs = [
      for (final c in g)
        ...c.signalIds.map((id) => r.signals[id]).whereType<Signal>(),
    ]..sort((a, b) => a.time.compareTo(b.time));
    rest.add(
      PlaceStory(
        g,
        sigs,
        focus: g.any(
          (c) => c.calendarTitle != null && c.calendarTitle == r.focusTitle,
        ),
      ),
    );
  }
  rest.addAll(r.contradictions.map(ConflictStory.new));
  if (r.gaps.isNotEmpty) {
    final g = r.gaps.reduce((a, b) => a.length >= b.length ? a : b);
    rest.add(SilenceStory(g));
  }
  rest.sort((a, b) => a.time.compareTo(b.time));
  return out..addAll(rest);
}

class StoryCarousel extends StatefulWidget {
  const StoryCarousel({super.key, required this.r, required this.onConflict});
  final Reconstruction r;
  final ValueChanged<Contradiction> onConflict;

  @override
  State<StoryCarousel> createState() => _StoryCarouselState();
}

class _StoryCarouselState extends State<StoryCarousel> {
  late final PageController pc = PageController(viewportFraction: 0.84);
  int page = 0;

  @override
  void dispose() {
    pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final stories = buildStories(widget.r);
    return Column(
      children: [
        SizedBox(
          height: 208,
          child: PageView.builder(
            controller: pc,
            padEnds: false,
            itemCount: stories.length,
            onPageChanged: (i) => setState(() => page = i),
            itemBuilder: (_, i) => Padding(
              padding: EdgeInsets.only(
                left: i == 0 ? Space.page : Space.x2 + 2,
                right: i == stories.length - 1 ? Space.page : 0,
              ),
              child: _StoryCard(
                story: stories[i],
                onConflict: widget.onConflict,
                onOpen: (st) =>
                    showStory(context, widget.r, st is PlaceStory ? st : null),
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.x3 - 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < stories.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == page ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == page ? h.ink : h.line,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _StoryCard extends StatelessWidget {
  const _StoryCard({
    required this.story,
    required this.onConflict,
    required this.onOpen,
  });
  final Story story;
  final ValueChanged<Contradiction> onConflict;
  final ValueChanged<Story> onOpen;

  Widget _place(PlaceStory p, Color fg, Color soft) {
    final dur = p.end.difference(p.start);
    final photos = p.photos;
    final named = p.c.place != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          p.start == p.end ? hm(p.start) : '${hm(p.start)} – ${hm(p.end)}',
          style: Txt.micro(c: soft),
        ),
        const SizedBox(height: Space.x2),
        Text(
          named && dur.inMinutes > 0
              ? '${durationLabel(dur)} at ${p.name}'
              : p.name,
          style: Txt.title(c: fg),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: Space.x1),
        Text(
          p.calendarTitle ??
              [
                if (photos.isNotEmpty)
                  '${photos.length} ${photos.length == 1 ? 'photo' : 'photos'}',
                if (!named && dur.inMinutes > 0) durationLabel(dur),
                if (photos.isEmpty) '${p.signalCount} signals',
              ].join(', '),
          style: Txt.caption(c: soft),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const Spacer(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final ph in photos.take(3))
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: PhotoThumb(
                  ph,
                  size: 40,
                  radius: 10,
                  border: fg.withValues(alpha: 0.5),
                ),
              ),
            const Spacer(),
            Icon(Icons.play_circle_fill_rounded, color: fg, size: 30),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (story) {
      OverviewStory() => (Brand.navy, Colors.white),
      PlaceStory(:final focus, :final start) =>
        focus ? (Brand.indigo, Colors.white) : partOfDayColors(start),
      ConflictStory() => (Brand.orange, Colors.white),
      SilenceStory() => (Brand.yellow, Brand.navy),
    };
    final soft = fg.withValues(alpha: 0.72);

    final Widget content = switch (story) {
      OverviewStory(:final r) => _overview(r, fg, soft),
      PlaceStory() => _place(story as PlaceStory, fg, soft),
      ConflictStory(:final x) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 16, color: soft),
              const SizedBox(width: 6),
              Text('Conflict at ${hm(x.time)}', style: Txt.micro(c: soft)),
            ],
          ),
          const SizedBox(height: Space.x2),
          Text(
            x.headline,
            style: Txt.headline(c: fg),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          const Spacer(),
          Row(
            children: [
              Text('See how it was resolved', style: Txt.caption(c: fg)),
              const SizedBox(width: 4),
              Icon(Icons.arrow_forward_rounded, size: 16, color: fg),
            ],
          ),
        ],
      ),
      SilenceStory(:final g) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${hm(g.start)} – ${hm(g.end)}', style: Txt.micro(c: soft)),
          const SizedBox(height: Space.x2),
          Text(
            '${durationLabel(g.length)} with no signals',
            style: Txt.title(c: fg),
          ),
          const Spacer(),
          Text(
            'Left blank on purpose. Nothing is guessed here.',
            style: Txt.caption(c: soft),
          ),
        ],
      ),
    };

    return Semantics(
      container: true,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(Radii.card),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: switch (story) {
            ConflictStory(:final x) => () => onConflict(x),
            SilenceStory() => null,
            _ => () => onOpen(story),
          },
          child: Padding(
            padding: const EdgeInsets.all(Space.page),
            child: content,
          ),
        ),
      ),
    );
  }

  Widget _overview(Reconstruction r, Color fg, Color soft) {
    final places = r.clusters.where((c) => c.centroid != null).toList();
    return Stack(
      children: [
        Positioned(
          right: -4,
          bottom: 0,
          width: 150,
          height: 96,
          child: CustomPaint(painter: _RoutePainter(places, fg)),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              DateFormat('EEEE d MMMM').format(r.from),
              style: Txt.micro(c: soft),
            ),
            const SizedBox(height: Space.x2),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                CountUp(
                  places.isEmpty ? r.clusters.length : places.length,
                  style: Txt.s(44, w: 760, h: 1, ls: -1.5, c: fg),
                ),
                const SizedBox(width: 6),
                Text(
                  places.isEmpty
                      ? (r.clusters.length == 1 ? 'moment' : 'moments')
                      : (places.length == 1 ? 'place' : 'places'),
                  style: Txt.headline(c: soft),
                ),
              ],
            ),
            const SizedBox(height: Space.x1),
            Text(
              '${hm(r.from)} – ${hm(r.to.subtract(const Duration(minutes: 1)))}',
              style: Txt.caption(c: soft),
            ),
            const Spacer(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    r.contradictions.isEmpty
                        ? '${r.signals.length} signals, all consistent'
                        : '${r.signals.length} signals, ${r.contradictions.length} don\'t add up',
                    style: Txt.caption(c: fg),
                  ),
                ),
                Icon(Icons.play_circle_fill_rounded, color: fg, size: 30),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// The places of the day as dots joined in order. Solid where both ends are
/// recorded, dashed yellow where the leg between them is inferred.
class _RoutePainter extends CustomPainter {
  _RoutePainter(this.clusters, this.fg);
  final List<EventCluster> clusters;
  final Color fg;

  @override
  void paint(Canvas canvas, Size s) {
    if (clusters.isEmpty) return;
    final lats = clusters.map((c) => c.centroid!.lat),
        lngs = clusters.map((c) => c.centroid!.lng);
    final minLat = lats.reduce((a, b) => a < b ? a : b),
        maxLat = lats.reduce((a, b) => a > b ? a : b);
    final minLng = lngs.reduce((a, b) => a < b ? a : b),
        maxLng = lngs.reduce((a, b) => a > b ? a : b);
    final span = [
      maxLat - minLat,
      maxLng - minLng,
      1e-4,
    ].reduce((a, b) => a > b ? a : b);
    Offset p(EventCluster c) {
      final x = (c.centroid!.lng - minLng) / span,
          y = (maxLat - c.centroid!.lat) / span;
      return Offset(10 + x * (s.width - 20), 10 + y * (s.height - 20));
    }

    final pts = clusters.map(p).toList();
    final dash = Paint()
      ..color = Brand.yellow
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1], b = pts[i];
      final d = (b - a).distance;
      for (var t = 0.0; t < d; t += 8) {
        canvas.drawLine(
          a + (b - a) * (t / d),
          a + (b - a) * ((t + 4).clamp(0, d) / d),
          dash,
        );
      }
    }
    for (var i = 0; i < pts.length; i++) {
      canvas.drawCircle(
        pts[i],
        i == pts.length - 1 ? 6 : 4.5,
        Paint()..color = fg,
      );
    }
  }

  @override
  bool shouldRepaint(_RoutePainter o) => o.clusters != clusters || o.fg != fg;
}

/// Card colours by the time of day the moment began.
(Color, Color) partOfDayColors(DateTime t) => switch (t.hour) {
  < 5 => (Brand.navy, Colors.white),
  < 12 => (const Color(0xFFFFB547), Brand.navy),
  < 17 => (Brand.orange, Colors.white),
  < 21 => (Brand.indigo, Colors.white),
  _ => (const Color(0xFF241D7A), Colors.white),
};
