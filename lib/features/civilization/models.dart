import '../../core/api.dart';
import '../../core/widgets/illustrations.dart';

class Person {
  const Person({required this.id, required this.username, required this.displayName, required this.avatarSeed});
  factory Person.fromJson(Json j) =>
      Person(id: j['id'] as String, username: j['username'] as String, displayName: j['display_name'] as String, avatarSeed: j['avatar_seed'] as int);
  final String id, username, displayName;
  final int avatarSeed;
}

class Planet {
  const Planet._(this.id, this.seed, this.designation, this.classification, this.system, this.starClass, this.sector, this.traits, this.modifiers);
  factory Planet.fromJson(Json j) => Planet._(
        j['id'] as String,
        j['seed'] as int,
        j['designation'] as String,
        j['classification'] as String,
        j['system'] as String,
        j['star_class'] as String,
        j['sector'] as String,
        j['traits'] as Json,
        (j['modifiers'] as Json).map((k, v) => MapEntry(k, parseNum(v))),
      );
  final String id, designation, classification, system, starClass, sector;
  final int seed;
  final Json traits;
  final Map<String, double> modifiers;

  double trait(String k) => parseNum(traits[k]);
  double get water => trait('water');
  String get terrain => traits['terrain'] as String;
  Map<String, double> get atmosphere => (traits['atmosphere'] as Json).map((k, v) => MapEntry(k, parseNum(v)));
  String get className => '${classification[0].toUpperCase()}${classification.substring(1)}';
}

/// The compact public form of a civilization used in posts, maps and lists.
class CivilizationCard {
  CivilizationCard.fromJson(Json j)
      : id = j['id'] as String,
        name = j['name'] as String,
        era = j['era'] as String,
        eraOrdinal = j['era_ordinal'] as int,
        foundedAt = parseTime(j['founded_at']),
        emblem = EmblemSpec.fromJson(j['emblem'] as Json),
        planetSeed = (j['planet'] as Json)['seed'] as int,
        planetDesignation = (j['planet'] as Json)['designation'] as String,
        planetClass = (j['planet'] as Json)['classification'] as String,
        planetWater = parseNum((j['planet'] as Json)['water']),
        population = j['population'] as int,
        dormant = j['dormant'] as bool;
  final String id, name, era, planetDesignation, planetClass;
  final int eraOrdinal, planetSeed, population;
  final double planetWater;
  final DateTime foundedAt;
  final EmblemSpec emblem;
  final bool dormant;
}

class Stock {
  const Stock({required this.key, required this.amount, required this.cap, required this.rate, required this.produced, required this.consumed});
  factory Stock.fromJson(Json j) => Stock(
        key: j['key'] as String,
        amount: parseNum(j['amount']),
        cap: j['cap'] == null ? null : parseNum(j['cap']),
        rate: parseNum(j['rate']),
        produced: parseNum(j['produced']),
        consumed: parseNum(j['consumed']),
      );
  final String key;
  final double amount, rate, produced, consumed;
  final double? cap;

  /// A display estimate. The server alone decides the real balance.
  double at(Duration elapsed) {
    if (elapsed.isNegative || rate == 0) return amount;
    final v = amount + rate * elapsed.inMilliseconds / 3600000;
    if (rate > 0 && cap != null) return amount >= cap! ? amount : (v > cap! ? cap! : v);
    return v < 0 ? 0 : v;
  }

  bool get isFull => cap != null && amount >= cap! && produced > 0;
}

class Facility {
  Facility.fromJson(Json j)
      : key = j['key'] as String,
        name = j['name'] as String,
        summary = j['summary'] as String,
        level = j['level'] as int,
        isOnline = j['is_online'] as bool,
        canIdle = j['can_idle'] as bool,
        outputKind = j['output_kind'] as String,
        output = parseNum(j['output']),
        nextOutput = parseNum(j['next_output']),
        inputMinerals = parseNum(j['input_minerals']),
        power = parseNum(j['power']),
        nextPower = parseNum(j['next_power']),
        jobs = parseNum(j['jobs']),
        nextJobs = parseNum(j['next_jobs']),
        upkeep = parseNum(j['upkeep']),
        nextUpkeep = parseNum(j['next_upkeep']),
        cost = _cost(j['cost']),
        time = Duration(seconds: j['seconds'] as int),
        atEraLimit = j['at_era_limit'] as bool,
        lockedBy = j['locked_by'] as String?;
  final String key, name, summary, outputKind;
  final int level;
  final bool isOnline, canIdle, atEraLimit;
  final double output, nextOutput, inputMinerals, power, nextPower, jobs, nextJobs, upkeep, nextUpkeep;
  final Map<String, double> cost;
  final Duration time;
  final String? lockedBy;
}

Map<String, double> _cost(Object? j) => {
      for (final e in (j! as Json).entries)
        if (parseNum(e.value) > 0) e.key: parseNum(e.value),
    };

enum TechState { complete, active, available, locked, later }

class Technology {
  Technology.fromJson(Json j)
      : key = j['key'] as String,
        name = j['name'] as String,
        summary = j['summary'] as String,
        discipline = j['discipline'] as String,
        era = j['era'] as String,
        effects = [for (final e in parseList(j['effects'])) (target: e['target'] as String, add: parseNum(e['add']))],
        unlocks = (j['unlocks'] as List).cast<String>(),
        cost = _cost(j['cost']),
        time = Duration(seconds: j['seconds'] as int),
        requires = (j['requires'] as List).cast<String>(),
        state = TechState.values.byName(j['state'] as String),
        startedAt = j['started_at'] == null ? null : parseTime(j['started_at']),
        completesAt = j['completes_at'] == null ? null : parseTime(j['completes_at']);
  final String key, name, summary, discipline, era;
  final List<({String target, double add})> effects;
  final List<String> unlocks, requires;
  final Map<String, double> cost;
  final Duration time;
  final TechState state;
  final DateTime? startedAt, completesAt;
}

class Order {
  Order.fromJson(Json j)
      : facility = j['facility'] as String,
        level = j['level'] as int,
        startedAt = parseTime(j['started_at']),
        completesAt = parseTime(j['completes_at']);
  final String facility;
  final int level;
  final DateTime startedAt, completesAt;
}

class Requirement {
  Requirement.fromJson(Json j)
      : kind = j['kind'] as String,
        key = j['key'] as String,
        target = j['target'] as int,
        current = j['current'] as int,
        met = j['met'] as bool;
  final String kind, key;
  final int target, current;
  final bool met;
}

class NextEra {
  NextEra.fromJson(Json j)
      : name = j['name'] as String,
        summary = j['summary'] as String,
        unlocks = (j['unlocks'] as List).cast<String>(),
        isOpen = j['is_open'] as bool,
        requirements = [for (final r in parseList(j['requirements'])) Requirement.fromJson(r)];
  final String name, summary;
  final List<String> unlocks;
  final bool isOpen;
  final List<Requirement> requirements;
  bool get isReady => isOpen && requirements.every((r) => r.met);
}

class Constraint {
  const Constraint(this.kind, this.facility, this.data);
  factory Constraint.fromJson(Json j) => Constraint(j['kind'] as String, j['facility'] as String, j);
  final String kind, facility;
  final Json data;
  double get ratio => parseNum(data['ratio']);
  double get short => parseNum(data['short']);
}

class HistoryEvent {
  HistoryEvent.fromJson(Json j)
      : id = j['id'] as int?,
        kind = j['kind'] as String,
        payload = j['payload'] as Json,
        occurredAt = parseTime(j['occurred_at']),
        civilization = j['civilization'] == null ? null : CivilizationCard.fromJson(j['civilization'] as Json);
  final int? id;
  final String kind;
  final Json payload;
  final DateTime occurredAt;
  final CivilizationCard? civilization;
}

class AwayReport {
  AwayReport.fromJson(Json j)
      : since = parseTime(j['since']),
        changes = ((j['changes'] ?? const <String, dynamic>{}) as Json).map((k, v) => MapEntry(k, parseNum(v))),
        facilities = [for (final f in parseList(j['facilities'])) (facility: f['facility'] as String, level: f['level'] as int)],
        technologies = (j['technologies'] as List).cast<String>();
  final DateTime since;
  final Map<String, double> changes;
  final List<({String facility, int level})> facilities;
  final List<String> technologies;
}

/// Everything the founder's screens show, as of one server instant.
class Snapshot {
  Snapshot.fromJson(Json j, {required DateTime receivedAt})
      : _offset = parseTime(j['server_time']).difference(receivedAt),
        asOf = parseTime(j['as_of']),
        nextChangeAt = j['next_change_at'] == null ? null : parseTime(j['next_change_at']),
        card = CivilizationCard.fromJson(j['civilization'] as Json),
        declaration = (j['civilization'] as Json)['declaration'] as String,
        directive = (j['civilization'] as Json)['directive'] as String,
        planet = Planet.fromJson(j['planet'] as Json),
        stocks = {for (final r in parseList(j['resources'])) r['key'] as String: Stock.fromJson(r)},
        powerSupply = parseNum((j['power'] as Json)['supply']),
        powerDemand = parseNum((j['power'] as Json)['demand']),
        workers = parseNum((j['workforce'] as Json)['available']).toInt(),
        jobs = parseNum((j['workforce'] as Json)['required']).toInt(),
        population = parseNum((j['population'] as Json)['current']).toInt(),
        housing = parseNum((j['population'] as Json)['housing']).toInt(),
        populationTarget = parseNum((j['population'] as Json)['target']).toInt(),
        efficiency = parseNum(j['efficiency']),
        personal = Stock(key: 'personal', amount: parseNum((j['personal'] as Json)['credits']), cap: null, rate: parseNum((j['personal'] as Json)['rate']), produced: parseNum((j['personal'] as Json)['rate']), consumed: 0),
        constraints = [for (final c in parseList(j['constraints'])) Constraint.fromJson(c)],
        facilities = [for (final f in parseList(j['facilities'])) Facility.fromJson(f)],
        slots = (j['construction'] as Json)['slots'] as int,
        orders = [for (final o in parseList((j['construction'] as Json)['orders'])) Order.fromJson(o)],
        technologies = [for (final t in parseList(j['technologies'])) Technology.fromJson(t)],
        nextEra = j['next_era'] == null ? null : NextEra.fromJson(j['next_era'] as Json),
        away = j['away'] == null ? null : AwayReport.fromJson(j['away'] as Json),
        developments = [for (final d in parseList(j['developments'])) HistoryEvent.fromJson(d)],
        unread = j['unread'] as int;

  final Duration _offset;
  final DateTime asOf;
  final DateTime? nextChangeAt;
  final CivilizationCard card;
  final String declaration, directive;
  final Planet planet;
  final Map<String, Stock> stocks;
  final double powerSupply, powerDemand, efficiency;
  final int workers, jobs, population, housing, populationTarget, slots, unread;
  final Stock personal;
  final List<Constraint> constraints;
  final List<Facility> facilities;
  final List<Order> orders;
  final List<Technology> technologies;
  final NextEra? nextEra;
  final AwayReport? away;
  final List<HistoryEvent> developments;

  /// The server's clock, estimated from the device's.
  DateTime get now => DateTime.now().toUtc().add(_offset);
  double live(Stock s) => s.at(now.difference(asOf));

  Facility facility(String key) => facilities.firstWhere((f) => f.key == key);
  Facility? maybeFacility(String key) => facilities.where((f) => f.key == key).firstOrNull;
  Technology? technology(String key) => technologies.where((t) => t.key == key).firstOrNull;
  Technology? get activeResearch => technologies.where((t) => t.state == TechState.active).firstOrNull;
  Order? orderFor(String facility) => orders.where((o) => o.facility == facility).firstOrNull;

  double held(String resource) => live(stocks[resource]!);
  bool canAfford(Map<String, double> cost) => cost.entries.every((e) => held(e.key) >= e.value);

  /// Time until [cost] is affordable at current rates; null if it never will be.
  Duration? timeToAfford(Map<String, double> cost) {
    var hours = 0.0;
    for (final e in cost.entries) {
      final s = stocks[e.key]!;
      final missing = e.value - held(e.key);
      if (missing <= 0) continue;
      if (s.rate <= 0 || (s.cap != null && e.value > s.cap!)) return null;
      final h = missing / s.rate;
      if (h > hours) hours = h;
    }
    return Duration(seconds: (hours * 3600).ceil());
  }
}
