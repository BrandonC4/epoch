import 'package:epoch/core/api.dart';

/// A snapshot in the shape the server returns, for tests only.
Json snapshotJson({DateTime? at, List<Json> constraints = const [], Json? away, List<Json> orders = const [], double minerals = 1000, double cap = 4000}) {
  final t = (at ?? DateTime.now().toUtc()).toIso8601String();
  Json stock(String k, double a, double? c, double r) => {'key': k, 'amount': a, 'cap': c, 'rate': r, 'produced': r > 0 ? r : 0, 'consumed': r < 0 ? -r : 0};
  Json facility(String key, String name, String kind, int level) => {
        'key': key, 'name': name, 'summary': 'Summary.', 'era': 'foundation', 'level': level, 'is_online': true, 'can_idle': key == 'extractor', 'output_kind': kind,
        'output': 100, 'next_output': 210, 'input_minerals': 0, 'power': 8, 'next_power': 16, 'jobs': 30, 'next_jobs': 60, 'upkeep': 10, 'next_upkeep': 20,
        'cost': {'minerals': 120, 'biomass': 0, 'alloys': 0, 'credits': 80}, 'seconds': 26, 'at_era_limit': false, 'locked_by': null,
      };
  return {
    'server_time': t, 'as_of': t, 'next_change_at': null,
    'civilization': {
      'id': 'c1', 'name': 'Meridian Compact', 'era': 'Foundation Era', 'era_ordinal': 1, 'founded_at': t, 'emblem': {'field': 0, 'mark': 1, 'tone': 1},
      'planet': {'seed': 77, 'designation': 'Kesolyn c', 'classification': 'oceanic', 'water': 88}, 'population': 153, 'dormant': false, 'declaration': 'We begin.', 'directive': 'balanced',
    },
    'planet': {
      'id': 'p1', 'seed': 77, 'designation': 'Kesolyn c', 'classification': 'oceanic', 'system': 'Kesolyn', 'star_class': 'G2 V', 'sector': 'S500.500', 'x': 1, 'y': 2,
      'traits': {'radius': 1.1, 'mass': 1.3, 'gravity': 10.5, 'temperature': 15, 'water': 88, 'habitability': 80, 'orbital_period': 300.5, 'rotation_period': 25, 'terrain': 'Isolated atolls', 'atmosphere': {'N2': 78, 'O2': 20, 'CO2': 1, 'Ar': 1}},
      'modifiers': {'solar': 0.95, 'mineral': 0.92, 'biomass': 1.13, 'research': 1.0},
    },
    'resources': [stock('credits', 1240, null, 146), stock('minerals', minerals, cap, 600), stock('biomass', 480, cap, -60), stock('alloys', 0, cap, 0), stock('research', 12, 800, 90)],
    'power': {'supply': 20, 'demand': 26, 'ratio': 0.77}, 'workforce': {'available': 91, 'required': 100, 'ratio': 0.91},
    'population': {'current': 153, 'housing': 280, 'target': 280}, 'efficiency': 0.7, 'personal': {'credits': 250, 'rate': 7.5},
    'constraints': constraints,
    'facilities': [
      facility('solar_array', 'Solar array', 'power', 1), facility('extractor', 'Mineral extraction', 'minerals', 1), facility('farm', 'Biomass cultivation', 'biomass', 0),
      facility('habitation', 'Habitation district', 'housing', 1), facility('laboratory', 'Research laboratory', 'research', 1), facility('storage', 'Resource storage', 'storage', 0),
    ],
    'construction': {'slots': 1, 'orders': orders},
    'technologies': [
      {'key': 'seismic_survey', 'name': 'Seismic survey', 'summary': 'Map ore.', 'discipline': 'engineering', 'era': 'foundation', 'effects': [{'target': 'minerals', 'add': 0.15}], 'unlocks': <String>[], 'cost': {'research': 40, 'credits': 60, 'biomass': 0}, 'seconds': 90, 'requires': <String>[], 'state': 'available', 'started_at': null, 'completes_at': null},
      {'key': 'metallurgy', 'name': 'Metallurgy', 'summary': 'Smelt.', 'discipline': 'engineering', 'era': 'foundation', 'effects': <Json>[], 'unlocks': ['Manufactory'], 'cost': {'research': 160, 'credits': 160, 'biomass': 0}, 'seconds': 420, 'requires': ['seismic_survey'], 'state': 'locked', 'started_at': null, 'completes_at': null},
    ],
    'next_era': {'key': 'industrial', 'name': 'Industrial Era', 'summary': 'Scale.', 'unlocks': ['Manufacturing'], 'is_open': true, 'requirements': [{'kind': 'population', 'key': 'population', 'target': 450, 'current': 153, 'met': false}]},
    'away': away, 'developments': [{'kind': 'civilization.founded', 'payload': <String, dynamic>{}, 'occurred_at': t}], 'unread': 2,
  };
}
