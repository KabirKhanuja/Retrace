import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/digest.dart';
import '../model/signal.dart';
import '../theme/tokens.dart';
import 'widgets/kit.dart';
import 'widgets/photo_gallery.dart';

/// Every recent moment, grouped by day, with its photos.
Future<void> openMoments(BuildContext context, List<Moment> moments, ValueChanged<Moment> onOpen) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => MomentsScreen(moments: moments, onOpen: onOpen)));

class MomentsScreen extends StatelessWidget {
  const MomentsScreen({super.key, required this.moments, required this.onOpen});
  final List<Moment> moments;
  final ValueChanged<Moment> onOpen;

  static const _tones = [Brand.indigo, Brand.orange, Brand.yellow, Color(0xFF8A84F0)];

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final days = <DateTime, List<Moment>>{};
    for (final m in moments) {
      days.putIfAbsent(DateTime(m.day.year, m.day.month, m.day.day), () => []).add(m);
    }
    final keys = days.keys.toList()..sort((a, b) => b.compareTo(a));
    var n = 0;
    return Scaffold(
      backgroundColor: h.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.page, Space.x2, Space.page, Space.x5),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: CircleBtn(icon: Icons.arrow_back_rounded, tooltip: 'Back', onTap: () => Navigator.pop(context)),
            ),
            const SizedBox(height: Space.x3),
            Text('${moments.length} moments', style: Txt.caption(c: h.muted)),
            Text('Moments', style: Txt.title(c: h.ink)),
            for (final d in keys) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.x1, Space.x4, 0, Space.x2),
                child: Text(DateFormat('EEEE d MMMM').format(d), style: Txt.headline(c: h.ink)),
              ),
              for (final m in (days[d]!..sort((a, b) => a.cluster.start.compareTo(b.cluster.start))))
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.x3),
                  child: _MomentCard(
                    m: m,
                    tone: _tones[n++ % _tones.length],
                    onOpen: () {
                      Navigator.pop(context);
                      onOpen(m);
                    },
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MomentCard extends StatelessWidget {
  const _MomentCard({required this.m, required this.tone, required this.onOpen});
  final Moment m;
  final Color tone;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final c = m.cluster;
    final title = c.place ?? c.calendarTitle ?? c.label;
    final span = c.start == c.end ? 'at ${hm(c.start)}' : '${hm(c.start)} – ${hm(c.end)}, ${durationLabel(c.end.difference(c.start))}';
    final photos = m.photos;
    return Material(
      color: h.surface,
      borderRadius: BorderRadius.circular(Radii.card),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.card),
          border: Border.all(color: h.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.x3, Space.x3, Space.x2, Space.x2),
                child: Row(
                  children: [
                    Container(width: 4, height: 40, decoration: BoxDecoration(color: tone, borderRadius: BorderRadius.circular(2))),
                    const SizedBox(width: Space.x3 - 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: Txt.body(c: h.ink), maxLines: 1, overflow: TextOverflow.ellipsis),
                          Text(span, style: Txt.caption(c: h.muted)),
                        ],
                      ),
                    ),
                    Text('${m.signalCount} signal${m.signalCount == 1 ? '' : 's'}', style: Txt.caption(c: h.muted)),
                    Icon(Icons.chevron_right_rounded, color: h.muted),
                  ],
                ),
              ),
            ),
            if (photos.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.x3, 0, Space.x3, Space.x3),
                child: _Mosaic(
                  photos: photos,
                  onTap: () => showPhotoGallery(context, photos, title: title),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One large photo and up to two stacked beside it, with a "+N" on the last.
class _Mosaic extends StatelessWidget {
  const _Mosaic({required this.photos, required this.onTap});
  final List<Signal> photos;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: LayoutBuilder(builder: (context, box) {
        const gap = 6.0;
        final w = box.maxWidth;
        if (photos.length == 1) {
          return PhotoThumb(photos[0], size: w, radius: 14).withHeight(w * 0.56);
        }
        final small = (w - gap) / 3;
        final big = w - small - gap;
        final height = small * 2 + gap;
        final extra = photos.length - 3;
        return SizedBox(
          height: height,
          child: Row(
            children: [
              SizedBox(width: big, height: height, child: _cover(photos[0], 14)),
              const SizedBox(width: gap),
              Column(
                children: [
                  SizedBox(width: small, height: small, child: _cover(photos[1], 12)),
                  const SizedBox(height: gap),
                  SizedBox(
                    width: small,
                    height: small,
                    child: photos.length > 2
                        ? Stack(
                            fit: StackFit.expand,
                            children: [
                              _cover(photos[2], 12),
                              if (extra > 0)
                                Container(
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.45),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text('+$extra', style: Txt.headline(c: Colors.white)),
                                ),
                            ],
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ],
          ),
        );
      }),
    );
  }

  Widget _cover(Signal s, double r) => ClipRRect(
        borderRadius: BorderRadius.circular(r),
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: PhotoThumb(s, size: 300, radius: 0),
        ),
      );
}

extension on Widget {
  Widget withHeight(double h) => SizedBox(height: h, child: ClipRRect(borderRadius: BorderRadius.circular(14), child: FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: this)));
}
