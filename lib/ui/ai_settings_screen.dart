import 'package:flutter/material.dart';

import '../ai/ai_config.dart';
import '../ai/llm_client.dart';
import '../ingest/device.dart';
import '../main.dart';
import '../theme/tokens.dart';
import 'widgets/kit.dart';

/// Short label for the current answer engine, used in Settings.
String aiModeLabel(AiConfig c) => switch (c.mode) {
      AiMode.builtIn => 'Gemini, built in',
      AiMode.ownKey => '${c.model} with your key',
      AiMode.off => 'On this phone only',
    };

/// Choose what answers questions: built-in Gemini, your own model and key,
/// or nothing leaving the phone.
class AiSettingsScreen extends StatefulWidget {
  const AiSettingsScreen({super.key});

  @override
  State<AiSettingsScreen> createState() => _AiSettingsScreenState();
}

class _AiSettingsScreenState extends State<AiSettingsScreen> {
  late AiConfig cfg;
  final url = TextEditingController();
  final model = TextEditingController();
  final key = TextEditingController();
  bool showKey = false;
  bool testing = false;
  String? testError;
  String builtInKey = '';
  bool loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (loaded) return;
    loaded = true;
    cfg = AppScope.read(context).aiConfig;
    url.text = cfg.baseUrl;
    model.text = cfg.model;
    key.text = cfg.apiKey;
    Device.geminiKey().then((k) {
      if (mounted) setState(() => builtInKey = k);
    });
  }

  @override
  void dispose() {
    url.dispose();
    model.dispose();
    key.dispose();
    super.dispose();
  }

  AiPreset? get _preset => AiPreset.all.where((p) => p.baseUrl == url.text.trim() && p.provider == cfg.provider).firstOrNull;

  AiConfig get _edited => cfg.copyWith(baseUrl: url.text.trim(), model: model.text.trim(), apiKey: key.text.trim());

  void _apply(AiPreset p) => setState(() {
        cfg = cfg.copyWith(provider: p.provider, baseUrl: p.baseUrl, model: p.model);
        url.text = p.baseUrl;
        model.text = p.model;
        if (!p.needsKey) key.clear();
        testError = null;
      });

  Future<void> _test() async {
    final c = _edited;
    final k = c.mode == AiMode.builtIn ? builtInKey : c.apiKey;
    setState(() {
      testing = true;
      testError = null;
    });
    try {
      await LlmClient(c.mode == AiMode.builtIn ? const AiConfig() : c, key: k).test();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Connected to ${c.mode == AiMode.builtIn ? const AiConfig().model : c.model}')));
    } on AiError catch (e) {
      if (mounted) setState(() => testError = e.message);
    } catch (e) {
      if (mounted) setState(() => testError = 'Could not connect: $e');
    } finally {
      if (mounted) setState(() => testing = false);
    }
  }

  Future<void> _save() async {
    final c = _edited;
    if (c.mode == AiMode.ownKey) {
      final needsKey = _preset?.needsKey ?? true;
      if (c.model.isEmpty || (c.provider == AiProvider.openAiCompatible && c.baseUrl.isEmpty) || (needsKey && c.apiKey.isEmpty)) {
        setState(() => testError = 'Fill in the model${needsKey ? ', the API key' : ''}${c.provider == AiProvider.openAiCompatible ? ' and the base URL' : ''} first.');
        return;
      }
    }
    await AppScope.read(context).setAiConfig(c);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved')));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);

    Widget section(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(Space.x1, Space.x4, 0, Space.x2),
          child: Text(t, style: Txt.caption(c: h.muted)),
        );

    Widget mode(AiMode m, IconData icon, Color tone, String title, String sub) {
      final on = cfg.mode == m;
      return InkWell(
        onTap: () => setState(() {
          cfg = cfg.copyWith(mode: m);
          testError = null;
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: Space.x3 - 4),
          child: Row(children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: tone.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, size: 20, color: tone),
            ),
            const SizedBox(width: Space.x3),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: Txt.body(c: h.ink)),
                Text(sub, style: Txt.caption(c: h.muted)),
              ]),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: on
                  ? const Icon(Icons.check_circle_rounded, key: ValueKey(1), color: Brand.indigo)
                  : Icon(Icons.circle_outlined, key: const ValueKey(0), color: h.line),
            ),
          ]),
        ),
      );
    }

    InputDecoration deco(String label, {String? hint, Widget? suffix}) => InputDecoration(
          labelText: label,
          hintText: hint,
          suffixIcon: suffix,
          filled: true,
          fillColor: h.surface,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.tile), borderSide: BorderSide(color: h.line)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.tile), borderSide: BorderSide(color: h.line)),
        );

    final preset = _preset;
    final own = cfg.mode == AiMode.ownKey;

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
            Text('Answer engine', style: Txt.title(c: h.ink)),
            const SizedBox(height: Space.x1),
            Text('What writes the answer above your timeline. The timeline itself is always built on this phone.', style: Txt.caption(c: h.muted)),
            section('Who answers'),
            Group(children: [
              mode(AiMode.builtIn, Icons.auto_awesome_outlined, Brand.indigo, 'Gemini (built in)', builtInKey.isEmpty ? 'No key in this build' : 'Ready'),
              mode(AiMode.ownKey, Icons.key_rounded, Brand.orange, 'Your own model', 'Gemini, OpenAI, OpenRouter, Groq or a local model'),
              mode(AiMode.off, Icons.phone_iphone_rounded, const Color(0xFF1F9E7A), 'On this phone only', 'Nothing leaves the phone. Answers are written from your timeline.'),
            ]),
            if (own) ...[
              section('Model'),
              Wrap(
                spacing: Space.x2,
                runSpacing: Space.x2,
                children: [
                  for (final p in AiPreset.all)
                    ChoiceChip(
                      label: Text(p.label),
                      selected: preset == p,
                      onSelected: (_) => _apply(p),
                      showCheckmark: false,
                      selectedColor: Brand.indigo.withValues(alpha: 0.18),
                      side: BorderSide(color: preset == p ? Brand.indigo : h.line, width: preset == p ? 1.6 : 1),
                      labelStyle: Txt.caption(c: h.ink),
                    ),
                ],
              ),
              const SizedBox(height: Space.x3),
              if (cfg.provider == AiProvider.openAiCompatible) ...[
                TextField(
                  controller: url,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: deco('Base URL', hint: 'https://…/v1'),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: Space.x3 - 4),
              ],
              TextField(controller: model, autocorrect: false, decoration: deco('Model ID', hint: 'e.g. gemini-3.5-flash')),
              const SizedBox(height: Space.x3 - 4),
              TextField(
                controller: key,
                obscureText: !showKey,
                autocorrect: false,
                enableSuggestions: false,
                decoration: deco(
                  (preset?.needsKey ?? true) ? 'API key' : 'API key (optional)',
                  suffix: IconButton(
                    tooltip: showKey ? 'Hide key' : 'Show key',
                    icon: Icon(showKey ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: h.muted),
                    onPressed: () => setState(() => showKey = !showKey),
                  ),
                ),
              ),
              const SizedBox(height: Space.x1),
              Padding(
                padding: const EdgeInsets.only(left: Space.x1),
                child: Text('Stored only in this app\'s private storage on this phone.', style: Txt.micro(c: h.muted)),
              ),
            ],
            if (cfg.mode != AiMode.off) ...[
              section('Photos and recordings'),
              Group(children: [
                SwitchListTile(
                  value: cfg.sendMedia,
                  onChanged: (v) => setState(() => cfg = cfg.copyWith(sendMedia: v)),
                  activeThumbColor: Brand.indigo,
                  title: Text('Send photos and recordings', style: Txt.body(c: h.ink)),
                  subtitle: Text(
                    'Up to 10 small photos and 2 short clips from the moment you ask about. Only for Gemini or models that can see images.',
                    style: Txt.caption(c: h.muted),
                  ),
                ),
              ]),
            ],
            if (testError != null) ...[
              const SizedBox(height: Space.x3),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.info_outline_rounded, size: 18, color: Brand.orange),
                const SizedBox(width: Space.x2),
                Expanded(child: Text(testError!, style: Txt.caption(c: h.ink))),
              ]),
            ],
            const SizedBox(height: Space.x4),
            Row(children: [
              if (cfg.mode != AiMode.off)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: testing || (cfg.mode == AiMode.builtIn && builtInKey.isEmpty) ? null : _test,
                    icon: testing
                        ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.wifi_tethering_rounded, size: 18),
                    label: Text(testing ? 'Testing…' : 'Test'),
                  ),
                ),
              if (cfg.mode != AiMode.off) const SizedBox(width: Space.x2),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Brand.indigo, foregroundColor: Colors.white),
                  onPressed: _save,
                  child: const Text('Save'),
                ),
              ),
            ]),
            section('What is sent'),
            Group(padding: const EdgeInsets.all(Space.x3), children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _bullet(h, Icons.north_east_rounded, Brand.indigo, 'Sent', 'Your question, the reconstructed timeline as text, and the sampled photos and clips above.'),
                const SizedBox(height: Space.x3 - 4),
                _bullet(h, Icons.block_rounded, const Color(0xFF1F9E7A), 'Never sent', 'Your full photo library, contacts, chat exports or location history files.'),
              ]),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _bullet(Hue h, IconData icon, Color tone, String title, String text) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: tone),
          const SizedBox(width: Space.x2),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Txt.body(c: h.ink)),
              Text(text, style: Txt.caption(c: h.muted)),
            ]),
          ),
        ],
      );
}
