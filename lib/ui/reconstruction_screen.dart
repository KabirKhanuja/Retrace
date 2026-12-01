import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../engine/engine.dart';
import '../engine/narrator.dart';
import '../engine/place_book.dart';
import '../main.dart';
import '../model/reconstruction.dart';
import '../model/signal.dart';
import '../theme/tokens.dart';
import 'widgets/common.dart';
import 'widgets/provenance_sheet.dart';
import 'widgets/timeline.dart';

const _geminiKey = String.fromEnvironment('GEMINI_API_KEY');
const _geminiModel = String.fromEnvironment('GEMINI_MODEL', defaultValue: 'gemini-2.5-flash');

class _Job {
  const _Job(this.question, this.signals, this.places, this.now);
  final String question;
  final List<Signal> signals;
  final List<NamedPlace> places;
  final DateTime now;
}

Reconstruction _reconstruct(_Job j) =>
    Engine(PlaceBook(List.of(j.places))).answer(j.question, j.signals, now: j.now);

class ReconstructionScreen extends StatefulWidget {
  const ReconstructionScreen({super.key, required this.question, this.now});
  final String question;
  final DateTime? now;

  @override
  State<ReconstructionScreen> createState() => _ReconstructionScreenState();
}

enum _Phase { loading, ready, error }

class _ReconstructionScreenState extends State<ReconstructionScreen> with SingleTickerProviderStateMixin {
  _Phase phase = _Phase.loading;
  Reconstruction? r;
  Object? error;
  TimelineFilter filter = TimelineFilter.all;

  String summary = '';
  bool summaryFromCloud = false;
  bool summaryLoading = false;
  String? summaryError;

  late final AnimationController reveal =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void dispose() {
    reveal.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final state = AppScope.read(context);
    setState(() {
      phase = _Phase.loading;
      error = null;
    });
    try {
      final job = _Job(widget.question, List.of(state.signals), List.of(state.places.places), widget.now ?? DateTime.now());
      final result = await compute(_reconstruct, job);
      if (!mounted) return;
      setState(() {
        r = result;
        summary = LocalNarrator.describe(result);
        summaryFromCloud = false;
        phase = _Phase.ready;
      });
      if (MediaQuery.of(context).disableAnimations) {
        reveal.value = 1;
      } else {
        reveal.forward(from: 0);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e;
        phase = _Phase.error;
      });
    }
  }

  Future<void> _cloudSummary() async {
    final rec = r;
    if (rec == null) return;
    setState(() {
      summaryLoading = true;
      summaryError = null;
    });
    try {
      final text = await GeminiNarrator(apiKey: _geminiKey, model: _geminiModel).summarize(rec);
      if (!mounted) return;
      setState(() {
        summary = text;
        summaryFromCloud = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => summaryError = 'Gemini could not be reached ($e). The on-device summary is shown.');
    } finally {
      if (mounted) setState(() => summaryLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = Engine.interpret(widget.question, now: widget.now);
    final title = r?.focusTitle ?? DateFormat('EEE d MMM').format(q.from);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
            expandedHeight: 152,
          ),
          ...switch (phase) {
            _Phase.loading => [_loading(context)],
            _Phase.error => [_error(context)],
            _Phase.ready => r!.isEmpty ? [_empty(context, q.from)] : _content(context, r!),
          },
        ],
      ),
    );
  }

  Widget _loading(BuildContext context) {
    final l = Ledger.of(context);
    return SliverToBoxAdapter(
      child: Measure(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: Space.x3),
            const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: Space.x3),
            Text('Aligning clocks, clustering events, checking for conflicts…',
                style: Fonts.sans(15).copyWith(color: l.muted)),
          ],
        ),
      ),
    );
  }

  Widget _error(BuildContext context) => SliverToBoxAdapter(
        child: Measure(
          child: Padding(
            padding: const EdgeInsets.only(top: Space.x3),
            child: Notice(
              message: 'Reconstruction failed: $error',
              action: TextButton(onPressed: _run, child: const Text('Retry')),
            ),
          ),
        ),
      );

  Widget _empty(BuildContext context, DateTime day) {
    final t = Theme.of(context).textTheme;
    return SliverToBoxAdapter(
      child: Measure(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: Space.x3),
            Text('Nothing on file for ${DateFormat('EEEE d MMMM').format(day)}.', style: t.headlineSmall),
            const SizedBox(height: Space.x2),
            Text(
              'Retrace only shows what it can find. Scan that day\'s photos, or import a calendar, '
              'chat export or location history that covers it, then ask again.',
              style: t.bodyMedium,
            ),
            const SizedBox(height: Space.x4),
            OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back to sources')),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, Reconstruction r) {
    final l = Ledger.of(context);
    final t = Theme.of(context).textTheme;
    final parsed = Engine.interpret(widget.question, now: widget.now);
    final items = buildItems(r, filter);
    final places = AppScope.read(context).places;
    final day = DateFormat('EEE d MMM yyyy').format(r.from).toUpperCase();
    final span = '${DateFormat('HH:mm').format(r.from)}–${DateFormat('HH:mm').format(r.to.subtract(const Duration(minutes: 1)))}';

    return [
      SliverToBoxAdapter(
        child: Measure(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('"${widget.question}"', style: Fonts.serif(19, weight: 420, italic: true, height: 1.35).copyWith(color: l.muted)),
              const SizedBox(height: Space.x2),
              Text('$day   $span   ${r.signals.length} SIGNALS', style: Fonts.label().copyWith(color: l.ink)),
              const SizedBox(height: Space.x1),
              Text(
                'Read "${parsed.dateReading}" as ${DateFormat('EEEE d MMMM').format(parsed.from)}.'
                '${r.focusTitle != null ? ' Matched the calendar entry "${r.focusTitle}" and widened 90 minutes each side.' : ''}',
                style: t.bodySmall,
              ),
              const SizedBox(height: Space.x4),
              _FilterBar(
                value: filter,
                counts: {
                  TimelineFilter.all: r.entries.length,
                  TimelineFilter.evidence: r.count(EntryBasis.evidence),
                  TimelineFilter.inferred: r.count(EntryBasis.inferred),
                  TimelineFilter.conflicts: r.contradictions.length,
                },
                onChanged: (f) => setState(() => filter = f),
              ),
              const SizedBox(height: Space.x3),
              const BasisKey(),
              const SizedBox(height: Space.x4),
              _Summary(
                text: summary,
                cloud: summaryFromCloud,
                loading: summaryLoading,
                error: summaryError,
                onCloud: _geminiKey.isEmpty ? null : _cloudSummary,
              ),
              const SizedBox(height: Space.x2),
            ],
          ),
        ),
      ),
      if (items.isEmpty)
        SliverToBoxAdapter(
          child: Measure(
            child: Padding(
              padding: const EdgeInsets.only(top: Space.x4),
              child: Text(
                filter == TimelineFilter.conflicts
                    ? 'No conflicts. Every source agrees within this window.'
                    : 'Nothing in this view.',
                style: t.bodyMedium?.copyWith(color: l.muted),
              ),
            ),
          ),
        ),
      SliverList.builder(
        itemCount: items.length,
        itemBuilder: (context, i) {
          final it = items[i];
          final Widget row = switch (it) {
            ClusterHeaderItem(:final cluster) => ClusterHeaderRow(cluster),
            EntryItem(:final entry) => EntryRow(entry, onTap: () => showProvenance(context, entry, r, places)),
            ConflictItem(:final conflict) => ConflictRow(conflict),
            GapItem(:final gap) => GapRow(gap),
          };
          return Measure(child: Reveal(animation: reveal, index: i, child: row));
        },
      ),
      SliverToBoxAdapter(
        child: Measure(
          child: Padding(
            padding: const EdgeInsets.only(top: Space.x5, bottom: Space.x7),
            child: Text(
              'Reconstructed on this phone. Tap any entry to see the files and clocks behind it.',
              style: t.bodySmall,
            ),
          ),
        ),
      ),
    ];
  }
}

/// Underlined text tabs with counts. Doubles as the summary of the day.
class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.value, required this.counts, required this.onChanged});
  final TimelineFilter value;
  final Map<TimelineFilter, int> counts;
  final ValueChanged<TimelineFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    const names = {
      TimelineFilter.all: 'All',
      TimelineFilter.evidence: 'Evidence',
      TimelineFilter.inferred: 'Inferred',
      TimelineFilter.conflicts: 'Conflicts',
    };
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: l.line))),
      child: Row(
        children: [
          for (final f in TimelineFilter.values)
            Expanded(
              child: Semantics(
                selected: f == value,
                button: true,
                label: '${names[f]}, ${counts[f]}',
                excludeSemantics: true,
                child: InkWell(
                  onTap: () => onChanged(f),
                  child: Container(
                    padding: const EdgeInsets.only(top: Space.x1, bottom: Space.x2),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: f == value ? l.ink : Colors.transparent, width: 2),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${counts[f]}',
                          style: Fonts.serif(26, weight: 500, height: 1.1).copyWith(
                            color: f == TimelineFilter.conflicts && (counts[f] ?? 0) > 0
                                ? l.conflict
                                : f == TimelineFilter.inferred
                                    ? l.ochre
                                    : l.ink,
                          ),
                        ),
                        Text(names[f]!, style: Fonts.sans(13, weight: f == value ? 600 : 400).copyWith(
                          color: f == value ? l.ink : l.muted,
                        )),
                      ],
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

class _Summary extends StatelessWidget {
  const _Summary({required this.text, required this.cloud, required this.loading, this.error, this.onCloud});
  final String text;
  final bool cloud;
  final bool loading;
  final String? error;
  final VoidCallback? onCloud;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionLabel('Summary', trailing: cloud ? 'GEMINI, CLOUD' : 'ON-DEVICE'),
        const SizedBox(height: Space.x2),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Text(text, key: ValueKey(text), style: Fonts.serif(18, weight: 420, height: 1.5).copyWith(color: l.ink)),
        ),
        if (loading) ...[
          const SizedBox(height: Space.x3),
          const LinearProgressIndicator(minHeight: 2),
          const SizedBox(height: Space.x1),
          Text('Sending the timeline as text. Photos, audio and files stay on the phone.',
              style: Fonts.sans(13).copyWith(color: l.muted)),
        ],
        if (error != null) ...[
          const SizedBox(height: Space.x3),
          Notice(message: error!),
        ],
        if (onCloud != null && !cloud && !loading)
          Padding(
            padding: const EdgeInsets.only(top: Space.x1),
            child: TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
              onPressed: onCloud,
              child: const Text('Rewrite with Gemini'),
            ),
          ),
      ],
    );
  }
}
