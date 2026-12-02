import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../model/signal.dart';
import '../../theme/tokens.dart';

/// Signals per day for the last [days] days. Tap or drag across the bars to
/// pick a day; the caption updates and offers to retrace it.
class WeekChart extends StatefulWidget {
  const WeekChart({super.key, required this.signals, required this.today, required this.onRetrace, this.days = 14});
  final List<Signal> signals;
  final DateTime today;
  final int days;
  final ValueChanged<DateTime> onRetrace;

  @override
  State<WeekChart> createState() => _WeekChartState();
}

class _WeekChartState extends State<WeekChart> {
  int? selected;

  List<({DateTime day, int n})> get _data {
    final t = DateTime(widget.today.year, widget.today.month, widget.today.day);
    return [
      for (var i = widget.days - 1; i >= 0; i--)
        () {
          final d = t.subtract(Duration(days: i));
          final e = d.add(const Duration(days: 1));
          return (day: d, n: widget.signals.where((s) => !s.time.isBefore(d) && s.time.isBefore(e)).length);
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final data = _data;
    final maxN = data.fold<int>(0, (m, d) => d.n > m ? d.n : m);
    final sel = selected ?? () {
      final i = data.lastIndexWhere((d) => d.n > 0);
      return i < 0 ? data.length - 1 : i;
    }();
    final pick = data[sel];

    void hit(double x, double width) {
      final i = (x / width * data.length).floor().clamp(0, data.length - 1);
      if (i != selected) setState(() => selected = i);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, box) => GestureDetector(
            onTapDown: (d) => hit(d.localPosition.dx, box.maxWidth),
            onHorizontalDragUpdate: (d) => hit(d.localPosition.dx, box.maxWidth),
            child: SizedBox(
              height: 96,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < data.length; i++)
                    Expanded(
                      child: Semantics(
                        label: '${DateFormat('EEEE d MMMM').format(data[i].day)}, ${data[i].n} signals',
                        selected: i == sel,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2.5),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                            height: maxN == 0 ? 6 : 6 + 90 * data[i].n / maxN,
                            decoration: BoxDecoration(
                              color: i == sel ? Brand.indigo : (data[i].n > 0 ? Brand.indigo.withValues(alpha: 0.22) : h.surface2),
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.x2),
        Row(
          children: [
            Text(DateFormat('EEE d MMM').format(data.first.day), style: Txt.micro(c: h.muted)),
            const Spacer(),
            Text('Today', style: Txt.micro(c: h.muted)),
          ],
        ),
        const SizedBox(height: Space.x3),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(DateFormat('EEEE d MMMM').format(pick.day), style: Txt.caption(c: h.muted)),
                  Text(pick.n == 0 ? 'No signals' : '${pick.n} signals', style: Txt.headline(c: h.ink)),
                ],
              ),
            ),
            if (pick.n > 0)
              FilledButton(onPressed: () => widget.onRetrace(pick.day), child: const Text('Retrace')),
          ],
        ),
      ],
    );
  }
}
