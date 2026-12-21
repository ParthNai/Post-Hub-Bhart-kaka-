import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/features/festivals/data/services/festival_service.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';
import 'package:panchayat_post/features/festivals/presentation/screens/festival_detail_screen.dart';
import 'package:panchayat_post/features/festivals/presentation/screens/festivals_screen.dart';
import 'package:panchayat_post/features/home/data/home_content_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EmptyFestivalService extends FestivalService {
  @override
  Future<List<FestivalItem>> fetchAdminFestivals() async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  ({HomeContentService service, Future<void> loaded}) buildFakeHomeContentService() {
    final completer = Completer<void>();
    final mockClient = MockClient((request) async {
      if (!completer.isCompleted) {
        // Complete on next microtask so caller finishes deserializing before pump
        scheduleMicrotask(() {
          if (!completer.isCompleted) completer.complete();
        });
      }
      return http.Response(
        jsonEncode({
          'data': {
            'subCategories': [
              {
                '_id': 'sub_suvichar',
                'subcategoryName': 'Suvichar Posters',
                'priority': 1,
                'images': [
                  for (var i = 1; i <= 6; i++)
                    {
                      '_id': 'img_s_$i',
                      'path': 'uploaded/image/suvichar_$i.png',
                    },
                ],
              },
              {
                '_id': 'sub_short',
                'subcategoryName': 'Daily Quotes',
                'priority': 2,
                'images': [
                  {'_id': 'img_q_1', 'path': 'uploaded/image/quote_1.png'},
                  {'_id': 'img_q_2', 'path': 'uploaded/image/quote_2.png'},
                ],
              },
            ],
            'upComingFestivals': [],
            'greetings': [
              {
                '_id': 'greet_morning',
                'greetingName': 'Good Morning',
                'images': [
                  for (var i = 1; i <= 5; i++)
                    {
                      '_id': 'img_g_$i',
                      'path': 'uploaded/image/morning_$i.png',
                    },
                ],
              },
            ],
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    return (
      service: HomeContentService(
        sessionService: SessionService(),
        httpClient: mockClient,
      ),
      loaded: completer.future,
    );
  }

  Widget wrapScreen({
    required HomeContentService homeContentService,
    required Size size,
    RouteFactory? onGenerateRoute,
  }) {
    return LocaleScope(
      controller: LocaleController(initialLanguage: 'en'),
      child: MaterialApp(
        onGenerateRoute: onGenerateRoute,
        home: MediaQuery(
          data: MediaQueryData(size: size),
          child: FestivalsScreen(
            festivalService: _EmptyFestivalService(),
            homeContentService: homeContentService,
          ),
        ),
      ),
    );
  }

  testWidgets(
    'renders home categories in circular tiles matching Today\'s Festival, caps to one line, and shows View More when overflowing',
    (tester) async {
      const size = Size(390, 844);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final fake = buildFakeHomeContentService();
      addTearDown(fake.service.dispose);

      await tester.pumpWidget(wrapScreen(
        homeContentService: fake.service,
        size: size,
      ));
      await tester.runAsync(() async {
        await fake.loaded;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();

      // Category titles render cleanly (and no top-bar notification bell icon)
      expect(find.byIcon(Icons.notifications_none_rounded), findsNothing);
      expect(find.text('Suvichar Posters'), findsOneWidget);
      expect(find.text('Daily Quotes'), findsOneWidget);
      expect(find.text('Good Morning'), findsOneWidget);

      // View More appears for sections exceeding one line (6 > 4 and 5 > 4),
      // and is omitted when all items fit on one line (2 <= 4).
      expect(find.byKey(const Key('view_more_sub_suvichar')), findsOneWidget);
      expect(find.byKey(const Key('view_more_greet_morning')), findsOneWidget);
      expect(find.byKey(const Key('view_more_sub_short')), findsNothing);

      // Verify only 4 circular items fit on a 390px line for Suvichar Posters
      final suvicharCircles = find.descendant(
        of: find.byKey(const Key('category_section_sub_suvichar')),
        matching: find.byType(ClipOval),
      );
      expect(suvicharCircles, findsNWidgets(4));

      // Tapping View More opens modal sheet showing all 6 posters
      await tester.ensureVisible(
        find.byKey(const Key('view_more_sub_suvichar')),
      );
      await tester.tap(find.byKey(const Key('view_more_sub_suvichar')));
      await tester.pumpAndSettle();

      // Bottom sheet displays header & 2-column GridView with all 6 posters
      final sheetGrid = find.descendant(
        of: find.byType(DraggableScrollableSheet),
        matching: find.byType(GridView),
      );
      expect(sheetGrid, findsOneWidget);
      final sheetImages = find.descendant(
        of: sheetGrid,
        matching: find.byType(Image),
      );
      expect(sheetImages, findsNWidgets(6));
    },
  );

  testWidgets(
    'fits more circular items in one line on wider viewports and hides View More when all fit',
    (tester) async {
      // Width 620 -> available 588 -> ((588 + 12) / (76 + 12)) = 6 items fit
      const wideSize = Size(620, 900);
      tester.view.physicalSize = wideSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final fake = buildFakeHomeContentService();
      addTearDown(fake.service.dispose);

      String? navigatedRoute;
      Map<String, dynamic>? navigatedArgs;

      await tester.pumpWidget(wrapScreen(
        homeContentService: fake.service,
        size: wideSize,
        onGenerateRoute: (settings) {
          navigatedRoute = settings.name;
          navigatedArgs = settings.arguments as Map<String, dynamic>?;
          return MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Editor')),
          );
        },
      ));
      await tester.runAsync(() async {
        await fake.loaded;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();

      // All 6 items in Suvichar Posters and all 5 in Good Morning fit on 620px width
      expect(find.byKey(const Key('view_more_sub_suvichar')), findsNothing);
      expect(find.byKey(const Key('view_more_greet_morning')), findsNothing);

      // Tapping second item in Suvichar Posters opens FestivalDetail with all siblings
      final secondSuvicharCircle = find.descendant(
        of: find.byKey(const Key('category_section_sub_suvichar')),
        matching: find.byType(ClipOval),
      ).at(1);

      await tester.ensureVisible(secondSuvicharCircle);
      await tester.tap(secondSuvicharCircle);
      await tester.pumpAndSettle();

      expect(navigatedRoute, AppRoutes.festivalDetail);
      expect(navigatedArgs?['subCategoryId'], 'sub_suvichar');
      expect(navigatedArgs?['imageId'], 'img_s_2');
      expect(navigatedArgs?['autoOpenFirstTemplate'], isTrue);

      final passedFestival = navigatedArgs?['festival'] as FestivalItem?;
      expect(passedFestival, isNotNull);
      expect(passedFestival!.templateCount, 6);
      expect(passedFestival.posterTemplates, hasLength(6));
      expect(passedFestival.posterTemplates.first.imageId, 'img_s_2');
      expect(
        passedFestival.posterTemplates.map((t) => t.imageId).toList(),
        ['img_s_2', 'img_s_1', 'img_s_3', 'img_s_4', 'img_s_5', 'img_s_6'],
      );
    },
  );

  testWidgets(
    'FestivalDetailScreen renders all sibling subcategory posts instead of only the selected one',
    (tester) async {
      const size = Size(390, 844);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final fake = buildFakeHomeContentService();
      addTearDown(fake.service.dispose);

      Map<String, dynamic>? capturedArgs;

      await tester.pumpWidget(wrapScreen(
        homeContentService: fake.service,
        size: size,
        onGenerateRoute: (settings) {
          if (settings.name == AppRoutes.festivalDetail) {
            capturedArgs = settings.arguments as Map<String, dynamic>?;
            return MaterialPageRoute<void>(
              settings: RouteSettings(
                name: AppRoutes.festivalDetail,
                arguments: {
                  ...?capturedArgs,
                  // Open detail page without auto-opening sheet so grid is immediately visible
                  'autoOpenFirstTemplate': false,
                },
              ),
              builder: (_) => const FestivalDetailScreen(),
            );
          }
          return null;
        },
      ));
      await tester.runAsync(() async {
        await fake.loaded;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();

      final firstSuvicharCircle = find.descendant(
        of: find.byKey(const Key('category_section_sub_suvichar')),
        matching: find.byType(ClipOval),
      ).first;

      await tester.ensureVisible(firstSuvicharCircle);
      await tester.tap(firstSuvicharCircle);
      await tester.pumpAndSettle();

      for (var i = 1; i <= 6; i++) {
        expect(
          find.byKey(ValueKey('poster_card_subcat_sub_suvichar_img_s_$i')),
          findsOneWidget,
        );
      }
    },
  );

  for (final phoneSize in const [Size(360, 640), Size(320, 640)]) {
    testWidgets(
      'fits 4 circular items cleanly on one line at ${phoneSize.width.toInt()}px phone width',
      (tester) async {
        tester.view.physicalSize = phoneSize;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final fake = buildFakeHomeContentService();
        addTearDown(fake.service.dispose);

        await tester.pumpWidget(wrapScreen(
          homeContentService: fake.service,
          size: phoneSize,
        ));
        await tester.runAsync(() async {
          await fake.loaded;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('view_more_sub_suvichar')), findsOneWidget);
        expect(find.byKey(const Key('view_more_greet_morning')), findsOneWidget);

        final suvicharCircles = find.descendant(
          of: find.byKey(const Key('category_section_sub_suvichar')),
          matching: find.byType(ClipOval),
        );
        expect(suvicharCircles, findsNWidgets(4));
      },
    );
  }

  testWidgets(
    'Buy Frames sheet grid card renders without RenderFlex overflow on 356px screen with long price and Order on WhatsApp label',
    (tester) async {
      const size = Size(356, 640);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: size),
            child: Scaffold(
              body: buildBuyFramesSheetForTest(
                initialFrameStore: {
                  'popupTitle': 'Buy Frames',
                  'popupSubtitle': 'Premium election & personal frames',
                  'buyButtonLabel': 'Order on WhatsApp',
                  'activeItems': [
                    {
                      'title': 'Premium Political Campaign Golden Frame Style',
                      'price': '1999',
                      'badge': 'BESTSELLER EDITION',
                      'description': 'High resolution custom portrait frame',
                      'imageUrl': '',
                    },
                    {
                      'title': 'Election Special VIP Frame',
                      'price': '499',
                      'badge': 'POPULAR',
                      'description': 'Custom design ready in 24h',
                      'imageUrl': '',
                    },
                  ],
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Order on WhatsApp'), findsNWidgets(2));
      expect(find.text('\u20B91999'), findsOneWidget);
      expect(find.textContaining('â‚¹'), findsNothing);
      expect(find.text('Premium Political Campaign Golden Frame Style'), findsOneWidget);
    },
  );

  test(
    'buildBuyFrameOrderMessage sends frame title without leaking raw imageUrl',
    () {
      final msg = buildBuyFrameOrderMessage(
        template:
            'Hi! I want to order "{{frameTitle}}" (\u20B9{{price}}). My ID: #{{uniqueId}} {{imageUrl}}',
        item: {
          '_id': 'frame_77',
          'title': 'Royal Gold Frame',
          'price': '499',
          'imageUrl': 'https://panchayat.kparkit.com/uploaded/paid/frame_77.png',
        },
        uniqueId: 'USER42',
      );

      expect(msg, contains('Royal Gold Frame'));
      expect(msg, contains('499'));
      expect(msg, contains('#USER42'));
      expect(msg, isNot(contains('frame_77.png')));
      expect(msg, isNot(contains('http')));
    },
  );

  test('kClientWebsiteUrl points to egrampanchayat.in', () {
    expect(kClientWebsiteUrl, 'https://egrampanchayat.in/');
  });

  testWidgets(
    'shows hero, Today\'s Posts, and category skeleton loaders instead of blank screen while Home content is loading',
    (tester) async {
      const size = Size(390, 844);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final gate = Completer<void>();
      final pendingClient = MockClient((request) async {
        await gate.future;
        return http.Response(
          jsonEncode({
            'data': {
              'subCategories': [
                {
                  '_id': 'sub_loaded',
                  'subcategoryName': 'Loaded Category',
                  'images': [
                    {'_id': 'img_1', 'path': 'uploaded/image/loaded_1.png'},
                  ],
                },
              ],
              'upComingFestivals': [],
              'greetings': [],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final pendingSvc = HomeContentService(
        sessionService: SessionService(),
        httpClient: pendingClient,
      );
      addTearDown(pendingSvc.dispose);

      await tester.pumpWidget(
        wrapScreen(homeContentService: pendingSvc, size: size),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const ValueKey('home_hero_loader')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('home_today_posts_loader')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('home_categories_loader')),
        findsOneWidget,
      );
      expect(find.text('No festivals found'), findsNothing);

      gate.complete();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('home_hero_loader')), findsNothing);
      expect(
        find.byKey(const ValueKey('home_today_posts_loader')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('home_categories_loader')),
        findsNothing,
      );
      expect(find.text('Loaded Category'), findsOneWidget);
    },
  );

  testWidgets(
    'FestivalDetailScreen shows template loaders while subcategory templates are loading',
    (tester) async {
      const size = Size(390, 844);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final gate = Completer<void>();
      final client = MockClient((request) async {
        if (request.url.path == '/api/category/subcategory') {
          await gate.future;
          return http.Response(
            jsonEncode({
              'data': {
                'images': [
                  {'_id': 'sub_1', 'path': 'uploaded/image/sub_1.png'},
                  {'_id': 'sub_2', 'path': 'uploaded/image/sub_2.png'},
                ],
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 404);
      });

      const subCatFestival = FestivalItem(
        id: 'subcat_123',
        name: 'Quotes',
        nameGu: 'Quotes',
        nameHi: 'Quotes',
        dateDisplay: '',
        category: 'custom',
        categoryName: 'Quotes',
        imageAsset: '',
        templateCount: 0,
        posterTemplates: [],
      );

      await tester.pumpWidget(
        LocaleScope(
          controller: LocaleController(initialLanguage: 'en'),
          child: MaterialApp(
            onGenerateRoute: (settings) => MaterialPageRoute(
              settings: const RouteSettings(
                name: AppRoutes.festivalDetail,
                arguments: {
                  'festival': subCatFestival,
                  'subCategoryId': '123',
                },
              ),
              builder: (_) => FestivalDetailScreen(
                imageEditorClient: client,
                authTokenProvider: () async => null,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.byKey(const ValueKey('festival_templates_loader')),
        findsOneWidget,
      );

      gate.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('festival_templates_loader')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('poster_card_subcat_123_sub_1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('poster_card_subcat_123_sub_2')),
        findsOneWidget,
      );
    },
  );
}
