import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import 'models.dart';

/// Planet characteristics, with what they mean for production first.
class PlanetDetails extends StatelessWidget {
  const PlanetDetails(this.planet, {super.key, this.showModifiers = true});
  final Planet planet;
  final bool showModifiers;

  @override
  Widget build(BuildContext context) {
    final p = planet;
    const names = {'solar': 'Solar output', 'mineral': 'Mineral yield', 'biomass': 'Biomass yield', 'research': 'Research conditions'};
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (showModifiers) ...[
        for (final e in names.entries)
          () {
            final v = ((p.modifiers[e.key]! - 1) * 100).round();
            return KeyValueRow(e.value, v == 0 ? 'Standard' : '${v > 0 ? '+' : '\u2212'}${v.abs()}%', valueColor: v > 0 ? Tone.accent : v < 0 ? Tone.textSoft : null);
          }(),
        const Padding(padding: EdgeInsets.symmetric(vertical: Space.m), child: Divider()),
      ],
      KeyValueRow('Temperature', '${plain(p.trait('temperature'))} °C average'),
      KeyValueRow('Water coverage', '${plain(p.water)}%'),
      KeyValueRow('Surface gravity', '${p.trait('gravity').toStringAsFixed(1)} m/s²'),
      KeyValueRow('Radius', '${p.trait('radius')} Earth radii'),
      KeyValueRow('Mass', '${p.trait('mass')} Earth masses'),
      KeyValueRow('Habitability', '${plain(p.trait('habitability'))} of 100'),
      KeyValueRow('Day', '${plain(p.trait('rotation_period'))} hours'),
      KeyValueRow('Year', '${plain(p.trait('orbital_period'))} days'),
      KeyValueRow('Terrain', p.terrain),
      KeyValueRow('Atmosphere', [for (final e in (p.atmosphere.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))) '${_sub(e.key)} ${plain(e.value)}%'].join(', ')),
    ]);
  }

  static String _sub(String f) => f.replaceAll('2', '\u2082');
}
