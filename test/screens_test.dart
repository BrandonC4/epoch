import 'package:epoch/core/alerts.dart';
import 'package:epoch/core/api.dart';
import 'package:epoch/core/theme/tokens.dart';
import 'package:epoch/core/widgets/widgets.dart';
import 'package:epoch/features/auth/session.dart';
import 'package:epoch/features/civilization/facilities_screen.dart';
import 'package:epoch/features/civilization/home_screen.dart';
import 'package:epoch/features/civilization/models.dart';
import 'package:epoch/features/civilization/research_screen.dart';
import 'package:epoch/features/signal/signal_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fixture.dart';

class FakeApi implements Api {
  FakeApi(this.answers);
  final Map<String, Object? Function(Map<String, dynamic>)> answers;
  final calls = <String>[];

  @override
  Future<T> call<T>(String function, [Map<String, dynamic> params = const {}]) async {
    calls.add(function);
    final a = answers[function];
    if (a == null) throw AppError.offline;
    return a(params) as T;
  }

  @override
  Future<T> command<T>(String function, [Map<String, dynamic> params = const {}, String? key]) => call<T>(function, params);
}

class FakeSession extends SessionController {
  @override
  Future<Session> build() async => const Session(Stage.active, profile: Person(id: 'u1', username: 'ada', displayName: 'Ada', avatarSeed: 5));
}

class SilentAlerts extends Alerts {
  @override
  Future<bool> isAllowed() async => true;
  @override
  Future<void> sync(List<({DateTime at, String title, String body})> items) async {}
}

const _settings = {'show_wealth': false, 'notify_construction': true, 'notify_research': true, 'notify_civilization': true, 'notify_social': true};

Future<FakeApi> pump(WidgetTester t, Widget screen, Map<String, Object? Function(Map<String, dynamic>)> answers, {double scale = 1, Size size = const Size(390, 844)}) async {
  t.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final api = FakeApi({'get_settings': (_) => _settings, ...answers});
  final overrides = <Override>[apiProvider.overrideWithValue(api), sessionProvider.overrideWith(FakeSession.new), alertsProvider.overrideWithValue(SilentAlerts())];
  await t.pumpWidget(ProviderScope(
    retry: (_, _) => null,
    overrides: overrides,
    child: MaterialApp(theme: buildTheme(), builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!), home: screen),
  ));
  await t.pump();
  await t.pump();
  await t.pump();
  return api;
}

Future<void> finish(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('Manrope')..addFont(rootBundle.load('assets/fonts/Manrope-VF.ttf'));
    await loader.load();
  });

  final power = {'kind': 'power', 'ratio': 0.77, 'short': 6, 'facility': 'solar_array'};

  for (final (name, scale, size) in [('a phone', 1.0, const Size(390, 844)), ('a small phone with large text', 1.6, const Size(320, 568)), ('a tablet', 1.0, const Size(1024, 1366))]) {
    testWidgets('core screens fit $name', (t) async {
      for (final screen in const [HomeScreen(), FacilitiesScreen(), ResearchScreen()]) {
        await pump(t, screen, {'get_home': (_) => snapshotJson(constraints: [power], away: {'since': DateTime.now().toUtc().subtract(const Duration(hours: 9)).toIso8601String(), 'changes': {'minerals': 900, 'credits': -20}, 'facilities': [{'facility': 'farm', 'level': 2}], 'technologies': ['metallurgy']})}, scale: scale, size: size);
        expect(t.takeException(), isNull);
        final list = find.byType(Scrollable).first;
        for (var i = 0; i < 6; i++) {
          await t.drag(list, const Offset(0, -400), warnIfMissed: false);
          await t.pump();
          expect(t.takeException(), isNull);
        }
        await finish(t);
      }
    });
  }

  testWidgets('Home explains a constraint and what to do', (t) async {
    await pump(t, const HomeScreen(), {'get_home': (_) => snapshotJson(constraints: [power])});
    expect(find.text('Power is 6 MW short'), findsOneWidget);
    expect(find.textContaining('Expand solar arrays'), findsOneWidget);
    await finish(t);
  });

  testWidgets('a failed first load can be retried', (t) async {
    var online = false;
    await pump(t, const HomeScreen(), {'get_home': (_) => online ? snapshotJson() : throw AppError.offline});
    expect(find.text('No connection'), findsOneWidget);
    online = true;
    await t.tap(find.text('Try again'));
    await t.pump();
    await t.pump();
    await t.pump();
    expect(find.text('Meridian Compact'), findsOneWidget);
    await finish(t);
  });

  testWidgets('building sends one command and shows the server result', (t) async {
    final now = DateTime.now().toUtc();
    final api = await pump(t, const FacilitiesScreen(), {
      'get_home': (_) => snapshotJson(),
      'start_construction': (p) => snapshotJson(orders: [{'facility': p['p_facility'], 'level': 2, 'started_at': now.toIso8601String(), 'completes_at': now.add(const Duration(seconds: 26)).toIso8601String()}]),
    });
    await t.tap(find.text('Mineral extraction'));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
    await t.tap(find.text('Upgrade to level 2').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(api.calls.where((c) => c == 'start_construction').length, 1);
    expect(find.textContaining('Mineral extraction, level 2'), findsOneWidget);
    await finish(t);
  });

  testWidgets('a refusal shows the server explanation', (t) async {
    await pump(t, const FacilitiesScreen(), {
      'get_home': (_) => snapshotJson(),
      'start_construction': (_) => throw const AppError('NO_CAPACITY', 'Your construction crews are occupied.'),
    });
    await t.tap(find.text('Mineral extraction'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Upgrade to level 2').last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Your construction crews are occupied.'), findsWidgets);
    await finish(t);
  });

  testWidgets('an empty universe is honest about being empty', (t) async {
    await pump(t, const SignalScreen(), {'get_feed': (_) => {'items': <Object>[], 'cursor': null}});
    await t.tap(find.text('Discover'));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('No one else yet'), findsOneWidget);
    await finish(t);
  });

  testWidgets('sheets sit at the bottom, and the space above closes them', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Builder(builder: (c) => Center(child: TextButton(onPressed: () => showEpochSheet<void>(c, (_) => const Text('Sheet body')), child: const Text('Open')))),
    ));
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    expect(t.getCenter(find.text('Sheet body')).dy, greaterThan(t.view.physicalSize.height / t.view.devicePixelRatio * 0.7));
    await t.tapAt(const Offset(200, 120));
    await t.pumpAndSettle();
    expect(find.text('Sheet body'), findsNothing);
  });
}
