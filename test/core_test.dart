import 'package:epoch/app/router.dart';
import 'package:epoch/core/api.dart';
import 'package:epoch/core/format.dart';
import 'package:epoch/core/widgets/illustrations.dart';
import 'package:epoch/features/auth/session.dart';
import 'package:epoch/features/civilization/models.dart';
import 'package:epoch/features/civilization/wording.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixture.dart';

void main() {
  group('formatting', () {
    test('amounts are floored so they never overstate what can be spent', () {
      expect(amount(59.99), '59');
      expect(amount(12345.9), '12,345');
      expect(amount(1239999), '1.23M');
      expect(amount(2500000000), '2.50B');
    });
    test('rates carry a sign', () {
      expect(rate(600), '+600');
      expect(rate(-60.5), '\u221260.5');
      expect(rate(0), '0');
    });
    test('durations use at most two units', () {
      expect(duration(const Duration(seconds: 45)), '45s');
      expect(duration(const Duration(minutes: 2, seconds: 5)), '2m 5s');
      expect(duration(const Duration(hours: 4)), '4h');
      expect(duration(const Duration(days: 1, hours: 3, minutes: 9)), '1d 3h');
      expect(duration(const Duration(seconds: -4)), '0s');
    });
  });

  group('estimates', () {
    const filling = Stock(key: 'minerals', amount: 100, cap: 200, rate: 60, produced: 60, consumed: 0);
    test('accrue linearly and stop at storage', () {
      expect(filling.at(const Duration(minutes: 30)), 130);
      expect(filling.at(const Duration(hours: 10)), 200);
    });
    test('never fall below zero', () {
      const s = Stock(key: 'biomass', amount: 10, cap: 200, rate: -60, produced: 0, consumed: 60);
      expect(s.at(const Duration(hours: 1)), 0);
    });
    test('keep a stock that is already above its limit', () {
      const s = Stock(key: 'minerals', amount: 300, cap: 200, rate: 60, produced: 60, consumed: 0);
      expect(s.at(const Duration(hours: 1)), 300);
    });
    test('ignore a device clock that runs backwards', () => expect(filling.at(const Duration(minutes: -5)), 100));
  });

  group('snapshot', () {
    test('follows the server clock when the device clock is wrong', () {
      final server = DateTime.now().toUtc().add(const Duration(hours: 3));
      final s = Snapshot.fromJson(snapshotJson(at: server), receivedAt: DateTime.now().toUtc());
      expect(s.now.difference(server).inSeconds.abs(), lessThan(2));
      expect(s.held('minerals'), closeTo(1000, 1));
    });
    test('says when a cost will be affordable, or that it will not be', () {
      final s = Snapshot.fromJson(snapshotJson(), receivedAt: DateTime.now().toUtc());
      expect(s.timeToAfford({'minerals': 1600})!.inMinutes, closeTo(60, 1));
      expect(s.timeToAfford({'biomass': 9000}), isNull, reason: 'falling');
      expect(s.timeToAfford({'minerals': 9000}), isNull, reason: 'more than storage holds');
    });
    test('explains every constraint in words', () {
      final s = Snapshot.fromJson(snapshotJson(), receivedAt: DateTime.now().toUtc());
      for (final k in ['power', 'workforce', 'arrears', 'biomass', 'minerals', 'research_storage']) {
        final e = explain(Constraint(k, 'farm', const {'ratio': 0.5, 'short': 6}), s);
        expect(e.title, isNotEmpty);
        expect(e.body, isNotEmpty);
      }
      expect(explain(const Constraint('storage', 'storage', {'resources': ['minerals', 'biomass', 'alloys']}), s).title, 'Minerals, biomass and alloys storage is full');
    });
  });

  test('a seed draws the same planet everywhere', () {
    final a = SeededRandom(8812345678901234), b = SeededRandom(8812345678901234);
    final xs = [for (var i = 0; i < 100; i++) a.next()];
    expect(xs, [for (var i = 0; i < 100; i++) b.next()]);
    expect(xs.every((x) => x >= 0 && x < 1), isTrue);
    expect(xs.toSet().length, greaterThan(95));
  });

  group('navigation follows the session stage', () {
    String? go(Stage s, String at) => redirectFor(AsyncData(Session(s)), at);
    test('signed out', () {
      expect(go(Stage.signedOut, '/home'), '/welcome');
      expect(go(Stage.signedOut, '/welcome/register'), isNull);
      expect(go(Stage.signedOut, '/guidelines'), isNull);
    });
    test('onboarding cannot be skipped', () {
      expect(go(Stage.identity, '/home'), '/onboarding/identity');
      expect(go(Stage.planet, '/signal'), '/onboarding/planet');
      expect(go(Stage.civilization, '/onboarding/planet'), '/onboarding/civilization');
    });
    test('founders go on to build, returning players go home', () {
      expect(go(Stage.active, '/onboarding/civilization'), '/begin');
      expect(go(Stage.active, '/start'), '/home');
      expect(go(Stage.active, '/signal'), isNull);
    });
    test('waits while the session loads', () => expect(redirectFor(const AsyncLoading(), '/home'), '/start'));
  });

  test('unknown failures never expose internals', () {
    expect(AppError.from(StateError('secret')).message, AppError.unknown.message);
  });
}
