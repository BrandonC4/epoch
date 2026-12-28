import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent;

import '../../core/api.dart';
import '../civilization/models.dart';

enum Stage { signedOut, identity, planet, civilization, active }

class Session {
  const Session(this.stage, {this.profile, this.planet, this.suspendedUntil});
  final Stage stage;
  final Person? profile;
  final Planet? planet;
  final DateTime? suspendedUntil;

  static const signedOut = Session(Stage.signedOut);

  static Session fromJson(Json j) {
    final profile = j['profile'] == null ? null : Person.fromJson(j['profile'] as Json);
    final planet = j['planet'] == null ? null : Planet.fromJson(j['planet'] as Json);
    return Session(
      profile == null
          ? Stage.identity
          : planet == null
          ? Stage.planet
          : j['civilization_id'] == null
          ? Stage.civilization
          : Stage.active,
      profile: profile,
      planet: planet,
      suspendedUntil: j['suspended_until'] == null ? null : parseTime(j['suspended_until']),
    );
  }
}

class SessionController extends AsyncNotifier<Session> {
  @override
  Future<Session> build() async {
    final auth = ref.watch(supabaseProvider).auth;
    final sub = auth.onAuthStateChange.listen((s) {
      final user = s.session?.user.id;
      if (s.event == AuthChangeEvent.initialSession || s.event == AuthChangeEvent.tokenRefreshed) return;
      if (user != _user) ref.invalidateSelf();
    }, onError: (_) {});
    ref.onDispose(sub.cancel);
    _user = auth.currentUser?.id;
    if (auth.currentSession == null) return Session.signedOut;
    try {
      return Session.fromJson(await ref.watch(apiProvider).call<Json>('get_session'));
    } on AppError catch (e) {
      if (e.code == 'NOT_AUTHENTICATED') return Session.signedOut;
      rethrow;
    }
  }

  String? _user;

  Future<void> _advance(String function, [Json params = const {}]) async {
    final next = Session.fromJson(await ref.read(apiProvider).call<Json>(function, params));
    state = AsyncData(next);
  }

  Future<void> registerIdentity(String username, String displayName) => _advance('register_identity', {'p_username': username, 'p_display_name': displayName});
  Future<void> surveyPlanet() async => _surveyed = Session.fromJson(await ref.read(apiProvider).call<Json>('survey_planet'));

  /// The planet is revealed on the survey screen before the session moves on.
  Session? _surveyed;
  Planet? get surveyedPlanet => _surveyed?.planet;
  void acceptPlanet() {
    if (_surveyed != null) state = AsyncData(_surveyed!);
  }

  Future<void> foundCivilization(String name, String declaration, int field, int mark, int tone) =>
      _advance('found_civilization', {'p_name': name, 'p_declaration': declaration, 'p_field': field, 'p_mark': mark, 'p_tone': tone});
}

final sessionProvider = AsyncNotifierProvider<SessionController, Session>(SessionController.new);
