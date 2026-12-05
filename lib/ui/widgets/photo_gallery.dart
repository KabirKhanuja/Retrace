import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../model/signal.dart';
import '../../theme/tokens.dart';
import 'kit.dart';

/// Opens a full-screen gallery of [photos] (photos and screenshots), grouped
/// by day, with a swipeable viewer.
Future<void> showPhotoGallery(BuildContext context, List<Signal> photos, {required String title}) {
  final sorted = [...photos]..sort((a, b) => a.time.compareTo(b.time));
  return Navigator.of(context).push(MaterialPageRoute(builder: (_) => _Gallery(photos: sorted, title: title)));
}

class _Gallery extends StatelessWidget {
  const _Gallery({required this.photos, required this.title});
  final List<Signal> photos;
  final String title;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final days = <DateTime, List<int>>{};
    for (var i = 0; i < photos.length; i++) {
      final t = photos[i].time;
      days.putIfAbsent(DateTime(t.year, t.month, t.day), () => []).add(i);
    }
    final multi = days.length > 1;
    return Scaffold(
      backgroundColor: h.bg,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: h.bg,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(icon: Icon(Icons.arrow_back_rounded, color: h.ink), onPressed: () => Navigator.pop(context)),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Txt.headline(c: h.ink)),
                Text('${photos.length} ${photos.length == 1 ? 'photo' : 'photos'}', style: Txt.caption(c: h.muted)),
              ],
            ),
          ),
          for (final e in days.entries) ...[
            if (multi)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(Space.page, Space.x3, Space.page, Space.x1),
                sliver: SliverToBoxAdapter(child: Text(DateFormat('EEEE d MMMM').format(e.key), style: Txt.body(c: h.ink))),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(Space.page, Space.x1, Space.page, Space.x1),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 4, crossAxisSpacing: 4),
                delegate: SliverChildBuilderDelegate(
                  childCount: e.value.length,
                  (context, j) {
                    final i = e.value[j];
                    return GestureDetector(
                      onTap: () => Navigator.of(context).push(PageRouteBuilder(
                        opaque: false,
                        pageBuilder: (_, a, _) => FadeTransition(opacity: a, child: _Viewer(photos: photos, start: i)),
                      )),
                      child: Hero(
                        tag: 'g-${photos[i].id}',
                        child: LayoutBuilder(builder: (_, box) => PhotoThumb(photos[i], size: box.maxWidth, radius: 10)),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: Space.x5)),
        ],
      ),
    );
  }
}

class _Viewer extends StatefulWidget {
  const _Viewer({required this.photos, required this.start});
  final List<Signal> photos;
  final int start;

  @override
  State<_Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<_Viewer> {
  late final ctl = PageController(initialPage: widget.start);
  late int at = widget.start;

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.photos[at];
    final where = s.place ?? (s.geo != null ? '${s.geo!.lat.toStringAsFixed(4)}, ${s.geo!.lng.toStringAsFixed(4)}' : null);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: ctl,
            itemCount: widget.photos.length,
            onPageChanged: (i) => setState(() => at = i),
            itemBuilder: (_, i) {
              final p = widget.photos[i];
              final path = p.mediaPath;
              final ok = path != null && !kIsWeb && File(path).existsSync();
              return Hero(
                tag: 'g-${p.id}',
                child: InteractiveViewer(
                  maxScale: 4,
                  child: Center(
                    child: ok
                        ? Image.file(File(path), fit: BoxFit.contain)
                        : PhotoThumb(p, size: MediaQuery.of(context).size.width, radius: 0),
                  ),
                ),
              );
            },
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(Space.x1),
              child: Row(
                children: [
                  IconButton(icon: const Icon(Icons.close_rounded, color: Colors.white), onPressed: () => Navigator.pop(context)),
                  const Spacer(),
                  Text('${at + 1} of ${widget.photos.length}', style: Txt.caption(c: Colors.white70)),
                  const SizedBox(width: Space.x3),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(Space.page, Space.x5, Space.page, MediaQuery.of(context).padding.bottom + Space.x3),
              decoration: const BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xCC000000)]),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(DateFormat('EEE d MMM, h:mm a').format(s.time), style: Txt.headline(c: Colors.white)),
                  if (where != null) Text(where, style: Txt.caption(c: Colors.white70)),
                  if (s.kind == SignalKind.screenshot) Text('Screenshot', style: Txt.caption(c: Colors.white70)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
