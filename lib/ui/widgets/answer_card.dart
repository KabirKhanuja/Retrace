import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../ai/answer.dart';
import '../../engine/place_book.dart';
import '../../model/reconstruction.dart';
import '../../model/signal.dart';
import '../../theme/tokens.dart';
import 'day_summary.dart';
import 'kit.dart';
import 'moment_catcher.dart';
import 'timeline_list.dart' show showEntrySheet;

/// The direct answer above the timeline, like a search engine's AI answer:
/// a colourful header with a short headline, the story in plain words, then
/// the points behind it as a small timeline, each time shown once.
/// While the model works, a small game plays instead of a spinner.
class AnswerCard extends StatelessWidget {
  const AnswerCard({super.key, required this.r, required this.places, this.answer, this.answering = false});
  final Reconstruction r;
  final PlaceBook places;
  final Answer? answer;
  final bool answering;

  @override
  Widget build(BuildContext context) {
    if (answering) return const MomentCatcher(caption: 'Retracing your answer');
    final a = answer;
    if (a == null) return const SizedBox.shrink();
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: _Body(key: ValueKey(a), a: a, r: r, places: places),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({super.key, required this.a, required this.r, required this.places});
  final Answer a;
  final Reconstruction r;
  final PlaceBook places;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final ai = a.origin == AnswerOrigin.ai;
    final (icon, label) = switch (a.origin) {
      AnswerOrigin.ai => (Icons.auto_awesome_rounded, 'Answer by ${_model(a.model)}'),
      AnswerOrigin.device => (Icons.phone_iphone_rounded, 'Answer from your phone'),
      AnswerOrigin.guard => (Icons.shield_outlined, 'Retrace'),
    };
    final gradient = a.refused
        ? [h.surface2, h.surface2]
        : ai
            ? const [Brand.orange, Color(0xFFFF8A4C), Color(0xFFFFB547)]
            : const [Brand.indigo, Color(0xFF5B54D6)];
    final onHeader = a.refused ? h.ink : Colors.white;
    final accent = a.refused ? h.muted : (ai ? Brand.orange : Brand.indigo);

    // Points in time order, so they read as a small timeline.
    final points = [...a.points]..sort((x, y) => (_first(x)?.time ?? DateTime(9999)).compareTo(_first(y)?.time ?? DateTime(9999)));

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: h.surface,
        borderRadius: BorderRadius.circular(Radii.card),
        boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.18), blurRadius: 28, offset: const Offset(0, 10))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header.
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: gradient, begin: Alignment.topLeft, end: Alignment.bottomRight),
            ),
            padding: const EdgeInsets.fromLTRB(Space.x3, Space.x3, Space.x3, Space.x3),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: onHeader.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(icon, size: 14, color: onHeader),
                    const SizedBox(width: 6),
                    Text(label, style: Txt.micro(c: onHeader)),
                  ]),
                ),
                if (a.saved) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(color: onHeader.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.bookmark_rounded, size: 13, color: onHeader),
                      const SizedBox(width: 4),
                      Text('Saved', style: Txt.micro(c: onHeader)),
                    ]),
                  ),
                ],
                const Spacer(),
                if (!a.refused) _Confidence(a.confidence, color: onHeader),
              ]),
              if (a.headline != null) ...[
                const SizedBox(height: Space.x2 + 2),
                Text(a.headline!, style: Txt.s(23, w: 800, h: 1.2, c: onHeader)),
              ],
            ]),
          ),
          // Story.
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.x3, Space.x3, Space.x3, 0),
            child: _Typed(
              a.text,
              style: Txt.s(16.5, w: 480, h: 1.5, c: h.ink),
              bold: Txt.s(16.5, w: 760, h: 1.5, c: ai ? const Color(0xFFE2502C) : Brand.indigo),
            ),
          ),
          // Points as a small timeline.
          if (points.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.x3, Space.x3, Space.x3, 0),
              child: Column(children: [
                for (var i = 0; i < points.length; i++)
                  _Point(p: points[i], r: r, places: places, last: i == points.length - 1),
              ]),
            ),
          if (a.note != null || (ai && a.photosSent + a.clipsSent > 0))
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.x3, Space.x2, Space.x3, 0),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(a.note != null ? Icons.info_outline_rounded : Icons.lock_outline_rounded, size: 14, color: h.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    a.note ??
                        'Looked at ${[
                          if (a.photosSent > 0) '${a.photosSent} small photo${a.photosSent == 1 ? '' : 's'}',
                          if (a.clipsSent > 0) '${a.clipsSent} recording${a.clipsSent == 1 ? '' : 's'}',
                        ].join(' and ')} plus your timeline.',
                    style: Txt.micro(c: h.muted),
                  ),
                ),
              ]),
            ),
          const SizedBox(height: Space.x3),
        ],
      ),
    );
  }

  Signal? _first(AnswerPoint p) {
    final s = p.sources.map((id) => r.signals[id]).whereType<Signal>().toList()..sort((a, b) => a.time.compareTo(b.time));
    return s.firstOrNull;
  }

  static String _model(String? m) {
    if (m == null) return 'AI';
    if (m.startsWith('gemini')) return 'Gemini';
    return m.split('/').last;
  }
}

class _Confidence extends StatelessWidget {
  const _Confidence(this.level, {required this.color});
  final String level;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final n = switch (level) { 'high' => 3, 'medium' => 2, _ => 1 };
    return Semantics(
      label: '$level confidence',
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < 3; i++)
          Container(
            width: 5,
            height: 8.0 + i * 3,
            margin: const EdgeInsets.only(left: 2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: i < n ? 1 : 0.3),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        const SizedBox(width: 6),
        Text('${level[0].toUpperCase()}${level.substring(1)}', style: Txt.micro(c: color)),
      ]),
    );
  }
}

/// One point: its time once on the left (coloured by part of the day), a
/// rail dot, the claim, and small source icons that open the evidence.
class _Point extends StatelessWidget {
  const _Point({required this.p, required this.r, required this.places, required this.last});
  final AnswerPoint p;
  final Reconstruction r;
  final PlaceBook places;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final sources = p.sources.map((id) => r.signals[id]).whereType<Signal>().toList()..sort((a, b) => a.time.compareTo(b.time));
    final t = sources.firstOrNull?.time;
    final tone = t == null ? h.muted : DaySummary.parts[DaySummary.partOf(t)].$4;
    final tag = p.inferred ? h.inferredInk : h.evidence;

    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 48,
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(t == null ? '' : DateFormat('HH:mm').format(t), style: Txt.s(13.5, w: 760, c: tone)),
          ),
        ),
        SizedBox(
          width: 22,
          child: Column(children: [
            Container(
              width: 12,
              height: 12,
              margin: const EdgeInsets.only(top: 4),
              decoration: BoxDecoration(
                color: p.inferred ? h.surface : tone,
                shape: BoxShape.circle,
                border: Border.all(color: tone, width: 2.5),
              ),
            ),
            if (!last) Expanded(child: Container(width: 2, color: tone.withValues(alpha: 0.25))),
          ]),
        ),
        const SizedBox(width: Space.x1),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: last ? 0 : Space.x3),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _Rich(stripTimes(p.text), style: Txt.bodyRegular(c: h.ink), bold: Txt.body(c: h.ink)),
              const SizedBox(height: 6),
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: tag.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                  child: Text(p.inferred ? 'Worked out' : 'Recorded', style: Txt.micro(c: tag)),
                ),
                const SizedBox(width: 6),
                for (final s in sources.take(4)) _SourceDot(s: s, onTap: () => _open(context, s)),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }

  void _open(BuildContext context, Signal s) {
    final e = r.entries.where((e) => e.signalIds.contains(s.id)).firstOrNull;
    if (e != null) showEntrySheet(context, e, r, places);
  }
}

/// A small round icon for one source; tap to open it.
class _SourceDot extends StatelessWidget {
  const _SourceDot({required this.s, required this.onTap});
  final Signal s;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = kindStyle(s.kind);
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Tooltip(
        message: '${s.kind.short} ${DateFormat('HH:mm').format(s.time)}',
        child: Material(
          color: k.color.withValues(alpha: 0.14),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 26, height: 26, child: Icon(k.icon, size: 14, color: k.color)),
          ),
        ),
      ),
    );
  }
}

/// Text with **bold** spans.
class _Rich extends StatelessWidget {
  const _Rich(this.text, {required this.style, required this.bold, this.upTo});
  final String text;
  final TextStyle style;
  final TextStyle bold;
  final int? upTo;

  @override
  Widget build(BuildContext context) {
    final spans = <TextSpan>[];
    var shown = 0;
    final limit = upTo ?? 1 << 30;
    final parts = text.split('**');
    for (var i = 0; i < parts.length && shown < limit; i++) {
      final t = parts[i];
      final take = (limit - shown).clamp(0, t.length);
      spans.add(TextSpan(text: t.substring(0, take), style: i.isOdd ? bold : style));
      shown += take;
    }
    return Text.rich(TextSpan(children: spans));
  }
}

/// Reveals the answer as if being written, once.
class _Typed extends StatefulWidget {
  const _Typed(this.text, {required this.style, required this.bold});
  final String text;
  final TextStyle style;
  final TextStyle bold;

  @override
  State<_Typed> createState() => _TypedState();
}

class _TypedState extends State<_Typed> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (widget.text.length * 14).clamp(400, 1800)),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      c.value = 1;
    } else if (!c.isAnimating && c.value == 0) {
      c.forward();
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plain = widget.text.replaceAll('**', '').length;
    return AnimatedBuilder(
      animation: c,
      builder: (_, _) => Stack(children: [
        // Reserve the final height so the card doesn't grow while typing.
        Opacity(opacity: 0, child: _Rich(widget.text, style: widget.style, bold: widget.bold)),
        _Rich(widget.text, style: widget.style, bold: widget.bold, upTo: (plain * c.value).round()),
      ]),
    );
  }
}
