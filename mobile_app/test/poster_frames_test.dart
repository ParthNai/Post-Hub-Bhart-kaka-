import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

bool _hasDecorationBorder(Container container) =>
    container.decoration is BoxDecoration &&
    (container.decoration as BoxDecoration).border != null;

void _expectNoDecorationBorderInside(WidgetTester tester, Finder finder) {
  final containers = tester.widgetList<Container>(
    find.descendant(of: finder, matching: find.byType(Container)),
  );
  expect(containers.where(_hasDecorationBorder), isEmpty);
}

void main() {
  testWidgets('selected recipient photo overrides greeting photo regions', (
    tester,
  ) async {
    final selectedPhoto = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lWQAAAAASUVORK5CYII=',
    );
    final selectedPhotoUrl =
        'data:image/png;base64,${base64Encode(selectedPhoto)}';
    final registeredPhoto = base64Decode(
      'R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs=',
    );
    final user = UserProfile(
      userId: 'user-1',
      fullName: 'Test User',
      username: 'testuser',
      passwordHash: '',
      createdAt: DateTime(2025),
      acceptedLegalTimestamp: DateTime(2025),
      profilePhotoUrl: 'data:image/gif;base64,${base64Encode(registeredPhoto)}',
      customDetails: {
        'photo': 'https://example.test/admin-photo.png',
        'right_side_photo': 'https://example.test/profile-photo.png',
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 200,
          height: 200,
          child: PosterFrameOverlay(
            frameId: '__regions_only__',
            user: user,
            w: 200,
            h: 200,
            customPhotoUrl: selectedPhotoUrl,
            overrideRegions: const [
              {
                'type': 'image',
                'variableName': 'customDetails.photo',
                'x': 10,
                'y': 10,
                'width': 30,
                'height': 30,
                'isGreetingPhotoRegion': true,
                'properties': {
                  'borderColor': '#FF0000',
                  'borderWidth': 3,
                  'photoShape': 'rounded',
                },
              },
              {
                'type': 'image',
                'variableName': 'rightPhoto',
                'x': 50,
                'y': 10,
                'width': 30,
                'height': 30,
                'isGreetingPhotoRegion': true,
                'properties': {
                  'borderColor': '#FF0000',
                  'borderWidth': 3,
                  'photoShape': 'circle',
                },
              },
            ],
          ),
        ),
      ),
    );

    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(images, hasLength(2));
    for (final image in images) {
      expect(image.image, isA<MemoryImage>());
      expect((image.image as MemoryImage).bytes, selectedPhoto);
    }
    _expectNoDecorationBorderInside(tester, find.byType(PosterFrameOverlay));
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets(
    'greeting recipient slot is blank and pickable without own photo',
    (tester) async {
      var pickerCalls = 0;
      final ownPhoto = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lWQAAAAASUVORK5CYII=',
      );
      final user = UserProfile(
        userId: 'user-recipient',
        fullName: 'Registered User',
        username: 'registered',
        passwordHash: '',
        createdAt: DateTime(2025),
        acceptedLegalTimestamp: DateTime(2025),
        profilePhotoUrl: 'data:image/png;base64,${base64Encode(ownPhoto)}',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 200,
            height: 200,
            child: PosterFrameOverlay(
              frameId: '__regions_only__',
              user: user,
              w: 200,
              h: 200,
              onTapPhoto: () => pickerCalls++,
              overrideRegions: const [
                {
                  'type': 'image',
                  'variableName': 'userPhoto',
                  'x': 10,
                  'y': 10,
                  'width': 30,
                  'height': 30,
                  'properties': {
                    'photoShape': 'circle',
                    'borderColor': '#FF0000',
                    'borderWidth': 2,
                  },
                },
              ],
            ),
          ),
        ),
      );

      expect(find.text("Add Person's Photo"), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      _expectNoDecorationBorderInside(tester, find.byType(PosterFrameOverlay));
      await tester.tap(find.text("Add Person's Photo"));
      expect(pickerCalls, 1);
    },
  );

  testWidgets(
    'ordinary frame photo ignores greeting overrides and stays locked',
    (tester) async {
      var pickerCalls = 0;
      final registeredPhoto = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lWQAAAAASUVORK5CYII=',
      );
      final attemptedOverride = base64Decode(
        'R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs=',
      );
      final user = UserProfile(
        userId: 'user-frame',
        fullName: 'Registered User',
        username: 'registered',
        passwordHash: '',
        createdAt: DateTime(2025),
        acceptedLegalTimestamp: DateTime(2025),
        profilePhotoUrl:
            'data:image/png;base64,${base64Encode(registeredPhoto)}',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 200,
            height: 200,
            child: PosterFrameOverlay(
              frameId: 'gold_vip',
              user: user,
              w: 200,
              h: 200,
              customPhotoUrl:
                  'data:image/gif;base64,${base64Encode(attemptedOverride)}',
              onTapPhoto: () => pickerCalls++,
            ),
          ),
        ),
      );

      final image = tester.widget<Image>(find.byType(Image).first);
      expect((image.image as MemoryImage).bytes, registeredPhoto);
      final circularPhotoContainers = tester
          .widgetList<Container>(
            find.byWidgetPredicate((widget) {
              if (widget is! Container || widget.decoration is! BoxDecoration) {
                return false;
              }
              final decoration = widget.decoration! as BoxDecoration;
              final width = widget.constraints?.maxWidth ?? 0;
              return decoration.shape == BoxShape.circle &&
                  width > 30 &&
                  widget.child is ClipOval;
            }),
          )
          .toList();
      expect(circularPhotoContainers, isNotEmpty);
      expect(circularPhotoContainers.where(_hasDecorationBorder), isEmpty);
      await tester.tapAt(const Offset(25, 177));
      expect(pickerCalls, 0);
      expect(find.text("Add Person's Photo"), findsNothing);
    },
  );

  testWidgets('cards without greeting image regions show no recipient slot', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SizedBox(
          width: 200,
          height: 200,
          child: PosterFrameOverlay(
            frameId: '__regions_only__',
            w: 200,
            h: 200,
            overrideRegions: [],
          ),
        ),
      ),
    );

    expect(find.text("Add Person's Photo"), findsNothing);
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets('cutout fallback has no photo outline', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 200,
          height: 240,
          child: PosterFrameOverlay(frameId: 'cutout_leader', w: 200, h: 240),
        ),
      ),
    );

    final avatar = tester.widget<Container>(
      find.byWidgetPredicate((widget) {
        if (widget is! Container ||
            widget.decoration is! BoxDecoration ||
            widget.child is! Center) {
          return false;
        }
        final child = (widget.child as Center).child;
        return child is Icon && child.icon == Icons.person_rounded;
      }),
    );
    expect(_hasDecorationBorder(avatar), isFalse);
  });

  testWidgets('recipient placeholder is hidden in export mode', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SizedBox(
          width: 200,
          height: 200,
          child: PosterFrameOverlay(
            frameId: '__regions_only__',
            w: 200,
            h: 200,
            showRecipientPhotoPlaceholder: false,
            overrideRegions: [
              {
                'type': 'image',
                'variableName': 'userPhoto',
                'x': 10,
                'y': 10,
                'width': 30,
                'height': 30,
                'properties': {
                  'photoShape': 'rounded',
                  'borderColor': '#FF0000',
                  'borderWidth': 4,
                },
              },
            ],
          ),
        ),
      ),
    );

    expect(find.text("Add Person's Photo"), findsNothing);
    expect(find.byIcon(Icons.add_a_photo_outlined), findsNothing);
    expect(find.byType(Image), findsNothing);
    _expectNoDecorationBorderInside(tester, find.byType(PosterFrameOverlay));
  });

  testWidgets('photo regions use matching custom fields and primary photo', (
    tester,
  ) async {
    final originalFrames = PosterFrames.list;
    addTearDown(() {
      PosterFrames.list = originalFrames;
    });
    final primaryPhoto = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lWQAAAAASUVORK5CYII=',
    );
    final fieldPhoto = base64Decode('R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs=');
    final user = UserProfile(
      userId: 'user-2',
      fullName: 'Test User',
      username: 'testuser',
      passwordHash: '',
      createdAt: DateTime(2025),
      acceptedLegalTimestamp: DateTime(2025),
      profilePhotoUrl: 'data:image/png;base64,${base64Encode(primaryPhoto)}',
      customDetails: {
        'president_photo': 'data:image/gif;base64,${base64Encode(fieldPhoto)}',
      },
    );
    const regions = [
      {
        'type': 'image',
        'variableName': 'userPhoto',
        'x': 10,
        'y': 10,
        'width': 30,
        'height': 30,
      },
      {
        'type': 'image',
        'variableName': 'president_photo',
        'x': 50,
        'y': 10,
        'width': 30,
        'height': 30,
      },
    ];
    PosterFrames.list = [
      ...originalFrames,
      PosterFrameDef(
        id: 'test_regions',
        name: 'Test regions',
        previewColor: Colors.transparent,
        imageUrl: 'data:image/gif;base64,${base64Encode(fieldPhoto)}',
        regions: regions,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 200,
          height: 200,
          child: PosterFrameOverlay(
            frameId: 'test_regions',
            user: user,
            w: 200,
            h: 200,
          ),
        ),
      ),
    );

    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    final imageBytes = images
        .map((image) => base64Encode((image.image as MemoryImage).bytes))
        .toList();
    expect(imageBytes, contains(base64Encode(primaryPhoto)));
    expect(imageBytes, contains(base64Encode(fieldPhoto)));
    expect(find.text('ફોટો ઉમેરો'), findsNothing);
  });

  testWidgets(
    'missing frame photo shows a neutral placeholder without a prompt',
    (tester) async {
      final originalFrames = PosterFrames.list;
      addTearDown(() {
        PosterFrames.list = originalFrames;
      });
      PosterFrames.list = [
        ...originalFrames,
        const PosterFrameDef(
          id: 'test_missing_photo',
          name: 'Test missing photo',
          previewColor: Colors.transparent,
          imageUrl:
              'data:image/gif;base64,R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs=',
          regions: [
            {
              'type': 'image',
              'variableName': 'userPhoto',
              'x': 10,
              'y': 10,
              'width': 30,
              'height': 30,
            },
          ],
        ),
      ];
      await tester.pumpWidget(
        const MaterialApp(
          home: SizedBox(
            width: 200,
            height: 200,
            child: PosterFrameOverlay(
              frameId: 'test_missing_photo',
              w: 200,
              h: 200,
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.person_rounded), findsOneWidget);
      expect(find.text('ફોટો ઉમેરો'), findsNothing);
      _expectNoDecorationBorderInside(tester, find.byType(PosterFrameOverlay));
    },
  );

  test('admin frame entries are unique by id', () {
    final originalFrames = PosterFrames.list;
    addTearDown(() {
      PosterFrames.list = originalFrames;
    });

    PosterFrames.list = [
      const PosterFrameDef(
        id: 'none',
        name: 'No Frame',
        previewColor: Colors.grey,
      ),
    ];

    const uploadedFrame = PosterFrameDef(
      id: 'frame-123',
      name: 'kp',
      previewColor: Colors.orange,
      imageUrl: 'https://example.test/frame.png',
    );
    PosterFrames.addAdminFrames([uploadedFrame, uploadedFrame]);

    expect(
      PosterFrames.list.where((frame) => frame.id == 'frame-123'),
      hasLength(1),
    );
    expect(
      PosterFrames.list.where((frame) => frame.name == 'kp'),
      hasLength(1),
    );
  });

  test('fetchImageEditorFrames sends Authorization Bearer token for subcategory calls', () async {
    SharedPreferences.setMockInitialValues({});
    final originalFrames = PosterFrames.list;
    addTearDown(() => PosterFrames.list = originalFrames);

    final requests = <http.BaseRequest>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(
        jsonEncode({
          'data': {
            'personalFrames': [
              {
                '_id': 'subcat-pf-1',
                'path': 'uploaded/image/frames/suvichar_pf.png',
                'frameName': 'Suvichar Personal',
                'regions': [],
              },
            ],
            'frames': [],
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final result = await PosterFrames.fetchImageEditorFrames(
      subCategoryId: 'subcat-suvichar',
      imageId: 'img-123',
      httpClient: client,
      authTokenProvider: () async => 'suvichar-jwt-token',
    );

    expect(result, isNotNull);
    final req = requests.single;
    expect(req.url.path, '/api/imageeditor');
    expect(req.url.queryParameters['subCategoryId'], 'subcat-suvichar');
    expect(req.url.queryParameters['imageId'], 'img-123');
    expect(req.headers['Authorization'], 'Bearer suvichar-jwt-token');
    expect(
      PosterFrames.list.any((f) => f.id == 'subcat-pf-1' && f.isPersonalFrame),
      isTrue,
    );
  });

  testWidgets(
    'PosterFrameOverlay binds frameData/profileImage/customDetails image and text regions when top-level fields are null',
    (tester) async {
      final originalFrames = PosterFrames.list;
      addTearDown(() => PosterFrames.list = originalFrames);

      final frameDataPng = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lWQAAAAASUVORK5CYII=',
      );
      final frameDataPhotoUrl =
          'data:image/png;base64,${base64Encode(frameDataPng)}';

      PosterFrames.list = [
        PosterFrameDef(
          id: 'suvichar_frame',
          name: 'Suvichar Frame',
          previewColor: Colors.orange,
          imageUrl: frameDataPhotoUrl,
          regions: const [
            {
              'type': 'image',
              'variableName': 'customDetails.photo',
              'x': 5,
              'y': 75,
              'width': 20,
              'height': 20,
            },
            {
              'type': 'text',
              'variableName': 'designation',
              'x': 30,
              'y': 76,
              'width': 60,
              'height': 6,
            },
            {
              'type': 'text',
              'variableName': 'taluka',
              'x': 30,
              'y': 83,
              'width': 30,
              'height': 6,
            },
            {
              'type': 'text',
              'variableName': 'district',
              'x': 60,
              'y': 83,
              'width': 30,
              'height': 6,
            },
            {
              'type': 'text',
              'variableName': 'village',
              'x': 30,
              'y': 90,
              'width': 60,
              'height': 6,
            },
          ],
        ),
      ];

      final user = UserProfile(
        userId: 'u-frame-test',
        fullName: 'Maheshbhai Desai',
        username: '9876500000',
        passwordHash: '',
        villageCity: null,
        state: null,
        profilePhotoUrl: 'https://example.test/profile.png',
        frameData: {
          'userPhoto': frameDataPhotoUrl,
          'designation': 'Up-Sarpanch',
          'taluka': 'Kalol',
        },
        customDetails: const {'district': 'Gandhinagar', 'village': 'Pansar'},
        createdAt: DateTime(2025),
        acceptedLegalTimestamp: DateTime(2025),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 300,
            height: 400,
            child: PosterFrameOverlay(
              frameId: 'suvichar_frame',
              user: user,
              w: 300,
              h: 400,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Up-Sarpanch'), findsOneWidget);
      expect(find.text('Kalol'), findsOneWidget);
      expect(find.text('Gandhinagar'), findsOneWidget);
      expect(find.text('Pansar'), findsOneWidget);
      // Should resolve from frameData['userPhoto'] as an Image.memory widget rather than falling back to placeholder
      expect(find.byType(Image), findsWidgets);
    },
  );

  testWidgets(
    'user photo initializes at frame region, moves freely anywhere outside bounds, pinches 0.2x-5.0x & rotates, and mirrors only photo',
    (tester) async {
      final originalFrames = PosterFrames.list;
      addTearDown(() => PosterFrames.list = originalFrames);

      const frameDataPhotoUrl =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lWQAAAAASUVORK5CYII=';

      PosterFrames.list = [
        const PosterFrameDef(
          id: 'free_move_frame',
          name: 'Free Move Frame',
          previewColor: Colors.deepPurple,
          imageUrl: frameDataPhotoUrl,
          imageWidth: 300,
          imageHeight: 400,
          regions: [
            {
              'type': 'image',
              'variableName': 'userPhoto',
              'x': 10,
              'y': 75,
              'width': 20,
              'height': 20,
              'properties': {'photoShape': 'rounded'},
            },
            {
              'type': 'text',
              'variableName': 'name',
              'x': 35,
              'y': 80,
              'width': 55,
              'height': 10,
            },
          ],
        ),
      ];

      final user = UserProfile(
        userId: 'u-free-photo',
        fullName: 'Maheshbhai Desai',
        username: '9876500000',
        passwordHash: '',
        profilePhotoUrl: frameDataPhotoUrl,
        frameData: const {'userPhoto': frameDataPhotoUrl},
        createdAt: DateTime(2025),
        acceptedLegalTimestamp: DateTime(2025),
      );

      var transform = const PosterPhotoTransform();
      late StateSetter setHostState;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                height: 400,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    setHostState = setState;
                    return PosterFrameOverlay(
                      frameId: 'free_move_frame',
                      user: user,
                      w: 300,
                      h: 400,
                      photoTransform: transform,
                      onPhotoTransformChanged: (t) =>
                          setState(() => transform = t),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Identify the region user photo Image (wrapped inside ClipRRect for rounded shape)
      final photoFinder = find.descendant(
        of: find.byType(ClipRRect),
        matching: find.byType(Image),
      );
      expect(photoFinder, findsOneWidget);
      final initialPhotoWidget = tester.widget<Image>(photoFinder);
      expect(initialPhotoWidget.gaplessPlayback, isTrue);
      final initialProvider = initialPhotoWidget.image as MemoryImage;

      final initialCenter = tester.getCenter(photoFinder);
      final overlayBox = tester.getTopLeft(find.byType(PosterFrameOverlay));
      // Region x:10%, width:20% -> center x = overlayLeft + 60; y:75%, height:20% -> center y = overlayTop + 340
      expect(initialCenter.dx, closeTo(overlayBox.dx + 60.0, 2.0));
      expect(initialCenter.dy, closeTo(overlayBox.dy + 340.0, 2.0));

      // Single-finger drag upward & right far outside the original bottom region
      final drag = await tester.startGesture(initialCenter);
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await drag.moveBy(const Offset(11, -22));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await drag.up();
      await tester.pumpAndSettle();

      // Decoded photo bytes stay identical across frames (never evicted or re-decoded)
      final movedPhotoWidget = tester.widget<Image>(photoFinder);
      final movedProvider = movedPhotoWidget.image as MemoryImage;
      expect(identical(initialProvider.bytes, movedProvider.bytes), isTrue);

      expect(transform.offset.dx, greaterThan(90.0));
      expect(transform.offset.dy, lessThan(-180.0));
      final movedCenter = tester.getCenter(photoFinder);
      expect(movedCenter.dx, greaterThan(initialCenter.dx + 90.0));
      expect(movedCenter.dy, lessThan(initialCenter.dy - 180.0));

      // Two-finger pinch out & twist to resize bigger and rotate
      final pinch1 = await tester.startGesture(
        overlayBox + const Offset(48, 340),
      );
      final pinch2 = await tester.startGesture(
        overlayBox + const Offset(72, 340),
      );
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await pinch1.moveBy(const Offset(-14, -8));
        await pinch2.moveBy(const Offset(14, 8));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await pinch1.up();
      await pinch2.up();
      await tester.pumpAndSettle();

      expect(transform.scale, greaterThan(1.3));
      expect(transform.scale, lessThanOrEqualTo(PosterPhotoTransform.maxScale));
      expect(transform.rotation.abs(), greaterThan(0.05));

      // Mirror toggles horizontal flip ONLY on the user's photo, not frame text
      setHostState(() => transform = transform.copyWith(isMirrored: true));
      await tester.pumpAndSettle();

      final mirroredTransform = find.ancestor(
        of: photoFinder,
        matching: find.byWidgetPredicate(
          (w) =>
              w is Transform &&
              w.transform.storage[0] < 0 &&
              w.transform.storage[5] > 0,
        ),
      );
      expect(mirroredTransform, findsOneWidget);

      final textFinder = find.text('Maheshbhai Desai');
      expect(textFinder, findsOneWidget);
      final textMirroredTransform = find.ancestor(
        of: textFinder,
        matching: find.byWidgetPredicate(
          (w) =>
              w is Transform &&
              w.transform.storage[0] < 0 &&
              w.transform.storage[5] > 0,
        ),
      );
      expect(textMirroredTransform, findsNothing);
    },
  );

  testWidgets(
    'personal frames stay locked and non-editable even when transform callbacks are supplied',
    (tester) async {
      final originalFrames = PosterFrames.list;
      addTearDown(() => PosterFrames.list = originalFrames);

      const frameDataPhotoUrl =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lWQAAAAASUVORK5CYII=';

      PosterFrames.list = [
        const PosterFrameDef(
          id: 'personal_locked_1',
          name: 'Personal Frame',
          previewColor: Colors.teal,
          imageUrl: frameDataPhotoUrl,
          isPersonalFrame: true,
        ),
      ];

      PosterPhotoTransform? updated;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                height: 320,
                child: PosterFrameOverlay(
                  frameId: 'personal_locked_1',
                  w: 240,
                  h: 320,
                  photoTransform: const PosterPhotoTransform(
                    scale: 2.0,
                    offset: Offset(40, -40),
                    isMirrored: true,
                  ),
                  onPhotoTransformChanged: (t) => updated = t,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(PosterFrames.isPersonalFrameId('personal_locked_1'), isTrue);

      final center = tester.getCenter(find.byType(PosterFrameOverlay));
      await tester.dragFrom(center, const Offset(60, -80));
      await tester.pumpAndSettle();

      expect(updated, isNull);
    },
  );

  testWidgets(
    'admin-configured mobile region renders small phone icon alongside number',
    (tester) async {
      final originalFrames = PosterFrames.list;
      addTearDown(() => PosterFrames.list = originalFrames);

      const blankFrameUrl =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lWQAAAAASUVORK5CYII=';

      PosterFrames.list = [
        const PosterFrameDef(
          id: 'mobile_icon_frame',
          name: 'Mobile Icon Frame',
          previewColor: Colors.blue,
          imageUrl: blankFrameUrl,
          imageWidth: 600,
          imageHeight: 800,
          regions: [
            {
              'type': 'text',
              'title': 'Mobile Number',
              'variableName': 'mobile',
              'x': 10,
              'y': 85,
              'width': 45,
              'height': 8,
              'properties': {'fontSize': 22, 'fontColor': '#FFFFFF'},
            },
            {
              'type': 'text',
              'title': 'User Name',
              'variableName': 'userName',
              'x': 10,
              'y': 75,
              'width': 45,
              'height': 8,
              'properties': {'fontSize': 24, 'fontColor': '#FFFFFF'},
            },
          ],
        ),
      ];

      final user = UserProfile(
        userId: 'u-mobile-icon',
        fullName: 'Rameshbhai Patel',
        username: '9876543210',
        passwordHash: '',
        createdAt: DateTime(2025),
        acceptedLegalTimestamp: DateTime(2025),
        customDetails: const {'mobile': '9876543210'},
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                height: 400,
                child: PosterFrameOverlay(
                  frameId: 'mobile_icon_frame',
                  user: user,
                  w: 300,
                  h: 400,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('9876543210'), findsOneWidget);
      expect(find.text('Rameshbhai Patel'), findsOneWidget);
      expect(find.byIcon(Icons.phone_rounded), findsOneWidget);

      final iconRect = tester.getRect(find.byIcon(Icons.phone_rounded));
      final numberRect = tester.getRect(find.text('9876543210'));
      expect(iconRect.right, lessThanOrEqualTo(numberRect.left));
    },
  );
}
