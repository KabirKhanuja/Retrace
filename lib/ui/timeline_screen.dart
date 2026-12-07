import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/app_state.dart';
import '../engine/engine.dart';
import '../engine/narrator.dart';
import '../main.dart';
import '../model/reconstruction.dart';
import '../model/signal.dart';
import '../theme/tokens.dart';
import 'graph_screen.dart';
import 'report.dart';
import 'tour.dart';
import 'widgets/day_strip.dart';
import 'widgets/kit.dart';
import 'widgets/story_cards.dart';
import 'widgets/timeline_extras.dart';
import 'widgets/timeline_list.dart';
import 'widgets/bring_in.dart';
import 'widgets/day_summary.dart';
import 'widgets/graph_entry_card.dart';
import 'widgets/answer_card.dart';
import '../ai/answer.dart';
import '../ingest/sms.dart';
import '../ingest/device.dart';
import '../ingest/importers.dart';

class TimelineScreen extends StatefulWidget {
  const TimelineScreen({super.key, required this.onAskTab, required this.onSources});
  final VoidCallback onAskTab;
  final VoidCallback onSources;

  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends State<TimelineScreen> {
  Filter filter = Filter.all;
  Reconstruction? shownFor;
  bool searching = false;
  bool exporting = false;
  final searchCtl = TextEditingController();
  String query = '';

  /// Days the bring-in sheet was already offered for; after that the banner
  /// on the timeline is enough.
  final offeredDays = <String>{};

  /// Scrolls the timeline; used to bring a freshly arrived answer into view.
  final scroll = ScrollController();
  bool wasAnswering = false;

  /// Shown when the answer lands while the reader has scrolled away from it.
  bool answerReady = false;

  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      if (answerReady && scroll.offset < 120) setState(() => answerReady = false);
    });
  }

  @override
  void dispose() {
    searchCtl.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _toAnswer() {
    setState(() => answerReady = false);
    scroll.animateTo(0, duration: const Duration(milliseconds: 600), curve: Curves.easeOutCubic);
  }

  /// Notices the moment an answer arrives and, if it is off screen, offers it.
  void _watchAnswer(bool answering, bool hasAnswer) {
    if (wasAnswering && !answering && hasAnswer && scroll.hasClients && scroll.offset > 240) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => answerReady = true);
        Future.delayed(const Duration(seconds: 8), () {
          if (mounted && answerReady) setState(() => answerReady = false);
        });
      });
    }
    if (answering) answerReady = false;
    wasAnswering = answering;
  }

  Future<void> _export(Reconstruction r, String summary) async {
    setState(() => exporting = true);
    try {
      await shareReport(r, summary: summary);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not build the report: $e')));
      }
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  bool _hit(Item it) {
    final q = query.toLowerCase();
    return switch (it) {
      EntryItem(:final e) => '${e.label} ${e.detail ?? ''} ${e.rationale}'.toLowerCase().contains(q),
      ConflictItem(:final x) => '${x.headline} ${x.title} ${x.explanation}'.toLowerCase().contains(q),
      HeaderItem(:final c) => '${c.place ?? ''} ${c.label} ${c.calendarTitle ?? ''}'.toLowerCase().contains(q),
      GapItem() => false,
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final h = Hue.of(context);
    final r = state.current;
    _watchAnswer(state.answering, state.answer != null);
    if (!identical(r, shownFor)) {
      shownFor = r;
      final day = r == null ? null : state.dayToBringIn(r);
      if (day != null && mounted && offeredDays.add(AppState.dayKey(day))) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && identical(state.current, r)) showBringInSheet(context, state, day, r!.signals.length);
        });
      }
      filter = Filter.all;
      searching = false;
      query = '';
      searchCtl.clear();
    }

    final Widget body;
    if (state.reconstructing) {
      body = _Message(
        title: 'Retracing…',
        text: 'Aligning clocks, grouping events and checking for conflicts.',
        child: const Padding(
          padding: EdgeInsets.only(top: Space.x3),
          child: LinearProgressIndicator(minHeight: 3),
        ),
      );
    } else if (state.reconstructError != null) {
      body = _Message(
        title: 'Something went wrong',
        text: '${state.reconstructError}',
        child: FilledButton(onPressed: () => state.ask(state.question!), child: const Text('Try again')),
      );
    } else if (r == null) {
      final days = state.digest.days;
      body = _Message(
        title: 'Nothing retraced yet',
        text: days.isEmpty ? 'Ask about a moment and its timeline appears here.' : 'Pick a recent day, or ask about a specific moment.',
        child: days.isEmpty
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: Space.x2,
                    runSpacing: Space.x2,
                    children: [
                      if (state.signals.isEmpty)
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: Brand.orange, foregroundColor: Colors.white),
                          onPressed: () => state.run('Sample day', state.loadSampleDay),
                          child: const Text('Load sample day'),
                        ),
                      OutlinedButton(onPressed: widget.onAskTab, child: const Text('Ask a question')),
                    ],
                  ),
                  const SizedBox(height: Space.x5),
                  Text('What you will see here', style: Txt.headline(c: h.ink)),
                  const SizedBox(height: Space.x3),
                  const TimelinePreview(),
                ],
              )
            : Group(
                children: [
                  for (final d in days.take(7))
                    ListTile(
                      title: Text(DateFormat('EEEE d MMMM').format(d.from), style: Txt.body(c: h.ink)),
                      subtitle: Text('${d.clusters.length} places, ${d.signals.length} signals', style: Txt.caption(c: h.muted)),
                      trailing: Icon(Icons.chevron_right_rounded, color: h.muted),
                      onTap: () => state.ask('Reconstruct ${DateFormat('d MMMM').format(d.from)}'),
                    ),
                ],
              ),
      );
    } else if (r.isEmpty) {
      // Offer the closest day that does have something on file.
      final counts = <DateTime, int>{};
      for (final s in state.signals) {
        if (s.kind == SignalKind.calendar) continue;
        final d = DateTime(s.time.year, s.time.month, s.time.day);
        counts[d] = (counts[d] ?? 0) + 1;
      }
      DateTime? near;
      for (final d in counts.keys) {
        if (near == null || (d.difference(r.from).abs() < near.difference(r.from).abs())) {
          near = d;
        }
      }
      body = _Message(
        title: 'Nothing on file for ${DateFormat('EEEE d MMMM').format(r.from)}',
        text: near == null
            ? 'Retrace only shows what it can find. Add photos, a calendar or location history that covers this day.'
            : 'Retrace only shows what it can find. The closest day with signals is ${DateFormat('EEEE d MMMM').format(near)}.',
        child: Wrap(
          spacing: Space.x2,
          runSpacing: Space.x2,
          children: [
            if (near != null)
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Brand.orange, foregroundColor: Colors.white),
                onPressed: () => state.ask('Reconstruct ${DateFormat('d MMMM').format(near!)}'),
                child: Text('Show ${DateFormat('EEE d MMM').format(near)} (${counts[near]})'),
              ),
            if (Device.android)
              OutlinedButton.icon(
                icon: const Icon(Icons.photo_outlined, size: 18),
                onPressed: state.busy != null
                    ? null
                    : () async {
                        final n = await Importers(state).photosForDay(r.from);
                        if (n != null && n > 0 && state.question != null) {
                          await state.ask(state.question!);
                        }
                      },
                label: Text('Scan photos from ${DateFormat('d MMM').format(r.from)}'),
              ),
            OutlinedButton(onPressed: widget.onSources, child: const Text('Add sources')),
          ],
        ),
      );
    } else {
      return _content(context, r);
    }

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(Space.page, Space.x4, Space.page, Space.tabClearance),
        children: [
          Text('Timeline', style: Txt.caption(c: h.muted)),
          const SizedBox(height: Space.x5),
          body,
        ],
      ),
    );
  }

  Widget _content(BuildContext context, Reconstruction r) {
    final state = AppScope.read(context);
    final h = Hue.of(context);
    final parsed = Engine.interpret(r.query, now: state.clock());
    final all = buildItems(r, query.isEmpty ? filter : Filter.all);
    final items = query.isEmpty ? all : all.where(_hit).toList();
    final summary = state.answer?.origin == AnswerOrigin.ai ? state.answer!.text.replaceAll('**', '') : LocalNarrator.describe(r);

    return SafeArea(
      bottom: false,
      child: Stack(
        children: [
          CustomScrollView(
            controller: scroll,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.page, Space.x4, Space.page, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(DateFormat('EEE d MMM').format(r.from), style: Txt.caption(c: h.muted)),
                            const SizedBox(height: 2),
                            Text(r.focusTitle ?? 'Your day', style: Txt.title(c: h.ink), maxLines: 2),
                          ],
                        ),
                      ),
                      if (r.signals.isNotEmpty) ...[
                        const SizedBox(width: Space.x2),
                        CircleBtn(
                          icon: Icons.hub_outlined,
                          tooltip: 'Experience graph',
                          onTap: () => GraphScreen.open(context, r, state.places),
                        ),
                      ],
                      const SizedBox(width: Space.x2),
                      CircleBtn(
                        key: TourKeys.tlActions,
                        icon: searching ? Icons.close_rounded : Icons.search_rounded,
                        tooltip: searching ? 'Close search' : 'Search this timeline',
                        onTap: () => setState(() {
                          searching = !searching;
                          if (!searching) {
                            query = '';
                            searchCtl.clear();
                          }
                        }),
                      ),
                      const SizedBox(width: Space.x2),
                      exporting
                          ? const SizedBox.square(
                              dimension: 44,
                              child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2.4)),
                            )
                          : CircleBtn(icon: Icons.ios_share_rounded, tooltip: 'Export as PDF', onTap: () => _export(r, summary)),
                    ],
                  ),
                ),
              ),
              if (searching)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, Space.x3, Space.page, 0),
                    child: TextField(
                      controller: searchCtl,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onChanged: (v) => setState(() => query = v.trim()),
                      decoration: InputDecoration(
                        hintText: 'Search places, events, messages',
                        prefixIcon: Icon(Icons.search_rounded, color: h.muted),
                        filled: true,
                        fillColor: h.surface,
                        contentPadding: const EdgeInsets.symmetric(vertical: 14),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(28),
                          borderSide: BorderSide(color: h.line),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(28),
                          borderSide: BorderSide(color: h.line),
                        ),
                      ),
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.page, Space.x2, Space.page, Space.x3),
                  child: Text(r.focusTitle != null ? 'Matched to your calendar for ${parsed.dateReading}' : 'Read as ${parsed.dateReading}', style: Txt.caption(c: h.muted)),
                ),
              ),
              if (query.isEmpty && state.dayToBringIn(r) != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.x3),
                    child: BringInBanner(
                      day: state.dayToBringIn(r)!,
                      busy: state.busy != null,
                      onTap: () => bringInDay(state, state.dayToBringIn(r)!),
                    ),
                  ),
                ),
              if (query.isEmpty && (state.answering || state.answer != null))
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.x3),
                    child: AnswerCard(r: r, places: state.places, answer: state.answer, answering: state.answering),
                  ),
                ),
              if (query.isEmpty && state.history.length > 1)
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 44,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: Space.page),
                      itemCount: state.history.length - 1,
                      separatorBuilder: (_, _) => const SizedBox(width: Space.x2),
                      itemBuilder: (_, i) {
                        final q = state.history[i + 1];
                        return ActionChip(
                          avatar: Icon(Icons.history_rounded, size: 16, color: h.muted),
                          label: Text(q, style: Txt.caption(c: h.ink)),
                          backgroundColor: h.surface,
                          side: BorderSide(color: h.line),
                          shape: const StadiumBorder(),
                          onPressed: () => state.ask(q),
                        );
                      },
                    ),
                  ),
                ),
              if (query.isEmpty && state.history.length > 1) const SliverToBoxAdapter(child: SizedBox(height: Space.x3)),
              if (query.isEmpty) ...[
                SliverToBoxAdapter(
                  child: StoryCarousel(key: TourKeys.tlStories, r: r, onConflict: (x) => showConflictSheet(context, x, r)),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, Space.x3, Space.page, 0),
                    child: DaySummary(r: r, exporting: exporting, onExport: () => _export(r, summary)),
                  ),
                ),
                if (r.signals.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(Space.page, Space.x3, Space.page, 0),
                      child: GraphEntryCard(r: r, onTap: () => GraphScreen.open(context, r, state.places)),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, Space.x4, Space.page, 0),
                    child: Group(
                      padding: const EdgeInsets.fromLTRB(Space.x3, Space.x2, Space.x3, Space.x3),
                      children: [DayStrip(key: TourKeys.tlStrip, r: r)],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, Space.x3, Space.page, 0),
                    child: GlanceRow(r: r),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, Space.x3, Space.page, 0),
                    child: RouteCard(key: TourKeys.tlRoute, r: r),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, Space.x3, Space.page, 0),
                    child: ConfidenceChart(r: r, places: state.places),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, Space.x3, Space.page, 0),
                    child: SourceMix(key: TourKeys.tlMix, r: r),
                  ),
                ),
                if (Device.android)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(Space.page, Space.x3, Space.page, 0),
                      child: PhoneUseCard(
                        r: r,
                        busy: state.busy != null,
                        onConnect: () async {
                          final n = await Importers(state).screenTime();
                          if (n != null && n > 0 && state.question != null) {
                            await state.ask(state.question!);
                          }
                        },
                      ),
                    ),
                  ),
                if (_people(r).isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(Space.page, Space.x3, Space.page, 0),
                      child: _People(people: _people(r)),
                    ),
                  ),
              ],
              if (query.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, Space.x4, Space.page, Space.x1),
                    child: Segmented<Filter>(
                      key: TourKeys.tlFilter,
                      value: filter,
                      onChanged: (f) => setState(() => filter = f),
                      items: [
                        (value: Filter.all, label: 'All', count: r.entries.length, tone: null),
                        (value: Filter.evidence, label: 'Evidence', count: r.count(EntryBasis.evidence), tone: h.evidence),
                        (value: Filter.inferred, label: 'Inferred', count: r.count(EntryBasis.inferred), tone: h.inferredInk),
                        (value: Filter.conflicts, label: 'Conflicts', count: r.contradictions.length, tone: h.conflictInk),
                      ],
                    ),
                  ),
                ),
              if (filter != Filter.all || query.isNotEmpty) const SliverToBoxAdapter(child: SizedBox(height: Space.x3)),
              if (items.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.page),
                    child: Text(
                      query.isNotEmpty
                          ? 'Nothing matches "$query".'
                          : filter == Filter.conflicts
                          ? 'No conflicts. Every source agrees.'
                          : 'Nothing in this view.',
                      style: Txt.bodyRegular(c: h.muted),
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.tabClearance),
                sliver: SliverList.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) => switch (items[i]) {
                    HeaderItem(:final c) => HeaderRow(c),
                    EntryItem(:final e) => EntryRow(e, r: r, onTap: () => showEntrySheet(context, e, r, AppScope.read(context).places)),
                    ConflictItem(:final x) => ConflictRow(x, onTap: () => showConflictSheet(context, x, r)),
                    GapItem(:final g) => GapRow(g),
                  },
                ),
              ),
            ],
          ),
          Positioned(
            top: Space.x2,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !answerReady,
              child: AnimatedSlide(
                offset: answerReady ? Offset.zero : const Offset(0, -1.6),
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutBack,
                child: AnimatedOpacity(
                  opacity: answerReady ? 1 : 0,
                  duration: const Duration(milliseconds: 250),
                  child: Center(
                    child: _ReadyPill(onTap: _toAnswer, ai: state.answer?.origin == AnswerOrigin.ai),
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

/// "Your answer is ready": floats over the timeline; tap to jump up to it.
class _ReadyPill extends StatelessWidget {
  const _ReadyPill({required this.onTap, required this.ai});
  final VoidCallback onTap;
  final bool ai;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Your answer is ready. Go to the top.',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(Space.x3, 10, Space.x2, 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: ai ? const [Brand.orange, Color(0xFFFF8A4C)] : const [Brand.indigo, Color(0xFF5B54D6)]),
            borderRadius: BorderRadius.circular(30),
            boxShadow: [BoxShadow(color: (ai ? Brand.orange : Brand.indigo).withValues(alpha: 0.35), blurRadius: 20, offset: const Offset(0, 8))],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.auto_awesome_rounded, size: 18, color: Colors.white),
              const SizedBox(width: 8),
              Text('Your answer is ready', style: Txt.body(c: Colors.white)),
              const SizedBox(width: 8),
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), shape: BoxShape.circle),
                child: const Icon(Icons.arrow_upward_rounded, size: 16, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Who appears in the moment's messages: senders of received messages, and "You".
List<({String name, int n})> _people(Reconstruction r) {
  final counts = <String, int>{};
  // Texts from banks, shops and rides are evidence, not people.
  final person = RegExp(r'^(Message from|Sent|Received a message|You )');
  for (final s in r.signals.values.where((s) => s.kind == SignalKind.message && (s.origin != Sms.origin || person.hasMatch(s.title)))) {
    final name = s.title.startsWith('Sent') ? 'You' : (s.detail?.split(':').first.trim() ?? 'Someone');
    counts[name] = (counts[name] ?? 0) + 1;
  }
  return [for (final e in counts.entries) (name: e.key, n: e.value)]..sort((a, b) => b.n.compareTo(a.n));
}

class _People extends StatelessWidget {
  const _People({required this.people});
  final List<({String name, int n})> people;

  static const _tones = [Brand.indigo, Brand.orange, Color(0xFF1F9E7A), Color(0xFFE0A21F), Color(0xFF8A57C7)];

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return Group(
      padding: const EdgeInsets.all(Space.x3),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('People in this moment', style: Txt.caption(c: h.muted)),
            const SizedBox(height: Space.x3 - 4),
            Wrap(
              spacing: Space.x3,
              runSpacing: Space.x2,
              children: [
                for (var i = 0; i < people.length; i++)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: _tones[i % _tones.length],
                        child: Text(people[i].name.characters.first.toUpperCase(), style: Txt.body(c: Colors.white)),
                      ),
                      const SizedBox(width: Space.x2),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(people[i].name, style: Txt.body(c: h.ink)),
                          Text('${people[i].n} message${people[i].n == 1 ? '' : 's'}', style: Txt.micro(c: h.muted)),
                        ],
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.title, required this.text, required this.child});
  final String title;
  final String text;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Txt.title(c: h.ink)),
        const SizedBox(height: Space.x2),
        Text(text, style: Txt.bodyRegular(c: h.muted)),
        const SizedBox(height: Space.x4),
        child,
      ],
    );
  }
}
