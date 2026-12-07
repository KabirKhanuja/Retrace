import 'dart:convert';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifecache/ingest/device.dart';
import 'package:lifecache/ingest/doc_text.dart';

List<int> zip(Map<String, String> parts) {
  final a = Archive();
  parts.forEach((name, xml) => a.addFile(ArchiveFile.string(name, xml)));
  return ZipEncoder().encodeBytes(a);
}

String core({String? title, String? modified}) => '<?xml version="1.0"?>'
    '<cp:coreProperties xmlns:cp="x" xmlns:dc="y" xmlns:dcterms="z">'
    '${title == null ? '' : '<dc:title>$title</dc:title>'}'
    '<dcterms:created xsi:type="dcterms:W3CDTF">2026-11-20T08:00:00Z</dcterms:created>'
    '${modified == null ? '' : '<dcterms:modified xsi:type="dcterms:W3CDTF">$modified</dcterms:modified>'}'
    '</cp:coreProperties>';

String slide(String title, List<String> body) => '<p:sld><p:cSld><p:spTree>'
    '<p:sp><p:nvSpPr><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr><p:txBody><a:p><a:r><a:t>$title</a:t></a:r></a:p></p:txBody></p:sp>'
    '<p:sp><p:txBody>${body.map((b) => '<a:p><a:r><a:t>$b</a:t></a:r></a:p>').join()}</p:txBody></p:sp>'
    '</p:spTree></p:cSld></p:sld>';

void main() {
  group('DocText', () {
    test('pptx: slide count, first slide title, core modified time', () {
      final bytes = zip({
        'docProps/core.xml': core(modified: '2026-11-26T04:22:08Z'),
        'ppt/slides/slide1.xml': slide('Final review deck', ['Team &amp; guide', 'Northgate College']),
        'ppt/slides/slide2.xml': slide('Problem', ['Phones forget']),
        'ppt/slides/slide10.xml': slide('Thanks', []),
      });
      final d = DocText.read('Project_Final_v7.pptx', bytes)!;
      expect(d.type, 'Presentation');
      expect(d.title, 'Final review deck');
      expect(d.extent, '3 slides');
      expect(d.headline, 'Presentation: Final review deck (3 slides)');
      expect(d.snippet, contains('Problem'));
      expect(d.snippet, contains('Team & guide'));
      expect(d.time!.toUtc(), DateTime.utc(2026, 11, 26, 4, 22, 8));
    });

    test('pptx: core title wins over slide text', () {
      final d = DocText.read('deck.pptx', zip({
        'docProps/core.xml': core(title: 'Hackathon pitch'),
        'ppt/slides/slide1.xml': slide('Welcome', []),
      }))!;
      expect(d.title, 'Hackathon pitch');
      expect(d.snippet, 'Welcome');
      expect(d.time!.toUtc(), DateTime.utc(2026, 11, 20, 8));
    });

    test('docx: heading as title, paragraphs as snippet, page count', () {
      final d = DocText.read('notes.docx', zip({
        'docProps/core.xml': core(modified: '2026-11-26T05:00:00Z'),
        'docProps/app.xml': '<Properties><Pages>3</Pages></Properties>',
        'word/document.xml': '<w:document><w:body>'
            '<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>Meeting notes</w:t></w:r></w:p>'
            '<w:p><w:r><w:t xml:space="preserve">Guide asked for </w:t></w:r><w:r><w:t>the final PDF.</w:t></w:r></w:p>'
            '</w:body></w:document>',
      }))!;
      expect(d.headline, 'Document: Meeting notes (3 pages)');
      expect(d.snippet, 'Guide asked for the final PDF.');
      expect(d.time!.toUtc(), DateTime.utc(2026, 11, 26, 5));
    });

    test('xlsx: sheet names', () {
      final d = DocText.read('Budget_2026.xlsx', zip({
        'xl/workbook.xml': '<workbook><sheets><sheet name="Travel" sheetId="1"/><sheet name="Food &amp; tea" sheetId="2"/></sheets></workbook>',
      }))!;
      expect(d.headline, 'Spreadsheet: Budget 2026 (2 sheets)');
      expect(d.snippet, 'Sheets: Travel, Food & tea');
      expect(d.time, isNull);
    });

    test('pdf: Info title and dates, page count, uncompressed text', () {
      const content = 'BT /F1 24 Tf 72 700 Td (Hackathon brief) Tj ET\n'
          'BT /F1 12 Tf 72 650 Td [(Rebuild a ) -250 (moment) 120 (.)] TJ ET';
      const pdf = '%PDF-1.4\n'
          '1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n'
          '2 0 obj << /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >> endobj\n'
          '3 0 obj << /Type /Page /Parent 2 0 R /Contents 5 0 R >> endobj\n'
          '4 0 obj << /Type /Page /Parent 2 0 R >> endobj\n'
          '5 0 obj << /Length ${content.length} >>\nstream\n$content\nendstream\nendobj\n'
          "6 0 obj << /Title (AD-05 \\(LifeCache\\)) /CreationDate (D:20261120090000+05'30') /ModDate (D:20261126101500+05'30') >> endobj\n"
          'trailer << /Root 1 0 R /Info 6 0 R >>\n%%EOF';
      final d = DocText.read('brief.pdf', latin1.encode(pdf))!;
      expect(d.headline, 'PDF: AD-05 (LifeCache) (2 pages)');
      expect(d.time!.toUtc(), DateTime.utc(2026, 11, 26, 4, 45));
      expect(d.snippet, contains('Hackathon brief'));
      expect(d.snippet, contains('Rebuild a moment.'));
    });

    test('pdf: FlateDecode content and UTF-16 hex title', () {
      final content = latin1.decode(const ZLibEncoder().encodeBytes(latin1.encode('BT (Inside a zipped stream) Tj ET')));
      final pdf = '%PDF-1.7\n1 0 obj << /Type /Page >> endobj\n'
          '2 0 obj << /Length ${content.length} /Filter /FlateDecode >>\nstream\n$content\nendstream\nendobj\n'
          '3 0 obj << /Title <FEFF00440065006D006F> /ModDate (D:20261126) >> endobj\n'
          'trailer << /Info 3 0 R >>';
      final d = DocText.read('x.pdf', latin1.encode(pdf))!;
      expect(d.title, 'Demo');
      expect(d.extent, '1 page');
      expect(d.snippet, 'Inside a zipped stream');
      expect(d.time, DateTime(2026, 11, 26));
    });

    test('pdf dates', () {
      expect(DocText.pdfDate("D:20261126101500+05'30'")!.toUtc(), DateTime.utc(2026, 11, 26, 4, 45));
      expect(DocText.pdfDate('D:20261126101500Z')!.toUtc(), DateTime.utc(2026, 11, 26, 10, 15));
      expect(DocText.pdfDate('D:20261126101500'), DateTime(2026, 11, 26, 10, 15));
      expect(DocText.pdfDate('garbage'), isNull);
    });

    test('text and markdown: first meaningful line', () {
      final d = DocText.read('todo.md', utf8.encode('\n# Demo day plan\n\n---\n- Charge phone\n- **Print** the brief\n'))!;
      expect(d.headline, 'Text: Demo day plan');
      expect(d.snippet, 'Charge phone · Print the brief');
      expect(DocText.read('people.csv', utf8.encode('name,"role",team\nA,B,C'))!.snippet, 'Columns: name, role, team');
      expect(DocText.read('cfg.json', utf8.encode('{"a":1,"b":2}'))!.snippet, 'Keys: a, b');
    });

    test('unknown types return null; garbage never throws', () {
      expect(DocText.read('photo.jpg', [0xFF, 0xD8, 0xFF]), isNull);
      final rnd = Random(7);
      final junk = List.generate(5000, (_) => rnd.nextInt(256));
      for (final name in ['a.pptx', 'a.docx', 'a.xlsx', 'a.pdf', 'a.txt', 'a.json', 'a.csv']) {
        final d = DocText.read(name, junk);
        expect(d, isNotNull, reason: name);
        expect(d!.title, isNotEmpty);
      }
      expect(DocText.read('Final_Deck-v2.pptx', const [])!.headline, 'Presentation: Final Deck v2');
      expect(DocText.read('a.pdf', latin1.encode('%PDF-1.4\nstream\nBT (unterminated'))!.type, 'PDF');
    });
  });

  group('App sessions', () {
    test('read as actions', () {
      expect(Device.appAction('Google Slides', 'com.google.android.apps.docs.editors.slides'),
          'Opened a presentation in Google Slides');
      expect(Device.appAction('Sheets', 'com.google.android.apps.docs.editors.sheets'), 'Opened a spreadsheet in Sheets');
      expect(Device.appAction('Drive', 'com.google.android.apps.docs'), 'Opened a document in Drive');
      expect(Device.appAction('Adobe Acrobat'), 'Opened a document in Adobe Acrobat');
      expect(Device.appAction('Zoom', 'us.zoom.videomeetings'), 'Joined a call on Zoom');
      expect(Device.appAction('Maps', 'com.google.android.apps.maps'), 'Checked directions in Maps');
      expect(Device.appAction('Uber', 'com.ubercab'), 'Looked for a ride on Uber');
      expect(Device.appAction('PhonePe', 'com.phonepe.app'), 'Opened PhonePe');
      expect(Device.appAction('WordPress'), 'Opened WordPress');
    });
  });
}
