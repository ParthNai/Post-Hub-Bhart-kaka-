import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:panchayat_post/core/models/app_remote_config.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/app_init_service.dart';
import 'package:panchayat_post/core/services/firebase_notification_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/splash/presentation/widgets/brand_logo_widget.dart';
import 'package:panchayat_post/features/splash/presentation/widgets/dual_arc_loading_indicator.dart';
import 'package:panchayat_post/features/splash/presentation/widgets/splash_background_painter.dart';
import 'package:panchayat_post/features/splash/presentation/widgets/video_preloader_view.dart';

/// Screen 01: Preloader & Splash Screen for Panchayat Post.
/// Fully dynamic - responds live to Admin Panel settings:
/// - Supports full-screen Video Preloader with autoplay & skip button
/// - Supports Animated Emblem / Splash with custom gradient backgrounds
/// - Dynamic Tagline, App Icon, and Dual-Arc brand loader
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, this.initService, this.sessionService});

  final AppInitService? initService;
  final SessionService? sessionService;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  late final AppInitService _initService;
  late final SessionService _sessionService;
  bool _hasNavigated = false;
  bool _isSkipping = false;
  bool _initReady = false;
  bool _videoStarted = false;
  bool _videoEnded = false;
  Timer? _videoFallbackTimer;
  Future<SessionState>? _earlySessionFuture;
  Future<AppInitResult>? _initFuture;
  String _targetRoute = AppRoutes.welcome;

  @override
  void initState() {
    super.initState();
    _initService = widget.initService ?? AppInitService();
    _sessionService = widget.sessionService ?? SessionService();
    _earlySessionFuture = _sessionService.checkSession();
    _startStartupFlow();
  }

  @override
  void dispose() {
    _videoFallbackTimer?.cancel();
    super.dispose();
  }

  bool _hasVideoPreloader(AppRemoteConfig config) {
    final raw = config.preloaderVideoUrl?.trim() ?? '';
    return config.preloaderEnabled &&
        config.preloaderMediaType == 'video' &&
        raw.isNotEmpty;
  }

  Future<void> _startStartupFlow() async {
    _initFuture = _initService.initialize();
    final result = await _initFuture!;
    if (widget.initService == null) {
      await AppConfigService.instance.waitForInitialConfigSync();
    }

    if (!mounted || _hasNavigated || _isSkipping) return;
    _targetRoute = _determineTargetRoute(result.sessionState);
    _initReady = true;

    // If a video preloader is configured, wait for the video to finish
    // (or Skip) rather than cutting it off mid-playback.
    final config = AppConfigService.instance.config;
    if (_hasVideoPreloader(config) && !_videoEnded) {
      if (!_videoStarted) {
        // Safety timeout in case video fails to start buffering/downloading
        _videoFallbackTimer?.cancel();
        _videoFallbackTimer = Timer(const Duration(seconds: 10), () {
          if (!_videoStarted && !_hasNavigated) {
            _navigate();
          }
        });
      }
      return;
    }

    _navigate();
  }

  void _onVideoStarted(Duration? videoDuration) {
    _videoStarted = true;
    _videoFallbackTimer?.cancel();
    // Play at least one full pass of the video before navigating,
    // and ensure a safety timer completes navigation even if playback pauses.
    final config = AppConfigService.instance.config;
    final configMs = (config.preloaderDurationSeconds * 1000).toInt();
    final videoMs = videoDuration?.inMilliseconds ?? 0;
    if (config.preloaderVideoLoop) {
      final waitMs = (videoMs > configMs ? videoMs + 500 : configMs).clamp(
        2500,
        35000,
      );
      _videoFallbackTimer = Timer(Duration(milliseconds: waitMs), () {
        _videoEnded = true;
        if (_initReady) _navigate();
      });
    } else {
      final baseMs = videoMs > 0 ? videoMs : configMs;
      final safetyMs = (baseMs + 8000).clamp(6000, 45000);
      _videoFallbackTimer = Timer(Duration(milliseconds: safetyMs), () {
        _videoEnded = true;
        if (_initReady) _navigate();
      });
    }
  }

  void _onVideoFirstPassCompleted() {
    final config = AppConfigService.instance.config;
    if (!config.preloaderVideoLoop || _videoEnded) return;
    _videoEnded = true;
    _videoFallbackTimer?.cancel();
    if (_initReady) {
      _navigate();
    }
  }

  void _onVideoEnded() {
    _videoEnded = true;
    _videoFallbackTimer?.cancel();
    if (_initReady) {
      _navigate();
    }
  }

  Future<void> _onSkipTapped() async {
    if (_hasNavigated || _isSkipping || !mounted) return;
    _isSkipping = true;
    _videoFallbackTimer?.cancel();

    if (_initReady) {
      _navigate();
      return;
    }

    // Check saved session immediately instead of using the default welcome route
    // while AppInitService is still waiting on preloader duration/network config.
    final session =
        await (_earlySessionFuture ?? _sessionService.checkSession());
    if (!mounted || _hasNavigated) return;

    if (session == SessionState.authenticated || widget.initService == null) {
      _targetRoute = _determineTargetRoute(session);
      if (session == SessionState.authenticated) {
        unawaited(
          AuthService(sessionService: _sessionService)
              .getCurrentUser(refreshRemote: true),
        );
        unawaited(
          FirebaseNotificationService.instance.syncDeviceTokenWithBackend(),
        );
      }
      unawaited(
        _initService.localeController?.loadSavedLanguage() ??
            Future<void>.value(),
      );
      _navigate();
      return;
    }

    final result = await (_initFuture ?? _initService.initialize());
    if (!mounted || _hasNavigated) return;
    _targetRoute = _determineTargetRoute(result.sessionState);
    _navigate();
  }

  void _navigate() {
    if (_hasNavigated || !mounted) return;
    _hasNavigated = true;
    _videoFallbackTimer?.cancel();
    Navigator.of(context).pushReplacementNamed(_targetRoute);
  }

  String _determineTargetRoute(SessionState sessionState) {
    switch (sessionState) {
      case SessionState.firstTime:
        return AppRoutes.welcome;
      case SessionState.authenticated:
        return AppRoutes.home;
      case SessionState.unauthenticatedOrExpired:
        return AppRoutes.welcome;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: ValueListenableBuilder<AppRemoteConfig>(
          valueListenable: AppConfigService.instance.configNotifier,
          builder: (context, config, child) {
            final isVideo =
                config.preloaderEnabled &&
                config.preloaderMediaType == 'video' &&
                config.preloaderVideoUrl != null &&
                config.preloaderVideoUrl!.trim().isNotEmpty;

            if (isVideo) {
              final fullVideoUrl = AppConfigService.instance.resolveMediaUrl(
                config.preloaderVideoUrl,
              );
              final isDesktop = isDesktopViewport(context);

              return Stack(
                fit: StackFit.expand,
                children: [
                  // Fallback emblem preloader visible while video buffers
                  _buildEmblemPreloader(context, config),

                  // Video Preloader (framed cleanly on desktop, full-bleed on mobile)
                  if (isDesktop)
                    Container(
                      color: const Color(0xFF090D16),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32.0,
                        vertical: 28.0,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 920.0),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(24.0),
                            child: VideoPreloaderView(
                              videoUrl: fullVideoUrl,
                              fit: config.preloaderVideoFit,
                              muted: config.preloaderVideoMuted,
                              loop: config.preloaderVideoLoop,
                              onStarted: _onVideoStarted,
                              onFirstPassCompleted: _onVideoFirstPassCompleted,
                              onEnded: _onVideoEnded,
                              onError: _onVideoEnded,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    VideoPreloaderView(
                      videoUrl: fullVideoUrl,
                      fit: config.preloaderVideoFit,
                      muted: config.preloaderVideoMuted,
                      loop: config.preloaderVideoLoop,
                      onStarted: _onVideoStarted,
                      onFirstPassCompleted: _onVideoFirstPassCompleted,
                      onEnded: _onVideoEnded,
                      onError: _onVideoEnded,
                    ),

                  // Optional Skip Button
                  if (config.preloaderSkipButtonEnabled)
                    Positioned(
                      top: MediaQuery.of(context).padding.top + (isDesktop ? 24 : 12),
                      right: isDesktop ? 32 : 16,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          key: const ValueKey('preloader_skip_button'),
                          onTap: _onSkipTapped,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.35),
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Skip',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                SizedBox(width: 4),
                                Icon(
                                  Icons.chevron_right,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            }

            // Animated Emblem / Standard Preloader View
            return _buildEmblemPreloader(context, config);
          },
        ),
      ),
    );
  }

  Widget _buildEmblemPreloader(BuildContext context, AppRemoteConfig config) {
    final bg = config.preloaderBgGradient;
    Decoration backgroundDecoration;
    final isLight = bg == 'clean_white';
    final textColor = isLight ? const Color(0xFF0F172A) : Colors.white;

    switch (bg) {
      case 'saffron_gradient':
        backgroundDecoration = const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFEA580C), Color(0xFF9A3412)],
          ),
        );
        break;
      case 'clean_white':
        backgroundDecoration = const BoxDecoration(color: Colors.white);
        break;
      case 'tricolor':
        backgroundDecoration = const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFF9933), Color(0xFFFFFFFF), Color(0xFF138808)],
          ),
        );
        break;
      case 'gradient_blue':
      default:
        backgroundDecoration = const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF1E3A8A), Color(0xFF172554)],
          ),
        );
        break;
    }

    return Container(
      decoration: backgroundDecoration,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Fallback waves if default background
          if (bg == 'default')
            const RepaintBoundary(
              child: CustomPaint(painter: SplashBackgroundPainter()),
            ),

          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isDesktop = isDesktopViewport(context);
                if (isDesktop) {
                  return Stack(
                    children: [
                      if (config.preloaderSkipButtonEnabled)
                        Positioned(
                          top: 20,
                          right: 28,
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
                              key: const ValueKey('emblem_preloader_skip_button'),
                              onTap: _onSkipTapped,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: (isLight ? Colors.black : Colors.white)
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color:
                                        (isLight ? Colors.black : Colors.white)
                                            .withValues(alpha: 0.28),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Skip',
                                      style: TextStyle(
                                        color: textColor,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.chevron_right,
                                      size: 16,
                                      color: textColor,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      Center(
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 460.0),
                          margin: const EdgeInsets.all(24.0),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 36.0,
                            vertical: 40.0,
                          ),
                          decoration: BoxDecoration(
                            color: (isLight ? Colors.black : Colors.white)
                                .withValues(alpha: isLight ? 0.03 : 0.08),
                            borderRadius: BorderRadius.circular(28.0),
                            border: Border.all(
                              color: (isLight ? Colors.black : Colors.white)
                                  .withValues(alpha: 0.16),
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const BrandLogoWidget(),
                              const SizedBox(height: 24.0),
                              Text(
                                'Panchayat Post',
                                style: TextStyle(
                                  color: textColor,
                                  fontSize: 30,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              const SizedBox(height: 10.0),
                              Text(
                                config.preloaderTagline,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: textColor.withValues(alpha: 0.88),
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 32.0),
                              DualArcLoadingIndicator(
                                size: 42.0,
                                strokeWidth: 3.4,
                                primaryColor: config.preloaderPrimaryColor,
                                secondaryColor: config.preloaderSecondaryColor,
                              ),
                              if (config.preloaderShowVersion) ...[
                                const SizedBox(height: 18.0),
                                Text(
                                  'v2.4.0 • Official Digital Panchayat',
                                  style: TextStyle(
                                    color: textColor.withValues(alpha: 0.65),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                }

                return Column(
                  children: [
                    // Top Bar with Skip Action
                    Padding(
                      padding: const EdgeInsets.only(top: 8, right: 16),
                      child: Align(
                        alignment: Alignment.topRight,
                        child: config.preloaderSkipButtonEnabled
                            ? GestureDetector(
                                key: const ValueKey(
                                  'emblem_preloader_skip_button',
                                ),
                                onTap: _onSkipTapped,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        (isLight ? Colors.black : Colors.white)
                                            .withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color:
                                          (isLight
                                                  ? Colors.black
                                                  : Colors.white)
                                              .withValues(alpha: 0.25),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Skip',
                                        style: TextStyle(
                                          color: textColor,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      Icon(
                                        Icons.chevron_right,
                                        size: 14,
                                        color: textColor,
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : const SizedBox(height: 28),
                      ),
                    ),

                    SizedBox(height: constraints.maxHeight * 0.18),

                    // Central Brand Logo
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const BrandLogoWidget(),
                          const SizedBox(height: 24.0),
                          Text(
                            'Panchayat Post',
                            style: TextStyle(
                              color: textColor,
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(height: 8.0),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 32.0,
                            ),
                            child: Text(
                              config.preloaderTagline,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: textColor.withValues(alpha: 0.85),
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const Spacer(),

                    // Dual-arc smooth rotating brand loading indicator with dynamic admin colors
                    DualArcLoadingIndicator(
                      size: 38.0,
                      strokeWidth: 3.2,
                      primaryColor: config.preloaderPrimaryColor,
                      secondaryColor: config.preloaderSecondaryColor,
                    ),

                    const SizedBox(height: 16),

                    if (config.preloaderShowVersion)
                      Text(
                        'v2.4.0 • Official Digital Panchayat',
                        style: TextStyle(
                          color: textColor.withValues(alpha: 0.60),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                        ),
                      ),

                    SizedBox(height: constraints.maxHeight * 0.08),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
