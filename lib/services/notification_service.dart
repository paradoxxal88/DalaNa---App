import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  NotificationService({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static final NotificationService instance = NotificationService();

  static const String defaultChannelId = 'dalana_reminders';
  static const String alarmChannelId = 'dalana_reminders_alarm';

  final FlutterLocalNotificationsPlugin _plugin;

  bool _initialized = false;
  Future<void>? _initializing;

  @visibleForTesting
  FlutterLocalNotificationsPlugin get plugin => _plugin;

  Future<void> init() {
    return _initializing ??= _init();
  }

  Future<void> _init() async {
    if (_initialized) return;

    tz_data.initializeTimeZones();
    try {
      final localName = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(localName.identifier));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('UTC'));
    }

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: android);
    await _plugin.initialize(settings: settings);

    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        defaultChannelId,
        'DalaNa Reminders',
        description: 'Checklist reminders',
        importance: Importance.high,
      ),
    );
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        alarmChannelId,
        'DalaNa Strong Reminders',
        description: 'Stronger checklist reminders',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      ),
    );

    _initialized = true;
  }

  Future<bool> requestPermissions() async {
    await init();
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    final notifGranted = await androidPlugin?.requestNotificationsPermission();
    // Exact alarms are optional; schedule may fall back to inexact.
    await androidPlugin?.requestExactAlarmsPermission();
    return notifGranted ?? true;
  }

  Future<bool> canScheduleExact() async {
    await init();
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    return await androidPlugin?.canScheduleExactNotifications() ?? false;
  }

  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledLocal,
    required bool alarmStyle,
  }) async {
    await init();
    final now = DateTime.now();
    if (!scheduledLocal.isAfter(now)) return;

    final tzTime = tz.TZDateTime.from(scheduledLocal, tz.local);
    final androidDetails = AndroidNotificationDetails(
      alarmStyle ? alarmChannelId : defaultChannelId,
      alarmStyle ? 'DalaNa Strong Reminders' : 'DalaNa Reminders',
      channelDescription:
          alarmStyle ? 'Stronger checklist reminders' : 'Checklist reminders',
      importance: alarmStyle ? Importance.max : Importance.high,
      priority: alarmStyle ? Priority.max : Priority.high,
      category: AndroidNotificationCategory.reminder,
      playSound: true,
      enableVibration: true,
    );
    final details = NotificationDetails(android: androidDetails);

    AndroidScheduleMode mode = AndroidScheduleMode.inexactAllowWhileIdle;
    if (await canScheduleExact()) {
      mode = AndroidScheduleMode.exactAllowWhileIdle;
    }

    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: tzTime,
        notificationDetails: details,
        androidScheduleMode: mode,
      );
    } catch (_) {
      // Fallback if exact scheduling fails due to permission/device restrictions.
      try {
        await _plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: tzTime,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      } catch (e) {
        debugPrint('Failed to schedule notification $id: $e');
      }
    }
  }

  Future<void> cancel(int id) async {
    await init();
    await _plugin.cancel(id: id);
  }

  Future<void> cancelIds(Iterable<int> ids) async {
    await init();
    for (final id in ids) {
      await _plugin.cancel(id: id);
    }
  }

  Future<void> cancelAll() async {
    await init();
    await _plugin.cancelAll();
  }

  @visibleForTesting
  Future<void> resetForTesting() async {
    _initialized = false;
    _initializing = null;
  }
}
