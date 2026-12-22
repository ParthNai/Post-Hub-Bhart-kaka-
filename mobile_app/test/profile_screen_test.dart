import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/profile/presentation/screens/profile_screen.dart';

Widget buildTestableProfileScreen({
  Size size = const Size(390, 1200),
  LocaleController? localeController,
  AuthService? authService,
}) {
  return LocaleScope(
    controller: localeController ?? LocaleController(),
    child: MaterialApp(
      routes: {
        for (final entry in AppRoutes.routes.entries)
          if (entry.key != AppRoutes.splash) entry.key: entry.value,
      },
      home: MediaQuery(
        data: MediaQueryData(size: size),
        child: ProfileScreen(authService: authService),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocaleController englishController;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    englishController = LocaleController(initialLanguage: 'en');
  });

  group('Screen 15: Profile Screen Core UI Tests', () {
    testWidgets('Renders header with title, subtitle and settings icon', (tester) async {
      await tester.pumpWidget(buildTestableProfileScreen(localeController: englishController));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('profile_header')), findsOneWidget);
      expect(find.byKey(const ValueKey('profile_page_title')), findsOneWidget);
      expect(find.byKey(const ValueKey('profile_page_subtitle')), findsOneWidget);
      expect(find.byKey(const ValueKey('profile_settings_btn')), findsOneWidget);
    });

    testWidgets('Renders profile overview card with name and photo change button without edit profile button', (tester) async {
      await tester.pumpWidget(buildTestableProfileScreen(localeController: englishController));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('profile_overview_card')), findsOneWidget);
      expect(find.byKey(const ValueKey('profile_change_photo_btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('edit_profile_btn')), findsNothing);
      expect(find.byKey(const ValueKey('profile_user_name')), findsOneWidget);
    });

    testWidgets('Renders Personal Information section', (tester) async {
      await tester.pumpWidget(buildTestableProfileScreen(localeController: englishController));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('personal_info_section')), findsOneWidget);
      expect(find.text('Personal Information'), findsOneWidget);
      expect(find.text('Mobile Number'), findsOneWidget);
      expect(find.text('Email Address'), findsOneWidget);
      expect(find.text('Village / City'), findsOneWidget);
      expect(find.text('District'), findsOneWidget);
    });

    testWidgets('Renders Preferences section with language chips and notifications', (tester) async {
      await tester.pumpWidget(buildTestableProfileScreen(localeController: englishController));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('preferences_section')), findsOneWidget);
      expect(find.text('Preferences'), findsOneWidget);
      expect(find.text('App Language'), findsOneWidget);
      expect(find.text('Notification Preferences'), findsOneWidget);
      expect(find.text('Theme Preference'), findsOneWidget);

      // Language chips
      expect(find.byKey(const ValueKey('lang_chip_gu')), findsOneWidget);
      expect(find.byKey(const ValueKey('lang_chip_en')), findsOneWidget);
      expect(find.byKey(const ValueKey('lang_chip_hi')), findsOneWidget);

      // Notifications switch
      expect(find.byKey(const ValueKey('notifications_switch')), findsOneWidget);
    });

    testWidgets('Renders Account & Support section with all options', (tester) async {
      await tester.pumpWidget(buildTestableProfileScreen(localeController: englishController));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('account_support_section')), findsOneWidget);
      expect(find.byKey(const ValueKey('account_security_row')), findsOneWidget);
      expect(find.byKey(const ValueKey('help_support_row')), findsOneWidget);
      expect(find.byKey(const ValueKey('about_panchayat_row')), findsOneWidget);
      expect(find.byKey(const ValueKey('privacy_policy_row')), findsOneWidget);
      expect(find.byKey(const ValueKey('terms_conditions_row')), findsOneWidget);
    });

    testWidgets('Renders Logout button', (tester) async {
      await tester.pumpWidget(buildTestableProfileScreen(localeController: englishController));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('logout_btn')), findsOneWidget);
      expect(find.text('Log Out'), findsOneWidget);
    });

    testWidgets('Renders bottom navigation bar with Profile active', (tester) async {
      await tester.pumpWidget(buildTestableProfileScreen(localeController: englishController));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('nav_profile')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav_home')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav_festivals')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav_templates')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav_my_designs')), findsOneWidget);
    });
  });

  group('Screen 15: Interactive Functionality Tests', () {
    testWidgets('Tapping language chip changes language selection', (tester) async {
      await tester.pumpWidget(buildTestableProfileScreen(localeController: englishController));
      await tester.pumpAndSettle();

      final chipFinder = find.byKey(const ValueKey('lang_chip_gu'));
      await tester.scrollUntilVisible(chipFinder, 100);
      await tester.pumpAndSettle();

      await tester.tap(chipFinder);
      await tester.pumpAndSettle();

      expect(englishController.currentLanguageCode, 'gu');
    });

    testWidgets('Toggling notifications switch changes state', (tester) async {
      await tester.pumpWidget(buildTestableProfileScreen(localeController: englishController));
      await tester.pumpAndSettle();

      final switchFinder = find.byKey(const ValueKey('notifications_switch'));
      expect(switchFinder, findsOneWidget);

      await tester.scrollUntilVisible(switchFinder, 100);
      await tester.pumpAndSettle();

      final initialSwitch = tester.widget<Switch>(switchFinder);
      final initialValue = initialSwitch.value;

      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      final updatedSwitch = tester.widget<Switch>(switchFinder);
      expect(updatedSwitch.value, !initialValue);
    });

    testWidgets('Tapping Account Security opens info sheet', (tester) async {
      await tester.pumpWidget(buildTestableProfileScreen(localeController: englishController));
      await tester.pumpAndSettle();

      final rowFinder = find.byKey(const ValueKey('account_security_row'));
      await tester.scrollUntilVisible(rowFinder, 100);
      await tester.pumpAndSettle();

      await tester.tap(rowFinder);
      await tester.pumpAndSettle();

      expect(find.text('Account Security'), findsWidgets);
    });

    testWidgets('Tapping Log Out shows confirmation dialog', (tester) async {
      await tester.pumpWidget(buildTestableProfileScreen(localeController: englishController));
      await tester.pumpAndSettle();

      final logoutBtnFinder = find.byKey(const ValueKey('logout_btn'));
      await tester.scrollUntilVisible(logoutBtnFinder, 150);
      await tester.pumpAndSettle();

      await tester.tap(logoutBtnFinder);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('logout_dialog_title')), findsOneWidget);
      expect(find.byKey(const ValueKey('logout_cancel_btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('logout_confirm_btn')), findsOneWidget);
    });

    testWidgets('Cancelling logout dialog keeps user on profile screen', (tester) async {
      await tester.pumpWidget(buildTestableProfileScreen(localeController: englishController));
      await tester.pumpAndSettle();

      final logoutBtnFinder = find.byKey(const ValueKey('logout_btn'));
      await tester.scrollUntilVisible(logoutBtnFinder, 150);
      await tester.pumpAndSettle();

      await tester.tap(logoutBtnFinder);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('logout_cancel_btn')));
      await tester.pumpAndSettle();

      // Profile screen still visible
      expect(find.byKey(const ValueKey('profile_header')), findsOneWidget);
    });
  });

  group('Screen 15: Responsive Layout Tests', () {
    final deviceSizes = [
      const Size(360, 640),
      const Size(390, 844),
      const Size(412, 915),
      const Size(768, 1024),
    ];

    for (final size in deviceSizes) {
      testWidgets('Renders cleanly on ${size.width}x${size.height} without overflow', (tester) async {
        await tester.pumpWidget(buildTestableProfileScreen(
          size: size,
          localeController: englishController,
        ));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('profile_header')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Screen 15: Profile Image Upload & Sync Tests', () {
    Uint8List sampleJpgBytes() {
      final image = img.Image(width: 40, height: 24);
      return Uint8List.fromList(img.encodeJpg(image, quality: 80));
    }

    Future<({AuthService auth, SharedPreferences prefs})> seedSignedInUser() async {
      final user = UserProfile(
        userId: 'user-photo-1',
        fullName: 'Ramesh Patel',
        username: '9876543210',
        passwordHash: '',
        profilePhotoUrl: 'https://example.test/old_photo.png',
        frameData: const {
          'userPhoto': 'https://example.test/old_photo.png',
          'name': 'Ramesh Patel',
        },
        createdAt: DateTime(2026),
        acceptedLegalTimestamp: DateTime(2026),
      );
      SharedPreferences.setMockInitialValues({
        'auth_token': 'jwt-profile-secret',
        'user_id': 'user-photo-1',
        'is_first_time_user': false,
        'panchayat_registered_users_db': jsonEncode({
          '9876543210': user.toJson(),
        }),
      });
      final prefs = await SharedPreferences.getInstance();
      return (auth: AuthService(preferences: prefs), prefs: prefs);
    }

    testWidgets(
      'changing profile photo from Gallery posts base64 to /api/user/updateprofile with Bearer token and syncs profile + poster default photo',
      (tester) async {
        final seeded = await seedSignedInUser();
        final capturedRequests = <http.Request>[];
        final mockClient = MockClient((request) async {
          capturedRequests.add(request);
          if (request.url.path == '/api/user/updateprofile' &&
              request.method == 'POST') {
            return http.Response(
              jsonEncode({
                'status': 200,
                'data': {
                  'profileImage': '/uploaded/profile/cutout_new_avatar.png',
                  'user': {
                    '_id': 'user-photo-1',
                    'name': 'Ramesh Patel',
                    'profileImage': '/uploaded/profile/cutout_new_avatar.png',
                  },
                },
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        });

        final authService = AuthService(
          preferences: seeded.prefs,
          httpClient: mockClient,
        );

        await tester.pumpWidget(
          LocaleScope(
            controller: englishController,
            child: MaterialApp(
              routes: {
                for (final entry in AppRoutes.routes.entries)
                  if (entry.key != AppRoutes.splash) entry.key: entry.value,
              },
              home: ProfileScreen(
                authService: authService,
                pickProfileImage: (_) async => (
                  bytes: sampleJpgBytes(),
                  fileName: 'portrait.jpg',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile_change_photo_btn')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('photo_source_gallery_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('photo_source_camera_btn')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('photo_source_gallery_btn')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('profile_photo_preview_dialog')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('profile_photo_square_crop_toggle')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('profile_photo_save_btn')));
        await tester.pumpAndSettle();

        final updateReq = capturedRequests.singleWhere(
          (r) => r.url.path == '/api/user/updateprofile',
        );
        expect(updateReq.headers['Authorization'], 'Bearer jwt-profile-secret');
        final sentBody = jsonDecode(updateReq.body) as Map<String, dynamic>;
        expect(
          sentBody['profileImage'].toString(),
          startsWith('data:image/jpeg;base64,'),
        );

        final updatedUser = await authService.getCurrentUser(
          refreshRemote: false,
        );
        expect(updatedUser, isNotNull);
        expect(
          updatedUser!.profilePhotoUrl,
          endsWith('/uploaded/profile/cutout_new_avatar.png'),
        );
        expect(
          updatedUser.resolveRegionImageUrl('userPhoto'),
          endsWith('/uploaded/profile/cutout_new_avatar.png'),
        );
      },
    );

    testWidgets(
      'Profile screen camera button opens source sheet and reports backend errors cleanly',
      (tester) async {
        final seeded = await seedSignedInUser();
        final mockClient = MockClient((request) async {
          if (request.url.path == '/api/user/updateprofile') {
            return http.Response(
              jsonEncode({'message': 'Image upload rejected by server'}),
              500,
            );
          }
          return http.Response('{}', 404);
        });

        final authService = AuthService(
          preferences: seeded.prefs,
          httpClient: mockClient,
        );

        await tester.pumpWidget(
          LocaleScope(
            controller: englishController,
            child: MaterialApp(
              routes: {
                for (final entry in AppRoutes.routes.entries)
                  if (entry.key != AppRoutes.splash) entry.key: entry.value,
              },
              home: ProfileScreen(
                authService: authService,
                pickProfileImage: (_) async => (
                  bytes: sampleJpgBytes(),
                  fileName: 'camera.jpg',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('profile_change_photo_btn')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('photo_source_camera_btn')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile_photo_save_btn')));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Image upload rejected by server'),
          findsOneWidget,
        );
        final stillOldUser = await authService.getCurrentUser(
          refreshRemote: false,
        );
        expect(stillOldUser?.profilePhotoUrl, 'https://example.test/old_photo.png');
      },
    );

    testWidgets(
      'background removal preserves transparent PNG across square crop and /api/user/updateprofile upload',
      (tester) async {
        final seeded = await seedSignedInUser();
        final capturedRequests = <http.Request>[];
        final mockClient = MockClient((request) async {
          capturedRequests.add(request);
          if (request.url.path == '/api/user/updateprofile') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'status': 200,
                'data': {
                  'profileImage': body['profileImage'],
                },
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        });

        final authService = AuthService(
          preferences: seeded.prefs,
          httpClient: mockClient,
        );

        await tester.pumpWidget(
          LocaleScope(
            controller: englishController,
            child: MaterialApp(
              routes: {
                for (final entry in AppRoutes.routes.entries)
                  if (entry.key != AppRoutes.splash) entry.key: entry.value,
              },
              home: ProfileScreen(
                authService: authService,
                pickProfileImage: (_) async => (
                  bytes: sampleJpgBytes(),
                  fileName: 'portrait.jpg',
                ),
                removeProfileBackground: ({
                  required originalBytes,
                  filePath,
                }) async {
                  final cutout = img.Image(width: 30, height: 20, numChannels: 4);
                  cutout.setPixelRgba(15, 10, 200, 100, 50, 255);
                  return (
                    bytes: Uint8List.fromList(img.encodePng(cutout)),
                    removedBackground: true,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile_change_photo_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('photo_source_gallery_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('profile_photo_save_btn')));
        await tester.pumpAndSettle();

        final updateReq = capturedRequests.singleWhere(
          (r) => r.url.path == '/api/user/updateprofile',
        );
        final sentBody = jsonDecode(updateReq.body) as Map<String, dynamic>;
        expect(
          sentBody['profileImage'].toString(),
          startsWith('data:image/png;base64,'),
        );
        final updatedUser = await authService.getCurrentUser(
          refreshRemote: false,
        );
        expect(
          updatedUser?.resolveRegionImageUrl('userPhoto'),
          startsWith('data:image/png;base64,'),
        );
      },
    );
  });
}
