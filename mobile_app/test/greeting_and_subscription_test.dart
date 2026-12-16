import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/core/widgets/panchayat_bottom_nav.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';
import 'package:panchayat_post/features/festivals/data/services/festival_service.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';
import 'package:panchayat_post/features/festivals/presentation/screens/festival_detail_screen.dart';
import 'package:panchayat_post/features/festivals/presentation/screens/festivals_screen.dart';
import 'package:panchayat_post/features/home/data/home_content_service.dart';
import 'package:panchayat_post/features/subscription/data/subscription_service.dart';
import 'package:panchayat_post/features/subscription/domain/models/account_status.dart';
import 'package:panchayat_post/features/subscription/presentation/widgets/subscription_badges.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    SubscriptionService.instance.clear();
  });

  group('Greeting photo clipping, polygon border & editable text regions', () {
    testWidgets('clips greeting photo with polygon CustomClipper and draws border without InteractiveViewer overflow', (tester) async {
      final pngBytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lWQAAAAASUVORK5CYII=',
      );
      final photoUrl = 'data:image/png;base64,${base64Encode(pngBytes)}';

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 300,
            height: 400,
            child: PosterFrameOverlay(
              frameId: '__regions_only__',
              w: 300,
              h: 400,
              customPhotoUrl: photoUrl,
              overrideRegions: const [
                {
                  'type': 'image',
                  'x': 20,
                  'y': 25,
                  'width': 40,
                  'height': 30,
                  'isGreetingPhotoRegion': true,
                  'properties': {
                    'photoShape': 'polygon',
                    'borderWidth': 4,
                    'borderColor': '#FF5722',
                    'localPolygon': [
                      {'x': 50, 'y': 0},
                      {'x': 100, 'y': 50},
                      {'x': 50, 'y': 100},
                      {'x': 0, 'y': 50},
                    ],
                  },
                },
              ],
            ),
          ),
        ),
      );

      final clipPath = tester.widget<ClipPath>(find.byType(ClipPath));
      expect(clipPath.clipBehavior, Clip.hardEdge);
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('renders greeting text regions bound via variableName and data.dataType and updates live on edit', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final localeCtrl = LocaleController(initialLanguage: 'en');
      const greetingFestival = FestivalItem(
        id: 'greeting_test_1',
        greetingId: 'g1',
        name: 'Good Morning',
        nameGu: 'શુભ સવાર',
        nameHi: 'सुप्रभात',
        dateDisplay: 'Greeting',
        category: 'greetings',
        categoryName: 'Greetings',
        imageAsset: '',
        posterTemplates: [
          FestivalPosterTemplate(
            id: 'greeting_t1',
            title: 'Morning Card',
            imageAsset: '',
            greetingId: 'g1',
            imageId: 'img1',
            regions: [
              {
                'id': 'r_photo',
                'type': 'image',
                'x': 10,
                'y': 10,
                'width': 25,
                'height': 25,
                'properties': {'photoShape': 'rounded', 'borderWidth': 2, 'borderColor': '#FFFFFF'},
              },
              {
                'id': 'r_occ',
                'type': 'text',
                'variableName': 'text_slot_1',
                'data': {'dataType': 'businessName'},
                'defaultText': 'Gram Seva Kendra',
                'x': 10,
                'y': 70,
                'width': 80,
                'height': 10,
                'properties': {
                  'fontColor': '#FFFFFF',
                  'fontSize': 22,
                  'fontWeight': 'bold',
                  'fontStyle': 'italic',
                  'textAlign': 'center',
                  'letterSpacing': 1.2,
                  'strokeWidth': 1.5,
                  'strokeColor': '#000000',
                  'textShadow': true,
                },
              },
            ],
          ),
        ],
      );

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        LocaleScope(
          controller: localeCtrl,
          child: const MaterialApp(
            home: FestivalDetailScreen(festival: greetingFestival),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('poster_card_greeting_t1')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('greeting_text_fields_section')), findsOneWidget);
      expect(find.byKey(const ValueKey('greeting_text_input_r_occ')), findsOneWidget);
      expect(find.text('Gram Seva Kendra'), findsWidgets);

      await tester.enterText(
        find.byKey(const ValueKey('greeting_text_input_r_occ')),
        'Panchayat Digital Hub',
      );
      await tester.pumpAndSettle();

      expect(find.text('Panchayat Digital Hub'), findsWidgets);
    });

    testWidgets('shows image and text options when template has empty regions initially and details come from /api/greetings fallback', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final localeCtrl = LocaleController();
      const greetingFestival = FestivalItem(
        id: 'greeting_g2',
        greetingId: 'g2',
        name: 'Good Morning Greeting',
        nameGu: 'શુભ સવાર',
        nameHi: 'सुप्रभात',
        dateDisplay: 'Greeting',
        category: 'greetings',
        categoryName: 'Greetings',
        imageAsset: 'assets/images/posters/poster_navratri_1.png',
        isEditable: true,
        posterTemplates: [
          FestivalPosterTemplate(
            id: 'greeting_t2',
            title: 'Morning Card',
            imageAsset: 'assets/images/posters/poster_navratri_1.png',
            greetingId: 'g2',
            imageId: 'img_g2',
            regions: [],
            photoRegion: null,
          ),
        ],
      );

      final mockClient = MockClient((request) async {
        if (request.url.path == '/api/imageeditor') {
          return http.Response(
            jsonEncode({'status': 200, 'data': {'templates': [], 'frames': []}}),
            200,
          );
        }
        if (request.url.path == '/api/greetings') {
          return http.Response(
            jsonEncode({
              'status': 200,
              'data': {
                '_id': 'g2',
                'greetingName': 'Good Morning Greeting',
                'images': [
                  {
                    '_id': 'img_g2',
                    'path': '/uploaded/greetings/morning.png',
                    'photoRegion': {
                      'type': 'image',
                      'x': 10,
                      'y': 10,
                      'width': 30,
                      'height': 30,
                      'properties': {'photoShape': 'circle'},
                    },
                    'regions': [
                      {
                        'id': 'greet_name',
                        'type': 'text',
                        'variableName': 'name',
                        'title': 'Name',
                        'x': 10,
                        'y': 75,
                        'width': 80,
                        'height': 10,
                        'properties': {'fontSize': 18, 'fontColor': '#FFFFFF'},
                      },
                    ],
                  },
                ],
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      tester.view.physicalSize = const Size(500, 950);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        LocaleScope(
          controller: localeCtrl,
          child: MaterialApp(
            home: FestivalDetailScreen(
              festival: greetingFestival,
              imageEditorClient: mockClient,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('poster_card_greeting_t2')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('greeting_recipient_photo_action')), findsOneWidget);
      expect(find.byKey(const ValueKey('greeting_text_fields_section')), findsOneWidget);
      expect(find.byKey(const ValueKey('greeting_text_input_greet_name')), findsOneWidget);

      // Navigating back during exit transition must not dispose controllers early.
      await tester.tap(find.byIcon(Icons.arrow_back_rounded).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows only admin-added greeting fields without default name/photo or duplicate image/text', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final localeCtrl = LocaleController(initialLanguage: 'en');
      const greetingFestival = FestivalItem(
        id: 'greeting_g_dedup',
        greetingId: 'g_dedup',
        name: 'Festival Greeting',
        nameGu: 'શુભેચ્છા',
        nameHi: 'शुभकामनाएं',
        dateDisplay: 'Greeting',
        category: 'greetings',
        categoryName: 'Greetings',
        imageAsset: '',
        isEditable: true,
        posterTemplates: [
          FestivalPosterTemplate(
            id: 'greeting_t_dedup',
            title: 'Greeting Card',
            imageAsset: '',
            greetingId: 'g_dedup',
            imageId: 'img_dedup',
            photoRegion: {
              'type': 'image',
              'x': 12.0,
              'y': 14.0,
              'width': 28.0,
              'height': 28.0,
            },
            regions: [
              {
                'type': 'image',
                'x': 12,
                'y': 14,
                'width': 28,
                'height': 28,
                'title': 'Photo',
              },
              {
                'type': 'text',
                'variableName': 'postText',
                'title': 'Greeting Message',
                'defaultText': 'Warm Wishes',
                'x': 15,
                'y': 50,
                'width': 70,
                'height': 12,
              },
            ],
          ),
        ],
      );

      tester.view.physicalSize = const Size(1080, 2200);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        LocaleScope(
          controller: localeCtrl,
          child: const MaterialApp(
            home: FestivalDetailScreen(
              festival: greetingFestival,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('poster_card_greeting_t_dedup')));
      await tester.pumpAndSettle();

      // Exactly 1 photo option and 1 text field (no duplicates, no default Name field)
      expect(find.byKey(const ValueKey('greeting_recipient_photo_action')), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Name'), findsNothing);
    });

    testWidgets('second greeting template does not inherit first template cached regions', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final localeCtrl = LocaleController(initialLanguage: 'en');
      const greetingFestival = FestivalItem(
        id: 'greeting_g_multi',
        greetingId: 'g_multi',
        name: 'Multi Greeting',
        nameGu: 'શુભેચ્છા',
        nameHi: 'शुभकामनाएं',
        dateDisplay: 'Greeting',
        category: 'greetings',
        categoryName: 'Greetings',
        imageAsset: '',
        isEditable: true,
        posterTemplates: [
          FestivalPosterTemplate(
            id: 'greeting_t1',
            title: 'Card 1',
            imageAsset: '/uploaded/greetings/card1.png',
            greetingId: 'g_multi',
            imageId: 'img_1',
            regions: [
              {
                'id': 'r1_photo',
                'type': 'image',
                'x': 10,
                'y': 10,
                'width': 25,
                'height': 25,
              },
              {
                'id': 'r1_text',
                'type': 'text',
                'variableName': 'postText',
                'title': 'Message 1',
                'defaultText': 'First Card',
                'x': 10,
                'y': 50,
                'width': 70,
                'height': 10,
              },
            ],
          ),
          FestivalPosterTemplate(
            id: 'greeting_t2',
            title: 'Card 2',
            imageAsset: '/uploaded/greetings/card2.png',
            greetingId: 'g_multi',
            imageId: 'img_2',
            regions: [
              {
                'id': 'r2_photo',
                'type': 'image',
                'x': 20,
                'y': 20,
                'width': 30,
                'height': 30,
              },
              {
                'id': 'r2_text',
                'type': 'text',
                'variableName': 'postText',
                'title': 'Message 2',
                'defaultText': 'Second Card',
                'x': 15,
                'y': 60,
                'width': 70,
                'height': 10,
              },
            ],
          ),
        ],
      );

      final mockClient = MockClient((request) async {
        if (request.url.path == '/api/imageeditor') {
          return http.Response(
            jsonEncode({
              'status': 200,
              'data': {
                '_id': 'img_1',
                'greetingId': 'g_multi',
                'path': '/uploaded/greetings/card1.png',
                'regions': [
                  {
                    'id': 'r1_photo',
                    'type': 'image',
                    'x': 10,
                    'y': 10,
                    'width': 25,
                    'height': 25,
                  },
                  {
                    'id': 'r1_text',
                    'type': 'text',
                    'variableName': 'postText',
                    'title': 'Message 1',
                    'defaultText': 'First Card',
                    'x': 10,
                    'y': 50,
                    'width': 70,
                    'height': 10,
                  },
                ],
              },
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'status': 404}), 404);
      });

      tester.view.physicalSize = const Size(1080, 2200);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        LocaleScope(
          controller: localeCtrl,
          child: MaterialApp(
            home: FestivalDetailScreen(
              festival: greetingFestival,
              imageEditorClient: mockClient,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap the SECOND template
      await tester.tap(find.byKey(const ValueKey('poster_card_greeting_t2')));
      await tester.pumpAndSettle();

      // Second template must show ONLY its own 1 photo + 1 text (not template 1's)
      expect(find.byKey(const ValueKey('greeting_recipient_photo_action')), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byKey(const ValueKey('greeting_text_input_r2_text')), findsOneWidget);
      expect(find.byKey(const ValueKey('greeting_text_input_r1_text')), findsNothing);
    });
  });

  group('Unlimited Premium AccountStatus & WhatsApp ID resolution', () {
    testWidgets('AccountStatus, AccountPlanChip, and AppWatermarkOverlay handle Unlimited Premium cleanly', (tester) async {
      final status = AccountStatus.fromJson({
        'isSubscribed': true,
        'unlimitedCredits': true,
        'unlimitedDownloads': true,
        'totalCredits': -1,
        'remainingCredits': -1,
        'dailyDownloadLimit': 0,
        'planName': 'Premium (No Limit)',
        'blocked': false,
        'canAccessRestricted': true,
        'uniqueId': 'PP-9988',
      });

      expect(status.isUnlimited, isTrue);
      expect(status.isExhaustedOrBlocked, isFalse);
      expect(status.remainingLabel, 'Unlimited');
      expect(status.dailyLimitLabel, 'Unlimited');
      expect(status.watermarkEnabled, isFalse);

      SubscriptionService.instance.statusNotifier.value = status;

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                AccountPlanChip(),
                AppWatermarkOverlay(),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Premium (No Limit): Unlimited'), findsOneWidget);
      expect(find.text('Panchayat Post'), findsNothing);
    });

    testWidgets('AppWatermarkOverlay stays hidden even on free plan and AccountPlanChip handles huge credits without overflow', (tester) async {
      SubscriptionService.instance.statusNotifier.value = AccountStatus.fromJson({
        'isSubscribed': false,
        'unlimitedCredits': false,
        'unlimitedDownloads': false,
        'totalCredits': 999999999,
        'remainingCredits': 999999999,
        'dailyDownloadLimit': 10,
        'planName': 'Extra Long Admin Plan Name',
        'watermarkEnabled': true,
        'blocked': false,
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Positioned(
                  top: 8,
                  left: 8,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 165),
                    child: const AccountPlanChip(),
                  ),
                ),
                const AppWatermarkOverlay(),
              ],
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(AccountPlanChip), findsOneWidget);
      expect(find.text('Panchayat Post'), findsNothing);
    });

    test('UserProfile.effectiveMobile prefers customDetails/frameData mobile over username and avoids hardcoded placeholder', () {
      final now = DateTime(2026, 1, 1);
      final userWithCustomMobile = UserProfile(
        userId: 'u-1',
        fullName: 'Very Long Rameshbhai Chauhan Patel Of Palanpur Taluka',
        username: 'ramesh_login_id',
        passwordHash: '',
        createdAt: now,
        acceptedLegalTimestamp: now,
        customDetails: const {'mobile': '9825012345'},
      );
      expect(userWithCustomMobile.effectiveMobile, '9825012345');

      final resolvedRegionMobile = PosterFrameOverlay.resolveInitialRegionText(
        const {
          'type': 'text',
          'variableName': 'mobile',
          'properties': {},
        },
        user: userWithCustomMobile,
      );
      expect(resolvedRegionMobile, '9825012345');

      final userWithoutMobile = UserProfile(
        userId: 'u-2',
        fullName: 'Kiranbhai',
        username: 'kiran_user',
        passwordHash: '',
        createdAt: now,
        acceptedLegalTimestamp: now,
      );
      expect(userWithoutMobile.effectiveMobile, isNull);
      expect(
        PosterFrameOverlay.resolveInitialRegionText(
          const {
            'type': 'text',
            'variableName': 'mobile',
            'properties': {},
          },
          user: userWithoutMobile,
        ),
        '',
      );
    });

    test('resolveSupportUniqueId falls back to SubscriptionService / SessionService when explicit ID is omitted', () async {
      SharedPreferences.setMockInitialValues({'user_id': 'fallback-session-id'});
      final status = AccountStatus.fromJson({
        'isSubscribed': true,
        'unlimitedCredits': true,
        'unlimitedDownloads': true,
        'totalCredits': -1,
        'remainingCredits': -1,
        'dailyDownloadLimit': 0,
        'blocked': false,
        'uniqueId': 'PP-7744',
      });
      SubscriptionService.instance.statusNotifier.value = status;

      expect(await resolveSupportUniqueId(null), 'PP-7744');
      expect(await resolveSupportUniqueId('N/A'), 'PP-7744');
      SubscriptionService.instance.clear();
      expect(await resolveSupportUniqueId(null), 'fallback-session-id');

      final session = SessionService();
      expect(await session.getUserId(), 'fallback-session-id');
    });
  });

  group('Home Screen greetings ordering via /api/explore', () {
    testWidgets('renders greetings immediately after Today\'s Post when non-empty / showHomeGreetingsFirst is true, and hides when empty', (tester) async {
      SharedPreferences.setMockInitialValues({'user_id': 'home-user'});
      final localeCtrl = LocaleController();
      final mockClientWithGreetings = MockClient((request) async {
        if (request.url.path == '/api/explore') {
          return http.Response(
            jsonEncode({
              'status': 200,
              'data': {
                'showHomeGreetingsFirst': true,
                'greetings': [
                  {
                    '_id': 'g_home_1',
                    'greetingName': 'Morning Wishes',
                    'status': true,
                    'isHomePage': true,
                    'images': [
                      {
                        '_id': 'img_1',
                        'path': '/uploaded/greetings/m1.png',
                      },
                    ],
                  },
                ],
                'subCategories': [
                  {
                    '_id': 'sub_1',
                    'subcategoryName': 'Trending Posters',
                    'priority': 1,
                    'images': [
                      {'_id': 'simg_1', 'path': '/uploaded/sub/s1.png'},
                    ],
                  },
                ],
                'upComingFestivals': [],
              },
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'status': 200, 'data': []}), 200);
      });

      final homeContentSvc = HomeContentService(
        sessionService: SessionService(),
        httpClient: mockClientWithGreetings,
      );

      tester.view.physicalSize = const Size(500, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        LocaleScope(
          controller: localeCtrl,
          child: MaterialApp(
            home: FestivalsScreen(homeContentService: homeContentSvc),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final todaysPostFinder = find.text("Today's Posts");
      final greetingSectionFinder = find.byKey(const Key('category_section_g_home_1'));
      final subcatSectionFinder = find.byKey(const Key('category_section_sub_1'));

      expect(todaysPostFinder, findsOneWidget);
      expect(greetingSectionFinder, findsOneWidget);
      expect(subcatSectionFinder, findsOneWidget);
      expect(find.byIcon(Icons.search_rounded), findsNothing);
      expect(find.byKey(const ValueKey('header_whatsapp_support_btn')), findsOneWidget);
      expect(find.text('Profile'), findsOneWidget);
      expect(find.text('WhatsApp'), findsNothing);

      final todaysY = tester.getTopLeft(todaysPostFinder).dy;
      final greetingY = tester.getTopLeft(greetingSectionFinder).dy;
      final subcatY = tester.getTopLeft(subcatSectionFinder).dy;

      expect(greetingY, greaterThan(todaysY));
      expect(greetingY, lessThan(subcatY));

      // Empty greetings case should not render an empty greetings section
      final parsedEmpty = HomeExploreContent.fromApiResponse({
        'status': 200,
        'data': {
          'showHomeGreetingsFirst': false,
          'greetings': [],
          'upComingFestivals': [],
          'subCategories': [
            {
              '_id': 'sub_1',
              'subcategoryName': 'Trending Posters',
              'priority': 1,
              'images': [
                {'_id': 'simg_1', 'path': '/uploaded/sub/s1.png'},
              ],
            },
          ],
        },
      });
      expect(parsedEmpty.homeGreetings, isEmpty);
      expect(parsedEmpty.showHomeGreetingsFirst, isFalse);
    });

    test('FestivalService.sortNearestComingFirst orders Today and closest upcoming festivals first', () {
      final refNow = DateTime(2026, 12, 8, 14, 0);
      const itemNextMonth = FestivalItem(
        id: 'f_jan',
        name: 'Makarsankranti',
        nameGu: '',
        nameHi: '',
        dateDisplay: '2027-01-14',
        category: 'cultural',
        categoryName: 'Festival',
        imageAsset: '',
        isUpcoming: true,
      );
      const itemTomorrow = FestivalItem(
        id: 'f_tom',
        name: 'Tomorrow Event',
        nameGu: '',
        nameHi: '',
        dateDisplay: '2026-12-09',
        category: 'cultural',
        categoryName: 'Festival',
        imageAsset: '',
        isUpcoming: true,
      );
      const itemToday = FestivalItem(
        id: 'f_today',
        name: 'Today Event',
        nameGu: '',
        nameHi: '',
        dateDisplay: '2026-12-08',
        category: 'cultural',
        categoryName: 'Festival',
        imageAsset: '',
        isUpcoming: false,
      );
      const itemInFourDays = FestivalItem(
        id: 'f_4d',
        name: 'Next Week Event',
        nameGu: '',
        nameHi: '',
        dateDisplay: '2026-12-12',
        category: 'cultural',
        categoryName: 'Festival',
        imageAsset: '',
        isUpcoming: true,
      );
      const itemPast = FestivalItem(
        id: 'f_past',
        name: 'Past Event',
        nameGu: '',
        nameHi: '',
        dateDisplay: '2026-12-01',
        category: 'cultural',
        categoryName: 'Festival',
        imageAsset: '',
        isUpcoming: false,
      );
      const itemNoDate = FestivalItem(
        id: 'f_nodate',
        name: 'No Date',
        nameGu: '',
        nameHi: '',
        dateDisplay: '',
        category: 'cultural',
        categoryName: 'Festival',
        imageAsset: '',
      );

      final sorted = FestivalService.sortNearestComingFirst(
        [itemNextMonth, itemPast, itemNoDate, itemInFourDays, itemToday, itemTomorrow],
        referenceNow: refNow,
      );

      expect(
        sorted.map((f) => f.id).toList(),
        ['f_today', 'f_tom', 'f_4d', 'f_jan', 'f_past', 'f_nodate'],
      );
    });
  });

  group('Greeting region admin properties styling', () {
    testWidgets('applies Akhand font, #051f57 color, fontSize 51, weight 700, and stroke', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 600,
              height: 800,
              child: PosterFrameOverlay(
                frameId: '__regions_only__',
                w: 600,
                h: 800,
                regionBaseWidth: 600,
                regionBaseHeight: 800,
                overrideRegions: [
                  {
                    'id': 'r_bday',
                    'type': 'text',
                    'variableName': 'userName',
                    'x': 10,
                    'y': 70,
                    'width': 80,
                    'height': 15,
                    'defaultText': 'Happy Birthday',
                    'properties': {
                      'fontColor': '#051f57',
                      'fontSize': 51,
                      'fontWeight': 700,
                      'fontFamily': 'Akhand',
                      'textAlign': 'center',
                      'letterSpacing': 1.5,
                      'strokeColor': '#ffffff',
                      'strokeWidth': 2,
                      'textShadow': true,
                    },
                  },
                ],
                customTextValues: {'userName': 'Happy Birthday'},
              ),
            ),
          ),
        ),
      );

      final textFinder = find.text('Happy Birthday');
      expect(textFinder, findsNWidgets(2));
      final fillWidget = tester.widget<Text>(textFinder.last);
      expect(fillWidget.textAlign, TextAlign.center);
      expect(fillWidget.style?.color, const Color(0xFF051F57));
      expect(fillWidget.style?.fontFamily, 'Akhand');
      expect(fillWidget.style?.fontSize, closeTo(51.0, 0.01));
      expect(fillWidget.style?.fontWeight, FontWeight.w700);
      expect(fillWidget.style?.letterSpacing, 1.5);
      expect(fillWidget.style?.shadows, isNotEmpty);

      final strokeWidget = tester.widget<Text>(textFinder.first);
      expect(strokeWidget.style?.foreground?.style, PaintingStyle.stroke);
      expect(strokeWidget.style?.foreground?.color, const Color(0xFFFFFFFF));
    });
  });

  group('Account switching personal frames isolation', () {
    test('clears previous user 3 personal frames on logout and when next user has 0', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final authService = AuthService(preferences: prefs);
      final now = DateTime.now();

      final userWithFrames = UserProfile(
        userId: 'user_a',
        fullName: 'User A',
        username: 'user_a',
        passwordHash: '',
        createdAt: now,
        acceptedLegalTimestamp: now,
        personalFrames: const [
          {
            'id': 'pf1',
            'path': 'https://example.com/pf1.png',
            'frameName': 'PF 1',
            'isPersonalFrame': true,
          },
          {
            'id': 'pf2',
            'path': 'https://example.com/pf2.png',
            'frameName': 'PF 2',
            'isPersonalFrame': true,
          },
          {
            'id': 'pf3',
            'path': 'https://example.com/pf3.png',
            'frameName': 'PF 3',
            'isPersonalFrame': true,
          },
        ],
      );

      PosterFrames.loadPersonalFramesFromUser(userWithFrames);
      expect(
        PosterFrames.list.where((f) => f.isPersonalFrame).length,
        3,
      );

      await authService.logout();
      expect(
        PosterFrames.list.where((f) => f.isPersonalFrame).length,
        0,
      );

      final userWithoutFrames = UserProfile(
        userId: 'user_b',
        fullName: 'User B',
        username: 'user_b',
        passwordHash: '',
        createdAt: now,
        acceptedLegalTimestamp: now,
        personalFrames: const [],
      );

      PosterFrames.loadPersonalFramesFromUser(userWithoutFrames);
      expect(
        PosterFrames.list.where((f) => f.isPersonalFrame).length,
        0,
      );

      // Also verify replacePersonalFrames clears stale frames even if not logged out first.
      PosterFrames.loadPersonalFramesFromUser(userWithFrames);
      expect(PosterFrames.list.where((f) => f.isPersonalFrame).length, 3);
      PosterFrames.replacePersonalFrames(const []);
      expect(PosterFrames.list.where((f) => f.isPersonalFrame).length, 0);
    });
  });

  group('Subcategory video support', () {
    test('parses subcategory videos from images and videos arrays', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'upComingFestivals': [],
              'subCategories': [
                {
                  '_id': 'sub_vid_1',
                  'subcategoryName': 'Daily Video Quotes',
                  'priority': 1,
                  'images': [
                    {
                      '_id': 'img_v1',
                      'path': 'uploaded/image/sub/quote_vid.mp4',
                      'mediaType': 'video',
                    },
                  ],
                  'videos': [
                    {
                      '_id': 'vid_2',
                      'videoUrl': 'uploaded/video/sub/morning.mp4',
                    },
                  ],
                },
              ],
            },
          }),
          200,
        );
      });

      SharedPreferences.setMockInitialValues({});
      final service = HomeContentService(
        sessionService: SessionService(),
        httpClient: client,
      );
      final result = await service.load();
      expect(result.subcategories, hasLength(1));
      final sub = result.subcategories.first;
      expect(sub.images, hasLength(2));
      expect(sub.images[0].isVideo, isTrue);
      expect(sub.images[0].mediaType, 'video');
      expect(sub.images[1].isVideo, isTrue);
      expect(sub.images[1].mediaType, 'video');
    });

    test('resolveMediaUrl strips leaked server filesystem prefix before uploaded/', () {
      final resolved = AppConfigService.instance.resolveMediaUrl(
        '/root/panchayat-admin/panchayatpostbackend/uploaded/video/subcategoryVideos/1797396490557_37118.mp4',
        baseUrlOverride: 'http://panchayat.kparkit.com',
      );
      expect(
        resolved,
        'http://panchayat.kparkit.com/uploaded/video/subcategoryVideos/1797396490557_37118.mp4',
      );
    });
  });
}
