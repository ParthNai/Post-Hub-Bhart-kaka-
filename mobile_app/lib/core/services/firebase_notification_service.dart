import 'dart:async';
import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/notification_platform_helper.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';
import 'package:panchayat_post/features/festivals/data/services/festival_service.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';
import 'package:panchayat_post/features/festivals/presentation/screens/greetings_screen.dart';

const String _notificationTopic = 'panchayat_post_all';
const String _testNotificationTopic = 'panchayat_post_test';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage _) async {
  await Firebase.initializeApp();
}

class FirebaseNotificationService {
  FirebaseNotificationService._();

  static final instance = FirebaseNotificationService._();

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;
  final NotificationPlatformHelper _localNotifications =
      NotificationPlatformHelper();
  bool _initialized = false;
  bool _firebaseReady = false;
  bool _isSyncingToken = false;
  String? _lastSyncedToken;
  String? _lastSyncedJwt;
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;
  Map<String, dynamic>? _pendingNotificationData;

  bool get isInitialized => _initialized;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> initialize() async {
    if (!isSupported || _initialized) return;

    await _localNotifications.initialize(
      onSelectPayload: (rawPayload) {
        try {
          final decoded = jsonDecode(rawPayload);
          if (decoded is Map<String, dynamic>) {
            unawaited(handleNotificationNavigation(decoded));
          }
        } catch (_) {}
      },
    );

    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      FirebaseMessaging.onMessage.listen(_showForegroundNotification);
      _openedAppSub ??= FirebaseMessaging.onMessageOpenedApp.listen((message) {
        final payload = <String, dynamic>{
          ...message.data,
          if (message.notification?.title != null)
            'title': message.notification!.title,
        };
        unawaited(handleNotificationNavigation(payload));
      });
      final initialMessage = await _messaging.getInitialMessage();
      if (initialMessage != null) {
        _pendingNotificationData = <String, dynamic>{
          ...initialMessage.data,
          if (initialMessage.notification?.title != null)
            'title': initialMessage.notification!.title,
        };
      }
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

    await _localNotifications.requestPermission();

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

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;

    final imageUrl =
        notification.android?.imageUrl ??
        message.data['imageUrl']?.toString() ??
        '';
    final base = AppConfigService.instance.serverBaseUrl
        .replaceAll(RegExp(r'/+$'), '');
    final resolvedImage =
        imageUrl.isNotEmpty ? _resolveImageUrl(imageUrl, base) : '';
    final payload = jsonEncode(<String, dynamic>{
      ...message.data,
      if (notification.title != null) 'title': notification.title,
      if (resolvedImage.isNotEmpty) 'imageUrl': resolvedImage,
    });
    await _localNotifications.showNotification(
      id:
          message.messageId?.hashCode ??
          (DateTime.now().millisecondsSinceEpoch & 0x7fffffff),
      title: notification.title ?? 'Panchayat Post',
      body: notification.body ?? '',
      imageUrl: resolvedImage,
      payload: payload,
    );
  }

  /// Flushes any pending notification tap once Home/login is ready.
  Future<void> consumePendingNotificationTap() async {
    final pending = _pendingNotificationData;
    if (pending == null) return;
    _pendingNotificationData = null;
    await handleNotificationTap(pending);
  }

  Future<void> handleNotificationNavigation(Map<String, dynamic> data) =>
      handleNotificationTap(data);

  /// Unified router for notification taps from terminated, background,
  /// foreground local, and in-app notification list sources.
  Future<void> handleNotificationTap(Map<String, dynamic> data) async {
    final nav = AppRoutes.navigatorKey.currentState;
    final sessionState = await SessionService().checkSession();
    if (nav == null || sessionState != SessionState.authenticated) {
      _pendingNotificationData = Map<String, dynamic>.from(data);
      return;
    }

    final type = (data['type'] ?? '').toString().trim().toLowerCase();
    final refId = (data['refId'] ?? data['imageId'] ?? '').toString().trim();
    final title = (data['title'] ?? 'Panchayat Post').toString().trim();
    final base = AppConfigService.instance.serverBaseUrl
        .replaceAll(RegExp(r'/+$'), '');
    final rawImage = (data['imageUrl'] ?? '').toString().trim();
    final resolvedImage =
        rawImage.isNotEmpty ? _resolveImageUrl(rawImage, base) : '';

    try {
      final jwt = (await SessionService().getAuthToken())?.trim();
      final headers = <String, String>{
        'Accept': 'application/json',
        if (jwt != null && jwt.isNotEmpty && !jwt.startsWith('session_'))
          'Authorization': 'Bearer $jwt',
      };

      if (type.isNotEmpty || refId.isNotEmpty) {
        final resolveUri = Uri.parse('$base/api/notification/resolve').replace(
          queryParameters: {
            if (type.isNotEmpty) 'type': type,
            if (refId.isNotEmpty) 'refId': refId,
          },
        );
        final res = await http
            .get(resolveUri, headers: headers)
            .timeout(const Duration(seconds: 7));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map && decoded['data'] is Map) {
            final resolvedData = Map<String, dynamic>.from(decoded['data'] as Map);
            final handled = await _routeFromResolvedData(
              nav: nav,
              resolvedData: resolvedData,
              fallbackTitle: title,
              fallbackImageUrl: resolvedImage,
              base: base,
            );
            if (handled) return;
          }
        }
      }

      if (type == 'greeting' || type == 'greetings') {
        await nav.push(
          MaterialPageRoute<void>(builder: (_) => const GreetingsScreen()),
        );
        return;
      }

      if (type == 'festival' && refId.isNotEmpty) {
        final festivals = await FestivalService().fetchAdminFestivals();
        final matched = festivals.where((f) => f.id == refId).toList();
        if (matched.isNotEmpty) {
          await nav.pushNamed(AppRoutes.festivalDetail, arguments: matched.first);
          return;
        }
      }

      if (resolvedImage.isNotEmpty) {
        final item = FestivalItem(
          id: refId.isNotEmpty ? refId : 'notif_${resolvedImage.hashCode}',
          name: title,
          nameGu: title,
          nameHi: title,
          dateDisplay: '',
          category: type.isNotEmpty ? type : 'post',
          categoryName: title,
          imageAsset: resolvedImage,
          isEditable: true,
          templateCount: 1,
          posterTemplates: [
            FestivalPosterTemplate(
              id: refId.isNotEmpty ? refId : 'notif_0',
              title: title,
              imageAsset: resolvedImage,
            ),
          ],
        );
        await nav.pushNamed(
          AppRoutes.festivalDetail,
          arguments: {
            'festival': item,
            'autoOpenFirstTemplate': type == 'post',
          },
        );
      }
    } catch (e) {
      debugPrint('[FCM] Notification navigation failed: $e');
    }
  }

  Future<bool> _routeFromResolvedData({
    required NavigatorState nav,
    required Map<String, dynamic> resolvedData,
    required String fallbackTitle,
    required String fallbackImageUrl,
    required String base,
  }) async {
    final targetType =
        (resolvedData['targetType'] ?? '').toString().trim().toLowerCase();
    final refId = (resolvedData['refId'] ?? '').toString().trim();

    final personalRaw = resolvedData['personalFrames'] as List<dynamic>? ?? const [];
    final allFramesRaw = resolvedData['frames'] as List<dynamic>? ?? const [];
    if (personalRaw.isNotEmpty) {
      PosterFrames.mergeRemoteFrames(personalRaw, forcePersonal: true);
    }
    if (allFramesRaw.isNotEmpty) {
      PosterFrames.mergeRemoteFrames(allFramesRaw);
    }

    if (targetType == 'post' ||
        targetType == 'subcategory' ||
        targetType == 'festival' ||
        targetType == 'greeting' ||
        targetType == 'customcategory') {
      final rawTemplates =
          resolvedData['templates'] as List<dynamic>? ?? const [];
      final selectedImageId = resolvedData['selectedImageId']?.toString().trim();
      final selectedObj = resolvedData['selectedImage'] is Map
          ? Map<String, dynamic>.from(resolvedData['selectedImage'] as Map)
          : null;

      final templates = <FestivalPosterTemplate>[];
      for (var i = 0; i < rawTemplates.length; i++) {
        final rawT = rawTemplates[i];
        if (rawT is! Map) continue;
        final t = Map<String, dynamic>.from(rawT);
        final tid = (t['_id'] ?? t['id'] ?? '${targetType}_$i').toString();
        final tPath = (t['path'] ?? t['url'] ?? '').toString().trim();
        final tUrl = tPath.isNotEmpty ? _resolveImageUrl(tPath, base) : '';
        if (tUrl.isEmpty) continue;
        final tTitle = (t['festivalName'] ?? t['title'] ?? fallbackTitle)
            .toString()
            .trim();
        templates.add(
          FestivalPosterTemplate(
            id: tid,
            title: tTitle.isNotEmpty ? tTitle : fallbackTitle,
            imageAsset: tUrl,
            recommendedFrameId: t['recommendedFrameId']?.toString(),
          ),
        );
      }

      if (selectedImageId != null && selectedImageId.isNotEmpty) {
        final matchIdx = templates.indexWhere((t) => t.id == selectedImageId);
        if (matchIdx > 0) {
          final picked = templates.removeAt(matchIdx);
          templates.insert(0, picked);
        }
      }

      if (templates.isEmpty && selectedObj != null) {
        final sUrl = _resolveImageUrl(
          (selectedObj['url'] ?? selectedObj['path'] ?? '').toString(),
          base,
        );
        if (sUrl.isNotEmpty) {
          templates.add(
            FestivalPosterTemplate(
              id: (selectedObj['id'] ?? refId).toString(),
              title: fallbackTitle,
              imageAsset: sUrl,
            ),
          );
        }
      }

      if (templates.isEmpty && fallbackImageUrl.isNotEmpty) {
        templates.add(
          FestivalPosterTemplate(
            id: refId.isNotEmpty ? refId : 'notif_0',
            title: fallbackTitle,
            imageAsset: fallbackImageUrl,
          ),
        );
      }

      if (templates.isEmpty) return false;

      final item = FestivalItem(
        id: refId.isNotEmpty ? refId : 'notif_${templates.first.id}',
        name: templates.first.title,
        nameGu: templates.first.title,
        nameHi: templates.first.title,
        dateDisplay: '',
        category: targetType,
        categoryName: templates.first.title,
        imageAsset: templates.first.imageAsset,
        isEditable: true,
        templateCount: templates.length,
        recommendedFrameId: templates.first.recommendedFrameId,
        posterTemplates: templates,
      );

      await nav.pushNamed(
        AppRoutes.festivalDetail,
        arguments: {
          'festival': item,
          'autoOpenFirstTemplate': targetType == 'post',
        },
      );
      return true;
    }

    if (targetType == 'category') {
      final cat = resolvedData['category'] is Map
          ? Map<String, dynamic>.from(resolvedData['category'] as Map)
          : null;
      final subCats = cat?['subCategories'] as List<dynamic>? ??
          cat?['subcategories'] as List<dynamic>? ??
          const [];
      final ctx = nav.context;
      await showModalBottomSheet<void>(
        context: ctx,
        isScrollControlled: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        builder: (sheetCtx) => DraggableScrollableSheet(
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          expand: false,
          builder: (_, controller) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        (cat?['categoryName'] ?? fallbackTitle).toString(),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(sheetCtx).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: subCats.isEmpty
                    ? const Center(child: Text('No subcategories available.'))
                    : ListView.separated(
                        controller: controller,
                        itemCount: subCats.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, idx) {
                          final sc = subCats[idx] is Map
                              ? Map<String, dynamic>.from(subCats[idx] as Map)
                              : const <String, dynamic>{};
                          final scId = (sc['_id'] ?? sc['id'] ?? '').toString();
                          final scName = (sc['subcategoryName'] ?? sc['name'] ?? 'Section')
                              .toString();
                          return ListTile(
                            title: Text(
                              scName,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () {
                              Navigator.of(sheetCtx).pop();
                              unawaited(
                                handleNotificationTap({
                                  'type': 'subcategory',
                                  'refId': scId,
                                  'title': scName,
                                }),
                              );
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      );
      return true;
    }

    if (targetType == 'greetings') {
      await nav.push(
        MaterialPageRoute<void>(builder: (_) => const GreetingsScreen()),
      );
      return true;
    }

    if (targetType == 'categories' ||
        targetType == 'festivals' ||
        targetType == 'customcategories' ||
        targetType == 'posts') {
      nav.popUntil((route) => route.isFirst);
      return true;
    }

    return false;
  }

  /// Displays the in-app notification inbox from `GET /api/notification/list`.
  Future<void> showNotificationInbox(BuildContext context) async {
    final base = AppConfigService.instance.serverBaseUrl
        .replaceAll(RegExp(r'/+$'), '');
    final jwt = (await SessionService().getAuthToken())?.trim();
    final headers = <String, String>{
      'Accept': 'application/json',
      if (jwt != null && jwt.isNotEmpty && !jwt.startsWith('session_'))
        'Authorization': 'Bearer $jwt',
    };

    List<Map<String, dynamic>> items = const [];
    try {
      final res = await http
          .get(Uri.parse('$base/api/notification/list?limit=30'), headers: headers)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final rawList = decoded is Map && decoded['data'] is List
            ? decoded['data'] as List
            : const [];
        items = rawList
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
      }
    } catch (e) {
      debugPrint('[FCM] Notification list fetch failed: $e');
    }

    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) => DraggableScrollableSheet(
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        minChildSize: 0.4,
        expand: false,
        builder: (_, controller) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
              child: Row(
                children: [
                  const Icon(Icons.notifications_active_rounded,
                      color: Color(0xFF6D28D9)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Notifications',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(sheetCtx).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: items.isEmpty
                  ? const Center(child: Text('No notifications yet.'))
                  : ListView.separated(
                      controller: controller,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final item = items[idx];
                        final imgUrl = _resolveImageUrl(
                          (item['imageUrl'] ?? '').toString(),
                          base,
                        );
                        return ListTile(
                          leading: imgUrl.isNotEmpty
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.network(
                                    imgUrl,
                                    width: 44,
                                    height: 44,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => const Icon(
                                      Icons.notifications_none_rounded,
                                    ),
                                  ),
                                )
                              : const CircleAvatar(
                                  backgroundColor: Color(0xFFF3E8FF),
                                  child: Icon(
                                    Icons.notifications_none_rounded,
                                    color: Color(0xFF6D28D9),
                                  ),
                                ),
                          title: Text(
                            (item['title'] ?? 'Panchayat Post').toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            (item['body'] ?? '').toString(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            final meta = item['meta'] is Map
                                ? Map<String, dynamic>.from(item['meta'] as Map)
                                : const <String, dynamic>{};
                            unawaited(
                              handleNotificationTap({
                                ...meta,
                                'type': item['type'],
                                'refId': item['refId'],
                                'imageUrl': item['imageUrl'],
                                'title': item['title'],
                              }),
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
