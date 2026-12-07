import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../model/reconstruction.dart';
import '../model/signal.dart';
import 'widgets/day_summary.dart';
import 'widgets/kit.dart' show durationLabel;

const _navy = PdfColor.fromInt(0xFF16115E);
const _indigo = PdfColor.fromInt(0xFF3730AA);
const _orange = PdfColor.fromInt(0xFFFF653F);
const _yellow = PdfColor.fromInt(0xFFFFC85C);
const _muted = PdfColor.fromInt(0xFF6B6890);
const _line = PdfColor.fromInt(0xFFE4E2F0);
const _tint = PdfColor.fromInt(0xFFF5F4FB);
const _white = PdfColors.white;

PdfColor _pdf(int argb) => PdfColor.fromInt(argb);

/// Builds a PDF report of a reconstruction and opens the share sheet.
Future<void> shareReport(Reconstruction r, {String? summary}) async {
  final bytes = await buildReport(r, summary: summary);
  await Printing.sharePdf(bytes: bytes, filename: 'retrace-${DateFormat('yyyy-MM-dd').format(r.from)}.pdf');
}

Future<pw.Font?> _font(String w) async {
  try {
    return pw.Font.ttf(await rootBundle.load('assets/fonts/pdf/jakarta-$w.ttf'));
  } catch (_) {
    return null;
  }
}

Future<Uint8List> buildReport(Reconstruction r, {String? summary}) async {
  final regular = await _font('400'), semi = await _font('600'), bold = await _font('800');
  final theme = pw.ThemeData.withFont(
    base: regular ?? pw.Font.helvetica(),
    bold: bold ?? pw.Font.helveticaBold(),
  );
  final semiFont = semi ?? bold ?? pw.Font.helveticaBold();

  final hm = DateFormat('HH:mm');
  final sigs = [...r.signals.values]..sort((a, b) => a.time.compareTo(b.time));
  final first = sigs.isEmpty ? r.from : sigs.first.time;
  final last = sigs.isEmpty ? r.from : sigs.last.time;
  final entries = [...r.entries]..sort((a, b) => a.time.compareTo(b.time));
  final places = r.clusters.where((c) => c.place != null).toList();
  final photoSigs = sigs.where((s) => s.kind == SignalKind.photo || s.kind == SignalKind.screenshot).toList();

  final byPart = List.generate(DaySummary.parts.length, (_) => <Signal>[]);
  for (final s in sigs) {
    byPart[DaySummary.partOf(s.time)].add(s);
  }
  final headline = summary != null && summary.length < 260 ? summary : DaySummary.headline(r, sigs, byPart.map((l) => l.length).toList());

  // Up to nine photos, spread across the day.
  final photos = <(pw.MemoryImage, Signal)>[];
  if (!kIsWeb) {
    final picks = photoSigs.where((s) => s.kind == SignalKind.photo && s.mediaPath != null).toList();
    final step = picks.length <= 9 ? 1 : picks.length / 9;
    for (var i = 0.0; i < picks.length && photos.length < 9; i += step) {
      final s = picks[i.floor()];
      try {
        final f = File(s.mediaPath!);
        if (f.existsSync()) photos.add((pw.MemoryImage(await f.readAsBytes()), s));
      } catch (_) {}
    }
  }

  pw.TextStyle t(double size, {PdfColor c = _navy, pw.Font? font, double ls = 0, double lh = 1.3}) =>
      pw.TextStyle(fontSize: size, color: c, font: font, letterSpacing: ls, lineSpacing: size * (lh - 1));
  pw.TextStyle b(double size, {PdfColor c = _navy, double ls = 0}) =>
      pw.TextStyle(fontSize: size, color: c, fontWeight: pw.FontWeight.bold, letterSpacing: ls);

  pw.Widget section(String title, {String? note}) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 22, bottom: 10),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text(title, style: b(14)),
          if (note != null) ...[
            pw.SizedBox(width: 8),
            pw.Padding(padding: const pw.EdgeInsets.only(bottom: 1.5), child: pw.Text(note, style: t(8.5, c: _muted))),
          ],
        ]),
      );

  pw.Widget tile(String n, String label, PdfColor c) => pw.Expanded(
        child: pw.Container(
          margin: const pw.EdgeInsets.symmetric(horizontal: 3),
          padding: const pw.EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: pw.BoxDecoration(color: _white, borderRadius: pw.BorderRadius.circular(10), border: pw.Border.all(color: _line)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(n, style: b(22, c: c, ls: -0.6)),
            pw.Text(label, style: t(8, c: _muted)),
          ]),
        ),
      );

  // A horizontal bar of the day: moments coloured by time of day, quiet
  // stretches pale, from the first to the last signal.
  pw.Widget dayBar() {
    final from = DateTime(first.year, first.month, first.day, first.hour);
    final to = DateTime(last.year, last.month, last.day, last.hour).add(const Duration(hours: 1));
    final segs = <(int, PdfColor)>[];
    var cur = from;
    for (final c in r.clusters) {
      final s = c.start.isBefore(cur) ? cur : c.start;
      final e = c.end.isAfter(to) ? to : c.end;
      if (s.isAfter(cur)) segs.add((s.difference(cur).inMinutes, _tint));
      final mins = e.difference(s).inMinutes;
      segs.add((mins < 6 ? 6 : mins, _pdf(DaySummary.parts[DaySummary.partOf(c.start)].$4.toARGB32())));
      if (e.isAfter(cur)) cur = e.isAfter(s) ? e : s.add(Duration(minutes: mins < 6 ? 6 : mins));
    }
    if (to.isAfter(cur)) segs.add((to.difference(cur).inMinutes, _tint));
    final hours = to.difference(from).inHours;
    final every = hours <= 6 ? 1 : (hours <= 12 ? 2 : 3);
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.ClipRRect(
        horizontalRadius: 6,
        verticalRadius: 6,
        child: pw.SizedBox(
          height: 22,
          child: pw.Row(children: [
            for (final (m, c) in segs.where((s) => s.$1 > 0))
              pw.Expanded(flex: m, child: pw.Container(color: c, margin: const pw.EdgeInsets.only(right: 1.2))),
          ]),
        ),
      ),
      pw.SizedBox(height: 4),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        for (var h = 0; h <= hours; h += every) pw.Text(hm.format(from.add(Duration(hours: h))), style: t(7, c: _muted)),
      ]),
      pw.SizedBox(height: 8),
      pw.Wrap(spacing: 14, runSpacing: 4, children: [
        for (var i = 0; i < DaySummary.parts.length; i++)
          if (byPart[i].isNotEmpty)
            pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
              pw.Container(width: 8, height: 8, decoration: pw.BoxDecoration(color: _pdf(DaySummary.parts[i].$4.toARGB32()), borderRadius: pw.BorderRadius.circular(2))),
              pw.SizedBox(width: 4),
              pw.Text(DaySummary.parts[i].$1, style: t(7.5, c: _muted)),
            ]),
        pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
          pw.Container(width: 8, height: 8, decoration: pw.BoxDecoration(color: _tint, border: pw.Border.all(color: _line, width: .5), borderRadius: pw.BorderRadius.circular(2))),
          pw.SizedBox(width: 4),
          pw.Text('Nothing recorded', style: t(7.5, c: _muted)),
        ]),
      ]),
    ]);
  }

  String basis(EntryBasis e) => switch (e) {
        EntryBasis.evidence => 'Recorded',
        EntryBasis.scheduled => 'Planned',
        EntryBasis.inferred => 'Worked out',
      };
  PdfColor tone(EntryBasis e) => switch (e) {
        EntryBasis.evidence => _indigo,
        EntryBasis.scheduled => _muted,
        EntryBasis.inferred => const PdfColor.fromInt(0xFFD48A00),
      };

  pw.Widget entryRow(TimelineEntry e) => pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(width: 40, child: pw.Padding(padding: const pw.EdgeInsets.only(top: 1), child: pw.Text(hm.format(e.time), style: pw.TextStyle(font: semiFont, fontSize: 9, color: _navy)))),
          pw.Container(
            width: 9,
            height: 9,
            margin: const pw.EdgeInsets.only(top: 2, right: 10),
            decoration: pw.BoxDecoration(
              color: e.basis == EntryBasis.evidence ? _indigo : _white,
              shape: pw.BoxShape.circle,
              border: pw.Border.all(color: tone(e.basis), width: 1.6),
            ),
          ),
          pw.Expanded(
            child: pw.Container(
              padding: const pw.EdgeInsets.only(bottom: 9),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text(e.label, style: pw.TextStyle(font: semiFont, fontSize: 10, color: _navy)),
                pw.SizedBox(height: 1.5),
                pw.Text(e.rationale, style: t(7.8, c: _muted, lh: 1.35)),
              ]),
            ),
          ),
          pw.SizedBox(width: 10),
          pw.SizedBox(
            width: 70,
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
              pw.Text(basis(e.basis), style: pw.TextStyle(font: semiFont, fontSize: 8, color: tone(e.basis))),
              pw.SizedBox(height: 3),
              pw.Row(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
                pw.Container(
                  width: 40,
                  height: 4,
                  decoration: pw.BoxDecoration(color: _line, borderRadius: pw.BorderRadius.circular(2)),
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Container(width: 40 * e.confidence, height: 4, decoration: pw.BoxDecoration(color: tone(e.basis), borderRadius: pw.BorderRadius.circular(2))),
                ),
                pw.SizedBox(width: 4),
                pw.Text('${(e.confidence * 100).round()}%', style: t(7, c: _muted)),
              ]),
            ]),
          ),
        ],
      );

  // Timeline grouped under each moment.
  final groups = <(EventCluster?, List<TimelineEntry>)>[];
  for (final e in entries) {
    final c = r.clusters.where((c) => !e.time.isBefore(c.start) && !e.time.isAfter(c.end)).firstOrNull;
    if (groups.isNotEmpty && groups.last.$1 == c) {
      groups.last.$2.add(e);
    } else {
      groups.add((c, [e]));
    }
  }

  final longest = r.clusters.isEmpty ? 1 : r.clusters.map((c) => c.end.difference(c.start).inMinutes).reduce((a, b) => a > b ? a : b);
  final day = DateFormat('EEEE d MMMM yyyy').format(r.from);

  final logo = pw.MemoryImage((await rootBundle.load('assets/icon/icon.png')).buffer.asUint8List());
  pw.Widget mark(double size) => pw.ClipRRect(
        horizontalRadius: size * 0.24,
        verticalRadius: size * 0.24,
        child: pw.Image(logo, width: size, height: size),
      );

  final doc = pw.Document(title: 'Retrace: $day', author: 'Retrace', creator: 'Retrace');
  doc.addPage(pw.MultiPage(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(40, 36, 40, 34),
      theme: theme,
      buildBackground: (ctx) => ctx.pageNumber != 1
          ? pw.SizedBox()
          : pw.FullPage(
              ignoreMargins: true,
              child: pw.Stack(children: [
                pw.Positioned(left: 0, right: 0, top: 0, child: pw.Container(height: 214, color: _navy)),
                pw.Positioned(right: -40, top: -50, child: pw.Container(width: 190, height: 190, decoration: const pw.BoxDecoration(color: _indigo, shape: pw.BoxShape.circle))),
                pw.Positioned(right: 70, top: 120, child: pw.Container(width: 54, height: 54, decoration: const pw.BoxDecoration(color: _orange, shape: pw.BoxShape.circle))),
                pw.Positioned(right: 40, top: 92, child: pw.Container(width: 22, height: 22, decoration: const pw.BoxDecoration(color: _yellow, shape: pw.BoxShape.circle))),
              ]),
            ),
    ),
    header: (ctx) => ctx.pageNumber == 1
        ? pw.SizedBox()
        : pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 14),
            child: pw.Row(children: [
              mark(12),
              pw.SizedBox(width: 6),
              pw.Text('RETRACE', style: b(8, c: _indigo, ls: 2)),
              pw.SizedBox(width: 8),
              pw.Text(day, style: t(8, c: _muted)),
            ]),
          ),
    footer: (ctx) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 12),
      child: pw.Row(children: [
        pw.Container(width: 6, height: 6, decoration: const pw.BoxDecoration(color: _orange, shape: pw.BoxShape.circle)),
        pw.SizedBox(width: 6),
        pw.Text('Reconstructed on this phone by Retrace. Nothing was uploaded.', style: t(7.5, c: _muted)),
        pw.Spacer(),
        pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}', style: t(7.5, c: _muted)),
      ]),
    ),
    build: (ctx) => [
      // Cover band content (drawn over the navy background).
      pw.SizedBox(
        height: 180,
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Row(children: [
            mark(26),
            pw.SizedBox(width: 9),
            pw.Text('Retrace', style: b(14, c: _white, ls: -0.2)),
          ]),
          pw.Spacer(),
          pw.Text(DateFormat('EEEE d MMMM').format(r.from), style: b(28, c: _white, ls: -0.8)),
          pw.SizedBox(height: 4),
          pw.Text(r.focusTitle ?? 'Your day, retraced', style: t(13, c: const PdfColor(1, 1, 1, 0.85))),
          pw.SizedBox(height: 10),
          if (sigs.isEmpty)
            pw.Text('Nothing on file', style: t(9, c: _yellow))
          else
            pw.Row(children: [
              for (final (k, v) in [
                ('FIRST', hm.format(first)),
                ('LAST', hm.format(last)),
                ('SPAN', durationLabel(last.difference(first))),
                ('SIGNALS', '${sigs.length}'),
              ])
                pw.Padding(
                  padding: const pw.EdgeInsets.only(right: 22),
                  child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                    pw.Text(k, style: b(6.5, c: _yellow, ls: 1.5)),
                    pw.SizedBox(height: 2),
                    pw.Text(v, style: b(11, c: _white)),
                  ]),
                ),
            ]),
          pw.SizedBox(height: 18),
        ]),
      ),
      pw.SizedBox(height: 22),
      pw.Row(children: [
        tile('${places.isEmpty ? r.clusters.length : places.length}', places.isEmpty ? 'moments' : 'places', _navy),
        tile('${r.count(EntryBasis.evidence)}', 'recorded', _indigo),
        tile('${r.count(EntryBasis.inferred)}', 'worked out', const PdfColor.fromInt(0xFFD48A00)),
        tile('${r.contradictions.length}', 'conflicts resolved', _orange),
        tile('${photoSigs.length}', 'photos', _pdf(0xFF1F9E7A)),
      ]),

      section('The day in short'),
      pw.Container(
        padding: const pw.EdgeInsets.all(16),
        decoration: pw.BoxDecoration(color: _tint, borderRadius: pw.BorderRadius.circular(12)),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(headline, style: pw.TextStyle(font: semiFont, fontSize: 12.5, color: _navy, lineSpacing: 3)),
          pw.SizedBox(height: 12),
          for (var i = 0; i < DaySummary.parts.length; i++)
            if (byPart[i].isNotEmpty)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 8),
                child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.Container(
                    width: 4,
                    height: 26,
                    margin: const pw.EdgeInsets.only(right: 10),
                    decoration: pw.BoxDecoration(color: _pdf(DaySummary.parts[i].$4.toARGB32()), borderRadius: pw.BorderRadius.circular(2)),
                  ),
                  pw.Expanded(
                    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                      pw.Row(children: [
                        pw.Text(DaySummary.parts[i].$1, style: b(10)),
                        pw.SizedBox(width: 8),
                        pw.Text('${hm.format(byPart[i].first.time)} to ${hm.format(byPart[i].last.time)}', style: t(8, c: _muted)),
                      ]),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        DaySummary.describe(byPart[i], r.clusters.where((c) => DaySummary.partOf(c.start) == i).toList()),
                        style: t(9, c: _muted, lh: 1.35),
                      ),
                    ]),
                  ),
                ]),
              ),
        ]),
      ),

      if (sigs.isNotEmpty) ...[
        section('Across the day'),
        dayBar(),
      ],

      if (photos.isNotEmpty) ...[
        section('Photos', note: photoSigs.length > photos.length ? '${photos.length} of ${photoSigs.length}' : null),
        pw.Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (img, s) in photos)
            pw.SizedBox(
              width: 165,
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.ClipRRect(
                  horizontalRadius: 8,
                  verticalRadius: 8,
                  child: pw.Image(img, width: 165, height: 118, fit: pw.BoxFit.cover),
                ),
                pw.SizedBox(height: 3),
                pw.Text('${hm.format(s.time)}${s.place != null ? '   ${s.place}' : ''}', style: t(7.5, c: _muted)),
              ]),
            ),
        ]),
      ],

      if (r.clusters.isNotEmpty) ...[
        section(places.isEmpty ? 'Moments' : 'Where you were'),
        for (var i = 0; i < r.clusters.length; i++)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 7),
            child: pw.Row(children: [
              pw.Container(
                width: 18,
                height: 18,
                alignment: pw.Alignment.center,
                decoration: pw.BoxDecoration(color: _pdf(DaySummary.parts[DaySummary.partOf(r.clusters[i].start)].$4.toARGB32()), shape: pw.BoxShape.circle),
                child: pw.Text('${i + 1}', style: b(7.5, c: _white)),
              ),
              pw.SizedBox(width: 10),
              pw.SizedBox(width: 150, child: pw.Text(r.clusters[i].place ?? r.clusters[i].label, style: pw.TextStyle(font: semiFont, fontSize: 9.5, color: _navy))),
              pw.Expanded(
                child: pw.Container(
                  height: 6,
                  decoration: pw.BoxDecoration(color: _line, borderRadius: pw.BorderRadius.circular(3)),
                  alignment: pw.Alignment.centerLeft,
                  child: pw.LayoutBuilder(builder: (c, box) {
                    final w = (box?.maxWidth ?? 100) * (r.clusters[i].end.difference(r.clusters[i].start).inMinutes / (longest == 0 ? 1 : longest)).clamp(0.04, 1.0);
                    return pw.Container(width: w, height: 6, decoration: pw.BoxDecoration(color: _indigo, borderRadius: pw.BorderRadius.circular(3)));
                  }),
                ),
              ),
              pw.SizedBox(width: 10),
              pw.SizedBox(
                width: 92,
                child: pw.Text(
                  '${hm.format(r.clusters[i].start)} to ${hm.format(r.clusters[i].end)}',
                  textAlign: pw.TextAlign.right,
                  style: t(8, c: _muted),
                ),
              ),
            ]),
          ),
      ],

      if (r.contradictions.isNotEmpty) ...[
        section('What did not add up', note: 'and how it was resolved'),
        for (final x in r.contradictions)
          pw.Container(
            margin: const pw.EdgeInsets.only(bottom: 8),
            padding: const pw.EdgeInsets.fromLTRB(14, 10, 14, 10),
            decoration: pw.BoxDecoration(
              color: const PdfColor.fromInt(0xFFFFF1EC),
              borderRadius: pw.BorderRadius.circular(10),
              border: pw.Border.all(color: const PdfColor.fromInt(0xFFFFD3C5)),
            ),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Row(children: [
                pw.Text(hm.format(x.time), style: b(9, c: _orange)),
                pw.SizedBox(width: 8),
                pw.Expanded(child: pw.Text(x.headline, style: b(10))),
              ]),
              pw.SizedBox(height: 4),
              pw.Text(x.resolution, style: t(8.5, c: _muted, lh: 1.35)),
            ]),
          ),
      ],

      section('Timeline', note: 'every entry, with where it came from'),
      for (final (c, es) in groups) ...[
        if (c != null)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 6, bottom: 8),
            child: pw.Row(children: [
              pw.Container(width: 3, height: 12, color: _pdf(DaySummary.parts[DaySummary.partOf(c.start)].$4.toARGB32())),
              pw.SizedBox(width: 6),
              pw.Text(c.place ?? c.label, style: b(10.5)),
              pw.SizedBox(width: 8),
              pw.Text('${hm.format(c.start)} to ${hm.format(c.end)}', style: t(8, c: _muted)),
            ]),
          ),
        for (final e in es) entryRow(e),
      ],

      if (r.gaps.isNotEmpty) ...[
        section('Silent stretches', note: 'nothing was recorded, so nothing is guessed'),
        pw.Wrap(spacing: 6, runSpacing: 6, children: [
          for (final g in r.gaps)
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: pw.BoxDecoration(color: _tint, borderRadius: pw.BorderRadius.circular(12), border: pw.Border.all(color: _line)),
              child: pw.Text('${hm.format(g.start)} to ${hm.format(g.end)}   ${durationLabel(g.length)}', style: t(8, c: _navy)),
            ),
        ]),
      ],
    ],
  ));
  return doc.save();
}
