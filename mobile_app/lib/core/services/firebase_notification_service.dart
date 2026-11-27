import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

const String _notificationTopic = 'panchayat_post_all';
const String _testNotificationTopic = 'panchayat_post_test';
const String _notificationChannelId = 'panchayat_post_notifications';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage _) async {
  await Firebase.initializeApp();
}

class FirebaseNotificationService {
  FirebaseNotificationService._();

  static final instance = FirebaseNotificationService._();

  static const AndroidNotificationChannel _notificationChannel =
      AndroidNotificationChannel(
        _notificationChannelId,
        'Panchayat Post notifications',
        description: 'Updates and announcements from Panchayat Post',
        importance: Importance.max,
      );

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  bool get isInitialized => _initialized;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> initialize() async {
    if (!isSupported || _initialized) return;

    await Firebase.initializeApp();
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    await _localNotifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );

    final androidNotifications = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidNotifications?.createNotificationChannel(_notificationChannel);
    FirebaseMessaging.onMessage.listen(_showForegroundNotification);
    _initialized = true;
  }

  Future<bool> requestPermissionAndSubscribe() async {
    if (!isSupported) return false;
    if (!_initialized) {
      throw StateError('Firebase notifications must be initialized first.');
    }

    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    final permissionGranted =
        settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
    if (!permissionGranted) return false;

    await _messaging.subscribeToTopic(_notificationTopic);
    if (kDebugMode) {
      await _messaging.subscribeToTopic(_testNotificationTopic);
    }
    return true;
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;

    await _localNotifications.show(
      id:
          message.messageId?.hashCode ??
          (DateTime.now().millisecondsSinceEpoch & 0x7fffffff),
      title: notification.title ?? 'Panchayat Post',
      body: notification.body ?? '',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _notificationChannelId,
          'Panchayat Post notifications',
          channelDescription: 'Updates and announcements from Panchayat Post',
          importance: Importance.max,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
        ),
      ),
    );
  }
}
