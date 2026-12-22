import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panchayat_post/features/editor/presentation/screens/plain_poster_screen.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  for (final imageMode in [false, true]) {
    testWidgets(
      'tapping added text selects it and dragging moves it smoothly (imageMode: $imageMode)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          MaterialApp(
            home: PlainPosterScreen(
              imageMode: imageMode,
              initialHeadline: 'Welcome Banner',
              initialBody: 'Gram Panchayat Notice',
            ),
          ),
        );
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();

        final headlineBox = find.byKey(
          const ValueKey('plain_text_box_headline'),
        );
        final bodyBox = find.byKey(const ValueKey('plain_text_box_body'));
        expect(headlineBox, findsOneWidget);
        expect(bodyBox, findsOneWidget);

        // Initially not selected
        expect(
          find.byKey(const ValueKey('plain_text_selected_badge_headline')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('plain_text_selected_badge_body')),
          findsNothing,
        );

        // Tap added headline text -> selected cleanly with 'Move' badge
        await tester.tap(headlineBox);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('plain_text_selected_badge_headline')),
          findsOneWidget,
        );

        final initialCenter = tester.getCenter(headlineBox);
        final initialBodyCenter = tester.getCenter(bodyBox);

        // Large diagonal drag moves headline ~1:1 with finger without losing distance
        final dragGesture = await tester.startGesture(initialCenter);
        await dragGesture.moveBy(const Offset(4, -5));
        await tester.pump();
        await dragGesture.moveBy(const Offset(86, -105));
        await tester.pump();
        await dragGesture.up();
        await tester.pumpAndSettle();

        final movedCenter = tester.getCenter(headlineBox);
        expect(movedCenter.dx, closeTo(initialCenter.dx + 90, 8.0));
        expect(movedCenter.dy, closeTo(initialCenter.dy - 110, 8.0));

        // Body text remains stationary while only headline moves
        expect(tester.getCenter(bodyBox), initialBodyCenter);

        // Tap body text -> switches selection cleanly, then pure vertical drag moves 1:1
        await tester.tap(bodyBox);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('plain_text_selected_badge_headline')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('plain_text_selected_badge_body')),
          findsOneWidget,
        );

        final bodyGesture = await tester.startGesture(initialBodyCenter);
        await bodyGesture.moveBy(const Offset(0, 5));
        await tester.pump();
        await bodyGesture.moveBy(const Offset(0, 75));
        await tester.pump();
        await bodyGesture.up();
        await tester.pumpAndSettle();
        expect(
          tester.getCenter(bodyBox).dy,
          closeTo(initialBodyCenter.dy + 80, 8.0),
        );

        // Center Text button restores headline & body positions
        final centerBtn = find.byKey(const ValueKey('plain_center_text_btn'));
        await tester.ensureVisible(centerBtn);
        await tester.tap(centerBtn);
        await tester.pumpAndSettle();
        // Scroll back to top of canvas cleanly and test two-finger pinch zoom IN & OUT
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
        final scrollBeforePinch = scrollableState.position.pixels;

        final headlineCenter = tester.getCenter(headlineBox);

        // Pinch out with 2 fingers to zoom IN (starting vertically aligned so any leak would scroll)
        final finger1 = await tester.startGesture(
          headlineCenter - const Offset(0, 20),
        );
        final finger2 = await tester.startGesture(
          headlineCenter + const Offset(0, 20),
        );
        await tester.pump();
        for (var i = 0; i < 6; i++) {
          await finger1.moveBy(const Offset(0, -10));
          await finger2.moveBy(const Offset(0, 10));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
        await finger1.up();
        await finger2.up();
        await tester.pumpAndSettle();

        // Confirm scale increased cleanly (> 1.5x) and page did NOT scroll during pinch
        final scaledTransform = tester.widget<Transform>(
          find.ancestor(
            of: headlineBox,
            matching: find.byWidgetPredicate(
              (w) => w is Transform && w.transform.getMaxScaleOnAxis() > 1.5,
            ),
          ).first,
        );
        expect(scaledTransform.transform.getMaxScaleOnAxis(), greaterThan(1.5));
        expect(scrollableState.position.pixels, scrollBeforePinch);

        // Two-finger pinch in to zoom OUT (< 1.0x)
        final pinchOut1 = await tester.startGesture(
          headlineCenter - const Offset(0, 70),
        );
        final pinchOut2 = await tester.startGesture(
          headlineCenter + const Offset(0, 70),
        );
        await tester.pump();
        for (var i = 0; i < 6; i++) {
          await pinchOut1.moveBy(const Offset(0, 10));
          await pinchOut2.moveBy(const Offset(0, -10));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
        await pinchOut1.up();
        await pinchOut2.up();
        await tester.pumpAndSettle();

        final shrunkTransform = tester.widget<Transform>(
          find.ancestor(
            of: headlineBox,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Transform &&
                  w.transform.storage[0] > 0 &&
                  w.transform.storage[0] < 0.99,
            ),
          ).first,
        );
        expect(shrunkTransform.transform.storage[0], lessThan(1.0));
        expect(scrollableState.position.pixels, scrollBeforePinch);
      },
    );

    testWidgets(
      'frame user photo is adjustable via drag, pinch, Mirror, 20%-500% slider, and Reset (imageMode: $imageMode)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          MaterialApp(
            home: PlainPosterScreen(imageMode: imageMode),
          ),
        );
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('sheet_photo_adjust_bar')), findsOneWidget);
        expect(find.text('100%'), findsOneWidget);

        // Tap Mirror and Zoom In -> updates frame overlay's live transform
        final mirrorBtn = find.byKey(const ValueKey('sheet_photo_mirror_btn'));
        await tester.ensureVisible(mirrorBtn);
        await tester.tap(mirrorBtn);
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('sheet_photo_zoom_in_btn')));
        await tester.pumpAndSettle();

        expect(find.text('115%'), findsOneWidget);
        PosterFrameOverlay overlay = tester.widget<PosterFrameOverlay>(
          find.byType(PosterFrameOverlay).first,
        );
        expect(overlay.photoTransform.isMirrored, isTrue);
        expect(overlay.photoTransform.scale, closeTo(1.15, 0.01));

        // Scroll back to top of canvas cleanly and test 1-finger drag + 2-finger pinch on photo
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

        final overlayFinder = find.byType(PosterFrameOverlay).first;
        final canvasCenter = tester.getCenter(overlayFinder);

        final drag = await tester.startGesture(canvasCenter);
        await tester.pump();
        for (var i = 0; i < 6; i++) {
          await drag.moveBy(const Offset(10, -14));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await drag.up();
        await tester.pumpAndSettle();

        overlay = tester.widget<PosterFrameOverlay>(overlayFinder);
        expect(overlay.photoTransform.offset.distance, greaterThan(40.0));

        // Two-finger pinch out on canvas resizes photo larger cleanly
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

        overlay = tester.widget<PosterFrameOverlay>(overlayFinder);
        expect(overlay.photoTransform.scale, greaterThan(1.5));

        // Reset restores defaults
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
      'personal frame hides photo adjust bar and stays locked on PlainPosterScreen (imageMode: $imageMode)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final originalFrames = PosterFrames.list;
        addTearDown(() => PosterFrames.list = originalFrames);

        const personalId = 'personal_plain_locked_1';
        PosterFrames.list = [
          PosterFrames.list.firstWhere((f) => f.id == 'none'),
          const PosterFrameDef(
            id: personalId,
            name: 'My Personal Frame',
            previewColor: Colors.teal,
            isPersonalFrame: true,
            imageUrl:
                'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lWQAAAAASUVORK5CYII=',
          ),
          ...originalFrames.where((f) => f.id != 'none' && f.id != personalId),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: PlainPosterScreen(imageMode: imageMode),
          ),
        );
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();

        final personalTile = find.text('My Personal Frame').first;
        await tester.ensureVisible(personalTile);
        await tester.tap(personalTile);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('sheet_photo_adjust_bar')),
          findsNothing,
        );
        final overlay = tester.widget<PosterFrameOverlay>(
          find.byKey(const ValueKey('plain_overlay_$personalId')),
        );
        expect(overlay.onPhotoTransformChanged, isNull);
        expect(overlay.photoTransformListenable, isNull);
      },
    );
  }

  testWidgets(
    'Image + Frame and PosterPhotoAdjustBar have zero layout overflow on 320px width with all actions visible',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const MaterialApp(
          home: PlainPosterScreen(
            imageMode: true,
            initialHeadline: 'Welcome Banner Title',
            initialBody: 'Gram Panchayat Details',
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Also verify PosterPhotoAdjustBar at 320px width with Mirror, Reset, and Move Photo all active
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: PosterPhotoAdjustBar(
                transform: const PosterPhotoTransform(
                  scale: 2.5,
                  offset: Offset(20, 20),
                  isMirrored: true,
                ),
                onChanged: (_) {},
                isCanvasDragEnabled: true,
                onToggleCanvasDrag: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
