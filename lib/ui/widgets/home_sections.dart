import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/digest.dart';
import '../../theme/tokens.dart';
import 'kit.dart';

/// Auto-detected events from recent days. One idea per card; tap to retrace.
class MomentsCarousel extends StatelessWidget {
  const MomentsCarousel({super.key, required this.moments, required this.onOpen});
  final List<Moment> moments;
  final ValueChanged<Moment> onOpen;

  static const _tones = [
    (bg: Brand.indigo, fg: Colors.white),
    (bg: Brand.orange, fg: Colors.white),
    (bg: Brand.navy, fg: Colors.white),
    (bg: Brand.yellow, fg: Brand.navy),
  ];

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    if (moments.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Container(
          height: 120,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.card),
            border: Border.all(color: h.line),
            color: h.surface,
          ),
          alignment: Alignment.center,
          child: Text('Moments appear here once Retrace has signals', style: Txt.caption(c: h.muted)),
        ),
      );
    }
    return SizedBox(
      height: 196,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        itemCount: moments.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, i) {
          final m = moments[i];
          final t = _tones[i % _tones.length];
          final c = m.cluster;
          final soft = t.fg.withValues(alpha: 0.72);
          final mins = c.end.difference(c.start);
          return SizedBox(
            width: 248,
            child: Material(
              color: t.bg,
              borderRadius: BorderRadius.circular(Radii.card),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onOpen(m),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Text(DateFormat('EEE d MMM').format(m.day), style: Txt.micro(c: soft)),
                        const Spacer(),
                        Text(hm(c.start), style: Txt.micro(c: soft)),
                      ]),
                      const SizedBox(height: Space.x2 + 2),
                      Text(c.calendarTitle ?? c.place ?? c.label,
                          style: Txt.headline(c: t.fg), maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text(
                        [if (c.calendarTitle != null && c.place != null) c.place!, if (mins.inMinutes > 0) durationLabel(mins)]
                            .join(', '),
                        style: Txt.caption(c: soft),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          for (final p in m.photos.take(3))
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: PhotoThumb(p, size: 36, radius: 9, border: t.fg.withValues(alpha: 0.5)),
                            ),
                          const Spacer(),
                          Text('${m.signalCount} signals', style: Txt.caption(c: soft)),
                          const SizedBox(width: 4),
                          Icon(Icons.arrow_forward_rounded, size: 16, color: t.fg),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class PlacesRow extends StatelessWidget {
  const PlacesRow({super.key, required this.places, required this.onOpen});
  final List<PlaceVisit> places;
  final ValueChanged<PlaceVisit> onOpen;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    if (places.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Text('No places yet. Import location history or scan photos with GPS.', style: Txt.caption(c: h.muted)),
      );
    }
    final maxMin = places.fold<int>(1, (m, p) => p.minutes > m ? p.minutes : m);
    return SizedBox(
      height: 132,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        itemCount: places.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, i) {
          final p = places[i];
          return SizedBox(
            width: 156,
            child: Material(
              color: h.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Radii.row),
                side: BorderSide(color: h.line),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(Radii.row),
                onTap: () => onOpen(p),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: Brand.indigo.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.place_rounded, size: 18, color: h.evidence),
                      ),
                      const Spacer(),
                      Text(p.name, style: Txt.body(c: h.ink), maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text('${durationLabel(Duration(minutes: p.minutes))} total', style: Txt.caption(c: h.muted)),
                      const SizedBox(height: Space.x2),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: p.minutes / maxMin,
                          minHeight: 5,
                          backgroundColor: h.surface2,
                          color: Brand.orange,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class InsightsGroup extends StatelessWidget {
  const InsightsGroup({super.key, required this.d});
  final Digest d;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final total = d.evidence + d.inferred;
    final rows = [
      (Icons.schedule_rounded, Brand.indigo, 'Clocks corrected', d.clockFixes == 0 ? 'None' : '${d.clockFixes}'),
      (Icons.call_split_rounded, Brand.orange, 'Conflicts resolved', d.conflicts == 0 ? 'None' : '${d.conflicts}'),
      (Icons.hourglass_empty_rounded, const Color(0xFFE0A21F), 'Longest silence',
          d.longestGap == null ? 'None' : durationLabel(d.longestGap!.length)),
      (Icons.bolt_rounded, const Color(0xFF1F9E7A), 'Busiest hour',
          d.busiestHour == null ? '–' : '${d.busiestHour.toString().padLeft(2, '0')}:00'),
    ];
    return Column(
      children: [
        Group(
          padding: const EdgeInsets.all(Space.x3),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Text('Recorded vs inferred', style: Txt.caption(c: h.muted)),
                  const Spacer(),
                  Text(total == 0 ? '–' : '${(d.evidence * 100 / total).round()}% recorded', style: Txt.caption(c: h.ink)),
                ]),
                const SizedBox(height: Space.x2),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    height: 12,
                    child: Row(children: [
                      Expanded(flex: total == 0 ? 1 : d.evidence, child: Container(color: total == 0 ? h.surface2 : Brand.indigo)),
                      if (d.inferred > 0) ...[
                        const SizedBox(width: 3),
                        Expanded(flex: d.inferred, child: Container(color: Brand.yellow)),
                      ],
                    ]),
                  ),
                ),
                const SizedBox(height: Space.x2),
                Row(children: [
                  _dot(Brand.indigo),
                  Text(' ${d.evidence} recorded', style: Txt.micro(c: h.muted)),
                  const SizedBox(width: Space.x3),
                  _dot(Brand.yellow),
                  Text(' ${d.inferred} inferred', style: Txt.micro(c: h.muted)),
                ]),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.55,
          padding: EdgeInsets.zero,
          children: [
            for (final (icon, color, title, value) in rows)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: h.surface,
                  borderRadius: BorderRadius.circular(Radii.row),
                  border: Border.all(color: h.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 20, color: color),
                    const Spacer(),
                    Text(value, style: Txt.headline(c: h.ink)),
                    Text(title, style: Txt.caption(c: h.muted)),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _dot(Color c) => Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle));
}
