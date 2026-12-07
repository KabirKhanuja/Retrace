import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../data/app_state.dart';
import '../data/digest.dart';
import '../main.dart';
import '../model/signal.dart';
import '../theme/tokens.dart';
import 'widgets/agent_blob.dart';
import 'widgets/home_sections.dart';
import 'moments_screen.dart';
import 'tour.dart';
import 'widgets/brand.dart';
import 'widgets/chime.dart';
import 'widgets/kit.dart';
import 'widgets/photo_gallery.dart';
import 'widgets/week_chart.dart';

class AskScreen extends StatefulWidget {
  const AskScreen({
    super.key,
    required this.onAsk,
    required this.onSources,
    required this.onSettings,
  });
  final VoidCallback onSettings;
  final ValueChanged<String> onAsk;
  final VoidCallback onSources;

  @override
  State<AskScreen> createState() => _AskScreenState();
}

enum _Range { today, twoWeeks }

class _AskScreenState extends State<AskScreen> {
  final ctl = TextEditingController();
  final focus = FocusNode();
  final scrolled = ValueNotifier<bool>(false);
  final speech = SpeechToText();
  bool speechReady = false;
  BlobMode mode = BlobMode.idle;
  double level = 0;
  String heard = '';
  _Range? range;
  Timer? clockTimer;

  @override
  void initState() {
    super.initState();
    // Keeps the greeting and "today" numbers current while the app stays open.
    clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    clockTimer?.cancel();
    speech.cancel();
    ctl.dispose();
    focus.dispose();
    scrolled.dispose();
    super.dispose();
  }

  void _openMoment(Moment m) => widget.onAsk(
    m.cluster.calendarTitle != null
        ? 'What happened during ${m.cluster.calendarTitle} on ${DateFormat('d MMMM yyyy').format(m.day)}'
        : 'Reconstruct ${DateFormat('d MMMM yyyy').format(m.day)}',
  );

  /// Pick any day on a calendar and retrace it straight away.
  Future<void> _pickDay() async {
    final now = AppScope.read(context).clock();
    final today = DateTime(now.year, now.month, now.day);
    final day = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: today,
      initialDate: today,
      helpText: 'Retrace a day',
    );
    if (day == null || !mounted) return;
    widget.onAsk('Reconstruct ${DateFormat('d MMMM yyyy').format(day)}');
  }

  void _submit(String q) {
    if (q.trim().isEmpty) {
      focus.requestFocus();
      return;
    }
    focus.unfocus();
    widget.onAsk(q.trim());
    ctl.clear();
  }

  /// Listening stays open for up to 20 s. Android's recognizer gives up after
  /// a few seconds of silence, so it is restarted until words arrive, the
  /// window closes, or the orb is tapped again.
  DateTime _listenUntil = DateTime(0);
  bool _submitted = false;

  void _stopListening() {
    _listenUntil = DateTime(0);
    speech.stop();
    Chime.stop();
    if (mounted) setState(() => mode = BlobMode.idle);
  }

  void _onSpeechEnded() {
    if (!mounted || mode != BlobMode.listening || _submitted) return;
    if (heard.trim().isNotEmpty) {
      _finish();
    } else if (DateTime.now().isBefore(_listenUntil)) {
      Future.delayed(const Duration(milliseconds: 150), () {
        if (mounted && mode == BlobMode.listening && !_submitted) _listen();
      });
    } else {
      Chime.stop();
      setState(() => mode = BlobMode.idle);
    }
  }

  void _finish() {
    if (_submitted) return;
    _submitted = true;
    _listenUntil = DateTime(0);
    Chime.stop();
    setState(() => mode = BlobMode.thinking);
    Future.delayed(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      setState(() => mode = BlobMode.idle);
      _submit(heard);
    });
  }

  Future<void> _listen() async {
    try {
      await speech.listen(
        onResult: (r) {
          if (!mounted || _submitted) return;
          setState(() => heard = r.recognizedWords);
          if (r.finalResult && heard.trim().isNotEmpty) _finish();
        },
        onSoundLevelChange: (db) => level = ((db + 2) / 12).clamp(0.0, 1.0),
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: false,
          listenMode: ListenMode.dictation,
          localeId: AppScope.read(context).voiceLocale,
          listenFor: _listenUntil.difference(DateTime.now()),
          pauseFor: const Duration(seconds: 5),
        ),
      );
    } catch (_) {
      _onSpeechEnded();
    }
  }

  Future<void> _talk() async {
    if (mode == BlobMode.listening) {
      if (heard.trim().isNotEmpty) {
        speech.stop();
        _finish();
      } else {
        _stopListening();
      }
      return;
    }
    try {
      speechReady =
          speechReady ||
          await speech.initialize(
            onStatus: (s) {
              if (s == 'done' || s == 'notListening') _onSpeechEnded();
            },
            onError: (_) => _onSpeechEnded(),
          );
    } catch (_) {
      speechReady = false;
    }
    if (!mounted) return;
    if (!speechReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Voice is not available here. Type your question instead.',
          ),
        ),
      );
      return;
    }
    _submitted = false;
    _listenUntil = DateTime.now().add(const Duration(seconds: 20));
    setState(() {
      heard = '';
      mode = BlobMode.listening;
    });
    // Play the cue first so the microphone does not pick it up.
    await Chime.start();
    await Future.delayed(const Duration(milliseconds: 260));
    if (!mounted || mode != BlobMode.listening) return;
    await _listen();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final h = Hue.of(context);
    final now = state.clock();
    final greeting = now.hour < 5
        ? 'Up late'
        : now.hour < 12
        ? 'Good morning'
        : now.hour < 17
        ? 'Good afternoon'
        : 'Good evening';

    final today0 = DateTime(now.year, now.month, now.day);
    final range =
        this.range ??
        (state.signals.any((s) => !s.time.isBefore(today0))
            ? _Range.today
            : _Range.twoWeeks);
    final caption = switch (mode) {
      BlobMode.listening =>
        heard.isEmpty ? (_voiceLangs.firstWhere((l) => l.$1 == state.voiceLocale, orElse: () => _voiceLangs.first).$3) : '"$heard"',
      BlobMode.thinking => 'Retracing…',
      BlobMode.idle => 'Touch the orb to talk, in any of these',
    };

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          // Stays put while the page scrolls; a hairline appears once scrolled.
          ValueListenableBuilder<bool>(
            valueListenable: scrolled,
            builder: (_, on, child) => AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              decoration: BoxDecoration(
                color: h.bg,
                border: Border(bottom: BorderSide(color: on ? h.line : h.bg)),
              ),
              child: child,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.page,
                Space.x3,
                Space.page,
                Space.x2,
              ),
              child: Row(
                children: [
                  const RetraceBrand(),
                  const Spacer(),
                  CircleBtn(
                    key: TourKeys.askSettings,
                    icon: Icons.tune_rounded,
                    tooltip: 'Settings',
                    onTap: widget.onSettings,
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.depth == 0) scrolled.value = n.metrics.pixels > 4;
                return false;
              },
              child: ListView(
                padding: const EdgeInsets.only(bottom: Space.tabClearance),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.page,
                      Space.x2,
                      Space.page,
                      0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          DateFormat('EEEE d MMMM').format(now),
                          style: Txt.caption(c: h.muted),
                        ),
                        Text(greeting, style: Txt.title(c: h.ink)),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.x4),
                  Padding(
                    key: TourKeys.askSearch,
                    padding: const EdgeInsets.symmetric(horizontal: Space.page),
                    child: TextField(
                      controller: ctl,
                      focusNode: focus,
                      textInputAction: TextInputAction.search,
                      onSubmitted: _submit,
                      style: Txt.body(c: h.ink),
                      decoration: InputDecoration(
                        hintText: 'What happened last Thursday?',
                        prefixIcon: Icon(Icons.search_rounded, color: h.muted),
                        suffixIcon: Padding(
                          padding: const EdgeInsets.all(6),
                          child: IconButton.filled(
                            style: IconButton.styleFrom(
                              backgroundColor: Brand.orange,
                              foregroundColor: Colors.white,
                            ),
                            tooltip: 'Retrace',
                            onPressed: () => _submit(ctl.text),
                            icon: const Icon(Icons.arrow_forward_rounded),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.x2),
                  _Prompts(
                    key: TourKeys.askPrompts,
                    prompts: _prompts(state, now),
                    onPick: (q) => setState(() {
                      ctl.text = q;
                      ctl.selection = TextSelection.collapsed(offset: q.length);
                    }),
                    onPickDay: _pickDay,
                  ),
                  const SizedBox(height: Space.x3),
                  Center(
                    key: TourKeys.askOrb,
                    child: AgentBlob(mode: mode, level: level, onTap: _talk),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Padding(
                      key: ValueKey(caption),
                      padding: const EdgeInsets.symmetric(horizontal: Space.x5),
                      child: Text(
                        caption,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: mode == BlobMode.idle
                            ? Txt.caption(c: h.muted)
                            : Txt.body(c: h.ink),
                      ),
                    ),
                  ),
                  if (mode == BlobMode.idle) ...[
                    const SizedBox(height: Space.x2),
                    _VoiceLangs(value: state.voiceLocale, onChanged: state.setVoiceLocale),
                  ],
                  const SizedBox(height: Space.x5),
                  ...[
                        if (state.ready && state.signals.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Space.page,
                            ),
                            child: _EmptyCard(
                              onSample: () =>
                                  state.run('Sample day', state.loadSampleDay),
                              onSources: widget.onSources,
                            ),
                          ),
                        _Section(
                          padded: false,
                          title: 'Moments',
                          trailing: state.digest.moments.isEmpty
                              ? null
                              : 'See all ${state.digest.moments.length}',
                          onTap: state.digest.moments.isEmpty
                              ? null
                              : () => openMoments(
                                  context,
                                  state.digest.moments,
                                  _openMoment,
                                ),
                          child: MomentsCarousel(
                            moments: state.digest.moments,
                            onOpen: _openMoment,
                          ),
                        ),
                        _Section(
                          title: range == _Range.today
                              ? 'Today so far'
                              : 'Last 14 days',
                          action: SizedBox(
                            width: 170,
                            child: Segmented<_Range>(
                              value: range,
                              onChanged: (r) => setState(() => this.range = r),
                              items: const [
                                (
                                  value: _Range.today,
                                  label: 'Today',
                                  count: null,
                                  tone: null,
                                ),
                                (
                                  value: _Range.twoWeeks,
                                  label: '14 days',
                                  count: null,
                                  tone: null,
                                ),
                              ],
                            ),
                          ),
                          child: KeyedSubtree(
                            key: TourKeys.askStats,
                            child: _Stats(state: state, range: range),
                          ),
                        ),
                        _Section(
                          padded: false,
                          title: 'Places',
                          child: PlacesRow(
                            places: state.digest.places,
                            onOpen: (p) => widget.onAsk(
                              'Reconstruct ${DateFormat('d MMMM').format(p.last)}',
                            ),
                          ),
                        ),
                        _Section(
                          title: 'Activity',
                          child: Group(
                            padding: const EdgeInsets.all(Space.x3),
                            children: [
                              WeekChart(
                                signals: state.signals,
                                today: now,
                                onRetrace: (d) => widget.onAsk(
                                  'Reconstruct ${DateFormat('d MMMM yyyy').format(d)}',
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(top: Space.x3),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: _pickDay,
                                        icon: const Icon(
                                          Icons.calendar_month_rounded,
                                          size: 18,
                                        ),
                                        label: const Text(
                                          'Pick a day',
                                          maxLines: 1,
                                          softWrap: false,
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: Space.x2),
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: widget.onSources,
                                        icon: const Icon(
                                          Icons.add_rounded,
                                          size: 18,
                                        ),
                                        label: const Text(
                                          'Add sources',
                                          maxLines: 1,
                                          softWrap: false,
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        _Section(
                          title: 'Insights',
                          child: InsightsGroup(d: state.digest),
                        ),
                      ]
                      .animate(interval: 70.ms)
                      .fadeIn(duration: 380.ms, curve: Curves.easeOutCubic)
                      .slideY(
                        begin: 0.06,
                        end: 0,
                        duration: 380.ms,
                        curve: Curves.easeOutCubic,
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

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.child,
    this.trailing,
    this.action,
    this.padded = true,
    this.onTap,
  });
  final String title;
  final String? trailing;
  final VoidCallback? onTap;
  final Widget? action;
  final Widget child;
  final bool padded;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: SizedBox(
                height: 44,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(title, style: Txt.headline(c: h.ink)),
                    ),
                    if (trailing != null)
                      Text(
                        trailing!,
                        style: Txt.caption(
                          c: onTap != null ? Brand.indigo : h.muted,
                        ),
                      ),
                    if (onTap != null)
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: Brand.indigo,
                      ),
                    ?action,
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.x2),
          padded
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.page),
                  child: child,
                )
              : child,
        ],
      ),
    );
  }
}

/// Two or three ready-made questions drawn from what is actually on file.
List<String> _prompts(AppState state, DateTime now) {
  final out = <String>[];
  final today = DateTime(now.year, now.month, now.day);
  final moment = state.digest.moments
      .where((m) => m.cluster.calendarTitle != null)
      .firstOrNull;
  if (moment != null) {
    out.add(
      '${moment.cluster.calendarTitle} on ${DateFormat('d MMM').format(moment.day)}',
    );
  }
  final days = state.digest.days;
  if (days.isNotEmpty) {
    final d = days.first.from;
    final day = DateTime(d.year, d.month, d.day);
    final ago = today.difference(day).inDays;
    out.add(switch (ago) {
      0 => 'What did I do today?',
      1 => 'What did I do yesterday?',
      < 7 => 'What happened last ${DateFormat('EEEE').format(day)}?',
      _ => 'What did I do on ${DateFormat('d MMMM').format(day)}?',
    });
  }
  if (out.length < 3) out.add('Where was I yesterday evening?');
  if (out.length < 3) out.add('What happened last week?');
  return out.take(3).toList();
}

class _Prompts extends StatelessWidget {
  const _Prompts({
    super.key,
    required this.prompts,
    required this.onPick,
    required this.onPickDay,
  });
  final List<String> prompts;
  final ValueChanged<String> onPick;
  final VoidCallback onPickDay;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        itemCount: prompts.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: Space.x2),
        itemBuilder: (_, j) => j == 0
            ? ActionChip(
                avatar: const Icon(
                  Icons.calendar_month_rounded,
                  size: 16,
                  color: Colors.white,
                ),
                label: Text('Pick a day', style: Txt.caption(c: Colors.white)),
                backgroundColor: Brand.indigo,
                side: BorderSide.none,
                shape: const StadiumBorder(),
                onPressed: onPickDay,
              )
            : _chip(h, j - 1),
      ),
    );
  }

  Widget _chip(Hue h, int i) => ActionChip(
    avatar: Icon(Icons.north_west_rounded, size: 15, color: Brand.indigo),
    label: Text(prompts[i], style: Txt.caption(c: h.ink)),
    backgroundColor: h.surface,
    side: BorderSide(color: h.line),
    shape: const StadiumBorder(),
    onPressed: () => onPick(prompts[i]),
  );
}

class _Stats extends StatelessWidget {
  const _Stats({required this.state, required this.range});
  final AppState state;
  final _Range range;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final now = state.clock();
    final today = DateTime(now.year, now.month, now.day);
    final from = range == _Range.today
        ? today
        : today.subtract(const Duration(days: 13));
    final inRange = state.signals
        .where(
          (s) =>
              !s.time.isBefore(from) &&
              s.time.isBefore(today.add(const Duration(days: 1))),
        )
        .toList();
    final places = <String>{
      for (final s in inRange)
        if (s.geo != null)
          state.places.at(s.geo)?.name ??
              '${s.geo!.lat.toStringAsFixed(2)},${s.geo!.lng.toStringAsFixed(2)}'
        else if (s.kind == SignalKind.location && s.place != null)
          s.place!,
    };
    final photoList = inRange
        .where(
          (s) => s.kind == SignalKind.photo || s.kind == SignalKind.screenshot,
        )
        .toList();
    final photos = photoList.length;
    final voice = inRange.where((s) => s.kind == SignalKind.voice).length;

    Widget stat(int n, String label, Color tone, {VoidCallback? onTap}) =>
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CountUp(
                  n,
                  key: ValueKey('$label$n${range.name}'),
                  style: Txt.s(30, w: 760, h: 1.1, ls: -0.8, c: tone),
                ),
                Row(
                  children: [
                    Text(label, style: Txt.caption(c: h.muted)),
                    if (onTap != null)
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: h.muted,
                      ),
                  ],
                ),
              ],
            ),
          ),
        );

    return Group(
      padding: const EdgeInsets.all(Space.x3),
      children: [
        Row(
          children: [
            stat(inRange.length, 'signals', h.ink),
            stat(places.length, 'places', h.evidence),
            stat(
              photos,
              'photos',
              Brand.orange,
              onTap: photos == 0
                  ? null
                  : () => showPhotoGallery(
                      context,
                      photoList,
                      title: range == _Range.today ? 'Today' : 'Last 14 days',
                    ),
            ),
            stat(voice, 'voice', h.inferredInk),
          ],
        ),
      ],
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.onSample, required this.onSources});
  final VoidCallback onSample;
  final VoidCallback onSources;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x5),
      child: Group(
        padding: const EdgeInsets.all(Space.x3),
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Nothing on this phone yet', style: Txt.headline(c: h.ink)),
              const SizedBox(height: Space.x1),
              Text(
                'Load a sample day to try it, or add your own photos, calendar and chats.',
                style: Txt.bodyRegular(c: h.muted),
              ),
              const SizedBox(height: Space.x3),
              Wrap(
                spacing: Space.x2,
                children: [
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Brand.orange,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: onSample,
                    child: const Text('Load sample day'),
                  ),
                  TextButton(
                    onPressed: onSources,
                    child: const Text('Add my own'),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Languages the orb listens in: locale, chip label, and what it says while listening.
const _voiceLangs = [
  ('en_IN', 'English', 'Listening… tap the orb when done'),
  ('hi_IN', 'हिंदी', 'सुन रहा हूँ… बोलकर ऑर्ब दबाएँ'),
  ('mr_IN', 'मराठी', 'ऐकत आहे… बोलून झाल्यावर ऑर्ब दाबा'),
];

class _VoiceLangs extends StatelessWidget {
  const _VoiceLangs({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: Space.x2,
      children: [
        for (final (id, label, _) in _voiceLangs)
          Semantics(
            selected: id == value,
            button: true,
            label: 'Speak in $label',
            child: GestureDetector(
              onTap: () => onChanged(id),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: id == value ? Brand.orange.withValues(alpha: 0.14) : h.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: id == value ? Brand.orange : h.line, width: 1.4),
                ),
                child: Text(label, style: Txt.caption(c: id == value ? const Color(0xFFE2502C) : h.muted)),
              ),
            ),
          ),
      ],
    );
  }
}
