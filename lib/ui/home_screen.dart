import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/app_state.dart';
import '../ingest/importers.dart';
import '../ingest/sample_day.dart';
import '../main.dart';
import '../model/signal.dart';
import '../theme/tokens.dart';
import 'reconstruction_screen.dart';
import 'voice_note_sheet.dart';
import 'widgets/common.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.now});

  /// Injected clock for tests and screenshots.
  final DateTime? now;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ask = TextEditingController();
  final focus = FocusNode();

  @override
  void dispose() {
    ask.dispose();
    focus.dispose();
    super.dispose();
  }

  void _open(String q) {
    final question = q.trim();
    if (question.isEmpty) {
      focus.requestFocus();
      return;
    }
    focus.unfocus();
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ReconstructionScreen(question: question, now: widget.now),
    ));
  }

  Future<void> _report(Future<int?> job, String what) async {
    final n = await job;
    if (!mounted || n == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(n == 0 ? 'No new $what found.' : 'Added $n $what.'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final l = Ledger.of(context);
    final t = Theme.of(context).textTheme;
    final sampleDay = DateFormat('EEEE').format(SampleDay.dayFor(widget.now ?? DateTime.now()));
    final examples = [
      'What happened during my college presentation last $sampleDay?',
      'Where was I last $sampleDay?',
      'Reconstruct yesterday',
    ];

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: Space.x7),
          children: [
            Measure(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 56,
                    child: Row(
                      children: [
                        Text('RETRACE', style: Fonts.label().copyWith(color: l.ink)),
                        const Spacer(),
                        if (state.signals.isNotEmpty)
                          PopupMenuButton<String>(
                            tooltip: 'More',
                            icon: Icon(Icons.more_horiz_rounded, color: l.ink),
                            onSelected: (v) async {
                              if (v == 'clear') await state.clear();
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'clear', child: Text('Delete all signals')),
                            ],
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.x5),
                  Text('What happened?', style: t.displaySmall),
                  const SizedBox(height: Space.x2),
                  Text(
                    'Ask about a moment. Retrace rebuilds it from what is already on this phone, '
                    'and marks every step it had to guess.',
                    style: Fonts.sans(16, height: 1.5).copyWith(color: l.muted),
                  ),
                  const SizedBox(height: Space.x4),
                  _AskField(controller: ask, focus: focus, onSubmit: _open),
                  const SizedBox(height: Space.x4),
                  const SectionLabel('Try'),
                  const SizedBox(height: Space.x1),
                  for (final e in examples) _ExampleRow(text: e, onTap: () => _open(e)),
                  const SizedBox(height: Space.x6),
                  _Sources(state: state, onReport: _report),
                  const SizedBox(height: Space.x4),
                  Text(
                    'Signals are read and stored only on this phone. The optional Gemini summary sends '
                    'the finished timeline as text, never photos, audio or files.',
                    style: t.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AskField extends StatelessWidget {
  const _AskField({required this.controller, required this.focus, required this.onSubmit});
  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onSubmit;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    return TextField(
      controller: controller,
      focusNode: focus,
      textInputAction: TextInputAction.search,
      onSubmitted: onSubmit,
      minLines: 1,
      maxLines: 3,
      style: Fonts.sans(17).copyWith(color: l.ink),
      decoration: InputDecoration(
        hintText: 'Ask about a day or an event',
        suffixIcon: Padding(
          padding: const EdgeInsets.all(Space.x1),
          child: IconButton.filled(
            tooltip: 'Reconstruct',
            onPressed: () => onSubmit(controller.text),
            icon: const Icon(Icons.arrow_upward_rounded),
          ),
        ),
      ),
    );
  }
}

class _ExampleRow extends StatelessWidget {
  const _ExampleRow({required this.text, required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(vertical: Space.x2),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: l.line))),
        child: Row(
          children: [
            Expanded(child: Text(text, style: Fonts.serif(17, weight: 430, height: 1.35).copyWith(color: l.ink))),
            const SizedBox(width: Space.x2),
            Icon(Icons.arrow_forward_rounded, size: 18, color: l.muted),
          ],
        ),
      ),
    );
  }
}

/// Source ledger: one row per signal type, its count and covered dates,
/// and the action that brings more in.
class _Sources extends StatelessWidget {
  const _Sources({required this.state, required this.onReport});
  final AppState state;
  final Future<void> Function(Future<int?>, String) onReport;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    final t = Theme.of(context).textTheme;
    final im = Importers(state);
    final by = state.byKind;

    Future<void> scanPhotos() async {
      final now = DateTime.now();
      final day = await showDatePicker(
        context: context,
        firstDate: DateTime(now.year - 5),
        lastDate: now,
        initialDate: SampleDay.dayFor(now),
        helpText: 'Scan photos from',
      );
      if (day != null) await onReport(im.photosForDay(day), 'photos');
    }

    Future<void> chat() async {
      final me = await _askName(context);
      if (me == null) return;
      await onReport(im.chatExport(me: me.isEmpty ? null : me), 'messages');
    }

    final rows = <(SignalKind, String, VoidCallback?)>[
      (SignalKind.photo, 'Scan a day', scanPhotos),
      (SignalKind.screenshot, 'Found by photo scan', null),
      (SignalKind.voice, 'Record', () => showVoiceNoteSheet(context, state)),
      (SignalKind.calendar, 'Import .ics', () => onReport(im.calendarFile(), 'events')),
      (SignalKind.location, 'Import Timeline', () => onReport(im.locationHistory(), 'location records')),
      (SignalKind.message, 'Import chat', chat),
      (SignalKind.document, 'Add files', () => onReport(im.documents(), 'documents')),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel('Sources', trailing: '${state.signals.length} signals'),
        const SizedBox(height: Space.x2),
        if (state.busy != null) ...[
          const LinearProgressIndicator(minHeight: 2),
          const SizedBox(height: Space.x1),
          Text('${state.busy} in progress…', style: t.bodySmall),
          const SizedBox(height: Space.x2),
        ],
        if (state.lastError != null) ...[
          Notice(message: state.lastError!, onDismiss: state.dismissError),
          const SizedBox(height: Space.x2),
        ],
        if (state.ready && state.signals.isEmpty) ...[
          Container(
            padding: const EdgeInsets.all(Space.x3),
            color: l.paper2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Nothing on file yet.', style: t.headlineSmall),
                const SizedBox(height: Space.x1),
                Text(
                  'Load a sample day to see a full reconstruction, or bring in your own photos, '
                  'calendar, chats and location history below.',
                  style: t.bodyMedium,
                ),
                const SizedBox(height: Space.x3),
                FilledButton(
                  onPressed: () => onReport(state.run('Sample day', state.loadSampleDay), 'sample signals'),
                  child: const Text('Load sample day'),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.x3),
        ],
        Divider(color: l.ink.withValues(alpha: 0.85), thickness: 1, height: 1),
        for (final (kind, action, onTap) in rows)
          _SourceRow(kind: kind, signals: by[kind]!, action: action, onTap: state.busy == null ? onTap : null),
      ],
    );
  }

  static Future<String?> _askName(BuildContext context) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Your name in the chat'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'As it appears in the export'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Choose file')),
        ],
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({required this.kind, required this.signals, required this.action, this.onTap});
  final SignalKind kind;
  final List<Signal> signals;
  final String action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = Ledger.of(context);
    final f = DateFormat('d MMM');
    String? span;
    if (signals.isNotEmpty) {
      final a = f.format(signals.first.time), b = f.format(signals.last.time);
      span = a == b ? a : '$a to $b';
    }
    return Container(
      constraints: const BoxConstraints(minHeight: 60),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: l.line))),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child: Text(signals.isEmpty ? '–' : '${signals.length}',
                style: Fonts.mono(15, weight: FontWeight.w500).copyWith(color: signals.isEmpty ? l.muted : l.ink)),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.x2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(kind.plural, style: Fonts.sans(15, weight: 520).copyWith(color: l.ink)),
                  if (span != null) Text(span, style: Fonts.mono(12).copyWith(color: l.muted)),
                ],
              ),
            ),
          ),
          if (onTap != null)
            TextButton(onPressed: onTap, child: Text(action))
          else
            Padding(
              padding: const EdgeInsets.only(right: Space.x3),
              child: Text(action, style: Fonts.sans(13).copyWith(color: l.muted)),
            ),
        ],
      ),
    );
  }
}
