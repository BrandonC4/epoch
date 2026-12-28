import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/alerts.dart';
import '../../core/api.dart';
import '../auth/session.dart';
import '../settings/settings_controller.dart';
import 'models.dart';
import 'wording.dart';

class OfflineController extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool value) {
    if (state != value) state = value;
  }
}

/// True while the last refresh failed and figures on screen are estimates.
final offlineProvider = NotifierProvider<OfflineController, bool>(OfflineController.new);

/// Owns the snapshot behind Home, infrastructure and research.
class HomeController extends AsyncNotifier<Snapshot> {
  Timer? _refresh;
  bool _foreground = true;

  @override
  Future<Snapshot> build() async {
    // A different account must never see the previous one's snapshot.
    ref.watch(sessionProvider.select((s) => s.value?.profile?.id));
    final lifecycle = AppLifecycleListener(
      onResume: () {
        _foreground = true;
        refresh();
      },
      onHide: () {
        _foreground = false;
        _refresh?.cancel();
      },
    );
    ref.onDispose(() {
      lifecycle.dispose();
      _refresh?.cancel();
    });
    return _accept(await ref.watch(apiProvider).call<Json>('get_home'));
  }

  Snapshot _accept(Json j) {
    final s = Snapshot.fromJson(j, receivedAt: DateTime.now().toUtc());
    ref.read(offlineProvider.notifier).set(false);
    _schedule(s);
    _syncAlerts(s);
    return s;
  }

  void _schedule(Snapshot s) {
    _refresh?.cancel();
    if (!_foreground) return;
    // Refetch when the server says rates will change; otherwise, a slow heartbeat.
    var wait = const Duration(minutes: 5);
    final next = s.nextChangeAt;
    if (next != null) {
      final until = next.difference(s.now) + const Duration(milliseconds: 250);
      if (until < wait) wait = until < const Duration(seconds: 1) ? const Duration(seconds: 1) : until;
    }
    _refresh = Timer(wait, refresh);
  }

  String? _alertKey;
  void _syncAlerts(Snapshot s) {
    final prefs = ref.read(settingsProvider).value;
    final research = s.activeResearch;
    final items = [
      if (prefs?.construction ?? true)
        for (final o in s.orders) (at: o.completesAt, title: '${facilityName(o.facility)} level ${o.level} is complete', body: '${s.card.name} is ready for its next project.'),
      if ((prefs?.research ?? true) && research != null)
        (at: research.completesAt!, title: '${research.name} is complete', body: 'Your laboratories are free.'),
    ];
    final key = items.map((i) => '${i.at}${i.title}').join();
    if (key == _alertKey) return;
    _alertKey = key;
    unawaited(ref.read(alertsProvider).sync(items));
  }

  Future<void> refresh() async {
    try {
      final next = _accept(await ref.read(apiProvider).call<Json>('get_home'));
      if (ref.mounted) state = AsyncData(next);
    } catch (e, st) {
      if (!ref.mounted) return;
      if (state.hasValue) {
        // Keep the last snapshot on screen; Home labels it as an estimate while disconnected.
        ref.read(offlineProvider.notifier).set(true);
      } else {
        state = AsyncError(AppError.from(e), st);
      }
      _refresh?.cancel();
      if (_foreground) _refresh = Timer(const Duration(seconds: 20), refresh);
    }
  }

  Future<void> _command(String function, [Json params = const {}]) async {
    final next = _accept(await ref.read(apiProvider).command<Json>(function, params));
    if (ref.mounted) state = AsyncData(next);
  }

  Future<void> build_(String facility) => _command('start_construction', {'p_facility': facility});
  Future<void> research(String technology) => _command('start_research', {'p_technology': technology});
  Future<void> advanceEra() => _command('advance_era');
  Future<void> contribute(int amount) => _command('contribute_to_treasury', {'p_amount': amount});

  Future<void> setDirective(String directive) async {
    final next = _accept(await ref.read(apiProvider).call<Json>('set_directive', {'p_directive': directive}));
    if (ref.mounted) state = AsyncData(next);
  }

  Future<void> setOnline(String facility, bool online) async {
    final next = _accept(await ref.read(apiProvider).call<Json>('set_facility_online', {'p_facility': facility, 'p_online': online}));
    if (ref.mounted) state = AsyncData(next);
  }

  Future<void> dismissAway() async {
    await ref.read(apiProvider).call<void>('dismiss_away');
    await refresh();
  }
}

final homeProvider = AsyncNotifierProvider<HomeController, Snapshot>(HomeController.new);
