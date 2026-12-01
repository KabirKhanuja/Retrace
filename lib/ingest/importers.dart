import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:photo_manager/photo_manager.dart';

import '../data/app_state.dart';
import '../model/signal.dart';
import 'parsers.dart';

/// Device-side importers. Each one reads local files or the media library,
/// hands bytes to [Parsers], and stores the result. Nothing leaves the phone.
class Importers {
  Importers(this.state);
  final AppState state;

  /// Scans the photo library for one day: camera photos and screenshots.
  Future<int?> photosForDay(DateTime day) => state.run('Photo scan', () async {
        final perm = await PhotoManager.requestPermissionExtend();
        if (!perm.hasAccess) {
          throw const ImportDenied('Photo access was not granted. Allow it in Settings to scan photos.');
        }
        final from = DateTime(day.year, day.month, day.day);
        final filter = FilterOptionGroup(
          imageOption: const FilterOption(needTitle: true),
          createTimeCond: DateTimeCond(min: from, max: from.add(const Duration(days: 1))),
          orders: [const OrderOption(type: OrderOptionType.createDate, asc: true)],
        );
        final paths = await PhotoManager.getAssetPathList(type: RequestType.image, onlyAll: true, filterOption: filter);
        if (paths.isEmpty) return 0;
        final count = await paths.first.assetCountAsync;
        final assets = await paths.first.getAssetListRange(start: 0, end: count);
        final out = <Signal>[];
        for (final a in assets) {
          final file = await a.originFile;
          if (file == null) continue;
          final ll = await a.latlngAsync();
          final geo = ll == null || (ll.latitude == 0 && ll.longitude == 0)
              ? null
              : GeoPoint(ll.latitude, ll.longitude);
          final s = await Parsers.photo(
            bytes: await file.readAsBytes(),
            name: a.title ?? file.uri.pathSegments.last,
            libraryTime: a.createDateTime,
            libraryGeo: geo,
            folder: a.relativePath,
            mediaPath: file.path,
          );
          if (s != null) out.add(s);
        }
        return state.add(out);
      });

  Future<int?> calendarFile() => _pickText('Calendar import', ['ics'], (name, text) async {
        return state.add(Parsers.ics(text, origin: name));
      });

  Future<int?> chatExport({String? me}) => _pickText('Chat import', ['txt'], (name, text) async {
        return state.add(Parsers.whatsApp(text, origin: name, me: me));
      });

  Future<int?> locationHistory() => _pickText('Location import', ['json'], (name, text) async {
        final t = Parsers.timeline(text, origin: name);
        return state.add(t.signals, newPlaces: t.places);
      });

  /// Documents carry only a file date, which copying can change. They are
  /// stored with the lowest clock reliability and say so on the timeline.
  Future<int?> documents() => state.run('Document import', () async {
        final files = await FilePicker.pickFiles(type: FileType.any);
        final out = <Signal>[];
        for (final f in files) {
          final stamp = Parsers.stampInName(f.name);
          final modified = await f.xFile.lastModified();
          out.add(Signal(
            id: 'doc-${DateTime.now().microsecondsSinceEpoch}-${out.length}',
            kind: SignalKind.document,
            time: stamp ?? modified,
            title: 'Saved ${f.name}',
            detail: _size(f.lengthSync()),
            timeSource: stamp != null ? TimeSource.filenameStamp : TimeSource.fileModified,
            altTime: stamp != null ? modified : null,
            altTimeSource: stamp != null ? TimeSource.fileModified : null,
            origin: f.name,
          ));
        }
        return state.add(out);
      });

  Future<int?> _pickText(String label, List<String> ext, Future<int> Function(String, String) parse) =>
      state.run(label, () async {
        final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ext);
        var n = 0;
        for (final f in files) {
          final text = utf8.decode(await f.readAsBytes(), allowMalformed: true);
          n += await parse(f.name, text);
        }
        return n;
      });

  static String? _size(int? bytes) {
    if (bytes == null) return null;
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class ImportDenied implements Exception {
  const ImportDenied(this.message);
  final String message;
  @override
  String toString() => message;
}
