import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/services/app_init_service.dart';
import 'package:panchayat_post/core/services/firebase_notification_service.dart';
import 'package:panchayat_post/features/editor/data/services/my_designs_archive_service.dart';
import 'package:panchayat_post/core/theme/app_theme.dart';
import 'package:panchayat_post/features/splash/presentation/screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Configure system chrome overlays with a black status bar and light icons
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.black,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  await FirebaseNotificationService.instance.initialize();
  runApp(const PanchayatPostApp());
  unawaited(_pruneExpiredDesigns());
}

Future<void> _pruneExpiredDesigns() async {
  try {
    await MyDesignsArchiveService.instance.loadSavedDesigns();
  } catch (error, stackTrace) {
    debugPrint(
      'Could not prune expired designs at startup: $error\n$stackTrace',
    );
  }
}

class PanchayatPostApp extends StatefulWidget {
  const PanchayatPostApp({super.key, this.initService, this.localeController});

  final AppInitService? initService;
  final LocaleController? localeController;

  @override
  State<PanchayatPostApp> createState() => _PanchayatPostAppState();
}

class _PanchayatPostAppState extends State<PanchayatPostApp> {
  late final LocaleController _localeController;
  final FirebaseNotificationService _notificationService =
      FirebaseNotificationService.instance;

  @override
  void initState() {
    super.initState();
    _localeController = widget.localeController ?? LocaleController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _requestNotificationPermission();
    });
  }

  Future<void> _requestNotificationPermission() async {
    if (!_notificationService.isInitialized ||
        !_notificationService.isSupported) {
      return;
    }
    try {
      final enabled = await _notificationService
          .requestPermissionAndSubscribe();
      if (!enabled) {
        debugPrint('Push notification permission was not granted.');
      }
    } catch (error, stackTrace) {
      debugPrint('Push notification setup failed: $error\n$stackTrace');
    }
  }

  @override
  Widget build(BuildContext context) {
    return LocaleScope(
      controller: _localeController,
      child: MaterialApp(
        navigatorKey: AppRoutes.navigatorKey,
        title: 'Panchayat Post',
        debugShowCheckedModeBanner: false,
        scrollBehavior: const _AppScrollBehavior(),
        theme: AppTheme.lightTheme,
        builder: (context, child) {
          final mediaQuery = MediaQuery.of(context);
          final topPadding = mediaQuery.padding.top;
          final barHeight = topPadding * 0.80;
          if (barHeight <= 0) {
            return child ?? const SizedBox.shrink();
          }
          final remainingTop = (topPadding - barHeight).clamp(0.0, topPadding);
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: const SystemUiOverlayStyle(
              statusBarColor: Colors.black,
              statusBarIconBrightness: Brightness.light,
              statusBarBrightness: Brightness.dark,
            ),
            child: Column(
              children: [
                if (barHeight > 0)
                  Container(
                    height: barHeight,
                    width: double.infinity,
                    color: Colors.black,
                  ),
                Expanded(
                  child: MediaQuery(
                    data: mediaQuery.copyWith(
                      padding: mediaQuery.padding.copyWith(top: remainingTop),
                      viewPadding: mediaQuery.viewPadding.copyWith(
                        top: remainingTop,
                      ),
                    ),
                    child: child ?? const SizedBox.shrink(),
                  ),
                ),
              ],
            ),
          );
        },
        initialRoute: AppRoutes.splash,
        onGenerateRoute: (settings) {
          if (settings.name == AppRoutes.splash) {
            return MaterialPageRoute<void>(
              builder: (context) =>
                  SplashScreen(initService: widget.initService),
              settings: settings,
            );
          }
          final builder = AppRoutes.routes[settings.name];
          if (builder != null) {
            return MaterialPageRoute<void>(
              builder: builder,
              settings: settings,
            );
          }
          return null;
        },
      ),
    );
  }
}

class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.unknown,
  };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    if (kIsWeb) {
      return const ClampingScrollPhysics();
    }
    return super.getScrollPhysics(context);
  }
}
