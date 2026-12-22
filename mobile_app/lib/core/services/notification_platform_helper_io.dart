import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class NotificationPlatformHelper {
  static const String _notificationChannelId = 'panchayat_post_notifications';

  static const AndroidNotificationChannel _notificationChannel =
      AndroidNotificationChannel(
        _notificationChannelId,
        'Panchayat Post notifications',
        description: 'Updates and announcements from Panchayat Post',
        importance: Importance.max,
      );

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  Future<void> initialize({
    required void Function(String payload) onSelectPayload,
  }) async {
    await _localNotifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (details) {
        final rawPayload = details.payload;
        if (rawPayload != null && rawPayload.isNotEmpty) {
          onSelectPayload(rawPayload);
        }
      },
    );

    final androidNotifications = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidNotifications?.createNotificationChannel(_notificationChannel);
  }

  Future<void> requestPermission() async {
    final androidNotifications = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidNotifications?.requestNotificationsPermission();
  }

  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String imageUrl = '',
    String? payload,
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

    await _localNotifications.show(
      id: id,
      title: title,
      body: body,
      payload: payload,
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
}
