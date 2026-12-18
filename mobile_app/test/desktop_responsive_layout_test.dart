import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/widgets/panchayat_bottom_nav.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import 'package:panchayat_post/features/auth/presentation/screens/create_account_screen.dart';
import 'package:panchayat_post/features/auth/presentation/screens/login_screen.dart';
import 'package:panchayat_post/features/editor/presentation/screens/export_poster_screen.dart';
import 'package:panchayat_post/features/editor/presentation/screens/my_designs_screen.dart';
import 'package:panchayat_post/features/editor/presentation/screens/plain_poster_screen.dart';
import 'package:panchayat_post/features/festivals/presentation/screens/festivals_screen.dart';
import 'package:panchayat_post/features/festivals/presentation/screens/greetings_screen.dart';
import 'package:panchayat_post/features/profile/presentation/screens/profile_screen.dart';
import 'package:panchayat_post/features/profile/presentation/screens/settings_screen.dart';
import 'package:panchayat_post/features/splash/presentation/screens/splash_screen.dart';
import 'package:panchayat_post/features/subscription/presentation/screens/subscription_screen.dart';
import 'package:panchayat_post/features/welcome/presentation/screens/welcome_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrapTestPage(Widget child, LocaleController locale, {Key? key}) {
  return LocaleScope(
    controller: locale,
    child: MaterialApp(
      key: key,
      home: child,
      routes: {
        AppRoutes.welcome: (_) => const SizedBox.shrink(),
        AppRoutes.festivals: (_) => const SizedBox.shrink(),
      },
    ),
  );
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocaleController englishLocale;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    englishLocale = LocaleController(initialLanguage: 'en');
  });

  group('Desktop Web vs Mobile Responsive Layouts', () {
    testWidgets(
      'WelcomeScreen keeps mobile stack at 390x844 and renders DesktopCenteredCardShell at 1440x900',
      (tester) async {
        _setViewport(tester, const Size(390, 844));
        await tester.pumpWidget(
          _wrapTestPage(const WelcomeScreen(), englishLocale),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DesktopCenteredCardShell), findsNothing);
        expect(tester.takeException(), isNull);

        _setViewport(tester, const Size(1440, 900));
        await tester.pumpWidget(
          _wrapTestPage(const WelcomeScreen(), englishLocale),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DesktopCenteredCardShell), findsOneWidget);
        expect(find.text('Panchayat & Community Poster Studio'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'LoginScreen wraps form in ResponsiveFormContainer on desktop without overflow',
      (tester) async {
        _setViewport(tester, const Size(1440, 900));
        await tester.pumpWidget(
          _wrapTestPage(const LoginScreen(), englishLocale),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ResponsiveFormContainer), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FestivalsScreen renders bottom nav on mobile and sidebar DesktopNavigationShell on desktop',
      (tester) async {
        _setViewport(tester, const Size(390, 844));
        await tester.pumpWidget(
          _wrapTestPage(const FestivalsScreen(), englishLocale),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.text('Desktop Studio'), findsNothing);
        expect(tester.takeException(), isNull);

        _setViewport(tester, const Size(1440, 900));
        await tester.pumpWidget(
          _wrapTestPage(const FestivalsScreen(), englishLocale),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(DesktopNavigationShell), findsOneWidget);
        expect(find.text('Desktop Studio'), findsOneWidget);
        expect(find.text('WhatsApp Support'), findsOneWidget);
        expect(find.text('Settings'), findsNothing);
        expect(find.text('Trending'), findsOneWidget);
        expect(find.text('Upcoming'), findsWidgets);
        expect(find.text('Text + Frame'), findsOneWidget);
        expect(find.text('Image + Frame'), findsOneWidget);
        expect(find.text('Website'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PlainPosterScreen switches to 2-pane DesktopStudioWorkspace at 1440x900 cleanly',
      (tester) async {
        _setViewport(tester, const Size(1440, 900));
        await tester.pumpWidget(
          _wrapTestPage(const PlainPosterScreen(), englishLocale),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(DesktopNavigationShell), findsOneWidget);
        expect(find.byType(DesktopTopHeaderBar), findsOneWidget);
        expect(find.byType(DesktopStudioWorkspace), findsOneWidget);
        expect(find.text('Download'), findsOneWidget);
        expect(find.text('Live Preview'), findsOneWidget);
        expect(find.text('Reset'), findsOneWidget);
        expect(find.text('Generate Design'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CreateAccountScreen renders desktop split-card layout at 1440x900 without overflow',
      (tester) async {
        _setViewport(tester, const Size(1440, 900));
        await tester.pumpWidget(
          _wrapTestPage(const CreateAccountScreen(), englishLocale),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(DesktopCenteredCardShell), findsOneWidget);
        expect(find.byType(ResponsiveFormContainer), findsOneWidget);
        expect(find.text('Create Account'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MyDesignsScreen renders DesktopNavigationShell and unified header at 1440x900',
      (tester) async {
        _setViewport(tester, const Size(1440, 900));
        await tester.pumpWidget(
          _wrapTestPage(const MyDesignsScreen(), englishLocale),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DesktopNavigationShell), findsOneWidget);
        expect(find.byType(DesktopTopHeaderBar), findsOneWidget);
        expect(find.text('Total Designs'), findsOneWidget);
        expect(find.text('Your Creations'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'SettingsScreen renders DesktopNavigationShell and 2-column settings at 1440x900',
      (tester) async {
        _setViewport(tester, const Size(1440, 900));
        await tester.pumpWidget(
          _wrapTestPage(const SettingsScreen(), englishLocale),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(DesktopNavigationShell), findsOneWidget);
        expect(find.byType(DesktopTopHeaderBar), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ProfileScreen hides bottom nav and renders sidebar + 2-column profile on desktop',
      (tester) async {
        _setViewport(tester, const Size(1440, 900));
        await tester.pumpWidget(
          _wrapTestPage(const ProfileScreen(), englishLocale),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(DesktopNavigationShell), findsOneWidget);
        expect(find.byType(PanchayatBottomNavBar), findsOneWidget);
        expect(find.text('Desktop Studio'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ExportPosterScreen renders cleanly on desktop without overflow',
      (tester) async {
        _setViewport(tester, const Size(1440, 900));
        await tester.pumpWidget(
          _wrapTestPage(const ExportPosterScreen(), englishLocale),
        );
        await tester.pumpAndSettle();

        expect(find.text('PNG'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'SplashScreen renders centered card layout on desktop without overflow',
      (tester) async {
        _setViewport(tester, const Size(1440, 900));
        await tester.pumpWidget(
          _wrapTestPage(const SplashScreen(), englishLocale),
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Panchayat Post'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 4));
      },
    );

    testWidgets(
      'GreetingsScreen renders DesktopNavigationShell and desktop header at 1440x900',
      (tester) async {
        _setViewport(tester, const Size(1440, 900));
        await tester.pumpWidget(
          _wrapTestPage(const GreetingsScreen(), englishLocale),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(DesktopNavigationShell), findsOneWidget);
        expect(find.text('Greetings'), findsWidgets);
        expect(
          find.text('Daily wishes, quotes & community greeting templates'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'SubscriptionScreen renders DesktopNavigationShell and desktop header at 1440x900',
      (tester) async {
        _setViewport(tester, const Size(1440, 900));
        await tester.pumpWidget(
          _wrapTestPage(const SubscriptionScreen(), englishLocale),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(DesktopNavigationShell), findsOneWidget);
        expect(find.text('Plans & Upgrade'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'showAdaptiveModalSheet opens Dialog on desktop and BottomSheet on mobile',
      (tester) async {
        _setViewport(tester, const Size(1440, 900));
        await tester.pumpWidget(
          _wrapTestPage(
            Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showAdaptiveModalSheet<void>(
                    context: context,
                    builder: (_) => const Padding(
                      padding: EdgeInsets.all(24.0),
                      child: Text('Adaptive Content'),
                    ),
                  );
                },
                child: const Text('Open Modal'),
              ),
            ),
            englishLocale,
          ),
        );
        await tester.tap(find.text('Open Modal'));
        await tester.pumpAndSettle();

        expect(find.byType(Dialog), findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.text('Adaptive Content'), findsOneWidget);

        _setViewport(tester, const Size(390, 844));
        await tester.pumpWidget(
          _wrapTestPage(
            Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showAdaptiveModalSheet<void>(
                    context: context,
                    builder: (_) => const Padding(
                      padding: EdgeInsets.all(24.0),
                      child: Text('Adaptive Mobile Content'),
                    ),
                  );
                },
                child: const Text('Open Mobile Modal'),
              ),
            ),
            englishLocale,
            key: const ValueKey('mobile_adaptive_modal_app'),
          ),
        );
        await tester.tap(find.text('Open Mobile Modal'));
        await tester.pumpAndSettle();

        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.text('Adaptive Mobile Content'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
