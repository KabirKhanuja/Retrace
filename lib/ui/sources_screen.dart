import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../ingest/device.dart';
import '../ingest/importers.dart';
import '../ingest/sample_day.dart';
import '../ingest/sms.dart';
import '../main.dart';
import '../model/signal.dart';
import '../theme/tokens.dart';
import 'tour.dart';
import 'voice_note_sheet.dart';
import 'widgets/kit.dart';

class SourcesScreen extends StatelessWidget {
  const SourcesScreen({super.key, this.onAsk});

  /// Asks a question and shows its timeline.
  final Future<void> Function(String)? onAsk;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final h = Hue.of(context);
    final im = Importers(state);
    final by = state.byKind;

    Future<void> report(Future<int?> job, String what) async {
      final n = await job;
      if (!context.mounted || n == null) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(n == 0 ? 'No new $what found.' : 'Added $n $what.')));
    }

    Future<void> scanPhotos() async {
      final now = state.clock();
      final day = await showDatePicker(
        context: context,
        firstDate: DateTime(now.year - 5),
        lastDate: now,
        initialDate: SampleDay.dayFor(now),
        helpText: 'Scan photos from',
      );
      if (day != null) await report(im.photosForDay(day), 'photos');
    }

    Future<void> chat() async {
      final c = TextEditingController();
      final me = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Your name in the chat'),
          content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'As it appears in the export')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Choose file')),
          ],
        ),
      );
      if (me != null) await report(im.chatExport(me: me.isEmpty ? null : me), 'messages');
    }

    Future<void> voice() async {
      final h = Hue.of(context);
      final pick = await showModalBottomSheet<int>(
        context: context,
        backgroundColor: h.surface,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.x2, 0, Space.x2, Space.x3),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                leading: const Icon(Icons.graphic_eq_rounded, color: Brand.orange),
                title: Text('Import recordings', style: Txt.body(c: h.ink)),
                subtitle: Text('Recorder app, WhatsApp voice notes, last 60 days', style: Txt.caption(c: h.muted)),
                onTap: () => Navigator.pop(ctx, 0),
              ),
              ListTile(
                leading: const Icon(Icons.mic_none_rounded, color: Brand.indigo),
                title: Text('Record a note now', style: Txt.body(c: h.ink)),
                subtitle: Text('Say what is happening', style: Txt.caption(c: h.muted)),
                onTap: () => Navigator.pop(ctx, 1),
              ),
            ]),
          ),
        ),
      );
      if (!context.mounted) return;
      if (pick == 0) await report(im.recordings(), 'recordings');
      if (pick == 1 && context.mounted) await showVoiceNoteSheet(context, state);
    }

    /// Texts from the last 60 days. A refused permission is a calm note, not an error.
    Future<void> texts() async {
      var refused = false;
      final n = await state.run('SMS import', () async {
        final now = state.clock();
        try {
          return await state.add(await Sms.read(now.subtract(const Duration(days: 60)), now));
        } on PlatformException catch (e) {
          if (e.code != 'no_access') rethrow;
          refused = true;
          return 0;
        }
      });
      if (!context.mounted) return;
      if (refused) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('SMS access was not allowed. You can allow it in Settings any time.')));
      } else {
        await report(Future.value(n), 'texts');
      }
    }

    const smsHint = 'Payments, orders and rides, no promotions';
    final rows = <(SignalKind, String, String, VoidCallback?)>[
      (SignalKind.photo, 'Camera roll, with time and place', 'Scan', scanPhotos),
      (SignalKind.screenshot, 'Found when photos are scanned', '', null),
      (SignalKind.voice, 'Recordings on this phone, or a new note', 'Add', voice),
      Device.android
          ? (SignalKind.calendar, 'Google Calendar and others on this phone', 'Connect', () => report(im.phoneCalendar(), 'events'))
          : (SignalKind.calendar, '.ics export from any calendar', 'Import', () => report(im.calendarFile(), 'events')),
      (SignalKind.location, 'Timeline export from phone Settings', 'Import', () => report(im.locationHistory(), 'location records')),
      if (Device.android) (SignalKind.app, 'Which apps you used, and when', 'Import', () => report(im.screenTime(), 'app sessions')),
      (SignalKind.message, 'Chat export file, without media', 'Import', chat),
      if (Device.android) (SignalKind.message, smsHint, 'Connect', texts),
      (SignalKind.document, 'Any file, dated by when it was saved', 'Add', () => report(im.documents(), 'documents')),
    ];

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(Space.page, Space.x4, Space.page, Space.tabClearance),
        children: [
          Text('${state.signals.length} signals', style: Txt.caption(c: h.muted)),
          Text('Sources', style: Txt.title(c: h.ink)),
          const SizedBox(height: Space.x4),
          if (state.busy != null) ...[
            const LinearProgressIndicator(minHeight: 3),
            const SizedBox(height: Space.x1),
            Text('${state.busy} in progress', style: Txt.caption(c: h.muted)),
            const SizedBox(height: Space.x3),
          ],
          if (state.lastError != null) ...[
            Material(
              color: Brand.orange.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(Radii.tile),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.x3, Space.x2, Space.x1, Space.x2),
                child: Row(children: [
                  Expanded(child: Text(state.lastError!, style: Txt.caption(c: h.ink))),
                  IconButton(tooltip: 'Dismiss', onPressed: state.dismissError, icon: Icon(Icons.close_rounded, color: h.muted, size: 18)),
                ]),
              ),
            ),
            const SizedBox(height: Space.x3),
          ],
          Group(children: [
            for (final (kind, hint, action, onTap) in rows)
              () {
                // Chats and texts share a kind; the SMS row is told apart by its import.
                final sms = kind == SignalKind.message && hint == smsHint;
                final signals = kind == SignalKind.message ? by[kind]!.where((s) => (s.origin == Sms.origin) == sms).toList() : by[kind]!;
                return KeyedSubtree(
                  key: sms ? null : _tourKey[kind],
                  child: _SourceRow(
                    kind: kind,
                    title: sms ? 'Text messages' : (kind == SignalKind.message ? 'WhatsApp chats' : null),
                    hint: hint,
                    signals: signals,
                    action: action,
                    onTap: state.busy == null ? onTap : null,
                  ),
                );
              }(),
          ]),
          const SizedBox(height: Space.x3),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.x1),
            child: Text(
              'Everything is read and stored on this phone. Only the optional answer card sends a few small photos and the timeline to Gemini.',
              style: Txt.caption(c: h.muted),
            ),
          ),
          const SizedBox(height: Space.x3),
          if (state.signals.isNotEmpty) ...[
            Group(children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: 4),
                leading: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: Brand.orange.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.auto_stories_outlined, size: 20, color: Brand.orange),
                ),
                title: Text(state.hasSampleDay ? 'Remove sample day' : 'Sample day', style: Txt.body(c: h.ink)),
                subtitle: Text(
                  state.hasSampleDay
                      ? 'Takes the example day out. Your own data stays.'
                      : 'A made-up presentation day with places, a route and conflicts. Kept apart from your days.',
                  style: Txt.caption(c: h.muted),
                ),
                trailing: Icon(state.hasSampleDay ? Icons.remove_circle_outline_rounded : Icons.chevron_right_rounded, color: h.muted),
                onTap: state.busy != null
                    ? null
                    : state.hasSampleDay
                        ? state.removeSampleDay
                        : () async {
                        final n = await state.run('Sample day', state.loadSampleDay);
                        final d = state.sampleOn;
                        if (n == null || d == null) return;
                        const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
                        await onAsk?.call('What happened during my college presentation on ${d.day} ${months[d.month - 1]}?');
                      },
              ),
            ]),
            const SizedBox(height: Space.x3),
          ],
          if (state.signals.isEmpty)
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Brand.orange, foregroundColor: Colors.white),
              onPressed: () => report(state.run('Sample day', state.loadSampleDay), 'sample signals'),
              child: const Text('Load sample day'),
            )
          else
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: h.conflictInk),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Delete all signals?'),
                    content: const Text('This removes everything Retrace has stored on this phone. Your original photos and files are not touched.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                      TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
                    ],
                  ),
                );
                if (ok == true) await state.clear();
              },
              child: const Text('Delete all signals'),
            ),
        ],
      ),
    );
  }
}

final _tourKey = <SignalKind, GlobalKey>{
  SignalKind.photo: TourKeys.srcPhotos,
  SignalKind.calendar: TourKeys.srcCalendar,
  SignalKind.location: TourKeys.srcLocation,
  SignalKind.message: TourKeys.srcMessages,
  SignalKind.app: TourKeys.srcApps,
  SignalKind.voice: TourKeys.srcVoice,
};

class _SourceRow extends StatelessWidget {
  const _SourceRow({required this.kind, required this.hint, required this.signals, required this.action, this.title, this.onTap});
  final SignalKind kind;

  /// Row name when it differs from the kind, e.g. chats and texts.
  final String? title;
  final String hint;
  final List<Signal> signals;
  final String action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    final f = DateFormat('d MMM');
    String sub = hint;
    if (signals.isNotEmpty) {
      final a = f.format(signals.first.time), b = f.format(signals.last.time);
      sub = '${signals.length} from ${a == b ? a : '$a to $b'}';
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: 12),
      child: Row(
        children: [
          KindTile(kind, size: 40),
          const SizedBox(width: Space.x3 - 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title ?? kind.plural, style: Txt.body(c: h.ink)),
                Text(sub, style: Txt.caption(c: h.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          if (onTap != null && action.isNotEmpty)
            TextButton(onPressed: onTap, child: Text(action)),
        ],
      ),
    );
  }
}

