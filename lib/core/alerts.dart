import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Completion alerts scheduled on the device. The finish time is already known when work starts,
/// so these need no push service.
class Alerts {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> _init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      ),
    );
    _ready = true;
  }

  Future<bool> isAllowed() async {
    try {
      await _init();
      final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) return (await ios.checkPermissions())?.isEnabled ?? false;
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      return await android?.areNotificationsEnabled() ?? false;
    } catch (e) {
      debugPrint('Alerts unavailable: $e');
      return false;
    }
  }

  Future<bool> request() async {
    try {
      await _init();
      final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) return await ios.requestPermissions(alert: true, sound: true) ?? false;
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      return await android?.requestNotificationsPermission() ?? false;
    } catch (e) {
      debugPrint('Alerts unavailable: $e');
      return false;
    }
  }

  /// Replaces every scheduled alert with [items]. Work finishing within two minutes is skipped:
  /// the player is probably still here.
  Future<void> sync(List<({DateTime at, String title, String body})> items) async {
    try {
      if (!await isAllowed()) return;
      await _plugin.cancelAll();
      final soonest = DateTime.now().toUtc().add(const Duration(minutes: 2));
      for (final (i, item) in items.indexed) {
        if (item.at.isBefore(soonest)) continue;
        await _plugin.zonedSchedule(
          id: i,
          scheduledDate: tz.TZDateTime.from(item.at, tz.UTC),
          title: item.title,
          body: item.body,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails('completions', 'Completed work', channelDescription: 'Construction and research that has finished'),
            iOS: DarwinNotificationDetails(threadIdentifier: 'completions'),
          ),
        );
      }
    } catch (e) {
      debugPrint('Alerts could not be scheduled: $e');
    }
  }

  Future<void> clear() async {
    try {
      await _init();
      await _plugin.cancelAll();
    } catch (_) {}
  }
}

final alertsProvider = Provider<Alerts>((_) => Alerts());
