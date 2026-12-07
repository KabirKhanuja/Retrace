import 'package:intl/intl.dart';

import '../model/reconstruction.dart';
import '../model/signal.dart';
import '../ui/widgets/day_summary.dart';
import '../ui/widgets/kit.dart' show durationLabel;
import 'answer.dart';

/// Answers a question from the reconstruction alone, on the phone. Used
/// when there is no model, no key or no connection. It reads the kind of
/// question (meetings, places, photos, people, leaving and arriving, phone
/// use) and answers that, citing the signals it used.
class LocalAnswer {
  static final _hm = DateFormat('HH:mm');

  static bool _has(String q, List<String> words) => words.any((w) => RegExp('\\b$w', caseSensitive: false).hasMatch(q));

  static String _when(DateTime t) => _hm.format(t);

  static Answer build(String question, Reconstruction r) {
    final q = question.toLowerCase();
    final day = DateFormat('EEEE d MMMM').format(r.from);
    final sigs = [...r.signals.values]..sort((a, b) => a.time.compareTo(b.time));
    if (r.isEmpty || sigs.isEmpty) {
      return Answer(
        text: 'Nothing on file for **$day** yet. Add photos, your calendar or recordings that cover it and ask again.',
        confidence: 'high',
      );
    }

    if (_has(q, ['meeting', 'event', 'class', 'lecture', 'calendar', 'appointment', 'attend', 'presentation', 'interview', 'call'])) {
      return _meetings(r, sigs, day);
    }
    if (_has(q, ['photo', 'picture', 'pic', 'selfie', 'camera', 'click'])) return _photos(r, sigs, day);
    if (_has(q, ['who', 'people', 'person', 'friend', 'message', 'chat', 'talk', 'text'])) return _people(r, sigs, day);
    if (_has(q, ['leave', 'left', 'arrive', 'reach', 'get home', 'got home', 'come back', 'came back'])) return _moves(r, day);
    if (_has(q, ['app', 'phone', 'screen', 'instagram', 'youtube', 'whatsapp', 'scroll'])) return _apps(r, sigs, day);
    if (_has(q, ['where', 'place', 'went', 'go ', 'visit', 'location'])) return _places(r, sigs, day);
    return _overview(r, sigs, day);
  }

  static Answer _overview(Reconstruction r, List<Signal> sigs, String day) {
    final byPart = List.generate(DaySummary.parts.length, (_) => <Signal>[]);
    for (final s in sigs) {
      byPart[DaySummary.partOf(s.time)].add(s);
    }
    final points = <AnswerPoint>[
      for (var i = 0; i < DaySummary.parts.length; i++)
        if (byPart[i].isNotEmpty)
          AnswerPoint(
            text: '**${DaySummary.parts[i].$1}**, ${_when(byPart[i].first.time)} to ${_when(byPart[i].last.time)}: '
                '${DaySummary.describe(byPart[i], r.clusters.where((c) => DaySummary.partOf(c.start) == i).toList())}',
            inferred: false,
            sources: byPart[i].take(3).map((s) => s.id).toList(),
          ),
    ];
    final headline = DaySummary.headline(r, sigs, byPart.map((l) => l.length).toList());
    final inferred = r.count(EntryBasis.inferred);
    return Answer(
      text: '$headline${r.contradictions.isNotEmpty ? ' **${r.contradictions.length}** thing${r.contradictions.length == 1 ? '' : 's'} didn\'t add up and ${r.contradictions.length == 1 ? 'was' : 'were'} resolved.' : ''}'
          '${inferred > 0 ? ' $inferred step${inferred == 1 ? ' is' : 's are'} worked out rather than recorded.' : ''}',
      points: points,
      confidence: r.contradictions.isEmpty ? 'high' : 'medium',
    );
  }

  static Answer _meetings(Reconstruction r, List<Signal> sigs, String day) {
    final events = sigs.where((s) => s.kind == SignalKind.calendar).toList();
    if (events.isEmpty) {
      return Answer(
        text: 'There\'s **no calendar event** on file for $day. ${_overviewLine(r, sigs)}',
        confidence: 'medium',
      );
    }
    final points = <AnswerPoint>[];
    var attended = 0;
    for (final e in events) {
      final end = e.end ?? e.time.add(const Duration(hours: 1));
      final backing = sigs.where((s) => s.kind != SignalKind.calendar && !s.time.isBefore(e.time.subtract(const Duration(minutes: 10))) && !s.time.isAfter(end)).toList();
      final clash = r.contradictions.where((x) => x.signalIds.contains(e.id)).firstOrNull;
      if (clash != null) {
        points.add(AnswerPoint(text: '**${e.title}** (${_when(e.time)} to ${_when(end)}): ${clash.headline}', inferred: true, sources: [e.id, ...clash.signalIds.where((i) => i != e.id).take(2)]));
      } else if (backing.isNotEmpty) {
        attended++;
        final kinds = backing.map((s) => s.kind.short.toLowerCase()).toSet().join(' and ');
        points.add(AnswerPoint(
          text: '**${e.title}** (${_when(e.time)} to ${_when(end)})${e.place != null ? ' at ${e.place}' : ''}: you were there, $kinds from ${_when(backing.first.time)} back it up.',
          inferred: false,
          sources: [e.id, ...backing.take(2).map((s) => s.id)],
        ));
      } else {
        points.add(AnswerPoint(
          text: '**${e.title}** (${_when(e.time)} to ${_when(end)}) was on your calendar, but nothing on the phone confirms you went.',
          inferred: true,
          sources: [e.id],
        ));
      }
    }
    final lead = attended == 0
        ? 'You had **${events.length}** event${events.length == 1 ? '' : 's'} on $day, but nothing on your phone confirms you attended.'
        : attended == events.length
            ? 'On $day you attended **${events.length == 1 ? events.first.title : '${events.length} events'}**, and your phone backs it up.'
            : 'You had **${events.length}** events on $day; **$attended** ${attended == 1 ? 'is' : 'are'} backed up by what your phone recorded.';
    return Answer(text: lead, points: points, confidence: attended == events.length ? 'high' : 'medium');
  }

  static Answer _photos(Reconstruction r, List<Signal> sigs, String day) {
    final photos = sigs.where((s) => s.kind == SignalKind.photo || s.kind == SignalKind.screenshot).toList();
    if (photos.isEmpty) return Answer(text: 'No photos or screenshots on file for **$day**. ${_overviewLine(r, sigs)}', confidence: 'high');
    final byPart = <int, List<Signal>>{};
    for (final p in photos) {
      byPart.putIfAbsent(DaySummary.partOf(p.time), () => []).add(p);
    }
    final busiest = byPart.entries.reduce((a, b) => a.value.length >= b.value.length ? a : b);
    return Answer(
      text: 'You took **${photos.length}** photo${photos.length == 1 ? '' : 's'} on $day, from ${_when(photos.first.time)} to ${_when(photos.last.time)}, '
          'most of them in the **${DaySummary.parts[busiest.key].$1.toLowerCase()}**.',
      points: [
        for (final e in byPart.entries)
          AnswerPoint(
            text: '**${DaySummary.parts[e.key].$1}**: ${e.value.length} between ${_when(e.value.first.time)} and ${_when(e.value.last.time)}'
                '${e.value.first.place != null ? ', at ${e.value.first.place}' : ''}',
            inferred: false,
            sources: e.value.take(3).map((s) => s.id).toList(),
          ),
      ],
      confidence: 'high',
    );
  }

  static Answer _people(Reconstruction r, List<Signal> sigs, String day) {
    final msgs = sigs.where((s) => s.kind == SignalKind.message).toList();
    if (msgs.isEmpty) {
      return Answer(text: 'No messages on file for **$day**, so Retrace can\'t say who you were with. Import a WhatsApp chat export to add them.', confidence: 'medium');
    }
    final who = <String, List<Signal>>{};
    for (final m in msgs) {
      final name = m.title.startsWith('Sent') ? 'You' : (m.detail?.split(':').first.trim() ?? 'Someone');
      who.putIfAbsent(name, () => []).add(m);
    }
    final others = who.keys.where((k) => k != 'You').toList();
    return Answer(
      text: others.isEmpty
          ? 'You sent **${msgs.length}** message${msgs.length == 1 ? '' : 's'} on $day.'
          : 'On $day you were in touch with **${others.take(3).join(', ')}**${others.length > 3 ? ' and ${others.length - 3} more' : ''}.',
      points: [
        for (final e in who.entries)
          AnswerPoint(text: '**${e.key}**: ${e.value.length} message${e.value.length == 1 ? '' : 's'}, first at ${_when(e.value.first.time)}', inferred: false, sources: e.value.take(2).map((s) => s.id).toList()),
      ],
      confidence: 'medium',
    );
  }

  static Answer _moves(Reconstruction r, String day) {
    final moves = r.entries.where((e) => RegExp(r'^(Left|Arrived|Travelled|Got)', caseSensitive: false).hasMatch(e.label)).toList();
    if (moves.isEmpty) {
      final first = r.clusters.first, last = r.clusters.last;
      return Answer(
        text: 'There\'s no location history for **$day**, so exact departures aren\'t known. Your first signal was at **${_when(first.start)}** and the last at **${_when(last.end)}**.',
        points: [
          AnswerPoint(text: 'First: ${first.place ?? first.label} at ${_when(first.start)}', inferred: true, sources: first.signalIds.take(1).toList()),
          AnswerPoint(text: 'Last: ${last.place ?? last.label} at ${_when(last.end)}', inferred: true, sources: last.signalIds.take(1).toList()),
        ],
        confidence: 'low',
      );
    }
    return Answer(
      text: 'Here is how you moved on **$day**: ${moves.length} step${moves.length == 1 ? '' : 's'}, from ${_when(moves.first.time)} to ${_when(moves.last.time)}.',
      points: [
        for (final m in moves.take(6))
          AnswerPoint(text: '${m.timeQualifier != null ? '${m.timeQualifier} ' : ''}**${_when(m.time)}** ${m.label}', inferred: m.basis == EntryBasis.inferred, sources: m.signalIds.take(2).toList()),
      ],
      confidence: moves.every((m) => m.basis == EntryBasis.evidence) ? 'high' : 'medium',
    );
  }

  static Answer _apps(Reconstruction r, List<Signal> sigs, String day) {
    final apps = sigs.where((s) => s.kind == SignalKind.app).toList();
    if (apps.isEmpty) {
      return Answer(text: 'No screen time on file for **$day**. Connect screen time from the Phone use card to see which apps you used.', confidence: 'high');
    }
    final total = <String, Duration>{};
    for (final a in apps) {
      final n = a.title.split(' for ').first;
      total[n] = (total[n] ?? Duration.zero) + (a.end ?? a.time).difference(a.time);
    }
    final top = total.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final sum = total.values.fold(Duration.zero, (a, b) => a + b);
    return Answer(
      text: 'You spent **${durationLabel(sum)}** in apps on $day. **${top.first.key}** took the most, ${durationLabel(top.first.value)}.',
      points: [
        for (final e in top.take(4))
          AnswerPoint(text: '**${e.key}**: ${durationLabel(e.value)}', inferred: false, sources: apps.where((a) => a.title.startsWith(e.key)).take(2).map((s) => s.id).toList()),
      ],
      confidence: 'high',
    );
  }

  static Answer _places(Reconstruction r, List<Signal> sigs, String day) {
    final named = r.clusters.where((c) => c.place != null).toList();
    if (named.isEmpty) {
      return Answer(
        text: 'Your photos and signals for **$day** carry no location, so places aren\'t known. ${_overviewLine(r, sigs)}',
        confidence: 'low',
      );
    }
    return Answer(
      text: 'On $day you were at **${named.map((c) => c.place).toSet().length}** place${named.length == 1 ? '' : 's'}, starting at **${named.first.place}**.',
      points: [
        for (final c in named)
          AnswerPoint(
            text: '**${c.place}**, ${_when(c.start)} to ${_when(c.end)} (${durationLabel(c.end.difference(c.start))})',
            inferred: false,
            sources: c.signalIds.take(2).toList(),
          ),
      ],
      confidence: 'high',
    );
  }

  static String _overviewLine(Reconstruction r, List<Signal> sigs) =>
      'What is on file runs from **${_when(sigs.first.time)}** to **${_when(sigs.last.time)}** across ${r.clusters.length} moment${r.clusters.length == 1 ? '' : 's'}.';
}
