import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';
import 'package:panchayat_post/features/festivals/presentation/screens/festival_detail_screen.dart';

const _testFrame = PosterFrameDef(
  id: 'test_personal_frame',
  name: 'Test frame',
  previewColor: Colors.transparent,
  imageUrl: 'data:image/gif;base64,R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs=',
  isPersonalFrame: true,
);

const _testAdminPhotoFrame = PosterFrameDef(
  id: 'test_gold_frame',
  name: 'Gold VIP test frame',
  previewColor: Colors.amber,
  imageUrl: 'data:image/gif;base64,R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs=',
  regions: [
    {
      'type': 'image',
      'variableName': 'userPhoto',
      'x': 10.0,
      'y': 10.0,
      'width': 80.0,
      'height': 80.0,
      'properties': {'photoShape': 'circle', 'fit': 'cover'},
    },
  ],
);

void _configureViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
}

Widget buildTestableFestivalDetailScreen({
  Size size = const Size(390, 844),
  LocaleController? localeController,
  FestivalItem? festival,
  http.Client? imageEditorClient,
  Future<String?> Function()? authTokenProvider,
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
        child: FestivalDetailScreen(
          festival: festival ?? _testFestival(),
          imageEditorClient: imageEditorClient,
          authTokenProvider: authTokenProvider,
        ),
      ),
    ),
  );
}

FestivalItem _testFestival({
  String id = 'fest_navratri',
  String name = 'Navratri',
  String category = 'hindu',
  String categoryName = 'Hindu Festivals',
  String dateDisplay = '22 Oct – 30 Oct',
  String? greetingId,
  List<FestivalPosterTemplate>? templates,
}) {
  return FestivalItem(
    id: id,
    name: name,
    nameGu: name,
    nameHi: name,
    dateDisplay: dateDisplay,
    category: category,
    categoryName: categoryName,
    imageAsset: '',
    isUpcoming: true,
    description: 'Celebrate $name with joyful greetings.',
    greetingId: greetingId,
    posterTemplates:
        templates ??
        const [
          FestivalPosterTemplate(
            id: 'navratri_shubh',
            title: 'શુભ નવરાત્રી',
            imageAsset: '',
          ),
          FestivalPosterTemplate(
            id: 'navratri_happy',
            title: 'Happy Navratri',
            imageAsset: '',
          ),
          FestivalPosterTemplate(
            id: 'navratri_garba',
            title: 'Garba Night',
            imageAsset: '',
          ),
          FestivalPosterTemplate(
            id: 'navratri_jay_mataji',
            title: 'જય માતાજી',
            imageAsset: '',
          ),
        ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocaleController englishController;
  late List<PosterFrameDef> originalFrames;

  setUp(() {
    englishController = LocaleController(initialLanguage: 'en');
    originalFrames = PosterFrames.list;
    PosterFrames.list = [
      originalFrames.firstWhere((frame) => frame.id == 'none'),
      _testFrame,
    ];
  });

  tearDown(() {
    PosterFrames.list = originalFrames;
  });

  test(
    'Greeting region placement scales against source artwork dimensions',
    () {
      final region = <String, dynamic>{
        'type': 'image',
        'title': 'Recipient Photo',
        'variableName': 'userPhoto',
        'x': 300.0,
        'y': 360.0,
        'width': 270.0,
        'height': 360.0,
      };
      final regionPosition =
          PosterFrameOverlay(frameId: '__regions_only__', w: 300.0, h: 400.0)
                  .buildRegionWidgets(
                    [region],
                    baseWidth: 1080.0,
                    baseHeight: 1440.0,
                  )
                  .single
              as Positioned;
      expect(regionPosition.left, closeTo(300.0 / 1080.0 * 300.0, 0.001));
      expect(regionPosition.top, closeTo(360.0 / 1440.0 * 400.0, 0.001));
      expect(regionPosition.width, closeTo(270.0 / 1080.0 * 300.0, 0.001));
      expect(regionPosition.height, closeTo(360.0 / 1440.0 * 400.0, 0.001));
    },
  );

  testWidgets('renders current festival details and poster controls', (
    tester,
  ) async {
    _configureViewport(tester);

    await tester.pumpWidget(
      buildTestableFestivalDetailScreen(localeController: englishController),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('festival_detail_back_button')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('festival_detail_title')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('festival_detail_notification_button')),
      findsNothing,
    );
    expect(find.byIcon(Icons.notifications_none_rounded), findsNothing);
    expect(
      find.byKey(const ValueKey('festival_detail_profile_avatar')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('festival_detail_hero_name')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('view_all_posters_button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('poster_card_navratri_shubh')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('poster_card_navratri_happy')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('poster_card_navratri_garba')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('poster_card_navratri_jay_mataji')),
      findsOneWidget,
    );
  });

  testWidgets('renders the supplied festival and its templates', (
    tester,
  ) async {
    _configureViewport(tester);
    const diwali = FestivalItem(
      id: 'fest_diwali',
      name: 'Diwali',
      nameGu: 'દિવાળી',
      nameHi: 'दिवाली',
      dateDisplay: '12 Nov – 20 Nov',
      category: 'hindu',
      categoryName: 'Hindu Festivals',
      imageAsset: '',
      isUpcoming: true,
      description: 'Celebrate Diwali with joyful lights and greetings.',
      posterTemplates: [
        FestivalPosterTemplate(
          id: 'diwali_happy',
          title: 'Happy Diwali',
          imageAsset: '',
        ),
        FestivalPosterTemplate(
          id: 'diwali_shubh',
          title: 'શુભ દીપાવલી',
          imageAsset: '',
        ),
      ],
    );

    await tester.pumpWidget(
      buildTestableFestivalDetailScreen(
        localeController: englishController,
        festival: diwali,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('poster_card_diwali_happy')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('poster_card_diwali_shubh')),
      findsOneWidget,
    );
    final firstCardSize = tester.getSize(
      find.byKey(const ValueKey('poster_card_diwali_happy')),
    );
    expect(
      firstCardSize.width / firstCardSize.height,
      closeTo(1.5 / 2.0, 0.01),
    );
  });

  testWidgets(
    'festival poster and daily shot editor renders frame overlay and frame selector',
    (tester) async {
      _configureViewport(tester);
      await tester.pumpWidget(
        buildTestableFestivalDetailScreen(localeController: englishController),
      );
      await tester.pumpAndSettle();

      final posterCard = find.byKey(
        const ValueKey('poster_card_navratri_shubh'),
      );
      await tester.ensureVisible(posterCard);
      await tester.pumpAndSettle();
      await tester.tap(posterCard);
      await tester.pumpAndSettle();

      expect(find.byType(PosterFrameOverlay), findsWidgets);
      expect(find.textContaining('Choose Frame'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('sheet_frame_selector_list')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sheet_download_poster_btn')),
        findsOneWidget,
      );

      // Initially renders the available personal frame overlay, and switching to None/back updates it
      expect(
        find.byKey(const ValueKey('sheet_frame_overlay_test_personal_frame')),
        findsOneWidget,
      );
      final noneOption = find.byKey(const ValueKey('sheet_frame_option_none'));
      await tester.ensureVisible(noneOption);
      await tester.pumpAndSettle();
      await tester.tap(noneOption);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('sheet_frame_overlay_test_personal_frame')),
        findsNothing,
      );

      final personalOption = find.byKey(
        const ValueKey('sheet_frame_option_test_personal_frame'),
      );
      await tester.tap(personalOption);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('sheet_frame_overlay_test_personal_frame')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'daily shot route arguments open directly into customizer with frame selector',
    (tester) async {
      _configureViewport(tester);
      await tester.pumpWidget(
        LocaleScope(
          controller: englishController,
          child: MaterialApp(
            routes: {
              AppRoutes.festivalDetail: (_) => const FestivalDetailScreen(),
            },
            home: Builder(
              builder: (btnCtx) => ElevatedButton(
                key: const ValueKey('open_daily_shot'),
                onPressed: () {
                  Navigator.of(btnCtx).pushNamed(
                    AppRoutes.festivalDetail,
                    arguments: const {
                      'title': 'Daily Suvichar',
                      'imageAsset': 'assets/images/home_template_suvichar.png',
                      'isEditable': true,
                      'autoOpenFirstTemplate': true,
                      'subCategoryId': 'subcat-daily-1',
                    },
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open_daily_shot')));
      await tester.pumpAndSettle();

      expect(find.text('Daily Suvichar'), findsWidgets);
      expect(find.textContaining('Choose Frame'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('sheet_frame_selector_list')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'subcategory editor sends Bearer token to /api/imageeditor and loads returned personal frame',
    (tester) async {
      _configureViewport(tester);
      final requests = <http.BaseRequest>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/api/imageeditor') {
          return http.Response(
            jsonEncode({
              'data': {
                'personalFrames': [
                  {
                    '_id': 'suvichar-personal-99',
                    'path': 'uploaded/image/frames/suvichar_99.png',
                    'frameName': 'Suvichar Gold Frame',
                    'regions': [],
                  },
                ],
                'frames': [],
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 404);
      });

      await tester.pumpWidget(
        LocaleScope(
          controller: englishController,
          child: MaterialApp(
            routes: {
              AppRoutes.festivalDetail: (_) => FestivalDetailScreen(
                imageEditorClient: client,
                authTokenProvider: () async => 'suvichar-jwt',
              ),
            },
            home: Builder(
              builder: (btnCtx) => ElevatedButton(
                key: const ValueKey('open_suvichar_auth'),
                onPressed: () {
                  Navigator.of(btnCtx).pushNamed(
                    AppRoutes.festivalDetail,
                    arguments: const {
                      'title': 'Suvichar',
                      'imageAsset': 'assets/images/home_template_suvichar.png',
                      'isEditable': true,
                      'autoOpenFirstTemplate': true,
                      'subCategoryId': 'subcat-suvichar-1',
                      'imageId': 'img-suvichar-99',
                    },
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open_suvichar_auth')));
      await tester.pumpAndSettle();

      final editorReq = requests.singleWhere(
        (r) => r.url.path == '/api/imageeditor',
      );
      expect(editorReq.headers['Authorization'], 'Bearer suvichar-jwt');
      expect(
        editorReq.url.queryParameters['subCategoryId'],
        'subcat-suvichar-1',
      );
      expect(editorReq.url.queryParameters['imageId'], 'img-suvichar-99');
      expect(
        find.byKey(const ValueKey('sheet_frame_option_suvichar-personal-99')),
        findsOneWidget,
      );
    },
  );

  testWidgets('view all posters displays confirmation', (tester) async {
    _configureViewport(tester);
    await tester.pumpWidget(
      buildTestableFestivalDetailScreen(localeController: englishController),
    );
    await tester.pumpAndSettle();

    final viewAll = find.byKey(const ValueKey('view_all_posters_button'));
    await tester.ensureVisible(viewAll);
    await tester.pumpAndSettle();
    await tester.tap(viewAll);
    await tester.pump();

    expect(
      find.text('Showing all available festival templates'),
      findsOneWidget,
    );
  });

  testWidgets('greeting card image region opens recipient photo picker', (
    tester,
  ) async {
    _configureViewport(tester);
    const greetingId = '66890efd6a416e78453742a0';
    const imageId = 'greeting-card-image-1';
    const photoRegion = {
      'x': 52.42,
      'y': 30.16,
      'width': 40.63,
      'height': 37.89,
      'type': 'image',
      'title': 'User Photo',
      'variableName': 'userPhoto',
      'properties': {
        'photoShape': 'rounded',
        'borderColor': '#FFFFFF',
        'borderWidth': 2,
      },
    };
    final requests = <http.BaseRequest>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/api/imageeditor') {
        return http.Response(
          jsonEncode({
            'data': {
              'images': [
                {
                  '_id': imageId,
                  'path': 'uploaded/image/subcategoryImages/card.png',
                  'greetingId': greetingId,
                  'regions': [photoRegion],
                  'photoRegion': photoRegion,
                },
              ],
            },
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    final greeting = _testFestival(
      id: 'greeting_$greetingId',
      name: 'Birthday',
      category: 'greetings',
      categoryName: 'Greetings',
      greetingId: greetingId,
      templates: const [
        FestivalPosterTemplate(
          id: 'greeting_card',
          title: 'Birthday',
          imageAsset: '',
          greetingId: greetingId,
          imageId: imageId,
        ),
      ],
    );

    await tester.pumpWidget(
      buildTestableFestivalDetailScreen(
        localeController: englishController,
        festival: greeting,
        imageEditorClient: client,
        authTokenProvider: () async => 'test-jwt',
      ),
    );
    await tester.pumpAndSettle();
    final posterCard = find.byKey(const ValueKey('poster_card_greeting_card'));
    await tester.ensureVisible(posterCard);
    await tester.pumpAndSettle();
    await tester.tap(posterCard);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('sheet_download_poster_btn')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('greeting_recipient_photo_action')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('sheet_frame_selector_list')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('sheet_frame_overlay_test_personal_frame')),
      findsNothing,
    );
    final greetingFrameOption = find.byKey(
      const ValueKey('sheet_frame_option_test_personal_frame'),
    );
    await tester.ensureVisible(greetingFrameOption);
    await tester.tap(greetingFrameOption);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('sheet_frame_overlay_test_personal_frame')),
      findsOneWidget,
    );
    expect(find.text("Add Person's Photo"), findsWidgets);
    final recipientSlotContainers = tester.widgetList<Container>(
      find.ancestor(
        of: find.text("Add Person's Photo").first,
        matching: find.byType(Container),
      ),
    );
    expect(
      recipientSlotContainers.where(
        (container) =>
            container.decoration is BoxDecoration &&
            (container.decoration as BoxDecoration).border != null,
      ),
      isEmpty,
    );
    final imageEditorRequest = requests.singleWhere(
      (request) => request.url.path == '/api/imageeditor',
    );
    expect(imageEditorRequest.url.queryParameters['greetingId'], greetingId);
    expect(imageEditorRequest.url.queryParameters['imageId'], imageId);
    expect(imageEditorRequest.headers['Authorization'], 'Bearer test-jwt');

    await tester.tap(
      find.byKey(const ValueKey('greeting_recipient_photo_action')),
    );
    await tester.pumpAndSettle();
    expect(find.text('કેમેરાથી ફોટો પાડો (Camera)'), findsOneWidget);
    expect(find.text('ગેલેરીમાંથી પસંદ કરો (Gallery)'), findsOneWidget);
  });

  testWidgets('image-editor greeting details also match the card by path', (
    tester,
  ) async {
    _configureViewport(tester);
    const greetingId = 'path-matched-greeting';
    const imagePath =
        'https://cdn.example.test/uploaded/image/subcategoryImages/path-card.png';
    const region = {
      'x': 52.42,
      'y': 30.16,
      'width': 40.63,
      'height': 37.89,
      'type': 'image',
      'variableName': 'userPhoto',
    };
    final requests = <http.BaseRequest>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(
        jsonEncode({
          'data': {
            'images': [
              {
                '_id': 'response-card-id',
                'path': 'uploaded/image/subcategoryImages/path-card.png',
                'regions': [region],
                'photoRegion': region,
              },
            ],
          },
        }),
        200,
      );
    });
    final greeting = _testFestival(
      id: 'greeting_path_match',
      name: 'Path-matched greeting',
      category: 'greetings',
      categoryName: 'Greetings',
      greetingId: greetingId,
      templates: const [
        FestivalPosterTemplate(
          id: 'path_matched_card',
          title: 'Path-matched greeting',
          imageAsset: imagePath,
          greetingId: greetingId,
        ),
      ],
    );

    await tester.pumpWidget(
      buildTestableFestivalDetailScreen(
        localeController: englishController,
        festival: greeting,
        imageEditorClient: client,
        authTokenProvider: () async => 'test-jwt',
      ),
    );
    await tester.pumpAndSettle();
    final posterCard = find.byKey(
      const ValueKey('poster_card_path_matched_card'),
    );
    await tester.ensureVisible(posterCard);
    await tester.pumpAndSettle();
    await tester.tap(posterCard);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey('sheet_download_poster_btn')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('greeting_recipient_photo_action')),
      findsOneWidget,
    );
    final editorRequest = requests.singleWhere(
      (request) => request.url.path == '/api/imageeditor',
    );
    expect(editorRequest.url.queryParameters['greetingId'], greetingId);
    expect(editorRequest.url.queryParameters.containsKey('imageId'), isFalse);
    expect(editorRequest.headers['Authorization'], 'Bearer test-jwt');
  });

  testWidgets(
    'greeting cards without admin text regions do not add a default name field',
    (tester) async {
      _configureViewport(tester);
      final greeting = _testFestival(
        id: 'greeting_empty',
        name: 'Greeting without photo',
        category: 'greetings',
        categoryName: 'Greetings',
        greetingId: 'greeting-id',
        templates: const [
          FestivalPosterTemplate(
            id: 'greeting_no_photo',
            title: 'Greeting without photo',
            imageAsset: 'https://cdn.example.test/greeting-without-regions.png',
            greetingId: 'greeting-id',
            imageId: 'greeting-image-id',
            regions: [],
          ),
        ],
      );

      final requests = <Uri>[];
      final client = MockClient((request) async {
        requests.add(request.url);
        if (request.url.path == '/api/imageeditor') {
          return http.Response(
            jsonEncode({
              'data': {
                'images': [
                  {
                    '_id': 'greeting-image-id',
                    'path': 'greeting-without-regions.png',
                    'regions': [],
                  },
                ],
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });
      await tester.pumpWidget(
        buildTestableFestivalDetailScreen(
          localeController: englishController,
          festival: greeting,
          imageEditorClient: client,
          authTokenProvider: () async => 'test-jwt',
        ),
      );
      await tester.pumpAndSettle();
      final posterCard = find.byKey(
        const ValueKey('poster_card_greeting_no_photo'),
      );
      await tester.ensureVisible(posterCard);
      await tester.pumpAndSettle();
      await tester.tap(posterCard);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('sheet_download_poster_btn')),
        findsOneWidget,
      );
      expect(requests, isNotEmpty);
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('greeting_recipient_photo_action')),
        findsOneWidget,
      );
      expect(find.text("Add Person's Photo"), findsWidgets);
      expect(
        find.byKey(const ValueKey('greeting_text_input_name')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('greeting_text_fields_section')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('sheet_frame_selector_list')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sheet_frame_overlay_test_personal_frame')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Greeting and frame photos have independent adjustment transforms',
    (tester) async {
      _configureViewport(tester);
      PosterFrames.list = [...PosterFrames.list, _testAdminPhotoFrame];
      final greeting = _testFestival(
        id: 'greeting_independent_adjust',
        name: 'Birthday',
        category: 'greetings',
        categoryName: 'Greetings',
        greetingId: 'independent-adjust-id',
        templates: const [
          FestivalPosterTemplate(
            id: 'greeting_independent_adjust_template',
            title: 'Birthday',
            imageAsset: '',
            greetingId: 'independent-adjust-id',
            regions: [
              {
                'type': 'image',
                'title': 'Recipient Photo',
                'variableName': 'userPhoto',
                'isGreetingPhotoRegion': true,
                'x': 108.0,
                'y': 144.0,
                'width': 324.0,
                'height': 432.0,
                'properties': {'photoShape': 'circle'},
              },
              {
                'type': 'text',
                'title': 'Name',
                'variableName': 'userName',
                'x': 108.0,
                'y': 1008.0,
                'width': 864.0,
                'height': 72.0,
                'properties': {'fontSize': 56.0},
              },
              {
                'type': 'text',
                'title': 'Admin Message',
                'variableName': 'adminMessage',
                'x': 108.0,
                'y': 900.0,
                'width': 864.0,
                'height': 72.0,
                'properties': {'fontSize': 48.0},
              },
            ],
            imageWidth: 1080.0,
            imageHeight: 1440.0,
          ),
        ],
      );

      await tester.pumpWidget(
        buildTestableFestivalDetailScreen(
          localeController: englishController,
          festival: greeting,
        ),
      );
      await tester.pumpAndSettle();
      final posterCard = find.byKey(
        const ValueKey('poster_card_greeting_independent_adjust_template'),
      );
      await tester.ensureVisible(posterCard);
      await tester.tap(posterCard);
      await tester.pumpAndSettle();

      final frameOption = find.byKey(
        const ValueKey('sheet_frame_option_test_gold_frame'),
      );
      await tester.ensureVisible(frameOption);
      await tester.tap(frameOption);
      await tester.pumpAndSettle();

      final greetingTarget = find.byKey(
        const ValueKey('greeting_adjust_target_recipient'),
      );
      final frameTarget = find.byKey(
        const ValueKey('greeting_adjust_target_frame'),
      );
      expect(greetingTarget, findsOneWidget);
      expect(frameTarget, findsOneWidget);
      expect(
        find.byKey(const ValueKey('greeting_text_input_userName')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('greeting_text_input_adminMessage')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('greeting_text_input_name')),
        findsNothing,
      );
      final greetingRegionOverlay = tester.widget<PosterFrameOverlay>(
        find.byKey(
          const ValueKey(
            'greeting_regions_greeting_independent_adjust_template',
          ),
        ),
      );
      expect(greetingRegionOverlay.regionBaseWidth, 1080.0);
      expect(greetingRegionOverlay.regionBaseHeight, 1440.0);

      await tester.ensureVisible(frameTarget);
      await tester.pumpAndSettle();
      await tester.tap(frameTarget);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sheet_photo_zoom_in_btn')));
      await tester.pumpAndSettle();

      var greetingOverlay = tester.widget<PosterFrameOverlay>(
        find.byKey(
          const ValueKey(
            'greeting_regions_greeting_independent_adjust_template',
          ),
        ),
      );
      var frameOverlay = tester.widget<PosterFrameOverlay>(
        find.byKey(const ValueKey('sheet_frame_overlay_test_gold_frame')),
      );
      expect(greetingOverlay.photoTransform.scale, closeTo(1.0, 0.001));
      expect(frameOverlay.photoTransform.scale, closeTo(1.15, 0.001));

      await tester.ensureVisible(greetingTarget);
      await tester.pumpAndSettle();
      await tester.tap(greetingTarget);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sheet_photo_zoom_in_btn')));
      await tester.pumpAndSettle();
      greetingOverlay = tester.widget<PosterFrameOverlay>(
        find.byKey(
          const ValueKey(
            'greeting_regions_greeting_independent_adjust_template',
          ),
        ),
      );
      frameOverlay = tester.widget<PosterFrameOverlay>(
        find.byKey(const ValueKey('sheet_frame_overlay_test_gold_frame')),
      );
      expect(greetingOverlay.photoTransform.scale, closeTo(1.15, 0.001));
      expect(frameOverlay.photoTransform.scale, closeTo(1.15, 0.001));
    },
  );

  testWidgets('greeting text-size slider stays within its maximum', (
    tester,
  ) async {
    _configureViewport(tester);
    final greeting = _testFestival(
      id: 'greeting_scale',
      name: 'Greeting scale',
      category: 'greetings',
      greetingId: 'greeting-scale-id',
      templates: const [
        FestivalPosterTemplate(
          id: 'greeting_scale_template',
          title: 'Greeting scale',
          imageAsset: '',
          greetingId: 'greeting-scale-id',
          regions: [
            {'type': 'text', 'key': 'recipient_name', 'label': 'Name'},
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      buildTestableFestivalDetailScreen(
        localeController: englishController,
        festival: greeting,
      ),
    );
    await tester.pumpAndSettle();
    final posterCard = find.byKey(
      const ValueKey('poster_card_greeting_scale_template'),
    );
    await tester.ensureVisible(posterCard);
    await tester.tap(posterCard);
    await tester.pumpAndSettle();

    final sliderFinder = find.byKey(
      const ValueKey('greeting_text_size_slider'),
    );
    expect(sliderFinder, findsOneWidget);
    await tester.ensureVisible(sliderFinder);
    await tester.pumpAndSettle();
    await tester.drag(sliderFinder, const Offset(1000, 0));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tester.widget<Slider>(sliderFinder).value, lessThanOrEqualTo(1.8));
    expect(find.text('180%'), findsOneWidget);
  });

  testWidgets('responsive layout has no overflow on phone and tablet sizes', (
    tester,
  ) async {
    for (final size in [
      const Size(360, 640),
      const Size(390, 844),
      const Size(412, 915),
      const Size(768, 1024),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        buildTestableFestivalDetailScreen(
          size: size,
          localeController: englishController,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('festival_detail_title')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('festival_detail_hero_name')),
        findsNothing,
      );
    }

    addTearDown(tester.view.resetPhysicalSize);
  });

  testWidgets(
    'editor photo adjust bar supports zoom out, zoom in, and reset for user photo inside frame',
    (tester) async {
      _configureViewport(tester);
      PosterFrames.list = [...PosterFrames.list, _testAdminPhotoFrame];

      await tester.pumpWidget(
        buildTestableFestivalDetailScreen(localeController: englishController),
      );
      await tester.pumpAndSettle();

      final firstPoster = find.byKey(
        const ValueKey('poster_card_navratri_shubh'),
      );
      await tester.ensureVisible(firstPoster);
      await tester.pumpAndSettle();
      await tester.tap(firstPoster);
      await tester.pumpAndSettle();

      // Switch to Gold VIP frame with circular user photo
      final goldOption = find.byKey(
        const ValueKey('sheet_frame_option_test_gold_frame'),
      );
      await tester.ensureVisible(goldOption);
      await tester.tap(goldOption);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('sheet_photo_adjust_bar')),
        findsOneWidget,
      );
      expect(find.text('100%'), findsOneWidget);

      // Zoom out below 100% (0.85 -> 85%)
      await tester.tap(find.byKey(const ValueKey('sheet_photo_zoom_out_btn')));
      await tester.pumpAndSettle();
      expect(find.text('85%'), findsOneWidget);

      PosterFrameOverlay overlay = tester.widget<PosterFrameOverlay>(
        find.byKey(const ValueKey('sheet_frame_overlay_test_gold_frame')),
      );
      expect(overlay.photoTransform.scale, closeTo(0.85, 0.01));
      expect(overlay.onPhotoTransformChanged, isNotNull);

      // Zoom in (0.85 + 0.15 + 0.15 = 1.15 -> 115%)
      await tester.tap(find.byKey(const ValueKey('sheet_photo_zoom_in_btn')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('sheet_photo_zoom_in_btn')));
      await tester.pumpAndSettle();
      expect(find.text('115%'), findsOneWidget);

      // Reset returns scale back to 100%
      await tester.tap(find.byKey(const ValueKey('sheet_photo_reset_btn')));
      await tester.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget);
      overlay = tester.widget<PosterFrameOverlay>(
        find.byKey(const ValueKey('sheet_frame_overlay_test_gold_frame')),
      );
      expect(overlay.photoTransform.scale, closeTo(1.0, 0.001));
    },
  );

  testWidgets(
    'editor photo bar Mirror button flips photo, slider spans 20%-500%, canvas supports 2-finger pinch & drag without scrolling, and Reset clears transform',
    (tester) async {
      _configureViewport(tester);
      PosterFrames.list = [...PosterFrames.list, _testAdminPhotoFrame];

      await tester.pumpWidget(
        buildTestableFestivalDetailScreen(localeController: englishController),
      );
      await tester.pumpAndSettle();

      final firstPoster = find.byKey(
        const ValueKey('poster_card_navratri_shubh'),
      );
      await tester.ensureVisible(firstPoster);
      await tester.pumpAndSettle();
      await tester.tap(firstPoster);
      await tester.pumpAndSettle();

      final goldOption = find.byKey(
        const ValueKey('sheet_frame_option_test_gold_frame'),
      );
      await tester.ensureVisible(goldOption);
      await tester.tap(goldOption);
      await tester.pumpAndSettle();

      // Verify 20% - 500% slider range
      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('sheet_photo_zoom_slider')),
      );
      expect(slider.min, closeTo(0.2, 0.001));
      expect(slider.max, closeTo(5.0, 0.001));

      // Tap Mirror button -> toggles isMirrored on the overlay photo
      final mirrorBtn = find.byKey(const ValueKey('sheet_photo_mirror_btn'));
      await tester.ensureVisible(mirrorBtn);
      await tester.tap(mirrorBtn);
      await tester.pumpAndSettle();

      PosterFrameOverlay overlay = tester.widget<PosterFrameOverlay>(
        find.byKey(const ValueKey('sheet_frame_overlay_test_gold_frame')),
      );
      expect(overlay.photoTransform.isMirrored, isTrue);

      // Scroll back to top of customization screen and pinch + drag on canvas
      final overlayFinder = find.byKey(
        const ValueKey('sheet_frame_overlay_test_gold_frame'),
      );
      final scrollableState = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      scrollableState.position.jumpTo(0.0);
      await tester.pumpAndSettle();
      final scrollBefore = scrollableState.position.pixels;

      final canvasCenter = tester.getCenter(overlayFinder);
      final canvasBounds = tester.getRect(overlayFinder);
      final outsidePhotoSlot = canvasBounds.topLeft + const Offset(2, 2);

      // Start outside the original photo slot; the moved photo must remain selectable.
      final drag = await tester.startGesture(outsidePhotoSlot);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await drag.moveBy(const Offset(10, -15));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await drag.up();
      await tester.pumpAndSettle();

      expect(scrollableState.position.pixels, scrollBefore);
      overlay = tester.widget<PosterFrameOverlay>(overlayFinder);
      expect(overlay.photoTransform.offset.distance, greaterThan(40.0));

      final reselectDrag = await tester.startGesture(
        canvasBounds.topRight + const Offset(-2, 2),
      );
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await reselectDrag.moveBy(const Offset(-8, 8));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await reselectDrag.up();
      await tester.pumpAndSettle();
      overlay = tester.widget<PosterFrameOverlay>(overlayFinder);
      expect(overlay.photoTransform.offset.distance, greaterThan(40.0));

      // Two-finger vertical pinch to zoom in cleanly without scrolling the sheet
      final p1 = await tester.startGesture(canvasCenter - const Offset(0, 20));
      final p2 = await tester.startGesture(canvasCenter + const Offset(0, 20));
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await p1.moveBy(const Offset(0, -12));
        await p2.moveBy(const Offset(0, 12));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await p1.up();
      await p2.up();
      await tester.pumpAndSettle();

      expect(scrollableState.position.pixels, scrollBefore);
      overlay = tester.widget<PosterFrameOverlay>(overlayFinder);
      expect(overlay.photoTransform.scale, greaterThan(1.4));

      // Reset clears offset, scale, rotation, and mirror state back to defaults
      final resetBtn = find.byKey(const ValueKey('sheet_photo_reset_btn'));
      await tester.ensureVisible(resetBtn);
      await tester.tap(resetBtn);
      await tester.pumpAndSettle();

      expect(find.text('100%'), findsOneWidget);
      overlay = tester.widget<PosterFrameOverlay>(overlayFinder);
      expect(overlay.photoTransform, const PosterPhotoTransform());
    },
  );

  testWidgets(
    'personal frame hides photo adjust bar and locks overlay transforms',
    (tester) async {
      _configureViewport(tester);
      const personalId = 'personal_locked_sheet_1';
      PosterFrames.list = [
        originalFrames.firstWhere((f) => f.id == 'none'),
        const PosterFrameDef(
          id: personalId,
          name: 'My Personal Frame',
          previewColor: Colors.indigo,
          isPersonalFrame: true,
          imageUrl: 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lWQAAAAASUVORK5CYII=',
        ),
        ...originalFrames.where((f) => f.id != 'none' && f.id != personalId),
      ];

      await tester.pumpWidget(
        buildTestableFestivalDetailScreen(localeController: englishController),
      );
      await tester.pumpAndSettle();

      final firstPoster = find.byKey(
        const ValueKey('poster_card_navratri_shubh'),
      );
      await tester.ensureVisible(firstPoster);
      await tester.pumpAndSettle();
      await tester.tap(firstPoster);
      await tester.pumpAndSettle();

      final personalOption = find.byKey(
        const ValueKey('sheet_frame_option_$personalId'),
      );
      await tester.ensureVisible(personalOption);
      await tester.tap(personalOption);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('sheet_photo_adjust_bar')),
        findsNothing,
      );
      final overlay = tester.widget<PosterFrameOverlay>(
        find.byKey(const ValueKey('sheet_frame_overlay_$personalId')),
      );
      expect(overlay.onPhotoTransformChanged, isNull);
      expect(overlay.photoTransformListenable, isNull);
      expect(overlay.photoTransform, const PosterPhotoTransform());
    },
  );
}
