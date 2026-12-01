import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../engine/place_book.dart';
import '../../model/reconstruction.dart';
import '../../model/signal.dart';
import '../../theme/tokens.dart';
import 'common.dart';

/// "How do you know?" for one timeline entry: basis, confidence, reasoning,
/// and every raw signal behind it, with both clocks where there were two.
Future<void> showProvenance(BuildContext context, TimelineEntry e, Reconstruction r, PlaceBook places) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.62,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) => _ProvenanceBody(e: e, r: r, places: places, scroll: scroll),
    ),
  );
}

class _ProvenanceBody extends StatelessWidget {
  const _ProvenanceBody({required this.e, required this.r, required this.places, required this.scroll});
  final TimelineEntry e;
  final Reconstruction r;
  final PlaceBook places;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    final t = Theme.of(context).textTheme;
    final when = DateFormat('HH:mm:ss, EEE d MMM');
    final (word, tone, note) = switch (e.basis) {
      EntryBasis.evidence => ('Evidence', l.ink, 'Read directly from a file or record on this phone.'),
      EntryBasis.scheduled => ('Planned', l.ink, 'A calendar entry. It shows intent, not that it happened.'),
      EntryBasis.inferred => (
          'Inferred',
          l.ochre,
          'Reasoning from the signals below, not a record. Inferences are never scored above the evidence they rest on.'
        ),
    };
    final sources = [for (final id in e.signalIds) r.signals[id]].whereType<Signal>().toList();
    final conflicts = r.contradictions.where((x) => x.signalIds.any(e.signalIds.contains)).toList();

    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x6),
      children: [
        Row(children: [
          BasisMarker(basis: e.basis, contested: e.contested),
          const SizedBox(width: Space.x2),
          Text(word.toUpperCase(), style: Fonts.label().copyWith(color: tone)),
          if (e.contested) ...[
            const SizedBox(width: Space.x3),
            Text('CONTESTED', style: Fonts.label().copyWith(color: l.conflict)),
          ],
        ]),
        const SizedBox(height: Space.x2),
        Text(e.label, style: t.headlineMedium),
        const SizedBox(height: Space.x2),
        Text(
          '${e.timeQualifier != null ? '${e.timeQualifier} ' : ''}${when.format(e.time)}'
          '${e.end != null ? ' to ${DateFormat('HH:mm').format(e.end!)}' : ''}',
          style: Fonts.mono(13).copyWith(color: l.muted),
        ),
        const SizedBox(height: Space.x3),
        ConfidenceMeter(e.confidence, color: tone, width: 160),
        const SizedBox(height: Space.x2),
        Text(note, style: t.bodySmall),
        const SizedBox(height: Space.x4),
        const SectionLabel('Why'),
        const SizedBox(height: Space.x1),
        Text(e.rationale, style: t.bodyMedium),
        if (conflicts.isNotEmpty) ...[
          const SizedBox(height: Space.x4),
          SectionLabel('Conflicts', color: l.conflict),
          for (final x in conflicts) ...[
            const SizedBox(height: Space.x1),
            Text(x.explanation, style: t.bodyMedium),
            const SizedBox(height: Space.x1),
            Text(x.resolution, style: t.bodySmall),
          ],
        ],
        const SizedBox(height: Space.x4),
        SectionLabel('Sources', trailing: '${sources.length}'),
        const SizedBox(height: Space.x1),
        if (sources.isEmpty) Text('No raw signals are attached to this entry.', style: t.bodySmall),
        for (final s in sources) _SourceBlock(s: s, places: places, when: when),
      ],
    );
  }
}

class _SourceBlock extends StatelessWidget {
  const _SourceBlock({required this.s, required this.places, required this.when});
  final Signal s;
  final PlaceBook places;
  final DateFormat when;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    final rows = <(String, String)>[
      ('Kind', s.kind.label),
      ('File', s.origin),
      ('Clock', '${s.timeSource.label}, trusted ${(s.timeSource.reliability * 100).round()}%'),
      ('Time', when.format(s.time)),
      if (s.end != null) ('Until', when.format(s.end!)),
      if (s.altTime != null) ('Other clock', '${s.altTimeSource?.label ?? 'Unknown'}: ${when.format(s.altTime!)}'),
      if (s.geo != null) ('Location', '${s.geo}  (${places.describe(s.geo!)})'),
      if (s.place != null) ('Place', s.place!),
      if (s.detail != null) ('Content', s.detail!),
    ];
    return Container(
      margin: const EdgeInsets.only(top: Space.x2),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: l.line))),
      padding: const EdgeInsets.only(top: Space.x2),
      child: Column(
        children: [
          for (final (k, v) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 96, child: Text(k, style: Fonts.mono(12).copyWith(color: l.muted))),
                  Expanded(child: SelectableText(v, style: Fonts.mono(12).copyWith(color: l.ink))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
