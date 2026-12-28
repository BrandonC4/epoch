import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../auth/session.dart';

class PlayerSettings {
  PlayerSettings.fromJson(Json j)
      : showWealth = j['show_wealth'] as bool,
        construction = j['notify_construction'] as bool,
        research = j['notify_research'] as bool,
        civilization = j['notify_civilization'] as bool,
        social = j['notify_social'] as bool;
  final bool showWealth, construction, research, civilization, social;
}

class SettingsController extends AsyncNotifier<PlayerSettings?> {
  @override
  Future<PlayerSettings?> build() async {
    final id = ref.watch(sessionProvider.select((s) => s.value?.profile?.id));
    if (id == null) return null;
    final j = await ref.watch(apiProvider).call<Json?>('get_settings');
    return j == null ? null : PlayerSettings.fromJson(j);
  }

  Future<void> set(String key, bool value) async {
    final j = await ref.read(apiProvider).call<Json>('update_settings', {'p_settings': {key: value}});
    state = AsyncData(PlayerSettings.fromJson(j));
  }
}

final settingsProvider = AsyncNotifierProvider<SettingsController, PlayerSettings?>(SettingsController.new);
