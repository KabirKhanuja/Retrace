import 'package:flutter/material.dart';

import '../main.dart';
import '../theme/tokens.dart';
import 'ask_screen.dart';
import 'sources_screen.dart';
import 'timeline_screen.dart';

/// Three tabs under a floating bar: Ask, Timeline, Sources.
class AppShell extends StatefulWidget {
  const AppShell({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late int tab = widget.initialTab;

  void go(int i) {
    setState(() => tab = i);
    // Opening Timeline with nothing asked yet shows the most recent day on file.
    final state = AppScope.read(context);
    if (i == 1 && state.current == null && !state.reconstructing && state.digest.days.isNotEmpty) {
      final d = state.digest.days.first.from;
      state.ask('Reconstruct ${d.day} ${const ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'][d.month - 1]}');
    }
  }

  Future<void> ask(String q) async {
    go(1);
    await AppScope.read(context).ask(q);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      AskScreen(onAsk: ask, onSources: () => go(2)),
      TimelineScreen(onAskTab: () => go(0), onSources: () => go(2)),
      const SourcesScreen(),
    ];
    return Scaffold(
      body: Stack(
        children: [
          for (var i = 0; i < pages.length; i++)
            Offstage(
              offstage: tab != i,
              child: TickerMode(
                enabled: tab == i,
                child: AnimatedOpacity(
                  opacity: tab == i ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: pages[i],
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: Space.x3),
              child: Center(child: _TabBar(index: tab, onTap: go)),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;

  static const _tabs = [
    (Icons.search_rounded, 'Ask'),
    (Icons.timeline_rounded, 'Timeline'),
    (Icons.layers_outlined, 'Sources'),
  ];

  @override
  Widget build(BuildContext context) {
    final h = Hue.of(context);
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: h.tabBar,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: h.line),
        boxShadow: [BoxShadow(color: Brand.navy.withValues(alpha: 0.10), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < _tabs.length; i++)
            Semantics(
              selected: i == index,
              button: true,
              label: _tabs[i].$2,
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => onTap(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  height: 48,
                  padding: EdgeInsets.symmetric(horizontal: i == index ? 18 : 16),
                  decoration: BoxDecoration(
                    color: i == index ? Brand.indigo : Colors.transparent,
                    borderRadius: BorderRadius.circular(26),
                  ),
                  child: Row(
                    children: [
                      Icon(_tabs[i].$1, size: 21, color: i == index ? Colors.white : h.muted),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        child: i == index
                            ? Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: Text(_tabs[i].$2, style: Txt.caption(c: Colors.white).copyWith(fontVariations: const [FontVariation('wght', 680)])),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
