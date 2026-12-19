import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/home/data/home_content_service.dart';
import '../localization/locale_controller.dart';
import 'app_config_service.dart';
import 'firebase_notification_service.dart';
import 'session_service.dart';

/// Result returned by application startup initialization.
class AppInitResult {
  const AppInitResult({
    required this.sessionState,
    this.errorMessage,
  });

  final SessionState sessionState;
  final String? errorMessage;

  bool get hasError => errorMessage != null;
}

/// Orchestrates application startup, service preloading, and authentication check.
class AppInitService {
  AppInitService({
    SessionService? sessionService,
    this.authService,
    this.localeController,
  }) : _sessionService = sessionService ?? SessionService();

  final SessionService _sessionService;
  final AuthService? authService;
  final LocaleController? localeController;

  /// Default minimum duration the splash screen remains visible (in ms)
  /// to ensure smooth brand presentation without jarring flicker.
  static const int minSplashDurationMs = 2000;

  /// Initializes essential background services and checks user session.
  Future<AppInitResult> initialize({int minDurationMs = minSplashDurationMs}) async {
    final stopwatch = Stopwatch()..start();
    SessionState determinedSession = SessionState.firstTime;
    String? initError;

    try {
      await _loadConfiguration();
      await AppConfigService.instance.waitForInitialConfigSync();

      final config = AppConfigService.instance.config;
      final hasVideoPreloader =
          config.preloaderEnabled &&
          config.preloaderMediaType == 'video' &&
          config.preloaderVideoUrl != null &&
          config.preloaderVideoUrl!.trim().isNotEmpty;
      final configDuration = (config.preloaderDurationSeconds * 1000).toInt();

      // When a video preloader is active, SplashScreen itself waits for the
      // video playback to complete; do not add an extra sleep that would freeze
      // the last frame of shorter videos.
      final int targetMs;
      if (minDurationMs != minSplashDurationMs) {
        targetMs = minDurationMs;
      } else if (hasVideoPreloader) {
        targetMs = 0;
      } else if (config.preloaderEnabled) {
        final desiredMs = configDuration.clamp(1000, 10000);
        targetMs = (desiredMs - stopwatch.elapsedMilliseconds).clamp(0, desiredMs);
      } else {
        targetMs = (800 - stopwatch.elapsedMilliseconds).clamp(0, 800);
      }

      final futures = <Future<dynamic>>[
        _sessionService.checkSession(),
        if (targetMs > 0) Future<void>.delayed(Duration(milliseconds: targetMs)),
      ];

      final controller = localeController;
      if (controller != null) {
        futures.add(controller.loadSavedLanguage());
      }

      final results = await Future.wait<dynamic>(futures);
      determinedSession = results[0] as SessionState;
      if (determinedSession == SessionState.authenticated) {
        unawaited(
          (authService ?? AuthService(sessionService: _sessionService))
              .getCurrentUser(refreshRemote: true),
        );
        unawaited(
          FirebaseNotificationService.instance.syncDeviceTokenWithBackend(),
        );
        if (authService == null) {
          unawaited(AppConfigService.instance.fetchAdminSliders());
          unawaited(AppConfigService.instance.fetchAdminFestivals());
          unawaited(
            HomeContentService(sessionService: _sessionService).load().then<void>(
              (_) {},
              onError: (_) {},
            ),
          );
        }
      }
    } catch (e, stack) {
      debugPrint('App initialization error: $e\n$stack');
      initError = e.toString();
      determinedSession = SessionState.firstTime;
    } finally {
      stopwatch.stop();
    }

    return AppInitResult(
      sessionState: determinedSession,
      errorMessage: initError,
    );
  }

  Future<void> _loadConfiguration() async {
    // Initialize remote configuration service to sync Admin Panel controls
    try {
      await AppConfigService.instance.initialize();
    } catch (e) {
      debugPrint('Remote config initialization error: $e');
    }
  }
}
