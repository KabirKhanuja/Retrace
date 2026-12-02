import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../data/app_state.dart';
import '../main.dart';
import '../model/signal.dart';
import '../theme/tokens.dart';
import 'widgets/agent_blob.dart';
import 'widgets/home_sections.dart';
import 'widgets/kit.dart';
import 'widgets/week_chart.dart';

class AskScreen extends StatefulWidget {
  const AskScreen({super.key, required this.onAsk, required this.onSources});
  final ValueChanged<String> onAsk;
  final VoidCallback onSources;

  @override
  State<AskScreen> createState() => _AskScreenState();
}

enum _Range { today, twoWeeks }

class _AskScreenState extends State<AskScreen> {
  final ctl = TextEditingController();
  final focus = FocusNode();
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
    super.dispose();
  }

  void _submit(String q) {
    if (q.trim().isEmpty) {
      focus.requestFocus();
      return;
    }
    focus.unfocus();
    widget.onAsk(q.trim());
  }

  Future<void> _talk() async {
    if (mode == BlobMode.listening) {
      await speech.stop();
      setState(() => mode = BlobMode.idle);
      return;
    }
    try {
      speechReady = speechReady ||
          await speech.initialize(
            onStatus: (s) {
              if ((s == 'done' || s == 'notListening') && mounted && mode == BlobMode.listening) {
                setState(() => mode = BlobMode.idle);
              }
            },
            onError: (_) {
              if (mounted) setState(() => mode = BlobMode.idle);
            },
          );
    } catch (_) {
      speechReady = false;
    }
    if (!mounted) return;
    if (!speechReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Voice is not available here. Type your question instead.')),
      );
      return;
    }
    setState(() {
      heard = '';
      mode = BlobMode.listening;
    });
    await speech.listen(
      onResult: (r) {
        setState(() => heard = r.recognizedWords);
        if (r.finalResult && heard.trim().isNotEmpty) {
          setState(() => mode = BlobMode.thinking);
          Future.delayed(const Duration(milliseconds: 600), () {
            if (!mounted) return;
            setState(() => mode = BlobMode.idle);
            _submit(heard);
          });
        }
      },
      onSoundLevelChange: (db) => level = ((db + 2) / 12).clamp(0.0, 1.0),
      listenOptions: SpeechListenOptions(
        partialResults: true,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
      ),
    );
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
    final range = this.range ??
        (state.signals.any((s) => !s.time.isBefore(today0)) ? _Range.today : _Range.twoWeeks);
    final caption = switch (mode) {
      BlobMode.listening => heard.isEmpty ? 'Listening…' : '"$heard"',
      BlobMode.thinking => 'Retracing…',
      BlobMode.idle => 'Touch the orb to talk',
    };

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.only(bottom: Space.tabClearance),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, Space.x4, Space.page, 0),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(DateFormat('EEEE d MMMM').format(now), style: Txt.caption(c: h.muted)),
                    Text(greeting, style: Txt.title(c: h.ink)),
                  ],
                ),
                const Spacer(),
                CircleBtn(
                  icon: Theme.of(context).brightness == Brightness.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                  tooltip: 'Switch theme',
                  onTap: () => state.cycleTheme(Theme.of(context).brightness),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.x4),
          Padding(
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
                    style: IconButton.styleFrom(backgroundColor: Brand.orange, foregroundColor: Colors.white),
                    tooltip: 'Retrace',
                    onPressed: () => _submit(ctl.text),
                    icon: const Icon(Icons.arrow_forward_rounded),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.x4),
          Center(child: AgentBlob(mode: mode, level: level, onTap: _talk)),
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
                style: mode == BlobMode.idle ? Txt.caption(c: h.muted) : Txt.body(c: h.ink),
              ),
            ),
          ),
          const SizedBox(height: Space.x5),
          ...[
            if (state.ready && state.signals.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.page),
                child: _EmptyCard(onSample: () => state.run('Sample day', state.loadSampleDay), onSources: widget.onSources),
              ),
            _Section(
              padded: false,
              title: 'Moments',
              trailing: state.digest.moments.isEmpty ? null : '${state.digest.moments.length}',
              child: MomentsCarousel(
                moments: state.digest.moments,
                onOpen: (m) => widget.onAsk(m.cluster.calendarTitle != null
                    ? 'What happened during ${m.cluster.calendarTitle} on ${DateFormat('d MMMM').format(m.day)}'
                    : 'Reconstruct ${DateFormat('d MMMM').format(m.day)}'),
              ),
            ),
            _Section(
              title: range == _Range.today ? 'Today so far' : 'Last 14 days',
              action: SizedBox(
                width: 170,
                child: Segmented<_Range>(
                  value: range,
                  onChanged: (r) => setState(() => this.range = r),
                  items: const [
                    (value: _Range.today, label: 'Today', count: null, tone: null),
                    (value: _Range.twoWeeks, label: '14 days', count: null, tone: null),
                  ],
                ),
              ),
              child: _Stats(state: state, range: range),
            ),
            _Section(
              padded: false,
              title: 'Places',
              child: PlacesRow(
                places: state.digest.places,
                onOpen: (p) => widget.onAsk('Reconstruct ${DateFormat('d MMMM').format(p.last)}'),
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
                    onRetrace: (d) => widget.onAsk('Reconstruct ${DateFormat('d MMMM').format(d)}'),
                  ),
                ],
              ),
            ),
            _Section(title: 'Insights', child: InsightsGroup(d: state.digest)),
          ].animate(interval: 70.ms).fadeIn(duration: 380.ms, curve: Curves.easeOutCubic).slideY(begin: 0.06, end: 0, duration: 380.ms, curve: Curves.easeOutCubic),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.trailing, this.action, this.padded = true});
  final String title;
  final String? trailing;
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
            child: SizedBox(
              height: 44,
              child: Row(children: [
                Expanded(child: Text(title, style: Txt.headline(c: h.ink))),
                if (trailing != null) Text(trailing!, style: Txt.caption(c: h.muted)),
                ?action,
              ]),
            ),
          ),
          const SizedBox(height: Space.x2),
          padded ? Padding(padding: const EdgeInsets.symmetric(horizontal: Space.page), child: child) : child,
        ],
      ),
    );
  }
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
    final from = range == _Range.today ? today : today.subtract(const Duration(days: 13));
    final inRange = state.signals.where((s) => !s.time.isBefore(from) && s.time.isBefore(today.add(const Duration(days: 1)))).toList();
    final places = <String>{
      for (final s in inRange)
        if (s.geo != null) state.places.at(s.geo)?.name ?? '${s.geo!.lat.toStringAsFixed(2)},${s.geo!.lng.toStringAsFixed(2)}'
        else if (s.kind == SignalKind.location && s.place != null) s.place!,
    };
    final photos = inRange.where((s) => s.kind == SignalKind.photo || s.kind == SignalKind.screenshot).length;
    final voice = inRange.where((s) => s.kind == SignalKind.voice).length;

    Widget stat(int n, String label, Color tone) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CountUp(n, key: ValueKey('$label$n${range.name}'), style: Txt.s(30, w: 760, h: 1.1, ls: -0.8, c: tone)),
              Text(label, style: Txt.caption(c: h.muted)),
            ],
          ),
        );

    return Group(
      padding: const EdgeInsets.all(Space.x3),
      children: [
        Row(children: [
          stat(inRange.length, 'signals', h.ink),
          stat(places.length, 'places', h.evidence),
          stat(photos, 'photos', Brand.orange),
          stat(voice, 'voice', h.inferredInk),
        ]),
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
              Text('Load a sample day to try it, or add your own photos, calendar and chats.',
                  style: Txt.bodyRegular(c: h.muted)),
              const SizedBox(height: Space.x3),
              Wrap(spacing: Space.x2, children: [
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Brand.orange, foregroundColor: Colors.white),
                  onPressed: onSample,
                  child: const Text('Load sample day'),
                ),
                TextButton(onPressed: onSources, child: const Text('Add my own')),
              ]),
            ],
          ),
        ],
      ),
    );
  }
}
