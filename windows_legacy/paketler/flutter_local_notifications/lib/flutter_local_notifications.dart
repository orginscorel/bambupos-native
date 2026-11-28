/// Windows Legacy: sistem bildirimi (toast) yok. Uygulama içi baloncuk, ses ve
/// görev çubuğu yanıp sönmesi ana kodda ayrıca çalışır. API ana uygulamanın
/// kullandığı sürümle (named parametreler) birebir aynıdır.
library flutter_local_notifications;

class AndroidInitializationSettings {
  const AndroidInitializationSettings(this.defaultIcon);
  final String defaultIcon;
}

class DarwinInitializationSettings {
  const DarwinInitializationSettings({
    this.requestAlertPermission = true,
    this.requestSoundPermission = true,
    this.requestBadgePermission = true,
  });
  final bool requestAlertPermission;
  final bool requestSoundPermission;
  final bool requestBadgePermission;
}

class WindowsInitializationSettings {
  const WindowsInitializationSettings({required this.appName, required this.appUserModelId, required this.guid, this.iconPath});
  final String appName;
  final String appUserModelId;
  final String guid;
  final String? iconPath;
}

class LinuxInitializationSettings {
  const LinuxInitializationSettings({required this.defaultActionName});
  final String defaultActionName;
}

class InitializationSettings {
  const InitializationSettings({this.android, this.iOS, this.macOS, this.linux, this.windows});
  final AndroidInitializationSettings? android;
  final DarwinInitializationSettings? iOS;
  final DarwinInitializationSettings? macOS;
  final LinuxInitializationSettings? linux;
  final WindowsInitializationSettings? windows;
}

class NotificationResponse {
  const NotificationResponse({this.id, this.actionId, this.input, this.payload});
  final int? id;
  final String? actionId;
  final String? input;
  final String? payload;
}

enum Importance { unspecified, none, min, low, defaultImportance, high, max }

enum Priority { min, low, defaultPriority, high, max }

class AndroidNotificationDetails {
  const AndroidNotificationDetails(
    this.channelId,
    this.channelName, {
    this.channelDescription,
    this.importance = Importance.defaultImportance,
    this.priority = Priority.defaultPriority,
    this.playSound = true,
  });
  final String channelId;
  final String channelName;
  final String? channelDescription;
  final Importance importance;
  final Priority priority;
  final bool playSound;
}

class DarwinNotificationDetails {
  const DarwinNotificationDetails({this.presentAlert, this.presentSound, this.presentBadge});
  final bool? presentAlert;
  final bool? presentSound;
  final bool? presentBadge;
}

class WindowsNotificationDetails {
  const WindowsNotificationDetails();
}

class NotificationDetails {
  const NotificationDetails({this.android, this.iOS, this.macOS, this.windows});
  final AndroidNotificationDetails? android;
  final DarwinNotificationDetails? iOS;
  final DarwinNotificationDetails? macOS;
  final WindowsNotificationDetails? windows;
}

class AndroidFlutterLocalNotificationsPlugin {
  Future<bool?> requestNotificationsPermission() async => false;
}

class FlutterLocalNotificationsPlugin {
  /// Windows 7'de sistem bildirimi yok: başlatma `false` döner, `show` hiçbir şey yapmaz.
  Future<bool?> initialize({
    required InitializationSettings settings,
    void Function(NotificationResponse)? onDidReceiveNotificationResponse,
    void Function(NotificationResponse)? onDidReceiveBackgroundNotificationResponse,
  }) async =>
      false;

  T? resolvePlatformSpecificImplementation<T>() => null;

  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {}

  Future<void> cancel({required int id}) async {}

  Future<void> cancelAll() async {}
}
