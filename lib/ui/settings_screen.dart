import 'package:flutter/material.dart';

import '../ingest/device.dart';
import '../ingest/sms.dart';
import '../main.dart';
import '../model/signal.dart';
import '../theme/tokens.dart';
import 'ai_settings_screen.dart';
import 'tour.dart';
import 'widgets/kit.dart';

/// What Settings asks the shell to do after it closes.
sealed class SettingsAction {
  const SettingsAction();
}

class StartTour extends SettingsAction {
  const StartTour(this.kind);
  final TourKind kind;
}

class OpenSources extends SettingsAction {
  const OpenSources();
}

Future<SettingsAction?> openSettings(BuildContext context) =>
    Navigator.of(context).push<SettingsAction>(MaterialPageRoute(builder: (_) => const SettingsScreen()));

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final h = Hue.of(context);
    final by = state.byKind;

    Widget section(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(Space.x1, Space.x4, 0, Space.x2),
          child: Text(t, style: Txt.caption(c: h.muted)),
        );

    Widget row({required IconData icon, required Color tone, required String title, String? sub, Widget? trailing, VoidCallback? onTap}) =>
        ListTile(
          onTap: onTap,
          contentPadding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: 2),
          leading: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: tone.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 20, color: tone),
          ),
          title: Text(title, style: Txt.body(c: h.ink)),
          subtitle: sub == null ? null : Text(sub, style: Txt.caption(c: h.muted)),
          trailing: trailing ?? (onTap == null ? null : Icon(Icons.chevron_right_rounded, color: h.muted)),
        );

    // Chats and texts share a kind, so they are counted by origin.
    final msgs = by[SignalKind.message]!;
    final sms = msgs.where((s) => s.origin == Sms.origin).toList();
    final connected = [
      (SignalKind.photo, 'Photos', by[SignalKind.photo]!, null),
      (SignalKind.calendar, 'Calendars on this phone', by[SignalKind.calendar]!, null),
      (SignalKind.location, 'Location history', by[SignalKind.location]!, null),
      (SignalKind.message, 'WhatsApp chats', msgs.where((s) => s.origin != Sms.origin).toList(), null),
      if (Device.android || sms.isNotEmpty) (SignalKind.message, 'Text messages (SMS)', sms, 'texts'),
      (SignalKind.voice, 'Voice notes', by[SignalKind.voice]!, null),
    ];

    return Scaffold(
      backgroundColor: h.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.page, Space.x2, Space.page, Space.x5),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: CircleBtn(icon: Icons.arrow_back_rounded, tooltip: 'Back', onTap: () => Navigator.pop(context)),
            ),
            const SizedBox(height: Space.x3),
            Text('Settings', style: Txt.title(c: h.ink)),
            section('Appearance'),
            Segmented<ThemeMode>(
              value: state.themeMode,
              onChanged: state.setTheme,
              items: const [
                (value: ThemeMode.light, label: 'Light', count: null, tone: null),
                (value: ThemeMode.dark, label: 'Dark', count: null, tone: null),
                (value: ThemeMode.system, label: 'System', count: null, tone: null),
              ],
            ),
            section('Answers'),
            Group(children: [
              row(
                icon: Icons.auto_awesome_outlined,
                tone: Brand.indigo,
                title: 'Answer engine',
                sub: aiModeLabel(state.aiConfig),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AiSettingsScreen())),
              ),
            ]),
            section('Guides'),
            Group(children: [
              row(
                icon: Icons.rule_rounded,
                tone: Brand.orange,
                title: 'How to get good answers',
                sub: 'Six rules, one minute',
                onTap: () => showRules(context),
              ),
              row(
                icon: Icons.play_circle_outline_rounded,
                tone: Brand.orange,
                title: 'Full tour',
                sub: 'Everything, step by step',
                onTap: () => Navigator.pop(context, const StartTour(TourKind.full)),
              ),
              row(
                icon: Icons.search_rounded,
                tone: Brand.indigo,
                title: 'Asking',
                sub: 'Search, suggestions and voice',
                onTap: () => Navigator.pop(context, const StartTour(TourKind.ask)),
              ),
              row(
                icon: Icons.timeline_rounded,
                tone: Brand.indigo,
                title: 'Reading a timeline',
                sub: 'Cards, route, recorded and inferred',
                onTap: () => Navigator.pop(context, const StartTour(TourKind.timeline)),
              ),
              row(
                icon: Icons.layers_outlined,
                tone: Brand.indigo,
                title: 'Adding your data',
                sub: 'Where each source comes from',
                onTap: () => Navigator.pop(context, const StartTour(TourKind.sources)),
              ),
            ]),
            section('Connected on this phone'),
            Group(children: [
              for (final (k, name, list, unit) in connected)
                row(
                  icon: kindStyle(k).icon,
                  tone: kindStyle(k).color,
                  title: name,
                  sub: list.isEmpty ? 'Not added yet' : '${list.length} ${unit ?? k.plural.toLowerCase()}',
                  trailing: list.isEmpty
                      ? Icon(Icons.add_circle_outline_rounded, color: h.muted)
                      : const Icon(Icons.check_circle_rounded, color: Brand.indigo),
                  onTap: () => Navigator.pop(context, const OpenSources()),
                ),
            ]),
            section('Privacy'),
            Group(children: [
              row(
                icon: Icons.lock_outline_rounded,
                tone: Brand.indigo,
                title: 'Stays on this phone',
                sub: 'Reading, matching and reconstruction all run here. Nothing is uploaded.',
              ),
              row(
                icon: Icons.delete_outline_rounded,
                tone: h.conflictInk,
                title: 'Delete all signals',
                sub: '${state.signals.length} stored. Your original files are not touched.',
                onTap: state.signals.isEmpty
                    ? null
                    : () async {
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
              ),
            ]),
            const SizedBox(height: Space.x4),
            Center(child: Text('Retrace 1.0', style: Txt.caption(c: h.muted))),
          ],
        ),
      ),
    );
  }
}

/// The ground rules: what Retrace needs before it can answer well.
const _rules = [
  (Icons.download_for_offline_outlined, 'Bring the day in first',
      'Retrace only knows what you bring in. Ask about a day and it offers to bring that day in: photos, recordings, texts, app use and calendar, in one tap.'),
  (Icons.event_rounded, 'One day at a time works best',
      'Ask about a date ("3 Dec", "last Thursday", "5 दिसंबर"). Retrace reads the date and gathers everything around it.'),
  (Icons.hourglass_top_rounded, 'Some sources forget',
      'Android keeps screen time for about a week. Texts and recordings go back 60 days. Bring days in while they are fresh.'),
  (Icons.location_on_outlined, 'Places need location',
      'For a map, turn on location in your camera, or import your Google Maps Timeline in Sources.'),
  (Icons.radio_button_checked_rounded, 'Recorded or worked out',
      'A filled dot means a file shows it. A hollow dot means Retrace worked it out. Tap any line to see why.'),
  (Icons.lock_outline_rounded, 'It stays on your phone',
      'Nothing is uploaded, except the few small photos the answer card shows Gemini. Turn that off in Answer engine.'),
];

Future<void> showRules(BuildContext context) {
  final h = Hue.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: h.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.x4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('How to get good answers', style: Txt.title(c: h.ink)),
          const SizedBox(height: Space.x3),
          for (var i = 0; i < _rules.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.x3),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: (i == 0 ? Brand.orange : Brand.indigo).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(_rules[i].$1, size: 21, color: i == 0 ? Brand.orange : Brand.indigo),
                ),
                const SizedBox(width: Space.x2),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${i + 1}. ${_rules[i].$2}', style: Txt.body(c: h.ink)),
                    const SizedBox(height: 2),
                    Text(_rules[i].$3, style: Txt.caption(c: h.muted)),
                  ]),
                ),
              ]),
            ),
        ]),
      ),
    ),
  );
}
