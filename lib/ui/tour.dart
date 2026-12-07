import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Anchors the tours point at. Each key is placed on exactly one widget.
class TourKeys {
  static final askSearch = GlobalKey(debugLabel: 'askSearch');
  static final askPrompts = GlobalKey(debugLabel: 'askPrompts');
  static final askOrb = GlobalKey(debugLabel: 'askOrb');
  static final askStats = GlobalKey(debugLabel: 'askStats');
  static final askSettings = GlobalKey(debugLabel: 'askSettings');
  static final tabBar = GlobalKey(debugLabel: 'tabBar');

  static final tlStories = GlobalKey(debugLabel: 'tlStories');
  static final tlStrip = GlobalKey(debugLabel: 'tlStrip');
  static final tlRoute = GlobalKey(debugLabel: 'tlRoute');
  static final tlMix = GlobalKey(debugLabel: 'tlMix');
  static final tlFilter = GlobalKey(debugLabel: 'tlFilter');
  static final tlActions = GlobalKey(debugLabel: 'tlActions');

  static final srcPhotos = GlobalKey(debugLabel: 'srcPhotos');
  static final srcCalendar = GlobalKey(debugLabel: 'srcCalendar');
  static final srcLocation = GlobalKey(debugLabel: 'srcLocation');
  static final srcMessages = GlobalKey(debugLabel: 'srcMessages');
  static final srcApps = GlobalKey(debugLabel: 'srcApps');
  static final srcVoice = GlobalKey(debugLabel: 'srcVoice');
}

class TourStep {
  const TourStep({
    required this.tab,
    required this.target,
    required this.title,
    required this.body,
    this.icon,
  });
  final int tab;
  final GlobalKey target;
  final String title;
  final String body;
  final IconData? icon;
}

enum TourKind { welcome, full, ask, timeline, sources }

extension TourKindX on TourKind {
  String get label => switch (this) {
    TourKind.welcome => 'Welcome',
    TourKind.full => 'Full tour',
    TourKind.ask => 'Asking',
    TourKind.timeline => 'Reading a timeline',
    TourKind.sources => 'Adding your data',
  };

  List<TourStep> get steps => switch (this) {
    TourKind.welcome => _welcome,
    TourKind.ask => _ask,
    TourKind.timeline => _timeline,
    TourKind.sources => _sources,
    TourKind.full => [..._ask, ..._timeline, ..._sources],
  };
}

/// First launch: four steps that work before any data is added.
final _welcome = [
  TourStep(
    tab: 0,
    target: TourKeys.askSearch,
    icon: Icons.search_rounded,
    title: 'Ask about any moment',
    body: 'Type a day or an event, like "last Thursday" or "26 Nov".',
  ),
  TourStep(
    tab: 0,
    target: TourKeys.askOrb,
    icon: Icons.mic_rounded,
    title: 'Or just say it',
    body: 'Touch the orb and ask out loud.',
  ),
  TourStep(
    tab: 0,
    target: TourKeys.tabBar,
    icon: Icons.layers_outlined,
    title: 'Bring your days in',
    body:
        'Sources reads photos, calendar, recordings and screen time. Everything stays on this phone.',
  ),
  TourStep(
    tab: 0,
    target: TourKeys.askSettings,
    icon: Icons.tune_rounded,
    title: 'Answers and guides',
    body:
        'Gemini answers your questions out of the box. To use your own AI key or model, or keep answers on this phone, open Settings, Answers. Every guide lives here too.',
  ),
];

final _ask = [
  TourStep(
    tab: 0,
    target: TourKeys.askSearch,
    icon: Icons.search_rounded,
    title: 'Ask about any moment',
    body:
        'Type a day, an event or a time. "Last Thursday", "26 Nov", "the project review".',
  ),
  TourStep(
    tab: 0,
    target: TourKeys.askPrompts,
    icon: Icons.north_west_rounded,
    title: 'Or tap a suggestion',
    body: 'Built from what is on your phone. Tap one, then the arrow.',
  ),
  TourStep(
    tab: 0,
    target: TourKeys.askOrb,
    icon: Icons.mic_rounded,
    title: 'Talk instead',
    body: 'Touch the orb and ask out loud. Touch it again when you are done.',
  ),
  TourStep(
    tab: 0,
    target: TourKeys.askSettings,
    icon: Icons.auto_awesome_rounded,
    title: 'Who answers',
    body:
        'Gemini, built in, looks at a few photos and your timeline to answer. Add your own key or model, or keep it all on the phone, in Settings, Answers.',
  ),
  TourStep(
    tab: 0,
    target: TourKeys.askStats,
    icon: Icons.insights_rounded,
    title: 'Your recent days',
    body: 'Signals, places and photos on file. Tap photos to open the gallery.',
  ),
  TourStep(
    tab: 0,
    target: TourKeys.tabBar,
    icon: Icons.view_carousel_outlined,
    title: 'Three places',
    body: 'Ask, Timeline for the answer, Sources for your data.',
  ),
];

final _timeline = [
  TourStep(
    tab: 1,
    target: TourKeys.tlStories,
    icon: Icons.auto_stories_outlined,
    title: 'The day in cards',
    body: 'Swipe through where you were, what clashed and what went quiet.',
  ),
  TourStep(
    tab: 1,
    target: TourKeys.tlStrip,
    icon: Icons.swipe_rounded,
    title: 'Scrub through time',
    body: 'Drag along the strip to see where you were at any minute.',
  ),
  TourStep(
    tab: 1,
    target: TourKeys.tlRoute,
    icon: Icons.map_outlined,
    title: 'Your route',
    body: 'Every stop, in order. Tap the map to expand it and explore.',
  ),
  TourStep(
    tab: 1,
    target: TourKeys.tlMix,
    icon: Icons.photo_library_outlined,
    title: 'What it was built from',
    body: 'Tap a colour to see that source. Tap the photos to open them.',
  ),
  TourStep(
    tab: 1,
    target: TourKeys.tlFilter,
    icon: Icons.verified_outlined,
    title: 'Recorded or guessed',
    body:
        'Recorded comes straight from a source. Inferred is worked out, with a reason. Conflicts show where sources disagree.',
  ),
  TourStep(
    tab: 1,
    target: TourKeys.tlActions,
    icon: Icons.ios_share_rounded,
    title: 'Search and export',
    body:
        'Find a place or event in this timeline, or share it as a PDF report.',
  ),
];

final _sources = [
  TourStep(
    tab: 2,
    target: TourKeys.srcPhotos,
    icon: Icons.photo_outlined,
    title: 'Photos',
    body: 'Scan a day. Each photo carries when and where it was taken.',
  ),
  TourStep(
    tab: 2,
    target: TourKeys.srcCalendar,
    icon: Icons.event_outlined,
    title: 'Calendar',
    body:
        'Connect reads every calendar synced to this phone: Google, Outlook and others.',
  ),
  TourStep(
    tab: 2,
    target: TourKeys.srcApps,
    icon: Icons.phone_android_rounded,
    title: 'Screen time',
    body: 'Which apps you used and when. Allow usage access once, then Import.',
  ),
  TourStep(
    tab: 2,
    target: TourKeys.srcLocation,
    icon: Icons.place_outlined,
    title: 'Location history',
    body:
        'Phone Settings, Location, Timeline, Export. Then Import that file here.',
  ),
  TourStep(
    tab: 2,
    target: TourKeys.srcMessages,
    icon: Icons.chat_bubble_outline_rounded,
    title: 'WhatsApp chats',
    body:
        'In a chat: menu, More, Export chat, Without media. Save it, then Import here.',
  ),
  TourStep(
    tab: 2,
    target: TourKeys.srcVoice,
    icon: Icons.mic_none_rounded,
    title: 'Voice',
    body: 'Import recordings already on your phone, or record a note now.',
  ),
];

/// Runs a coach-mark tour: dims the screen, cuts a spotlight around each
/// target and shows a card with "2 / 5", Back, Next and Skip.
class TourRunner {
  TourRunner(this.context, {required this.goTab});
  final BuildContext context;
  final Future<void> Function(int tab) goTab;

  OverlayEntry? _entry;
  late List<TourStep> _steps;
  int _i = 0;
  Rect? _rect;
  Completer<void>? _done;

  bool get running => _entry != null;

  Future<void> start(TourKind kind) async {
    if (running) return;
    _steps = kind.steps;
    _i = 0;
    _done = Completer();
    _entry = OverlayEntry(builder: _build);
    Overlay.of(context).insert(_entry!);
    await _show(0, 1);
    return _done!.future;
  }

  Future<void> _show(int i, int dir) async {
    // Skip steps whose widget is not on screen (e.g. no data yet).
    while (i >= 0 && i < _steps.length) {
      final s = _steps[i];
      await goTab(s.tab);
      await Future.delayed(const Duration(milliseconds: 260));
      final ctx = s.target.currentContext;
      if (ctx != null && ctx.mounted) {
        await Scrollable.ensureVisible(
          ctx,
          alignment: 0.3,
          duration: const Duration(milliseconds: 300),
        );
        await Future.delayed(const Duration(milliseconds: 60));
        final box = s.target.currentContext?.findRenderObject() as RenderBox?;
        if (box != null && box.hasSize && box.attached) {
          final o = box.localToGlobal(Offset.zero);
          _i = i;
          _rect = (o & box.size).inflate(8);
          _entry?.markNeedsBuild();
          return;
        }
      }
      i += dir;
    }
    _end();
  }

  void _end() {
    _entry?.remove();
    _entry = null;
    if (!(_done?.isCompleted ?? true)) _done!.complete();
  }

  Widget _build(BuildContext context) {
    final h = Hue.of(context);
    final rect = _rect;
    final size = MediaQuery.of(context).size;
    if (rect == null) return const SizedBox.shrink();
    final s = _steps[_i];
    final below = rect.center.dy < size.height * 0.55;
    final last = _i == _steps.length - 1;
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () {}, // swallow taps behind the tour
              child: TweenAnimationBuilder<Rect?>(
                tween: RectTween(end: rect),
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                builder: (_, r, _) => CustomPaint(painter: _Scrim(r ?? rect)),
              ),
            ),
          ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            left: Space.page,
            right: Space.page,
            top: below ? (rect.bottom + 14).clamp(0, size.height - 260) : null,
            bottom: below
                ? null
                : (size.height - rect.top + 14).clamp(0, size.height - 260),
            child: Container(
              padding: const EdgeInsets.fromLTRB(
                Space.x3,
                Space.x3,
                Space.x3,
                Space.x2,
              ),
              decoration: BoxDecoration(
                color: h.surface,
                borderRadius: BorderRadius.circular(Radii.card),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 30,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (s.icon != null)
                        Container(
                          width: 36,
                          height: 36,
                          margin: const EdgeInsets.only(right: Space.x2),
                          decoration: BoxDecoration(
                            color: Brand.indigo.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(s.icon, size: 19, color: Brand.indigo),
                        ),
                      Expanded(
                        child: Text(s.title, style: Txt.headline(c: h.ink)),
                      ),
                      Text(
                        '${_i + 1} / ${_steps.length}',
                        style: Txt.caption(c: h.muted),
                      ),
                      const SizedBox(width: Space.x2),
                    ],
                  ),
                  const SizedBox(height: Space.x2),
                  Padding(
                    padding: const EdgeInsets.only(right: Space.x2),
                    child: Text(s.body, style: Txt.bodyRegular(c: h.muted)),
                  ),
                  const SizedBox(height: Space.x2),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: (_i + 1) / _steps.length),
                      duration: const Duration(milliseconds: 300),
                      builder: (_, v, _) => LinearProgressIndicator(
                        value: v,
                        minHeight: 4,
                        color: Brand.orange,
                        backgroundColor: h.line,
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.x1),
                  Row(
                    children: [
                      if (!last)
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: _end,
                          child: Text('Skip', style: TextStyle(color: h.muted)),
                        ),
                      const Spacer(),
                      if (_i > 0)
                        TextButton(
                          onPressed: () => _show(_i - 1, -1),
                          child: const Text('Back'),
                        ),
                      const SizedBox(width: Space.x1),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Brand.indigo,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: last ? _end : () => _show(_i + 1, 1),
                        child: Text(last ? 'Done' : 'Next'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Scrim extends CustomPainter {
  _Scrim(this.hole);
  final Rect hole;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      Path()
        ..addRRect(RRect.fromRectAndRadius(hole, const Radius.circular(22))),
    );
    canvas.drawPath(
      path,
      Paint()..color = const Color(0xFF0B0930).withValues(alpha: 0.72),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(hole, const Radius.circular(22)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Brand.yellow,
    );
  }

  @override
  bool shouldRepaint(_Scrim o) => o.hole != hole;
}
