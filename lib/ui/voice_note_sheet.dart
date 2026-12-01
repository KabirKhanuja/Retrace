import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../data/app_state.dart';
import '../model/signal.dart';
import '../theme/tokens.dart';

Future<void> showVoiceNoteSheet(BuildContext context, AppState state) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _VoiceNoteSheet(state: state),
    );

enum _Rec { starting, unavailable, idle, listening, done }

/// Dictated voice note. Uses the platform recogniser with on-device
/// recognition preferred; the transcript and the start time become a signal.
class _VoiceNoteSheet extends StatefulWidget {
  const _VoiceNoteSheet({required this.state});
  final AppState state;

  @override
  State<_VoiceNoteSheet> createState() => _VoiceNoteSheetState();
}

class _VoiceNoteSheetState extends State<_VoiceNoteSheet> {
  final speech = SpeechToText();
  _Rec phase = _Rec.starting;
  String transcript = '';
  String? problem;
  DateTime? startedAt;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final ok = await speech.initialize(
        onError: (e) => setState(() => problem = 'Recogniser error: ${e.errorMsg}'),
        onStatus: (s) {
          if ((s == 'done' || s == 'notListening') && phase == _Rec.listening) {
            setState(() => phase = transcript.isEmpty ? _Rec.idle : _Rec.done);
          }
        },
      );
      setState(() {
        phase = ok ? _Rec.idle : _Rec.unavailable;
        if (!ok) problem = 'Speech recognition is not available on this device, or microphone access was denied.';
      });
    } catch (e) {
      setState(() {
        phase = _Rec.unavailable;
        problem = 'Speech recognition could not start: $e';
      });
    }
  }

  Future<void> _start() async {
    setState(() {
      transcript = '';
      problem = null;
      startedAt = DateTime.now();
      phase = _Rec.listening;
    });
    await speech.listen(
      onResult: (r) => setState(() => transcript = r.recognizedWords),
      listenOptions: SpeechListenOptions(
        partialResults: true,
        listenFor: const Duration(minutes: 2),
        pauseFor: const Duration(seconds: 6),
      ),
    );
  }

  Future<void> _stop() async {
    await speech.stop();
    setState(() => phase = transcript.isEmpty ? _Rec.idle : _Rec.done);
  }

  Future<void> _save() async {
    final t = startedAt ?? DateTime.now();
    await widget.state.add([
      Signal(
        id: 'voice-${t.microsecondsSinceEpoch}',
        kind: SignalKind.voice,
        time: t,
        title: 'Recorded a voice note',
        detail: '"$transcript"',
        timeSource: TimeSource.recorder,
        origin: 'Dictated note',
      )
    ]);
    if (mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    speech.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.x5 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(phase == _Rec.listening ? 'Listening' : 'Voice note', style: Txt.caption(c: phase == _Rec.listening ? Brand.orange : h.muted)),
          const SizedBox(height: Space.x2),
          Text(
            switch (phase) {
              _Rec.starting => 'Preparing the recogniser…',
              _Rec.unavailable => 'Voice notes are unavailable.',
              _Rec.idle => 'Say what is happening.',
              _Rec.listening => 'Listening.',
              _Rec.done => 'Save this note?',
            },
            style: Txt.title(c: h.ink),
          ),
          const SizedBox(height: Space.x2),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Text(
              transcript.isEmpty
                  ? 'The transcript and the time you started become one signal on your timeline.'
                  : '"$transcript"',
              style: transcript.isEmpty
                  ? Txt.bodyRegular(c: h.muted)
                  : Txt.s(18, w: 520, h: 1.45, c: h.ink),
            ),
          ),
          if (phase == _Rec.listening) const LinearProgressIndicator(minHeight: 2),
          if (problem != null) ...[
            const SizedBox(height: Space.x2),
            Text(problem!, style: Txt.caption(c: h.conflictInk)),
          ],
          const SizedBox(height: Space.x3),
          switch (phase) {
            _Rec.starting || _Rec.unavailable => OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            _Rec.idle => FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Brand.orange, foregroundColor: Colors.white),
                onPressed: _start,
                icon: const Icon(Icons.mic_none_rounded),
                label: const Text('Start'),
              ),
            _Rec.listening => FilledButton.icon(
                onPressed: _stop,
                icon: const Icon(Icons.stop_rounded),
                label: const Text('Stop'),
              ),
            _Rec.done => Row(children: [
                Expanded(child: OutlinedButton(onPressed: _start, child: const Text('Redo'))),
                const SizedBox(width: Space.x2),
                Expanded(child: FilledButton(onPressed: _save, child: const Text('Save'))),
              ]),
          },
        ],
      ),
    );
  }
}
