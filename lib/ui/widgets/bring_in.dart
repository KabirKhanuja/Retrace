import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../data/app_state.dart';
import '../../ingest/importers.dart';
import '../../model/signal.dart';
import '../../theme/tokens.dart';
import 'kit.dart';

/// Brings in everything the phone has from [day], then asks the question
/// again so the timeline and answer use it.
Future<void> bringInDay(AppState state, DateTime day) async {
  final n = await Importers(state).dayIn(day);
  if (n != null && state.question != null) await state.ask(state.question!);
}

/// Asks once, when a question lands on a day Retrace hasn't read yet.
Future<void> showBringInSheet(BuildContext context, AppState state, DateTime day, int have) {
  final h = Hue.of(context);
  final name = DateFormat('EEE d MMM').format(day);
  const sources = [
    (SignalKind.photo, 'Photos'),
    (SignalKind.voice, 'Recordings'),
    (SignalKind.message, 'Texts'),
    (SignalKind.app, 'App use'),
    (SignalKind.calendar, 'Calendar'),
  ];
  var chose = false;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: h.surface,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.x3),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: Brand.orange.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(16)),
            child: const Icon(Icons.download_for_offline_outlined, color: Brand.orange, size: 28),
          ),
          const SizedBox(height: Space.x2),
          Text('Bring in $name?', style: Txt.title(c: h.ink)),
          const SizedBox(height: Space.x1),
          Text(
            have == 0
                ? 'Retrace hasn\'t read anything from this day yet. Scan this phone for it, so the answer has all the evidence.'
                : 'Retrace has only $have thing${have == 1 ? '' : 's'} from this day. Scan this phone for the rest, so the answer has all the evidence.',
            style: Txt.bodyRegular(c: h.muted),
          ),
          const SizedBox(height: Space.x3),
          Wrap(spacing: Space.x1, runSpacing: Space.x1, children: [
            for (final (k, label) in sources)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(color: kindStyle(k).color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(kindStyle(k).icon, size: 16, color: kindStyle(k).color),
                  const SizedBox(width: 6),
                  Text(label, style: Txt.caption(c: h.ink)),
                ]),
              ),
          ]),
          const SizedBox(height: Space.x2),
          Row(children: [
            Icon(Icons.lock_outline_rounded, size: 14, color: h.muted),
            const SizedBox(width: 6),
            Expanded(child: Text('Read on this phone. Nothing is uploaded.', style: Txt.micro(c: h.muted))),
          ]),
          const SizedBox(height: Space.x3),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Brand.orange,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: () {
                chose = true;
                Navigator.pop(ctx);
                bringInDay(state, day);
              },
              child: Text('Bring in $name', style: Txt.body(c: Colors.white)),
            ),
          ),
          const SizedBox(height: Space.x1),
          SizedBox(
            width: double.infinity,
            child: TextButton(
              onPressed: () {
                chose = true;
                Navigator.pop(ctx);
                state.answerAnyway(day);
              },
              child: Text('Not now, answer from what\'s there', style: Txt.body(c: h.muted)),
            ),
          ),
        ]),
      ),
    ),
  ).whenComplete(() {
    if (!chose) state.answerAnyway(day);
  });
}

/// Stays on the timeline after "Not now", until the day is brought in.
class BringInBanner extends StatelessWidget {
  const BringInBanner({super.key, required this.day, required this.onTap, this.busy = false});
  final DateTime day;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return Material(
      color: Brand.orange.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(Radii.card),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.card),
        onTap: busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.x3, Space.x2, Space.x2, Space.x2),
          child: Row(children: [
            const Icon(Icons.download_for_offline_outlined, color: Brand.orange),
            const SizedBox(width: Space.x2),
            Expanded(
              child: Text(
                busy ? 'Bringing in ${DateFormat('d MMM').format(day)}…' : 'Bring in everything from ${DateFormat('d MMM').format(day)}',
                style: Txt.body(c: h.ink),
              ),
            ),
            if (busy)
              const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Brand.orange))
            else
              const Icon(Icons.chevron_right_rounded, color: Brand.orange),
          ]),
        ),
      ),
    );
  }
}
