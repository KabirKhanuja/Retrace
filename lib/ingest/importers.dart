import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import '../data/app_state.dart';
import '../model/signal.dart';
import 'device.dart';
import 'doc_text.dart';
import 'parsers.dart';
import 'sms.dart';

/// Device-side importers. Each one reads local files or the media library,
/// hands bytes to [Parsers], and stores the result. Nothing leaves the phone.
class Importers {
  Importers(this.state);
  final AppState state;

  /// Scans the photo library for one day: camera photos and screenshots.
  Future<int?> photosForDay(DateTime day) => state.run('Photo scan', () async {
        final from = DateTime(day.year, day.month, day.day);
        final n = await state.add(await _photos(from, from.add(const Duration(days: 1))));
        await state.markScanned(day);
        return n;
      });

  Future<List<Signal>> _photos(DateTime from, DateTime to) async {
    final perm = await PhotoManager.requestPermissionExtend();
    if (!perm.hasAccess) {
      throw const ImportDenied('Photo access was not granted. Allow it in Settings to scan photos.');
    }
    final filter = FilterOptionGroup(
      imageOption: const FilterOption(needTitle: true),
      createTimeCond: DateTimeCond(min: from, max: to),
      orders: [const OrderOption(type: OrderOptionType.createDate, asc: true)],
    );
    final paths = await PhotoManager.getAssetPathList(type: RequestType.image, onlyAll: true, filterOption: filter);
    if (paths.isEmpty) return const [];
    final count = await paths.first.assetCountAsync;
    final assets = await paths.first.getAssetListRange(start: 0, end: count);
    final out = <Signal>[];
    for (final a in assets) {
      final file = await a.originFile;
      if (file == null) continue;
      final ll = await a.latlngAsync();
      final geo = ll == null || (ll.latitude == 0 && ll.longitude == 0) ? null : GeoPoint(ll.latitude, ll.longitude);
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
    return out;
  }

  /// Everything this phone has from one day, in one go: photos, recordings,
  /// texts, app use and calendar. Sources without permission are skipped
  /// quietly; the day is marked as scanned either way.
  Future<int?> dayIn(DateTime day) => state.run('Bringing in ${_dm(day)}', () async {
        final from = DateTime(day.year, day.month, day.day);
        final to = from.add(const Duration(days: 1));
        final out = <Signal>[];
        Future<void> take(Future<List<Signal>> Function() read) async {
          try {
            out.addAll(await read());
          } catch (_) {
            // A source the person hasn't allowed: skip it, keep the rest.
          }
        }

        await take(() => _photos(from, to));
        await take(() => _recordings(from, to));
        await take(() => Sms.read(from, to));
        await take(() => Device.appUsage(from, to));
        await take(() => Device.calendarEvents(from, to));
        final n = await state.add(out);
        await state.markScanned(day);
        return n;
      });

  static String _dm(DateTime d) => '${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]}';

  /// Audio already on the phone from the last 60 days: the recorder app,
  /// saved WhatsApp voice notes and call recordings. Music, ringtones and
  /// alarms are skipped. Time comes from a stamp in the file name when
  /// there is one, otherwise from when the phone saved the file.
  Future<int?> recordings() => state.run('Recordings', () async {
        final now = state.clock();
        return state.add(await _recordings(now.subtract(const Duration(days: 60)), now.add(const Duration(days: 1))));
      });

  Future<List<Signal>> _recordings(DateTime from, DateTime to) async {
    final perm = await PhotoManager.requestPermissionExtend(
      requestOption: const PermissionRequestOption(
        androidPermission: AndroidPermission(type: RequestType.audio, mediaLocation: false),
      ),
    );
    if (!perm.hasAccess) {
      throw const ImportDenied('Audio access was not granted. Allow it in Settings to read your recordings.');
    }
    final filter = FilterOptionGroup(
      audioOption: const FilterOption(needTitle: true),
      createTimeCond: DateTimeCond(min: from, max: to),
      orders: [const OrderOption(type: OrderOptionType.createDate, asc: true)],
    );
    final paths = await PhotoManager.getAssetPathList(type: RequestType.audio, onlyAll: true, filterOption: filter);
    if (paths.isEmpty) return const [];
    final count = await paths.first.assetCountAsync;
    final assets = await paths.first.getAssetListRange(start: 0, end: count);
    final out = <Signal>[];
    for (final a in assets) {
      final folder = (a.relativePath ?? '').toLowerCase();
      final name = a.title ?? 'recording';
      if (RegExp(r'music|ringtone|notification|alarm|podcast|audiobook').hasMatch(folder)) continue;
      if (a.duration <= 0 || a.duration > 4 * 3600) continue;
      final len = Duration(seconds: a.duration);
      final kindLabel = folder.contains('whatsapp')
          ? 'WhatsApp voice note'
          : folder.contains('call')
              ? 'Call recording'
              : 'Voice recording';
      final stamp = Parsers.stampInName(name);
      // Recorder apps save the file when recording stops.
      final start = stamp ?? a.createDateTime.subtract(len);
      final mins = len.inMinutes;
      out.add(Signal(
        id: 'rec-${a.id}',
        kind: SignalKind.voice,
        time: start,
        end: start.add(len),
        title: '$kindLabel, ${mins < 1 ? '${len.inSeconds} s' : '$mins min'}',
        detail: name,
        timeSource: stamp != null ? TimeSource.filenameStamp : TimeSource.mediaStore,
        altTime: stamp != null ? a.createDateTime : null,
        altTimeSource: stamp != null ? TimeSource.mediaStore : null,
        origin: name,
        mediaPath: (await a.originFile)?.path,
      ));
    }
    return out;
  }

  /// Reads the phone's calendars (Google Calendar syncs into these) for the
  /// last 90 days and the coming week.
  Future<int?> phoneCalendar() => state.run('Calendar', () async {
        final now = state.clock();
        try {
          final events = await Device.calendarEvents(now.subtract(const Duration(days: 90)), now.add(const Duration(days: 7)));
          return state.add(events);
        } on PlatformException catch (e) {
          throw ImportDenied(e.code == 'denied' ? 'Calendar access was not granted. Allow it in Settings to read your calendar.' : 'Calendar could not be read: ${e.message}');
        }
      });

  /// Screen time: which apps were in the foreground over the last 7 days
  /// (Android keeps roughly a week of usage events).
  Future<int?> screenTime() => state.run('Screen time', () async {
        final now = state.clock();
        try {
          return state.add(await Device.appUsage(now.subtract(const Duration(days: 7)), now));
        } on PlatformException catch (e) {
          if (e.code == 'no_access') {
            await Device.openUsageSettings();
            throw const ImportDenied('Allow usage access for Retrace, then tap Import again.');
          }
          throw ImportDenied('Screen time could not be read: ${e.message}');
        }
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

  /// Documents are read on the phone for a title, a short snippet and the
  /// save time written inside them (Office properties, PDF Info). That time
  /// is preferred over the file date, which copying changes; the file date
  /// stays as the second clock. Both keep the lowest clock reliability.
  Future<int?> documents() => state.run('Document import', () async {
        final files = await FilePicker.pickFiles(type: FileType.any);
        final out = <Signal>[];
        for (final f in files) {
          final stamp = Parsers.stampInName(f.name);
          final modified = await f.xFile.lastModified();
          final size = f.lengthSync();
          final doc = size != null && DocText.worthReading(f.name, size) ? DocText.read(f.name, await f.readAsBytes()) : null;
          final inner = doc?.time;
          out.add(Signal(
            id: 'doc-${DateTime.now().microsecondsSinceEpoch}-${out.length}',
            kind: SignalKind.document,
            time: stamp ?? inner ?? modified,
            title: doc?.headline ?? 'Saved ${f.name}',
            detail: doc?.snippet ?? _size(size),
            timeSource: stamp != null ? TimeSource.filenameStamp : (inner != null ? TimeSource.documentMeta : TimeSource.fileModified),
            altTime: stamp != null || inner != null ? modified : null,
            altTimeSource: stamp != null || inner != null ? TimeSource.fileModified : null,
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
