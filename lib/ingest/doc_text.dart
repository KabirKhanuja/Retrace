import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// What a document says about itself: a clean title, a short snippet, and
/// the save time written inside it (Office core properties, PDF Info).
/// Pure Dart, best effort, never throws. Nothing leaves the phone.
class DocText {
  const DocText({required this.type, required this.title, this.snippet, this.time, this.extent});

  /// Presentation, Document, Spreadsheet, PDF or Text.
  final String type;
  final String title;

  /// Up to [maxSnippet] characters of the document's own words.
  final String? snippet;

  /// Last modified (or created) time stored inside the file, local.
  final DateTime? time;

  /// Size in the document's own unit: "12 slides", "3 pages", "2 sheets".
  final String? extent;

  /// "Presentation: Final review deck (12 slides)".
  String get headline => '$type: $title${extent == null ? '' : ' ($extent)'}';

  static const maxSnippet = 200;

  /// Text extraction is skipped above this; the file name still gives a title.
  static const maxBytes = 15 * 1024 * 1024;

  /// Office files are zips whose XML parts are small, so they get more room.
  static const maxZipBytes = 60 * 1024 * 1024;

  static const _types = {
    'pptx': 'Presentation',
    'docx': 'Document',
    'xlsx': 'Spreadsheet',
    'pdf': 'PDF',
    'txt': 'Text',
    'md': 'Text',
    'csv': 'Spreadsheet',
    'json': 'Text',
  };

  static String _ext(String name) {
    final i = name.lastIndexOf('.');
    return i < 0 ? '' : name.substring(i + 1).toLowerCase();
  }

  /// Whether [read] understands this file name.
  static bool supports(String name) => _types.containsKey(_ext(name));

  /// Whether it is worth loading [size] bytes of [name] to read it.
  static bool worthReading(String name, int size) =>
      supports(name) && size <= (const {'pptx', 'docx', 'xlsx'}.contains(_ext(name)) ? maxZipBytes : maxBytes);

  /// Reads [bytes] of a file called [name]. Returns null for file types it
  /// does not know, so callers can keep their plain "Saved `name`" entry.
  static DocText? read(String name, List<int> bytes) {
    var ext = _ext(name);
    if (!_types.containsKey(ext) && _startsWith(bytes, '%PDF')) ext = 'pdf';
    final type = _types[ext];
    if (type == null) return null;
    final fallback = DocText(type: type, title: cleanName(name));
    final limit = const {'pptx', 'docx', 'xlsx'}.contains(ext) ? maxZipBytes : maxBytes;
    if (bytes.isEmpty || bytes.length > limit) return fallback;
    try {
      return switch (ext) {
            'pptx' => _pptx(name, bytes),
            'docx' => _docx(name, bytes),
            'xlsx' => _xlsx(name, bytes),
            'pdf' => _pdf(name, bytes),
            'csv' => _csv(name, bytes),
            'json' => _json(name, bytes),
            _ => _text(name, bytes),
          } ??
          fallback;
    } catch (_) {
      return fallback;
    }
  }

  /// "Project_Final_v7.pptx" → "Project Final v7".
  static String cleanName(String name) {
    final i = name.lastIndexOf('.');
    final base = (i > 0 ? name.substring(0, i) : name).replaceAll(RegExp(r'[_\-.]+'), ' ');
    final s = _squash(base);
    return s.isEmpty ? name : s;
  }

  // ---------- Office (zip + XML) ----------

  static DocText? _pptx(String name, List<int> bytes) {
    final zip = ZipDecoder().decodeBytes(bytes);
    final core = _core(zip);
    final slides = <int, String>{};
    for (final f in zip) {
      final m = RegExp(r'^ppt/slides/slide(\d+)\.xml$').firstMatch(f.name);
      if (m != null) slides[int.parse(m[1]!)] = _xml(f);
    }
    final order = slides.keys.toList()..sort();
    final titles = <String>[];
    final body = <String>[];
    for (final n in order.take(3)) {
      final s = _slide(slides[n]!);
      if (s.title.isNotEmpty) titles.add(s.title);
      if (n == order.first) body.addAll(s.body);
    }
    final title = core.title ?? (titles.isNotEmpty ? titles.first : cleanName(name));
    final rest = [...titles, ...body].where((t) => t != title);
    return DocText(
      type: 'Presentation',
      title: _cap(title, 80),
      snippet: _snip(rest),
      time: core.time,
      extent: order.isEmpty ? null : _plural(order.length, 'slide'),
    );
  }

  /// Title and other text of one slide, from its shapes' `<a:t>` runs.
  static ({String title, List<String> body}) _slide(String xml) {
    var title = '';
    final body = <String>[];
    for (final sp in RegExp(r'<p:sp\b.*?</p:sp>', dotAll: true).allMatches(xml)) {
      final shape = sp[0]!;
      final paras = [
        for (final p in RegExp(r'<a:p\b.*?</a:p>', dotAll: true).allMatches(shape))
          _squash(_runs(p[0]!, 'a:t')),
      ].where((t) => t.isNotEmpty).toList();
      if (paras.isEmpty) continue;
      final isTitle = RegExp(r'<p:ph\b[^>]*type="(title|ctrTitle)"').hasMatch(shape);
      if (isTitle && title.isEmpty) {
        title = paras.join(' ');
      } else {
        body.addAll(paras);
      }
    }
    if (title.isEmpty && body.isNotEmpty) title = body.removeAt(0);
    return (title: title, body: body);
  }

  static DocText? _docx(String name, List<int> bytes) {
    final zip = ZipDecoder().decodeBytes(bytes);
    final core = _core(zip);
    final xml = _xml(zip.findFile('word/document.xml'));
    String? heading;
    final paras = <String>[];
    for (final p in RegExp(r'<w:p\b.*?</w:p>', dotAll: true).allMatches(xml)) {
      final text = _squash(_runs(p[0]!, 'w:t'));
      if (text.isEmpty) continue;
      if (heading == null && RegExp(r'<w:pStyle w:val="(Title|Heading1|Heading 1)"').hasMatch(p[0]!)) {
        heading = text;
      } else {
        paras.add(text);
      }
      if (paras.length >= 6) break;
    }
    heading ??= paras.isNotEmpty && paras.first.length <= 100 ? paras.removeAt(0) : null;
    final title = core.title ?? heading ?? cleanName(name);
    final pages = RegExp(r'<Pages>(\d+)</Pages>').firstMatch(_xml(zip.findFile('docProps/app.xml')));
    return DocText(
      type: 'Document',
      title: _cap(title, 80),
      snippet: _snip([?heading, ...paras].where((t) => t != title)),
      time: core.time,
      extent: pages == null ? null : _plural(int.parse(pages[1]!), 'page'),
    );
  }

  static DocText? _xlsx(String name, List<int> bytes) {
    final zip = ZipDecoder().decodeBytes(bytes);
    final core = _core(zip);
    final sheets = [
      for (final m in RegExp(r'<sheet\b[^>]*\bname="([^"]*)"').allMatches(_xml(zip.findFile('xl/workbook.xml'))))
        _entities(m[1]!),
    ];
    return DocText(
      type: 'Spreadsheet',
      title: _cap(core.title ?? cleanName(name), 80),
      snippet: sheets.isEmpty ? null : _cap('Sheets: ${sheets.join(', ')}', maxSnippet),
      time: core.time,
      extent: sheets.isEmpty ? null : _plural(sheets.length, 'sheet'),
    );
  }

  /// docProps/core.xml: dc:title, dcterms:modified, dcterms:created.
  static ({String? title, DateTime? time}) _core(Archive zip) {
    final xml = _xml(zip.findFile('docProps/core.xml'));
    String? tag(String t) {
      final m = RegExp('<$t\\b[^>]*>(.*?)</$t>', dotAll: true).firstMatch(xml);
      final v = m == null ? '' : _squash(_entities(m[1]!));
      return v.isEmpty ? null : v;
    }

    var title = tag('dc:title');
    if (title != null && RegExp(r'^(PowerPoint Presentation|Presentation|Slide \d+|Untitled.*|Document\d*)$', caseSensitive: false).hasMatch(title)) {
      title = null;
    }
    DateTime? when(String? s) => s == null ? null : _sane(DateTime.tryParse(s)?.toLocal());
    return (title: title, time: when(tag('dcterms:modified')) ?? when(tag('dcterms:created')));
  }

  static String _xml(ArchiveFile? f) {
    if (f == null || !f.isFile || f.size > 8 * 1024 * 1024) return '';
    return utf8.decode(f.content, allowMalformed: true);
  }

  /// Concatenated text of every `<tag>…</tag>` run inside [xml].
  static String _runs(String xml, String tag) => [
        for (final m in RegExp('<$tag(?:\\s[^>]*)?>([^<]*)</$tag>').allMatches(xml)) _entities(m[1]!),
      ].join();

  static String _entities(String s) => s.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|apos);'), (m) {
        final e = m[1]!;
        if (e.startsWith('#x')) return String.fromCharCode(int.parse(e.substring(2), radix: 16));
        if (e.startsWith('#')) return String.fromCharCode(int.parse(e.substring(1)));
        return const {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'"}[e]!;
      });

  // ---------- PDF ----------

  static DocText? _pdf(String name, List<int> bytes) {
    final src = latin1.decode(bytes);
    final info = _pdfInfo(src);
    final xmpTitle = RegExp(r'<dc:title>.*?<rdf:li[^>]*>(.*?)</rdf:li>', dotAll: true).firstMatch(src)?[1];
    final title = _nonEmpty(info['Title']) ?? _nonEmpty(xmpTitle == null ? null : _entities(xmpTitle));
    final time = pdfDate(info['ModDate']) ?? pdfDate(info['CreationDate']);

    var pages = RegExp(r'/Type\s*/Page(?![a-zA-Z])').allMatches(src).length;
    if (pages == 0) {
      // Page objects hidden in compressed object streams: trust the page tree.
      for (final m in RegExp(r'/Count\s+(\d+)').allMatches(src)) {
        final n = int.parse(m[1]!);
        if (n > pages) pages = n;
      }
    }
    final text = _pdfText(src);
    final lines = text.split('\n').map(_squash).where((l) => l.length > 1).toList();
    final shown = title ?? (lines.isNotEmpty && lines.first.length <= 100 ? lines.first : cleanName(name));
    return DocText(
      type: 'PDF',
      title: _cap(shown, 80),
      snippet: _snip(lines.where((l) => l != shown)),
      time: time,
      extent: pages == 0 ? null : _plural(pages, 'page'),
    );
  }

  /// Entries of the trailer's /Info dictionary, or of the first dictionary
  /// that looks like one.
  static Map<String, String> _pdfInfo(String src) {
    String? dict;
    final ref = RegExp(r'/Info\s+(\d+)\s+(\d+)\s+R').allMatches(src).lastOrNull;
    if (ref != null) {
      final obj = RegExp('(?:^|\\s)${ref[1]}\\s+${ref[2]}\\s+obj\\b').firstMatch(src);
      if (obj != null) dict = _dictAt(src, src.indexOf('<<', obj.end));
    }
    if (dict == null) {
      final i = src.indexOf(RegExp(r'/(CreationDate|Producer)\s*[(<]'));
      if (i >= 0) dict = _dictAt(src, src.lastIndexOf('<<', i));
    }
    if (dict == null) return const {};
    final out = <String, String>{};
    for (final key in const ['Title', 'CreationDate', 'ModDate']) {
      final m = RegExp('/$key\\s*([(<])').firstMatch(dict);
      if (m == null) continue;
      final at = m.end - 1;
      final raw = m[1] == '(' ? _literal(dict, at).$1 : _hex(dict, at);
      out[key] = _pdfString(raw);
    }
    return out;
  }

  /// The balanced `<<…>>` dictionary starting at [i], or null.
  static String? _dictAt(String src, int i) {
    if (i < 0 || i + 1 >= src.length) return null;
    var depth = 0;
    for (var j = i; j < src.length - 1 && j < i + 20000; j++) {
      if (src[j] == '(') {
        j = _literal(src, j).$2;
        continue;
      }
      if (src[j] == '<' && src[j + 1] == '<') {
        depth++;
        j++;
      } else if (src[j] == '>' && src[j + 1] == '>') {
        depth--;
        j++;
        if (depth == 0) return src.substring(i, j + 1);
      }
    }
    return null;
  }

  /// Decodes a PDF literal string starting at the '(' at [i]. Returns the
  /// raw bytes as a latin-1 string and the index of the closing ')'.
  static (String, int) _literal(String s, int i) {
    final out = StringBuffer();
    var depth = 0;
    var j = i;
    for (; j < s.length; j++) {
      final c = s[j];
      if (c == '\\' && j + 1 < s.length) {
        final n = s[++j];
        const esc = {'n': '\n', 'r': '\r', 't': '\t', 'b': '\b', 'f': '\f'};
        if (esc.containsKey(n)) {
          out.write(esc[n]);
        } else if (RegExp(r'[0-7]').hasMatch(n)) {
          var oct = n;
          while (oct.length < 3 && j + 1 < s.length && RegExp(r'[0-7]').hasMatch(s[j + 1])) {
            oct += s[++j];
          }
          out.writeCharCode(int.parse(oct, radix: 8) & 0xff);
        } else if (n == '\r' || n == '\n') {
          if (n == '\r' && j + 1 < s.length && s[j + 1] == '\n') j++;
        } else {
          out.write(n);
        }
        continue;
      }
      if (c == '(') {
        if (depth++ > 0) out.write(c);
      } else if (c == ')') {
        if (--depth == 0) break;
        out.write(c);
      } else {
        out.write(c);
      }
    }
    return (out.toString(), j);
  }

  static String _hex(String s, int i) {
    final end = s.indexOf('>', i);
    if (end < 0) return '';
    var h = s.substring(i + 1, end).replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
    if (h.length.isOdd) h += '0';
    return String.fromCharCodes([for (var k = 0; k < h.length; k += 2) int.parse(h.substring(k, k + 2), radix: 16)]);
  }

  /// Raw string bytes → text: UTF-16BE when it has a BOM, else PDFDocEncoding (≈ latin-1).
  static String _pdfString(String raw) {
    if (raw.length >= 2 && raw.codeUnitAt(0) == 0xFE && raw.codeUnitAt(1) == 0xFF) {
      final u = <int>[];
      for (var k = 2; k + 1 < raw.length; k += 2) {
        u.add((raw.codeUnitAt(k) << 8) | raw.codeUnitAt(k + 1));
      }
      return String.fromCharCodes(u);
    }
    if (raw.length >= 3 && raw.startsWith('ï»¿')) {
      return utf8.decode(raw.substring(3).codeUnits, allowMalformed: true);
    }
    return raw;
  }

  /// D:YYYYMMDDHHmmSS+hh'mm' (every part after the year optional), local.
  static DateTime? pdfDate(String? s) {
    if (s == null) return null;
    final m = RegExp(r"(?:D:)?(\d{4})(\d{2})?(\d{2})?(\d{2})?(\d{2})?(\d{2})?\s*([Zz+\-])?\s*(\d{2})?'?(\d{2})?'?").firstMatch(s.trim());
    if (m == null) return null;
    int p(int g, int d) => m[g] == null ? d : int.parse(m[g]!);
    final parts = [p(1, 0), p(2, 1), p(3, 1), p(4, 0), p(5, 0), p(6, 0)];
    final zone = m[7];
    if (zone == null) return _sane(DateTime(parts[0], parts[1], parts[2], parts[3], parts[4], parts[5]));
    var utc = DateTime.utc(parts[0], parts[1], parts[2], parts[3], parts[4], parts[5]);
    if (zone == '+' || zone == '-') {
      final off = Duration(hours: p(8, 0), minutes: p(9, 0));
      utc = zone == '+' ? utc.subtract(off) : utc.add(off);
    }
    return _sane(utc.toLocal());
  }

  /// Best-effort visible text from Tj/TJ operators, in plain or simple
  /// FlateDecode content streams. Fonts with custom encodings yield nothing.
  static String _pdfText(String src) {
    final out = StringBuffer();
    var inflated = 0;
    var streams = 0;
    for (final m in RegExp(r'stream\r?\n').allMatches(src)) {
      if (out.length > 600 || streams++ > 300) break;
      final start = m.end;
      final end = src.indexOf('endstream', start);
      if (end < 0) break;
      final head = src.substring((m.start - 400).clamp(0, m.start), m.start);
      final dict = head.substring(head.lastIndexOf('<<') < 0 ? 0 : head.lastIndexOf('<<'));
      if (RegExp(r'/(Subtype\s*/Image|Length1|Type\s*/(XObject|XRef|ObjStm|Metadata))').hasMatch(dict)) continue;
      var data = src.substring(start, end);
      if (dict.contains('/Filter')) {
        if (!RegExp(r'/Filter\s*(\[\s*)?/FlateDecode\s*\]?\s*(/|>>)').hasMatch(dict) || data.length > 2 * 1024 * 1024) continue;
        try {
          final raw = const ZLibDecoder().decodeBytes(Uint8List.fromList(data.codeUnits));
          inflated += raw.length;
          if (inflated > 8 * 1024 * 1024) break;
          data = latin1.decode(raw);
        } catch (_) {
          continue;
        }
      }
      if (!data.contains('BT')) continue;
      _showText(data, out);
    }
    return out.toString();
  }

  /// Appends the strings of Tj, ' , " and TJ operators, one line per BT block.
  static void _showText(String data, StringBuffer out) {
    final op = RegExp(r"\[((?:\((?:\\.|[^\\)])*\)|[^\]])*)\]\s*TJ|\(((?:\\.|[^\\)])*)\)\s*(Tj|'|\x22)|\bET\b|\bT\*|\bTd\b|\bTD\b", dotAll: true);
    final line = StringBuffer();
    void flush() {
      final t = _squash(line.toString());
      if (t.isNotEmpty && _readable(t)) out.writeln(t);
      line.clear();
    }

    for (final m in op.allMatches(data)) {
      if (m[1] != null) {
        for (final part in RegExp(r'\((?:\\.|[^\\)])*\)|-?\d+\.?\d*').allMatches(m[1]!)) {
          final p = part[0]!;
          if (p.startsWith('(')) {
            line.write(_literal(p, 0).$1);
          } else if ((double.tryParse(p) ?? 0) < -200) {
            line.write(' ');
          }
        }
      } else if (m[2] != null) {
        line.write(_literal('(${m[2]})', 0).$1);
      } else if (m[0] == 'ET') {
        flush();
      } else {
        line.write(' ');
      }
      if (out.length > 600) return;
    }
    flush();
  }

  /// Mostly letters, digits and punctuation: not glyph ids from a custom encoding.
  static bool _readable(String t) {
    final good = RegExp(r'[A-Za-z0-9 .,:;!?\-()/&%@#]').allMatches(t).length;
    return good >= t.length * 0.85 && RegExp(r'[A-Za-z]{2}').hasMatch(t);
  }

  // ---------- Plain text ----------

  static List<String> _lines(List<int> bytes) =>
      utf8.decode(bytes.length > 64 * 1024 ? bytes.sublist(0, 64 * 1024) : bytes, allowMalformed: true)
          .split(RegExp(r'\r?\n'))
          .map(_squash)
          .where((l) => l.isNotEmpty)
          .take(40)
          .toList();

  static DocText _text(String name, List<int> bytes) {
    final lines = [
      for (final l in _lines(bytes))
        _squash(l.replaceFirst(RegExp(r'^(#{1,6}\s+|[-*+>]\s+|\d+\.\s+)'), '').replaceAll(RegExp(r'[*_`]{1,3}'), '')),
    ].where((l) => l.isNotEmpty && !RegExp(r'^[-=*_#\s]+$').hasMatch(l)).toList();
    final title = lines.isNotEmpty && lines.first.length <= 80 ? lines.removeAt(0) : cleanName(name);
    return DocText(type: 'Text', title: title, snippet: _snip(lines));
  }

  static DocText _csv(String name, List<int> bytes) {
    final lines = _lines(bytes);
    return DocText(
      type: 'Spreadsheet',
      title: cleanName(name),
      snippet: lines.isEmpty ? null : _cap('Columns: ${lines.first.split(RegExp(r'[,;\t]')).map((c) => _squash(c.replaceAll('"', ''))).join(', ')}', maxSnippet),
    );
  }

  static DocText _json(String name, List<int> bytes) {
    String? snippet;
    if (bytes.length <= 2 * 1024 * 1024) {
      try {
        final v = jsonDecode(utf8.decode(bytes, allowMalformed: true));
        if (v is Map) snippet = 'Keys: ${v.keys.take(12).join(', ')}';
        if (v is List) snippet = '${v.length} items';
      } catch (_) {}
    }
    final lines = _lines(bytes);
    return DocText(type: 'Text', title: cleanName(name), snippet: _cap(snippet ?? (lines.isEmpty ? '' : lines.first), maxSnippet));
  }

  // ---------- Helpers ----------

  static bool _startsWith(List<int> b, String magic) =>
      b.length >= magic.length && String.fromCharCodes(b.take(magic.length)) == magic;

  static String _squash(String s) => s.replaceAll(RegExp(r'[\s\u0000-\u001F]+'), ' ').trim();

  static String? _nonEmpty(String? s) {
    final v = s == null ? '' : _squash(s);
    return v.isEmpty ? null : v;
  }

  static String _cap(String s, int n) => s.length <= n ? s : '${s.substring(0, n - 1).trimRight()}…';

  static String? _snip(Iterable<String> parts) {
    final s = _squash(parts.where((p) => p.isNotEmpty).take(12).join(' · '));
    return s.isEmpty ? null : _cap(s, maxSnippet);
  }

  static String _plural(int n, String unit) => '$n $unit${n == 1 ? '' : 's'}';

  /// Office and PDF tools write placeholder dates (1601, 1980); ignore them.
  static DateTime? _sane(DateTime? t) => t == null || t.year < 1995 || t.year > 2100 ? null : t;
}
