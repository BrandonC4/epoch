import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/illustrations.dart';

/// The planet as a cover image, seen from low orbit.
class PlanetCover extends StatelessWidget {
  const PlanetCover({super.key, this.seed, this.classification = '', this.water = 0, this.height = 118});
  final int? seed;
  final String classification;
  final double water, height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        width: double.infinity,
        child: ColoredBox(
          color: const Color(0xFF07090B),
          child: seed == null
              ? null
              : LayoutBuilder(builder: (_, box) {
                  final d = box.maxWidth * 1.15;
                  return ClipRect(
                    child: Stack(children: [
                      Positioned(left: (box.maxWidth - d) / 2 + box.maxWidth * 0.12, top: height * 0.2, child: PlanetArt(seed: seed!, classification: classification, water: water, size: d)),
                    ]),
                  );
                }),
        ),
      );
}

/// Cover, then a portrait that straddles its lower edge, with actions opposite.
class ProfileTop extends StatelessWidget {
  const ProfileTop({super.key, required this.cover, required this.portrait, required this.actions});
  final Widget cover, portrait;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Stack(children: [
        Column(children: [cover, const SizedBox(height: 52)]),
        Positioned(left: Space.page, bottom: 0, child: portrait),
        Positioned(right: Space.page, bottom: 0, child: Row(children: actions)),
      ]);
}

/// Tabs that stay put while the posts beneath them scroll.
class PinnedTabs extends SliverPersistentHeaderDelegate {
  PinnedTabs(this.child);
  final Widget child;
  @override
  double get minExtent => 45;
  @override
  double get maxExtent => 45;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => ColoredBox(color: Tone.ground, child: child);
  @override
  bool shouldRebuild(PinnedTabs old) => true;
}

/// "12 followers", with the number carrying the weight.
class Tally extends StatelessWidget {
  const Tally(this.items, {super.key});
  final List<(String, String)> items;
  @override
  Widget build(BuildContext context) => Text.rich(TextSpan(style: Type.small, children: [
        for (final (i, (n, label)) in items.indexed) ...[TextSpan(text: n, style: Type.smallStrong), TextSpan(text: ' $label${i == items.length - 1 ? '' : '    '}')],
      ]));
}
