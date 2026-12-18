import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panchayat_post/core/constants/app_colors.dart';
import 'package:panchayat_post/core/models/app_remote_config.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/app_init_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/core/theme/app_theme.dart';
import 'package:panchayat_post/features/splash/presentation/screens/splash_screen.dart';
import 'package:panchayat_post/features/splash/presentation/widgets/brand_logo_widget.dart';
import 'package:panchayat_post/features/splash/presentation/widgets/dual_arc_loading_indicator.dart';
import 'package:panchayat_post/features/splash/presentation/widgets/video_preloader_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class MockAppInitService extends AppInitService {
  MockAppInitService(this._mockState);

  final SessionState _mockState;

  @override
  Future<AppInitResult> initialize({int minDurationMs = 0}) async {
    return AppInitResult(sessionState: _mockState);
  }
}

class CompletableMockAppInitService extends AppInitService {
  CompletableMockAppInitService(this._mockState);

  final SessionState _mockState;
  bool shouldComplete = false;

  @override
  Future<AppInitResult> initialize({int minDurationMs = 0}) async {
    while (!shouldComplete) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return AppInitResult(sessionState: _mockState);
  }
}

Widget createTestApp({
  required AppInitService initService,
}) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    initialRoute: AppRoutes.splash,
    routes: {
      AppRoutes.splash: (context) => SplashScreen(initService: initService),
      AppRoutes.welcome: (context) => const Scaffold(body: Center(child: Text('Screen 02 Welcome'))),
      AppRoutes.home: (context) => const Scaffold(body: Center(child: Text('Screen 06 Home'))),
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Screen 01: Splash Screen UI & Fidelity Tests', () {
    testWidgets('Renders all approved brand visual elements correctly', (tester) async {
      final mockService = CompletableMockAppInitService(SessionState.firstTime);

      await tester.pumpWidget(createTestApp(initService: mockService));
      await tester.pump();

      // 1. Verify Brand Logo Widget is present
      expect(find.byType(BrandLogoWidget), findsOneWidget);

      // 2. Verify Brand Title "Panchayat Post"
      expect(find.text('Panchayat Post'), findsOneWidget);

      // 3. Verify Brand Tagline
      expect(find.text(AppConfigService.instance.config.preloaderTagline), findsOneWidget);

      // 4. Verify Dual-arc brand animated loading indicator is present
      expect(find.byType(DualArcLoadingIndicator), findsOneWidget);

      // Complete the mock service and settle
      mockService.shouldComplete = true;
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();
    });

    testWidgets('Dual-arc loading indicator renders with brand colors and spins', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: DualArcLoadingIndicator(
                primaryColor: AppColors.accentOrange,
                secondaryColor: AppColors.primaryBlue,
              ),
            ),
          ),
        ),
      );

      expect(find.byType(DualArcLoadingIndicator), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));

      // Replace tree to cleanly dispose animation controller
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('Screen 01: Startup Flow & Navigation Routing Tests', () {
    testWidgets('First-time user navigates to Welcome Screen (Screen 02)', (tester) async {
      final mockService = MockAppInitService(SessionState.firstTime);

      await tester.pumpWidget(createTestApp(initService: mockService));
      await tester.pump();
      await tester.pumpAndSettle();

      // Verify Welcome Screen is displayed
      expect(find.text('Screen 02 Welcome'), findsOneWidget);
      expect(find.text('Panchayat Post'), findsNothing);
    });

    testWidgets('Existing user with valid session navigates to Home Screen (Screen 06)', (tester) async {
      final mockService = MockAppInitService(SessionState.authenticated);

      await tester.pumpWidget(createTestApp(initService: mockService));
      await tester.pump();
      await tester.pumpAndSettle();

      // Verify Home Screen is displayed
      expect(find.text('Screen 06 Home'), findsOneWidget);
      expect(find.text('Screen 02 Welcome'), findsNothing);
    });

    testWidgets('User with expired/invalid session navigates to Welcome Screen (Screen 02)', (tester) async {
      final mockService = MockAppInitService(SessionState.unauthenticatedOrExpired);

      await tester.pumpWidget(createTestApp(initService: mockService));
      await tester.pump();
      await tester.pumpAndSettle();

      // Verify Welcome Screen is displayed
      expect(find.text('Screen 02 Welcome'), findsOneWidget);
      expect(find.text('Screen 06 Home'), findsNothing);
    });
  });

  group('Screen 01: Responsive Layout Multi-Device Tests', () {
    final deviceScreens = <String, Size>{
      'Small Android (360x640)': const Size(360, 640),
      'Standard Phone (390x844)': const Size(390, 844),
      'Large Android / Pixel (412x915)': const Size(412, 915),
      'Tall Phone (430x932)': const Size(430, 932),
      'Tablet (768x1024)': const Size(768, 1024),
    };

    for (final entry in deviceScreens.entries) {
      testWidgets('No layout overflow on ${entry.key}', (tester) async {
        tester.view.physicalSize = entry.value;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final mockService = CompletableMockAppInitService(SessionState.firstTime);

        await tester.pumpWidget(createTestApp(initService: mockService));
        await tester.pump();

        // Check for layout overflows
        expect(tester.takeException(), isNull);
        expect(find.text('Panchayat Post'), findsOneWidget);
        expect(find.text(AppConfigService.instance.config.preloaderTagline), findsOneWidget);
        expect(find.byType(DualArcLoadingIndicator), findsOneWidget);

        mockService.shouldComplete = true;
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pumpAndSettle();
      });
    }
  });

  testWidgets('VideoPreloaderView uses mixWithOthers audio focus option', (
    tester,
  ) async {
    VideoPlayerOptions? capturedOptions;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VideoPreloaderView(
            videoUrl: 'https://example.test/preloader.mp4',
            controllerFactory: (uri, options) {
              capturedOptions = options;
              return VideoPlayerController.networkUrl(
                uri,
                videoPlayerOptions: options,
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();

    expect(capturedOptions, isNotNull);
    expect(capturedOptions!.mixWithOthers, isTrue);
  });

  testWidgets(
    'Tapping preloader Skip keeps authenticated user logged in and goes to Home',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'is_first_time_user': false,
        'auth_token': 'valid-jwt-token',
        'user_id': 'user-123',
      });
      final previousConfig = AppConfigService.instance.configNotifier.value;
      addTearDown(() {
        AppConfigService.instance.configNotifier.value = previousConfig;
      });

      AppConfigService.instance.configNotifier.value = AppRemoteConfig(
        platform: previousConfig.platform,
        schemaVersion: previousConfig.schemaVersion,
        publishedAt: previousConfig.publishedAt,
        preloaderEnabled: true,
        preloaderPrimaryColor: previousConfig.preloaderPrimaryColor,
        preloaderSecondaryColor: previousConfig.preloaderSecondaryColor,
        preloaderMediaType: 'video',
        preloaderVideoUrl: 'https://example.test/splash.mp4',
        preloaderSkipButtonEnabled: true,
        themeMode: previousConfig.themeMode,
        primaryAccentColor: previousConfig.primaryAccentColor,
        isHeroVisible: previousConfig.isHeroVisible,
        heroBadge: previousConfig.heroBadge,
        heroHeadline: previousConfig.heroHeadline,
        heroSubtitle: previousConfig.heroSubtitle,
        screens: previousConfig.screens,
        templates: previousConfig.templates,
      );

      final pendingInitService = CompletableMockAppInitService(
        SessionState.authenticated,
      );
      final sessionService = SessionService();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          initialRoute: AppRoutes.splash,
          routes: {
            AppRoutes.splash: (context) => SplashScreen(
              initService: pendingInitService,
              sessionService: sessionService,
            ),
            AppRoutes.welcome: (context) =>
                const Scaffold(body: Center(child: Text('Screen 02 Welcome'))),
            AppRoutes.home: (context) =>
                const Scaffold(body: Center(child: Text('Screen 06 Home'))),
          },
        ),
      );
      await tester.pump();

      final skipBtn = find.byKey(const ValueKey('preloader_skip_button'));
      expect(skipBtn, findsOneWidget);

      // Tap Skip immediately while AppInitService.initialize() is still pending
      await tester.tap(skipBtn);
      await tester.pumpAndSettle();

      pendingInitService.shouldComplete = true;
      await tester.pump(const Duration(milliseconds: 60));

      expect(find.text('Screen 06 Home'), findsOneWidget);
      expect(find.text('Screen 02 Welcome'), findsNothing);
    },
  );

  testWidgets(
    'Tapping default preloader Skip (without video) keeps authenticated user logged in and goes to Home',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'is_first_time_user': false,
        'auth_token': 'valid-jwt-token',
        'user_id': 'user-123',
      });
      final previousConfig = AppConfigService.instance.configNotifier.value;
      addTearDown(() {
        AppConfigService.instance.configNotifier.value = previousConfig;
      });

      AppConfigService.instance.configNotifier.value = AppRemoteConfig(
        platform: previousConfig.platform,
        schemaVersion: previousConfig.schemaVersion,
        publishedAt: previousConfig.publishedAt,
        preloaderPrimaryColor: previousConfig.preloaderPrimaryColor,
        preloaderSecondaryColor: previousConfig.preloaderSecondaryColor,
        preloaderMediaType: 'none',
        preloaderVideoUrl: null,
        preloaderSkipButtonEnabled: true,
        themeMode: previousConfig.themeMode,
        primaryAccentColor: previousConfig.primaryAccentColor,
        isHeroVisible: previousConfig.isHeroVisible,
        heroBadge: previousConfig.heroBadge,
        heroHeadline: previousConfig.heroHeadline,
        heroSubtitle: previousConfig.heroSubtitle,
        screens: previousConfig.screens,
        templates: previousConfig.templates,
      );

      final pendingInitService = CompletableMockAppInitService(
        SessionState.authenticated,
      );
      final sessionService = SessionService();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          initialRoute: AppRoutes.splash,
          routes: {
            AppRoutes.splash: (context) => SplashScreen(
              initService: pendingInitService,
              sessionService: sessionService,
            ),
            AppRoutes.welcome: (context) =>
                const Scaffold(body: Center(child: Text('Screen 02 Welcome'))),
            AppRoutes.home: (context) =>
                const Scaffold(body: Center(child: Text('Screen 06 Home'))),
          },
        ),
      );
      await tester.pump();

      final skipBtn = find.byKey(
        const ValueKey('emblem_preloader_skip_button'),
      );
      expect(skipBtn, findsOneWidget);

      await tester.tap(skipBtn);
      await tester.pumpAndSettle();

      pendingInitService.shouldComplete = true;
      await tester.pump(const Duration(milliseconds: 60));

      expect(find.text('Screen 06 Home'), findsOneWidget);
      expect(find.text('Screen 02 Welcome'), findsNothing);
    },
  );

  testWidgets(
    'Video preloader waits until safety fallback when video has not finished yet and navigates once fallback triggers',
    (tester) async {
      SharedPreferences.setMockInitialValues({'is_first_time_user': true});
      final previousConfig = AppConfigService.instance.configNotifier.value;
      addTearDown(() {
        AppConfigService.instance.configNotifier.value = previousConfig;
      });

      AppConfigService.instance.configNotifier.value = AppRemoteConfig(
        platform: previousConfig.platform,
        schemaVersion: previousConfig.schemaVersion,
        publishedAt: previousConfig.publishedAt,
        preloaderEnabled: true,
        preloaderPrimaryColor: previousConfig.preloaderPrimaryColor,
        preloaderSecondaryColor: previousConfig.preloaderSecondaryColor,
        preloaderMediaType: 'video',
        preloaderVideoUrl: 'https://example.test/splash.mp4',
        preloaderVideoLoop: true,
        preloaderDurationSeconds: 10.0,
        preloaderSkipButtonEnabled: true,
        themeMode: previousConfig.themeMode,
        primaryAccentColor: previousConfig.primaryAccentColor,
        isHeroVisible: previousConfig.isHeroVisible,
        heroBadge: previousConfig.heroBadge,
        heroHeadline: previousConfig.heroHeadline,
        heroSubtitle: previousConfig.heroSubtitle,
        screens: previousConfig.screens,
        templates: previousConfig.templates,
      );

      final initService = MockAppInitService(SessionState.firstTime);
      await tester.pumpWidget(createTestApp(initService: initService));
      await tester.pump();

      // Still on splash while waiting for video playback / fallback
      expect(find.byType(VideoPreloaderView), findsOneWidget);

      // Advance past the 10-second start fallback timer
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();

      expect(find.text('Screen 02 Welcome'), findsOneWidget);
    },
  );
}
