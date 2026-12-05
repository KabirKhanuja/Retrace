import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../engine/narrator.dart';
import '../model/reconstruction.dart';
import '../model/signal.dart';

const _navy = PdfColor.fromInt(0xFF16115E);
const _indigo = PdfColor.fromInt(0xFF3730AA);
const _orange = PdfColor.fromInt(0xFFFF653F);
const _yellow = PdfColor.fromInt(0xFFFFC85C);
const _muted = PdfColor.fromInt(0xFF6B6890);
const _line = PdfColor.fromInt(0xFFE4E2F0);

/// Builds a PDF report of a reconstruction and opens the share sheet.
Future<void> shareReport(Reconstruction r, {String? summary}) async {
  final bytes = await buildReport(r, summary: summary);
  await Printing.sharePdf(bytes: bytes, filename: 'retrace-${DateFormat('yyyy-MM-dd').format(r.from)}.pdf');
}

Future<Uint8List> buildReport(Reconstruction r, {String? summary}) async {
  pw.Font? font;
  try {
    font = pw.Font.ttf(await rootBundle.load('assets/fonts/PlusJakartaSans.ttf'));
  } catch (_) {}
  final theme = font == null ? pw.ThemeData() : pw.ThemeData.withFont(base: font, bold: font);
  final day = DateFormat('EEEE d MMMM yyyy').format(r.from);
  final hm = DateFormat('h:mm a');
  final entries = [...r.entries]..sort((a, b) => a.time.compareTo(b.time));

  // Up to six photos from the moment, read from the phone.
  final photos = <pw.MemoryImage>[];
  if (!kIsWeb) {
    for (final s in r.signals.values.where((s) => s.kind == SignalKind.photo && s.mediaPath != null)) {
      if (photos.length == 6) break;
      try {
        final f = File(s.mediaPath!);
        if (f.existsSync()) photos.add(pw.MemoryImage(await f.readAsBytes()));
      } catch (_) {}
    }
  }

  String basis(EntryBasis b) => switch (b) {
        EntryBasis.evidence => 'Recorded',
        EntryBasis.scheduled => 'Planned',
        EntryBasis.inferred => 'Inferred',
      };
  PdfColor tone(EntryBasis b) => switch (b) {
        EntryBasis.evidence => _indigo,
        EntryBasis.scheduled => _muted,
        EntryBasis.inferred => _yellow,
      };

  pw.Widget stat(String n, String label, PdfColor c) => pw.Expanded(
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(n, style: pw.TextStyle(fontSize: 22, color: c, fontWeight: pw.FontWeight.bold)),
          pw.Text(label, style: const pw.TextStyle(fontSize: 9, color: _muted)),
        ]),
      );

  pw.Widget heading(String t) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 18, bottom: 8),
        child: pw.Text(t, style: pw.TextStyle(fontSize: 13, color: _navy, fontWeight: pw.FontWeight.bold)),
      );

  final doc = pw.Document(title: 'Retrace: $day', creator: 'Retrace');
  doc.addPage(pw.MultiPage(
    theme: theme,
    pageFormat: PdfPageFormat.a4.copyWith(marginLeft: 40, marginRight: 40, marginTop: 40, marginBottom: 40),
    footer: (c) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Text('Reconstructed on device by Retrace', style: const pw.TextStyle(fontSize: 8, color: _muted)),
      pw.Text('${c.pageNumber} / ${c.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: _muted)),
    ]),
    build: (c) => [
      pw.Container(
        padding: const pw.EdgeInsets.all(20),
        decoration: pw.BoxDecoration(color: _navy, borderRadius: pw.BorderRadius.circular(14)),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(day, style: const pw.TextStyle(fontSize: 10, color: _yellow)),
          pw.SizedBox(height: 4),
          pw.Text(r.focusTitle ?? 'Your day, retraced',
              style: pw.TextStyle(fontSize: 22, color: PdfColors.white, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.Text('${hm.format(r.from)} to ${hm.format(r.to)}', style: const pw.TextStyle(fontSize: 10, color: PdfColors.white)),
        ]),
      ),
      pw.SizedBox(height: 16),
      pw.Row(children: [
        stat('${r.clusters.length}', 'places and moments', _navy),
        stat('${r.count(EntryBasis.evidence)}', 'recorded', _indigo),
        stat('${r.count(EntryBasis.inferred)}', 'inferred', _yellow),
        stat('${r.contradictions.length}', 'conflicts', _orange),
        stat('${r.signals.length}', 'signals', _muted),
      ]),
      heading('Summary'),
      pw.Text(summary ?? LocalNarrator.describe(r), style: const pw.TextStyle(fontSize: 10.5, lineSpacing: 3)),
      if (photos.isNotEmpty) ...[
        heading('Photos'),
        pw.Wrap(spacing: 6, runSpacing: 6, children: [
          for (final p in photos)
            pw.ClipRRect(
              horizontalRadius: 8,
              verticalRadius: 8,
              child: pw.Image(p, width: 162, height: 120, fit: pw.BoxFit.cover),
            ),
        ]),
      ],
      if (r.clusters.isNotEmpty) ...[
        heading('Where you were'),
        for (var i = 0; i < r.clusters.length; i++)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 6),
            child: pw.Row(children: [
              pw.Container(
                width: 18,
                height: 18,
                alignment: pw.Alignment.center,
                decoration: const pw.BoxDecoration(color: _indigo, shape: pw.BoxShape.circle),
                child: pw.Text('${i + 1}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.white)),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(child: pw.Text(r.clusters[i].place ?? r.clusters[i].label, style: const pw.TextStyle(fontSize: 10.5))),
              pw.Text('${hm.format(r.clusters[i].start)} – ${hm.format(r.clusters[i].end)}',
                  style: const pw.TextStyle(fontSize: 9, color: _muted)),
            ]),
          ),
      ],
      heading('Timeline'),
      pw.Table(
        border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.6)),
        columnWidths: const {0: pw.FixedColumnWidth(58), 1: pw.FlexColumnWidth(), 2: pw.FixedColumnWidth(58), 3: pw.FixedColumnWidth(36)},
        children: [
          for (final e in entries)
            pw.TableRow(
              verticalAlignment: pw.TableCellVerticalAlignment.top,
              children: [
                pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 5), child: pw.Text(hm.format(e.time), style: const pw.TextStyle(fontSize: 9))),
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 5),
                  child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                    pw.Text(e.label, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _navy)),
                    pw.Text(e.rationale, style: const pw.TextStyle(fontSize: 8, color: _muted)),
                  ]),
                ),
                pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 5), child: pw.Text(basis(e.basis), style: pw.TextStyle(fontSize: 9, color: tone(e.basis)))),
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 5),
                  child: pw.Text('${(e.confidence * 100).round()}%', textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 9)),
                ),
              ],
            ),
        ],
      ),
      if (r.contradictions.isNotEmpty) ...[
        heading('Conflicts found'),
        for (final x in r.contradictions)
          pw.Container(
            margin: const pw.EdgeInsets.only(bottom: 6),
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(color: const PdfColor.fromInt(0xFFFFEEE8), borderRadius: pw.BorderRadius.circular(8)),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text('${hm.format(x.time)}  ${x.headline}', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _navy)),
              pw.Text(x.resolution, style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
            ]),
          ),
      ],
      if (r.gaps.isNotEmpty) ...[
        heading('Silent stretches'),
        pw.Text(
          r.gaps.map((g) => '${hm.format(g.start)} – ${hm.format(g.end)}').join('\n'),
          style: const pw.TextStyle(fontSize: 9.5, color: _muted, lineSpacing: 2),
        ),
        pw.SizedBox(height: 4),
        pw.Text('Nothing was recorded here, so nothing is guessed.', style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
      ],
    ],
  ));
  return doc.save();
}
