import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/tokens.dart';
import '../core/widgets/illustrations.dart';

/// The tab just tapped while already open, with a counter so repeats are noticed.
final tabReselected = ValueNotifier<(int, int)>((-1, 0));

class Shell extends StatelessWidget {
  const Shell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  static const _items = [
    (NavGlyph.home, 'Home'),
    (NavGlyph.universe, 'Universe'),
    (NavGlyph.signal, 'Signal'),
    (NavGlyph.exchange, 'Exchange'),
    (NavGlyph.identity, 'Identity'),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
        body: shell,
        bottomNavigationBar: DecoratedBox(
          decoration: const BoxDecoration(color: Tone.ground, border: Border(top: BorderSide(color: Tone.line, width: 0.5))),
          child: SafeArea(
            top: false,
            child: Row(children: [
              for (final (i, item) in _items.indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == shell.currentIndex,
                    label: item.$2,
                    excludeSemantics: true,
                    child: InkResponse(
                      onTap: () {
                        // A second tap returns to the top, then refreshes, as people expect of a tab bar.
                        if (i == shell.currentIndex) tabReselected.value = (i, tabReselected.value.$2 + 1);
                        shell.goBranch(i, initialLocation: i == shell.currentIndex);
                      },
                      child: Padding(
                        padding: const EdgeInsets.only(top: 7, bottom: 4),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          NavIcon(item.$1, selected: i == shell.currentIndex),
                          const SizedBox(height: 2),
                          Text(item.$2,
                              maxLines: 1,
                              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                              style: Type.caption.copyWith(fontSize: 10.5, color: i == shell.currentIndex ? Tone.text : Tone.textFaint)),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      );
}

/// Scrolls a tab's page to the top when its tab is tapped again.
class ReselectToTop extends StatefulWidget {
  const ReselectToTop(this.index, {super.key, required this.child});
  final int index;
  final Widget child;
  @override
  State<ReselectToTop> createState() => _ReselectToTopState();
}

class _ReselectToTopState extends State<ReselectToTop> {
  @override
  void initState() {
    super.initState();
    tabReselected.addListener(_go);
  }

  @override
  void dispose() {
    tabReselected.removeListener(_go);
    super.dispose();
  }

  void _go() {
    if (tabReselected.value.$1 != widget.index) return;
    final c = PrimaryScrollController.maybeOf(context);
    if (c == null) return;
    for (final p in c.positions) {
      p.animateTo(0, duration: Motion.of(context, Motion.settle), curve: Motion.curve);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
