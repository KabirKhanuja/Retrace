import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../ingest/sample_day.dart';
import '../main.dart';
import '../model/signal.dart';
import '../theme/tokens.dart';
import 'widgets/kit.dart';

class AskScreen extends StatefulWidget {
  const AskScreen({super.key, required this.onAsk, required this.onSources});
  final ValueChanged<String> onAsk;
  final VoidCallback onSources;

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final ctl = TextEditingController();
  final focus = FocusNode();

  @override
  void dispose() {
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

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final h = Hue.of(context);
    final now = state.clock();
    final day = DateFormat('EEEE').format(SampleDay.dayFor(now));
    final hour = now.hour;
    final greeting = hour < 12 ? 'Good morning' : (hour < 17 ? 'Good afternoon' : 'Good evening');
    final examples = [
      (q: 'What happened during my college presentation last $day?', c: Brand.indigo, fg: Colors.white, i: Icons.co_present_outlined),
      (q: 'Where was I last $day?', c: Brand.orange, fg: Colors.white, i: Icons.place_outlined),
      (q: 'Reconstruct yesterday', c: Brand.yellow, fg: Brand.navy, i: Icons.history_rounded),
    ];
    final by = state.byKind;
    final shown = [SignalKind.photo, SignalKind.voice, SignalKind.calendar, SignalKind.location];

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.only(bottom: Space.tabClearance),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, Space.x2, Space.page, 0),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(greeting, style: Txt.caption(c: h.muted)),
                    Text('Retrace', style: Txt.headline(c: h.ink)),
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
          const SizedBox(height: Space.x5),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(children: [
                    const TextSpan(text: 'What '),
                    TextSpan(text: 'happened', style: TextStyle(color: h.evidence)),
                    const TextSpan(text: '?'),
                  ]),
                  style: Txt.display(c: h.ink),
                ),
                const SizedBox(height: Space.x2),
                Text('Ask about any moment. Retrace rebuilds it from what is on this phone.',
                    style: Txt.bodyRegular(c: h.muted)),
                const SizedBox(height: Space.x4),
                TextField(
                  controller: ctl,
                  focusNode: focus,
                  textInputAction: TextInputAction.search,
                  onSubmitted: _submit,
                  style: Txt.body(c: h.ink),
                  decoration: InputDecoration(
                    hintText: 'Ask about a day or an event',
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
              ],
            ),
          ),
          const SizedBox(height: Space.x5),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: Space.page),
            child: SectionTitle('Try asking'),
          ),
          const SizedBox(height: Space.x3 - 4),
          SizedBox(
            height: 156,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Space.page),
              itemCount: examples.length,
              separatorBuilder: (_, _) => const SizedBox(width: Space.x3 - 4),
              itemBuilder: (_, i) {
                final e = examples[i];
                return SizedBox(
                  width: 172,
                  child: Material(
                    color: e.c,
                    borderRadius: BorderRadius.circular(Radii.card - 4),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(Radii.card - 4),
                      onTap: () => _submit(e.q),
                      child: Padding(
                        padding: const EdgeInsets.all(Space.x3),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(e.i, color: e.fg, size: 22),
                            const Spacer(),
                            Text(e.q, style: Txt.body(c: e.fg), maxLines: 4, overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: Space.x5),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionTitle(
                  'On this phone',
                  trailing: TextButton(onPressed: widget.onSources, child: const Text('All sources')),
                ),
                const SizedBox(height: Space.x2),
                if (state.ready && state.signals.isEmpty)
                  _EmptyCard(onSample: () => state.run('Sample day', state.loadSampleDay), onSources: widget.onSources)
                else
                  Row(
                    children: [
                      for (final k in shown)
                        Expanded(
                          child: Column(
                            children: [
                              KindTile(k, size: 56),
                              const SizedBox(height: Space.x2),
                              Text('${by[k]!.length}', style: Txt.headline(c: h.ink)),
                              Text(k.short, style: Txt.caption(c: h.muted)),
                            ],
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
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
    return Group(
      padding: const EdgeInsets.all(Space.x4 - 4),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Nothing here yet', style: Txt.headline(c: h.ink)),
            const SizedBox(height: Space.x1),
            Text('Load a sample day to see a full reconstruction, or add your own photos, calendar and chats.',
                style: Txt.bodyRegular(c: h.muted)),
            const SizedBox(height: Space.x3),
            Row(
              children: [
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Brand.orange, foregroundColor: Colors.white),
                  onPressed: onSample,
                  child: const Text('Load sample day'),
                ),
                const SizedBox(width: Space.x2),
                TextButton(onPressed: onSources, child: const Text('Add my own')),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
