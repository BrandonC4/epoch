import '../../core/format.dart';
import 'models.dart';

/// All the words that explain the simulation, in one place.
const resourceNames = {
  'credits': 'Credits',
  'minerals': 'Minerals',
  'biomass': 'Biomass',
  'alloys': 'Alloys',
  'research': 'Research',
  'population': 'Population',
};

const disciplineNames = {
  'energy': 'Energy',
  'engineering': 'Engineering',
  'biology': 'Biology',
  'computing': 'Computing',
  'astronomy': 'Astronomy',
  'economics': 'Economics',
  'transportation': 'Transportation',
  'physics': 'Advanced physics',
};

const directives = {
  'balanced': ('Balanced', 'Every sector runs at its normal rate.'),
  'industry': ('Industry', 'Minerals and alloys +15%. Biomass and research \u221210%.'),
  'growth': ('Growth', 'Biomass +15% and faster settlement. Industry and research \u22128%.'),
  'science': ('Science', 'Research +20%. Minerals, alloys and biomass \u22128%.'),
};

const facilityNames = {
  'solar_array': 'Solar array',
  'extractor': 'Mineral extraction',
  'farm': 'Biomass cultivation',
  'habitation': 'Habitation district',
  'laboratory': 'Research laboratory',
  'storage': 'Resource storage',
  'manufactory': 'Manufactory',
  'relay': 'Communications relay',
  'fusion_reactor': 'Fusion reactor',
};

const eraNames = {
  'foundation': 'Foundation Era',
  'industrial': 'Industrial Era',
  'connected': 'Connected Era',
  'orbital': 'Orbital Era',
};

String title(String key) => key.isEmpty ? key : '${key[0].toUpperCase()}${key.substring(1).replaceAll('_', ' ')}';
String facilityName(String key) => facilityNames[key] ?? title(key);

String outputText(String kind, double v) => switch (kind) {
      'power' => '${plain(v)} MW',
      'housing' => '${plain(v.floor())} homes',
      'storage' => '+${plain(v.round())} capacity',
      _ => '${plain(v.round())} ${resourceNames[kind]!.toLowerCase()}/h',
    };

String effectText(({String target, double add}) e) {
  final sign = e.add >= 0 ? '+' : '\u2212';
  final pct = '$sign${(e.add.abs() * 100).round()}%';
  return switch (e.target) {
    'build_time' => 'Construction time $pct',
    'jobs' => 'Staff required $pct',
    'slots' => '+${e.add.round()} construction crew',
    'credits' => 'Treasury income $pct',
    'storage' => 'Depot capacity $pct',
    'power' => 'Power output $pct',
    'housing' => 'Housing $pct',
    'research' => 'Research output $pct',
    'minerals' => 'Mineral output $pct',
    'biomass' => 'Biomass output $pct',
    'alloys' => 'Alloy output $pct',
    _ => '${facilityName(e.target)} output $pct',
  };
}

/// What is wrong, then what to do about it.
({String title, String body, String action}) explain(Constraint c, Snapshot s) => switch (c.kind) {
      'power' => (
          title: 'Power is ${plain(c.short)} MW short',
          body: 'Staffed facilities are running at ${percent(c.ratio)}. Expand solar arrays, or pause a facility you need less.',
          action: 'Solar array',
        ),
      'workforce' => (
          title: '${plain(c.short)} jobs are unfilled',
          body: c.data['growing'] == true
              ? 'Output is at ${percent(c.ratio)} while the settlement grows. More residents are arriving.'
              : 'Output is at ${percent(c.ratio)}. Expand habitation to house more residents.',
          action: 'Habitation district',
        ),
      'arrears' => (
          title: 'The treasury cannot cover upkeep',
          body: 'Output is reduced to ${percent(c.ratio)} until income recovers. House more residents, pause a facility, or contribute your own credits.',
          action: 'Habitation district',
        ),
      'biomass' => (
          title: parseHours(c) == 0 ? 'Food reserves are empty' : 'Food runs out in ${duration(Duration(minutes: (parseHours(c) * 60).round()))}',
          body: 'Residents use ${plain(c.short)} more biomass an hour than you grow. Without it the population will shrink.',
          action: 'Biomass cultivation',
        ),
      'minerals' => (
          title: 'Smelting is waiting for ore',
          body: 'Manufactories are at ${percent(c.ratio)} because mineral reserves are empty.',
          action: 'Mineral extraction',
        ),
      'storage' => (
          title: '${_list((c.data['resources'] as List).cast<String>())} storage is full',
          body: 'New output is not being kept. Spend some, or expand storage.',
          action: 'Resource storage',
        ),
      _ => (
          title: 'Research storage is full',
          body: 'Laboratories have nowhere to record results. Start a project, or expand a laboratory.',
          action: 'Research laboratory',
        ),
    };

double parseHours(Constraint c) => (c.data['hours'] as num? ?? 0).toDouble();

String _list(List<String> keys) {
  final names = [for (final k in keys) resourceNames[k]!];
  final first = names.first;
  final rest = names.skip(1).map((n) => n.toLowerCase()).toList();
  if (rest.isEmpty) return first;
  return '${[first, ...rest.take(rest.length - 1)].join(', ')} and ${rest.last}';
}

String requirementText(Requirement r, Snapshot s) => switch (r.kind) {
      'facility' => '${facilityName(r.key)} level ${r.target}',
      'population' => 'Population of ${plain(r.target)}',
      _ => 'Research ${s.technology(r.key)?.name ?? title(r.key)}',
    };

/// One sentence per recorded event. Shared by history, Signal and notifications.
String eventText(String kind, Map<String, dynamic> p, {String Function(String key)? techName}) {
  final tech = p['technology'] == null ? '' : (techName ?? technologyName)(p['technology'] as String);
  return switch (kind) {
    'person.registered' => 'Registered in the universe',
    'person.founded_civilization' => 'Founded a civilization',
    'civilization.founded' => 'Civilization founded',
    'era.entered' => 'Entered the ${eraNames[p['era']] ?? title(p['era'] as String)}',
    'facility.established' => 'First ${facilityName(p['facility'] as String).toLowerCase()} completed',
    'facility.milestone' => '${facilityName(p['facility'] as String)} reached level ${p['level']}',
    'technology.completed' => p['first'] == true ? '$tech completed, a first in the recorded universe' : '$tech completed',
    'population.milestone' => 'Population passed ${plain(p['population'] as num)}',
    'construction.completed' => '${facilityName(p['facility'] as String)} level ${p['level']} is complete',
    'research.completed' => '$tech is complete',
    _ => title(kind.split('.').last),
  };
}

const _technologyNames = {
  'photovoltaics': 'Tuned photovoltaics', 'seismic_survey': 'Seismic survey', 'hydroponics': 'Closed hydroponics',
  'computing': 'Shared computation', 'accounting': 'Public accounting', 'modular_construction': 'Modular construction',
  'metallurgy': 'Metallurgy', 'freight': 'Surface freight', 'optical_astronomy': 'Optical astronomy',
  'grid_balancing': 'Grid balancing', 'process_automation': 'Process automation', 'parallel_construction': 'Parallel construction',
  'alloy_refinement': 'Alloy refinement', 'crop_genetics': 'Crop genetics', 'market_theory': 'Market theory', 'maglev': 'Magnetic transit',
  'orbital_mechanics': 'Orbital mechanics', 'signal_theory': 'Signal theory', 'plasma_physics': 'Plasma physics',
  'controlled_fusion': 'Controlled fusion', 'network_economics': 'Network economics', 'closed_biosphere': 'Closed biosphere',
  'autonomous_industry': 'Autonomous industry',
};
String technologyName(String key) => _technologyNames[key] ?? title(key);
