import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:path_provider/path_provider.dart';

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
  bool _firebaseReady = false;
  bool _isSyncingToken = false;
  String? _lastSyncedToken;
  String? _lastSyncedJwt;
  StreamSubscription<String>? _tokenRefreshSub;

  bool get isInitialized => _initialized;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> initialize() async {
    if (!isSupported || _initialized) return;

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

    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      FirebaseMessaging.onMessage.listen(_showForegroundNotification);
      _tokenRefreshSub ??= _messaging.onRegistered.listen((newToken) {
        unawaited(
          syncDeviceTokenWithBackend(tokenOverride: newToken, force: true),
        );
      });
      _firebaseReady = true;
    } catch (e) {
      debugPrint('Firebase optional init skipped: $e');
      _firebaseReady = false;
    }
    _initialized = true;
  }

  Future<bool> requestPermissionAndSubscribe() async {
    if (!isSupported) return false;
    if (!_initialized) {
      throw StateError('Notifications must be initialized first.');
    }

    final androidNotifications = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidNotifications?.requestNotificationsPermission();

    if (!_firebaseReady) return false;

    try {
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
      unawaited(syncDeviceTokenWithBackend());
      return true;
    } catch (e) {
      debugPrint('FCM topic subscribe skipped: $e');
      return false;
    }
  }

  /// Registers the current FCM device token against the authenticated user
  /// (`POST <API base>/notification/register`) using the login JWT.
  /// Idempotent and safe against permission/network failures.
  Future<bool> syncDeviceTokenWithBackend({
    String? authToken,
    String? tokenOverride,
    bool force = false,
  }) async {
    if (!isSupported) {
      debugPrint('[FCM] sync skipped: unsupported platform');
      return false;
    }
    if (!_initialized) {
      try {
        await initialize();
      } catch (_) {
        return false;
      }
    }
    if (!_firebaseReady || _isSyncingToken) {
      debugPrint('[FCM] sync skipped: firebaseReady=$_firebaseReady syncing=$_isSyncingToken');
      return false;
    }

    _isSyncingToken = true;
    try {
      final session = SessionService();
      final jwt = (authToken ?? await session.getAuthToken())?.trim();
      if (jwt == null || jwt.isEmpty || jwt.startsWith('session_')) {
        debugPrint('[FCM] sync skipped: no real JWT in session');
        return false;
      }

      String? fcmToken = tokenOverride?.trim();
      if (fcmToken == null || fcmToken.isEmpty) {
        try {
          // ignore: deprecated_member_use
          fcmToken = (await _messaging
                  // ignore: deprecated_member_use
                  .getToken()
                  .timeout(const Duration(seconds: 6)))
              ?.trim();
        } catch (e) {
          debugPrint('[FCM] getToken skipped: $e');
          return false;
        }
      }
      if (fcmToken == null || fcmToken.isEmpty) {
        debugPrint('[FCM] sync skipped: empty FCM token');
        return false;
      }

      if (!force && _lastSyncedToken == fcmToken && _lastSyncedJwt == jwt) {
        return true;
      }

      final base = AppConfigService.instance.serverBaseUrl
          .replaceAll(RegExp(r'/+$'), '');
      debugPrint('[FCM] Registering token at $base/api/notification/register');
      final res = await http
          .post(
            Uri.parse('$base/api/notification/register'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer $jwt',
            },
            body: jsonEncode({'token': fcmToken}),
          )
          .timeout(const Duration(seconds: 8));

      if (res.statusCode >= 200 && res.statusCode < 300) {
        bool linkedToUser = false;
        try {
          final decoded = jsonDecode(res.body);
          if (decoded is Map<String, dynamic>) {
            final data = decoded['data'];
            if (data is Map<String, dynamic>) {
              linkedToUser = data['linkedToUser'] == true;
            }
          }
        } catch (_) {}

        if (linkedToUser) {
          _lastSyncedToken = fcmToken;
          _lastSyncedJwt = jwt;
          debugPrint('[FCM] Token registered & linkedToUser=true');
          return true;
        }
        debugPrint(
          '[FCM] Token register succeeded but data.linkedToUser is not true: ${res.body}',
        );
        return false;
      }
      debugPrint(
        '[FCM] Token register failed (${res.statusCode}): ${res.body}',
      );
      return false;
    } catch (e) {
      debugPrint('FCM token register error: $e');
      return false;
    } finally {
      _isSyncingToken = false;
    }
  }

  /// Disassociates the current device token from the previous account on logout.
  Future<void> unregisterDeviceToken({String? authToken}) async {
    _lastSyncedToken = null;
    _lastSyncedJwt = null;
    if (!isSupported || !_initialized || !_firebaseReady) return;

    try {
      // ignore: deprecated_member_use
      final fcmToken = (await _messaging
              // ignore: deprecated_member_use
              .getToken()
              .timeout(const Duration(seconds: 4)))
          ?.trim();
      if (fcmToken == null || fcmToken.isEmpty) return;

      final jwt = (authToken ?? await SessionService().getAuthToken())?.trim();
      final base = AppConfigService.instance.serverBaseUrl
          .replaceAll(RegExp(r'/+$'), '');
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (jwt != null && jwt.isNotEmpty && !jwt.startsWith('session_'))
          'Authorization': 'Bearer $jwt',
      };

      await http
          .post(
            Uri.parse('$base/api/notification/unregister'),
            headers: headers,
            body: jsonEncode({'token': fcmToken}),
          )
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('FCM token unregister skipped: $e');
    }
  }

  static String _resolveImageUrl(String rawUrl, String base) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    final replaced = trimmed.replaceFirst(
      RegExp(r'^https?://egrampost\.com/', caseSensitive: false),
      '$base/',
    );
    if (replaced.startsWith('http://') || replaced.startsWith('https://')) {
      return replaced;
    }
    final cleanPath = replaced.startsWith('/') ? replaced : '/$replaced';
    return '$base$cleanPath';
  }

  static Future<void> _showRichNotification({
    required FlutterLocalNotificationsPlugin plugin,
    required int id,
    required String title,
    required String body,
    String imageUrl = '',
  }) async {
    BigPictureStyleInformation? bigPictureStyle;
    if (imageUrl.isNotEmpty) {
      try {
        final res = await http
            .get(Uri.parse(imageUrl))
            .timeout(const Duration(seconds: 5));
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          final dir = await getTemporaryDirectory();
          final file = File('${dir.path}/notif_$id.jpg');
          await file.writeAsBytes(res.bodyBytes);
          bigPictureStyle = BigPictureStyleInformation(
            FilePathAndroidBitmap(file.path),
            contentTitle: title,
            summaryText: body,
          );
        }
      } catch (e) {
        debugPrint('Notification image download skipped: $e');
      }
    }

    await plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _notificationChannelId,
          'Panchayat Post notifications',
          channelDescription: 'Updates and announcements from Panchayat Post',
          importance: Importance.max,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
          styleInformation: bigPictureStyle,
        ),
      ),
    );
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;

    final imageUrl =
        notification.android?.imageUrl ??
        message.data['imageUrl']?.toString() ??
        '';
    await _showRichNotification(
      plugin: _localNotifications,
      id:
          message.messageId?.hashCode ??
          (DateTime.now().millisecondsSinceEpoch & 0x7fffffff),
      title: notification.title ?? 'Panchayat Post',
      body: notification.body ?? '',
      imageUrl: imageUrl.isNotEmpty
          ? _resolveImageUrl(imageUrl, 'http://panchayat.kparkit.com')
          : '',
    );
  }
}
