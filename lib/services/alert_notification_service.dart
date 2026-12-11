import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class AlertNotificationService {
  AlertNotificationService._();

  static final instance = AlertNotificationService._();

  static const _channel = AndroidNotificationChannel(
    'alerts',
    'Alertes',
    description: 'Notifications des alertes de la pisciculture',
    importance: Importance.max,
  );

  final _localNotifications = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> initialize() async {
    if (!_isMobile || _initialized) return;

    await _localNotifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/launcher_icon'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_channel);
    _initialized = true;
  }

  Future<void> requestPermission() async {
    if (!_isMobile) return;

    try {
      final android = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        final granted = await android.requestNotificationsPermission();
        if (granted == false) {
          debugPrint('Notifications désactivées pour cet appareil.');
        }
        return;
      }

      final ios = _localNotifications
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      final granted = await ios?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      if (granted == false) {
        debugPrint('Notifications désactivées pour cet appareil.');
      }
    } on PlatformException catch (error) {
      debugPrint('Erreur lors de la demande de permission: $error');
    }
  }

  Future<void> showAlert({
    required String id,
    required String level,
    required String message,
  }) async {
    if (!_isMobile || !_initialized) return;

    try {
      await _localNotifications.show(
        id: id.hashCode & 0x7fffffff,
        title: 'Nouvelle alerte $level',
        body: message,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'alerts',
            'Alertes',
            channelDescription: 'Notifications des alertes de la pisciculture',
            importance: Importance.max,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        payload: id,
      );
    } on PlatformException catch (error) {
      debugPrint('Erreur affichage de la notification: $error');
    }
  }
}
