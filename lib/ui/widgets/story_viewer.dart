import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../model/reconstruction.dart';
import '../../model/signal.dart';
import '../../theme/tokens.dart';
import 'kit.dart';
import 'story_cards.dart';

/// Plays a moment (or the whole day) as full-screen stories: a title card,
/// then every photo and signal in order. Tap right or left to move, hold to
/// pause, swipe down to close.
Future<void> showStory(BuildContext context, Reconstruction r, PlaceStory? place) {
  final signals = place?.signals ?? ([...r.signals.values]..sort((a, b) => a.time.compareTo(b.time)));
  final start = place?.start ?? r.from;
  final end = place?.end ?? r.to.subtract(const Duration(minutes: 1));
  final title = place == null ? DateFormat('EEEE d MMMM').format(r.from) : place.name;
  final (bg, fg) = place == null ? (Brand.navy, Colors.white) : partOfDayColors(place.start);
  return Navigator.of(context).push(PageRouteBuilder(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (_, a, _) => FadeTransition(
      opacity: a,
      child: _StoryViewer(
        signals: signals.where((s) => s.kind != SignalKind.calendar || place != null).toList(),
        title: title,
        subtitle: '${hm(start)} – ${hm(end)}',
        calendar: place?.calendarTitle,
        bg: bg,
        fg: fg,
      ),
    ),
  ));
}

class _StoryViewer extends StatefulWidget {
  const _StoryViewer({required this.signals, required this.title, required this.subtitle, required this.bg, required this.fg, this.calendar});
  final List<Signal> signals;
  final String title;
  final String subtitle;
  final String? calendar;
  final Color bg;
  final Color fg;

  @override
  State<_StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends State<_StoryViewer> with SingleTickerProviderStateMixin {
  late final AnimationController clock = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _next();
    })
    ..forward();
  int i = 0; // 0 is the title card
  double drag = 0;

  int get count => widget.signals.length + 1;

  void _go(int to) {
    if (to < 0) to = 0;
    if (to >= count) {
      Navigator.pop(context);
      return;
    }
    setState(() => i = to);
    clock.forward(from: 0);
  }

  void _next() => _go(i + 1);

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).padding;
    return GestureDetector(
      onTapUp: (d) => d.localPosition.dx < MediaQuery.of(context).size.width * 0.3 ? _go(i - 1) : _next(),
      onLongPressStart: (_) => clock.stop(),
      onLongPressEnd: (_) => clock.forward(),
      onVerticalDragUpdate: (d) => setState(() => drag = (drag + d.delta.dy).clamp(0, 400)),
      onVerticalDragEnd: (_) {
        if (drag > 120) {
          Navigator.pop(context);
        } else {
          setState(() => drag = 0);
        }
      },
      child: Transform.translate(
        offset: Offset(0, drag),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                child: KeyedSubtree(key: ValueKey(i), child: i == 0 ? _titleCard() : _slide(widget.signals[i - 1])),
              ),
              // Progress: one segment per slide, or one bar when there are many.
              Positioned(
                left: Space.x2,
                right: Space.x2,
                top: pad.top + Space.x1,
                child: AnimatedBuilder(
                  animation: clock,
                  builder: (_, _) => count <= 24
                      ? Row(children: [
                          for (var k = 0; k < count; k++)
                            Expanded(
                              child: Container(
                                height: 3,
                                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                                decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                                child: FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: k < i ? 1 : (k == i ? clock.value : 0),
                                  child: Container(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2))),
                                ),
                              ),
                            ),
                        ])
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: (i + clock.value) / count,
                            minHeight: 3,
                            color: Colors.white,
                            backgroundColor: Colors.white24,
                          ),
                        ),
                ),
              ),
              Positioned(
                left: Space.x3,
                right: Space.x1,
                top: pad.top + Space.x3,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.title, style: Txt.body(c: Colors.white), maxLines: 1, overflow: TextOverflow.ellipsis),
                          Text('${i + 1} of $count', style: Txt.micro(c: Colors.white70)),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(Icons.close_rounded, color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _titleCard() {
    final photos = widget.signals.where((s) => s.kind == SignalKind.photo || s.kind == SignalKind.screenshot).length;
    final others = widget.signals.length - photos;
    return Container(
      color: widget.bg,
      padding: const EdgeInsets.all(Space.x4 + 4),
      alignment: Alignment.bottomLeft,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.subtitle, style: Txt.headline(c: widget.fg.withValues(alpha: 0.75))),
          const SizedBox(height: Space.x2),
          Text(widget.title, style: Txt.s(44, w: 780, h: 1.05, ls: -1.4, c: widget.fg)),
          if (widget.calendar != null) ...[
            const SizedBox(height: Space.x2),
            Text(widget.calendar!, style: Txt.headline(c: widget.fg)),
          ],
          const SizedBox(height: Space.x4),
          Text(
            [
              if (photos > 0) '$photos ${photos == 1 ? 'photo' : 'photos'}',
              if (others > 0) '$others other ${others == 1 ? 'signal' : 'signals'}',
            ].join(' and '),
            style: Txt.body(c: widget.fg.withValues(alpha: 0.85)),
          ),
          const SizedBox(height: Space.x5 + Space.x4),
        ],
      ),
    );
  }

  Widget _slide(Signal s) {
    final path = s.mediaPath;
    final image = (s.kind == SignalKind.photo || s.kind == SignalKind.screenshot) && path != null && !kIsWeb && File(path).existsSync();
    final caption = Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(Space.x4, Space.x5, Space.x4, MediaQuery.of(context).padding.bottom + Space.x4),
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xB3000000)]),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(DateFormat('h:mm a').format(s.time), style: Txt.title(c: Colors.white)),
            if (s.place != null) Text(s.place!, style: Txt.body(c: Colors.white70)),
          ],
        ),
      ),
    );
    if (image) {
      return Stack(fit: StackFit.expand, children: [
        Image.file(File(path), fit: s.kind == SignalKind.screenshot ? BoxFit.contain : BoxFit.cover, cacheWidth: 1400),
        caption,
      ]);
    }
    final k = kindStyle(s.kind);
    return Container(
      color: Color.alphaBlend(k.color.withValues(alpha: 0.28), const Color(0xFF0E0B2E)),
      padding: const EdgeInsets.all(Space.x4 + 4),
      alignment: Alignment.centerLeft,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: k.color, borderRadius: BorderRadius.circular(20)),
            child: Icon(k.icon, color: Colors.white, size: 32),
          ),
          const SizedBox(height: Space.x4),
          Text(DateFormat('h:mm a').format(s.time), style: Txt.headline(c: Colors.white70)),
          const SizedBox(height: Space.x1),
          Text(s.title, style: Txt.s(30, w: 760, h: 1.15, ls: -0.8, c: Colors.white)),
          if (s.detail != null) ...[
            const SizedBox(height: Space.x2),
            Text(s.detail!, style: Txt.body(c: Colors.white70), maxLines: 6, overflow: TextOverflow.ellipsis),
          ],
          if (s.place != null) ...[
            const SizedBox(height: Space.x2),
            Row(children: [
              const Icon(Icons.place_outlined, size: 18, color: Colors.white70),
              const SizedBox(width: 6),
              Flexible(child: Text(s.place!, style: Txt.body(c: Colors.white70))),
            ]),
          ],
        ],
      ),
    );
  }
}
