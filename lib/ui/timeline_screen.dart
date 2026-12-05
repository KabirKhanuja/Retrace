import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../engine/engine.dart';
import '../engine/narrator.dart';
import '../main.dart';
import '../model/reconstruction.dart';
import '../model/signal.dart';
import '../theme/tokens.dart';
import 'report.dart';
import 'tour.dart';
import 'widgets/day_strip.dart';
import 'widgets/kit.dart';
import 'widgets/story_cards.dart';
import 'widgets/timeline_extras.dart';
import 'widgets/timeline_list.dart';

const _geminiKey = String.fromEnvironment('GEMINI_API_KEY');
const _geminiModel = String.fromEnvironment(
  'GEMINI_MODEL',
  defaultValue: 'gemini-2.5-flash',
);

class TimelineScreen extends StatefulWidget {
  const TimelineScreen({
    super.key,
    required this.onAskTab,
    required this.onSources,
  });
  final VoidCallback onAskTab;
  final VoidCallback onSources;

  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends State<TimelineScreen> {
  Filter filter = Filter.all;
  Reconstruction? shownFor;
  String? cloudSummary;
  bool cloudLoading = false;
  String? cloudError;
  bool searching = false;
  bool exporting = false;
  final searchCtl = TextEditingController();
  String query = '';

  @override
  void dispose() {
    searchCtl.dispose();
    super.dispose();
  }

  Future<void> _export(Reconstruction r, String summary) async {
    setState(() => exporting = true);
    try {
      await shareReport(r, summary: summary);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not build the report: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  bool _hit(Item it) {
    final q = query.toLowerCase();
    return switch (it) {
      EntryItem(:final e) =>
        '${e.label} ${e.detail ?? ''} ${e.rationale}'.toLowerCase().contains(q),
      ConflictItem(:final x) =>
        '${x.headline} ${x.title} ${x.explanation}'.toLowerCase().contains(q),
      HeaderItem(:final c) =>
        '${c.place ?? ''} ${c.label} ${c.calendarTitle ?? ''}'
            .toLowerCase()
            .contains(q),
      GapItem() => false,
    };
  }

  Future<void> _cloud(Reconstruction r) async {
    setState(() {
      cloudLoading = true;
      cloudError = null;
    });
    try {
      final t = await GeminiNarrator(
        apiKey: _geminiKey,
        model: _geminiModel,
      ).summarize(r);
      if (mounted) setState(() => cloudSummary = t);
    } catch (e) {
      if (mounted) {
        setState(
          () => cloudError =
              'Gemini could not be reached. The on-device summary is shown.',
        );
      }
    } finally {
      if (mounted) setState(() => cloudLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final h = Hue.of(context);
    final r = state.current;
    if (!identical(r, shownFor)) {
      shownFor = r;
      filter = Filter.all;
      cloudSummary = null;
      cloudError = null;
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
        child: FilledButton(
          onPressed: () => state.ask(state.question!),
          child: const Text('Try again'),
        ),
      );
    } else if (r == null) {
      final days = state.digest.days;
      body = _Message(
        title: 'Nothing retraced yet',
        text: days.isEmpty
            ? 'Ask about a moment and its timeline appears here.'
            : 'Pick a recent day, or ask about a specific moment.',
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
                          style: FilledButton.styleFrom(
                            backgroundColor: Brand.orange,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () =>
                              state.run('Sample day', state.loadSampleDay),
                          child: const Text('Load sample day'),
                        ),
                      OutlinedButton(
                        onPressed: widget.onAskTab,
                        child: const Text('Ask a question'),
                      ),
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
                      title: Text(
                        DateFormat('EEEE d MMMM').format(d.from),
                        style: Txt.body(c: h.ink),
                      ),
                      subtitle: Text(
                        '${d.clusters.length} places, ${d.signals.length} signals',
                        style: Txt.caption(c: h.muted),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        color: h.muted,
                      ),
                      onTap: () => state.ask(
                        'Reconstruct ${DateFormat('d MMMM').format(d.from)}',
                      ),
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
        if (near == null || (d.difference(r.from).abs() < near.difference(r.from).abs())) near = d;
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
        padding: const EdgeInsets.fromLTRB(
          Space.page,
          Space.x4,
          Space.page,
          Space.tabClearance,
        ),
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
    final summary = cloudSummary ?? LocalNarrator.describe(r);

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.page,
                Space.x4,
                Space.page,
                0,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          DateFormat('EEE d MMM').format(r.from),
                          style: Txt.caption(c: h.muted),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          r.focusTitle ?? 'Your day',
                          style: Txt.title(c: h.ink),
                          maxLines: 2,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.x2),
                  CircleBtn(
                    key: TourKeys.tlActions,
                    icon: searching
                        ? Icons.close_rounded
                        : Icons.search_rounded,
                    tooltip: searching
                        ? 'Close search'
                        : 'Search this timeline',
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
                          child: Padding(
                            padding: EdgeInsets.all(12),
                            child: CircularProgressIndicator(strokeWidth: 2.4),
                          ),
                        )
                      : CircleBtn(
                          icon: Icons.ios_share_rounded,
                          tooltip: 'Export as PDF',
                          onTap: () => _export(r, summary),
                        ),
                ],
              ),
            ),
          ),
          if (searching)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.page,
                  Space.x3,
                  Space.page,
                  0,
                ),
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
              padding: const EdgeInsets.fromLTRB(
                Space.page,
                Space.x2,
                Space.page,
                Space.x3,
              ),
              child: Text(
                r.focusTitle != null
                    ? 'Matched to your calendar for ${parsed.dateReading}'
                    : 'Read as ${parsed.dateReading}',
                style: Txt.caption(c: h.muted),
              ),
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
                      avatar: Icon(
                        Icons.history_rounded,
                        size: 16,
                        color: h.muted,
                      ),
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
          if (query.isEmpty && state.history.length > 1)
            const SliverToBoxAdapter(child: SizedBox(height: Space.x3)),
          if (query.isEmpty) ...[
            SliverToBoxAdapter(
              child: StoryCarousel(
                key: TourKeys.tlStories,
                r: r,
                onConflict: (x) => showConflictSheet(context, x, r),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.page,
                  Space.x4,
                  Space.page,
                  0,
                ),
                child: Group(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x3,
                    Space.x2,
                    Space.x3,
                    Space.x3,
                  ),
                  children: [DayStrip(key: TourKeys.tlStrip, r: r)],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.page,
                  Space.x3,
                  Space.page,
                  0,
                ),
                child: GlanceRow(r: r),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.page,
                  Space.x3,
                  Space.page,
                  0,
                ),
                child: RouteCard(key: TourKeys.tlRoute, r: r),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.page,
                  Space.x3,
                  Space.page,
                  0,
                ),
                child: ConfidenceChart(r: r, places: state.places),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.page,
                  Space.x3,
                  Space.page,
                  0,
                ),
                child: SourceMix(key: TourKeys.tlMix, r: r),
              ),
            ),
            if (_people(r).isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.page,
                    Space.x3,
                    Space.page,
                    0,
                  ),
                  child: _People(people: _people(r)),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.page,
                  Space.x3,
                  Space.page,
                  0,
                ),
                child: _Summary(
                  text: summary,
                  cloud: cloudSummary != null,
                  loading: cloudLoading,
                  error: cloudError,
                  onCloud: _geminiKey.isEmpty || cloudSummary != null
                      ? null
                      : () => _cloud(r),
                ),
              ),
            ),
          ],
          if (query.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.page,
                  Space.x4,
                  Space.page,
                  Space.x1,
                ),
                child: Segmented<Filter>(
                  key: TourKeys.tlFilter,
                  value: filter,
                  onChanged: (f) => setState(() => filter = f),
                  items: [
                    (
                      value: Filter.all,
                      label: 'All',
                      count: r.entries.length,
                      tone: null,
                    ),
                    (
                      value: Filter.evidence,
                      label: 'Evidence',
                      count: r.count(EntryBasis.evidence),
                      tone: h.evidence,
                    ),
                    (
                      value: Filter.inferred,
                      label: 'Inferred',
                      count: r.count(EntryBasis.inferred),
                      tone: h.inferredInk,
                    ),
                    (
                      value: Filter.conflicts,
                      label: 'Conflicts',
                      count: r.contradictions.length,
                      tone: h.conflictInk,
                    ),
                  ],
                ),
              ),
            ),
          if (filter != Filter.all || query.isNotEmpty)
            const SliverToBoxAdapter(child: SizedBox(height: Space.x3)),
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
            padding: const EdgeInsets.fromLTRB(
              Space.page,
              0,
              Space.page,
              Space.tabClearance,
            ),
            sliver: SliverList.builder(
              itemCount: items.length,
              itemBuilder: (context, i) => switch (items[i]) {
                HeaderItem(:final c) => HeaderRow(c),
                EntryItem(:final e) => EntryRow(
                  e,
                  r: r,
                  onTap: () => showEntrySheet(
                    context,
                    e,
                    r,
                    AppScope.read(context).places,
                  ),
                ),
                ConflictItem(:final x) => ConflictRow(
                  x,
                  onTap: () => showConflictSheet(context, x, r),
                ),
                GapItem(:final g) => GapRow(g),
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Who appears in the moment's messages: senders of received messages, and "You".
List<({String name, int n})> _people(Reconstruction r) {
  final counts = <String, int>{};
  for (final s in r.signals.values.where((s) => s.kind == SignalKind.message)) {
    final name = s.title.startsWith('Sent')
        ? 'You'
        : (s.detail?.split(':').first.trim() ?? 'Someone');
    counts[name] = (counts[name] ?? 0) + 1;
  }
  return [for (final e in counts.entries) (name: e.key, n: e.value)]
    ..sort((a, b) => b.n.compareTo(a.n));
}

class _People extends StatelessWidget {
  const _People({required this.people});
  final List<({String name, int n})> people;

  static const _tones = [
    Brand.indigo,
    Brand.orange,
    Color(0xFF1F9E7A),
    Color(0xFFE0A21F),
    Color(0xFF8A57C7),
  ];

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
                        child: Text(
                          people[i].name.characters.first.toUpperCase(),
                          style: Txt.body(c: Colors.white),
                        ),
                      ),
                      const SizedBox(width: Space.x2),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(people[i].name, style: Txt.body(c: h.ink)),
                          Text(
                            '${people[i].n} message${people[i].n == 1 ? '' : 's'}',
                            style: Txt.micro(c: h.muted),
                          ),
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

class _Summary extends StatefulWidget {
  const _Summary({
    required this.text,
    required this.cloud,
    required this.loading,
    this.error,
    this.onCloud,
  });
  final String text;
  final bool cloud;
  final bool loading;
  final String? error;
  final VoidCallback? onCloud;

  @override
  State<_Summary> createState() => _SummaryState();
}

class _SummaryState extends State<_Summary> {
  bool open = false;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final w = widget;
    final text = w.text,
        cloud = w.cloud,
        loading = w.loading,
        error = w.error,
        onCloud = w.onCloud;
    return Group(
      padding: const EdgeInsets.fromLTRB(
        Space.x3,
        Space.x3,
        Space.x3,
        Space.x1,
      ),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  cloud ? Icons.cloud_outlined : Icons.phone_iphone_rounded,
                  size: 16,
                  color: h.muted,
                ),
                const SizedBox(width: 6),
                Text(
                  cloud ? 'Summary by Gemini' : 'Summary, on this phone',
                  style: Txt.caption(c: h.muted),
                ),
              ],
            ),
            const SizedBox(height: Space.x2),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Text(
                text,
                style: Txt.bodyRegular(c: h.ink),
                maxLines: open ? null : 3,
                overflow: open ? null : TextOverflow.ellipsis,
              ),
            ),
            Row(
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 40),
                  ),
                  onPressed: () => setState(() => open = !open),
                  child: Text(open ? 'Less' : 'More'),
                ),
                const Spacer(),
                if (onCloud != null && !loading)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 40),
                    ),
                    onPressed: onCloud,
                    icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                    label: const Text('Rewrite with Gemini'),
                  ),
              ],
            ),
            if (loading) ...[
              const SizedBox(height: Space.x3),
              const LinearProgressIndicator(minHeight: 3),
              const SizedBox(height: Space.x1),
              Text(
                'Sending the timeline as text. Photos and audio stay here.',
                style: Txt.caption(c: h.muted),
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: Space.x2),
              Text(error, style: Txt.caption(c: h.conflictInk)),
            ],
          ],
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.title,
    required this.text,
    required this.child,
  });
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
