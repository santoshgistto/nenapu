import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'backup_health.dart';

/// Notifications on Android.
class PhoneNotifier implements BackupNotifier {
  const PhoneNotifier();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static Future<void>? _ready;

  static const _id = 1;

  Future<void> _start() => _ready ??= _plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('ic_notification'),
    ),
  );

  @override
  Future<void> ask() async {
    await _start();
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
  }

  @override
  Future<void> show(String title, String body) async {
    await _start();
    await _plugin.show(
      id: _id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'backup',
          'Backup',
          channelDescription: 'When photos are not being backed up',
          styleInformation: BigTextStyleInformation(body),
        ),
      ),
    );
  }

  @override
  Future<void> clear() async {
    await _start();
    await _plugin.cancel(id: _id);
  }
}
