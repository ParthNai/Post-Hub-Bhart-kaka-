import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/data/services/poster_export_service.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';
import 'package:panchayat_post/features/festivals/presentation/screens/festival_video_editor_screen.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _makePngDataUrl(int width, int height) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fillRect(
    image,
    x1: 0,
    y1: 0,
    x2: width - 1,
    y2: height - 1,
    color: img.ColorRgba8(245, 158, 11, 255),
  );
  final bytes = Uint8List.fromList(img.encodePng(image));
  return 'data:image/png;base64,${base64Encode(bytes)}';
}

class _FakeVideoExportService extends PosterExportService {
  _FakeVideoExportService({
    required this.tempDir,
    this.shouldFailCompose = false,
    this.composeCompleter,
  }) : super(tempDirectoryResolver: () => tempDir, exportDirectoryResolver: () => tempDir);

  final Directory tempDir;
  final bool shouldFailCompose;
  final Future<void> Function()? composeCompleter;

  int captureCount = 0;
  int exportMergedCount = 0;
  int saveGalleryCount = 0;
  int shareCount = 0;
  int cleanupCount = 0;
  bool? lastForSharing;
  Uint8List? lastCapturedBytes;
  File? lastSavedGalleryFile;
  File? lastSharedVideoFile;

  @override
  Future<Uint8List?> captureBoundaryToBytes(
    GlobalKey repaintBoundaryKey, {
    double pixelRatio = 2.0,
  }) async {
    captureCount++;
    return Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4]);
  }

  @override
  Future<File> exportMergedVideoFile({
    required String videoUrl,
    required String filename,
    Uint8List? bottomOverlayPngBytes,
    bool forSharing = false,
  }) async {
    exportMergedCount++;
    lastCapturedBytes = bottomOverlayPngBytes;
    lastForSharing = forSharing;
    if (composeCompleter != null) {
      await composeCompleter!();
    }
    if (shouldFailCompose) {
      throw StateError('Simulated video merge failure');
    }
    final out = File('${tempDir.path}/$filename.mp4');
    out.writeAsBytesSync([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70]);
    return out;
  }

  @override
  Future<void> saveVideoToGallery({required File file}) async {
    saveGalleryCount++;
    lastSavedGalleryFile = file;
  }

  @override
  Future<ShareResult> shareVideoFile({
    required File videoFile,
    String? text,
  }) async {
    shareCount++;
    lastSharedVideoFile = videoFile;
    return const ShareResult('shared', ShareResultStatus.success);
  }

  @override
  Future<void> cleanupTempFile(File? file) async {
    cleanupCount++;
    if (file != null && file.existsSync()) {
      file.deleteSync();
    }
  }
}

UserProfile _sampleUser() {
  return UserProfile(
    userId: 'u-1',
    fullName: 'Ramesh Patel',
    username: '9876543210',
    passwordHash: '',
    villageCity: 'Rampur',
    customDetails: const {'postTitle': 'Sarpanch'},
    createdAt: DateTime(2025),
    acceptedLegalTimestamp: DateTime(2025),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('PosterExportService video compositing', () {
    test(
      'exportMergedVideoFile downloads raw mp4, composites bottom PNG, returns single merged mp4, and cleans up temp files',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('video_export_test_');
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        final fakeVideoBytes = Uint8List.fromList([0, 0, 0, 24, 102, 116, 121, 112]);
        String? capturedVideoPath;
        String? capturedPngPath;
        String? capturedOutputPath;

        final service = PosterExportService(
          httpClient: MockClient((request) async {
            expect(request.url.toString(), 'https://cdn.example.test/diwali.mp4');
            return http.Response.bytes(fakeVideoBytes, 200);
          }),
          tempDirectoryResolver: () => tempDir,
          exportDirectoryResolver: () => tempDir,
          videoCompositor: ({
            required videoPath,
            required overlayPngPath,
            required outputPath,
          }) async {
            capturedVideoPath = videoPath;
            capturedPngPath = overlayPngPath;
            capturedOutputPath = outputPath;
            expect(File(videoPath).existsSync(), isTrue);
            expect(File(overlayPngPath).existsSync(), isTrue);
            final merged = File(outputPath);
            await merged.writeAsBytes([1, 2, 3, 4, 5]);
            return merged;
          },
        );

        final mergedFile = await service.exportMergedVideoFile(
          videoUrl: 'https://cdn.example.test/diwali.mp4',
          filename: 'diwali_post',
          bottomOverlayPngBytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
          forSharing: false,
        );

        expect(mergedFile.path, capturedOutputPath);
        expect(mergedFile.existsSync(), isTrue);
        expect(mergedFile.path.endsWith('.mp4'), isTrue);

        // Intermediate raw mp4 and overlay PNG must be deleted after compositing.
        expect(File(capturedVideoPath!).existsSync(), isFalse);
        expect(File(capturedPngPath!).existsSync(), isFalse);
      },
    );

    test('exportMergedVideoFile cleans up temp files when compositor throws', () async {
      final tempDir = Directory.systemTemp.createTempSync('video_export_fail_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final service = PosterExportService(
        httpClient: MockClient(
          (_) async => http.Response.bytes(Uint8List.fromList([1, 2, 3, 4]), 200),
        ),
        tempDirectoryResolver: () => tempDir,
        videoCompositor: ({
          required videoPath,
          required overlayPngPath,
          required outputPath,
        }) async {
          throw StateError('Media3 failed');
        },
      );

      await expectLater(
        () => service.exportMergedVideoFile(
          videoUrl: 'https://cdn.example.test/fail.mp4',
          filename: 'fail_post',
          bottomOverlayPngBytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
        ),
        throwsA(isA<StateError>()),
      );

      expect(tempDir.listSync(), isEmpty);
    });

    test('composeVideoWithBottomOverlay invokes native video compositor MethodChannel', () async {
      final tempDir = Directory.systemTemp.createTempSync('video_channel_test_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      const channel = MethodChannel('com.panchayatpost/video_compositor');
      MethodCall? recordedCall;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        recordedCall = call;
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final outFile = File(args['outputPath'] as String);
        await outFile.writeAsBytes([9, 8, 7, 6]);
        return outFile.path;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final service = PosterExportService();
      final outPath = '${tempDir.path}/merged.mp4';
      final result = await service.composeVideoWithBottomOverlay(
        videoPath: '${tempDir.path}/in.mp4',
        overlayPngPath: '${tempDir.path}/frame.png',
        outputPath: outPath,
      );

      expect(recordedCall?.method, 'composeBottomFrame');
      expect(recordedCall?.arguments['videoPath'], '${tempDir.path}/in.mp4');
      expect(recordedCall?.arguments['overlayPngPath'], '${tempDir.path}/frame.png');
      expect(recordedCall?.arguments['outputPath'], outPath);
      expect(result.path, outPath);
      expect(result.existsSync(), isTrue);
    });
  });

  group('FestivalVideoEditorScreen overlay & export UI', () {
    testWidgets(
      'overlaps personal bottom frame inside the same video Stack at full width without extra bottom space',
      (tester) async {
        final originalFrames = PosterFrames.list;
        addTearDown(() => PosterFrames.list = originalFrames);

        final personalStripUrl = _makePngDataUrl(400, 100);
        PosterFrames.list = [
          const PosterFrameDef(
            id: 'none',
            name: 'No Frame',
            previewColor: Colors.grey,
          ),
          PosterFrameDef(
            id: 'personal_strip_1',
            name: 'My Bottom Strip',
            previewColor: Colors.orange,
            imageUrl: personalStripUrl,
            isPersonalFrame: true,
          ),
        ];

        final tempDir = Directory.systemTemp.createTempSync('video_widget_1_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final fakeExport = _FakeVideoExportService(tempDir: tempDir);

        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          MaterialApp(
            home: FestivalVideoEditorScreen(
              title: 'Diwali Wishes',
              videoUrl: 'https://cdn.example.test/diwali.mp4',
              festivalId: 'fest-1',
              user: _sampleUser(),
              exportService: fakeExport,
              skipVideoInitForTest: true,
              previewAspectRatioOverride: 6.0 / 8.0,
              videoPlayerBuilder: (_) => const ColoredBox(
                key: ValueKey('mock_video_surface'),
                color: Colors.black,
              ),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        final stackFinder = find.byKey(
          const ValueKey('festival_video_canvas_stack'),
        );
        final videoFinder = find.byKey(const ValueKey('mock_video_surface'));
        final framePositionedFinder = find.byKey(
          const ValueKey('festival_video_bottom_frame_positioned'),
        );
        final frameBoxFinder = find.byKey(
          const ValueKey('video_personal_frame_overlay_box'),
        );

        expect(stackFinder, findsOneWidget);
        expect(videoFinder, findsOneWidget);
        expect(framePositionedFinder, findsOneWidget);
        expect(frameBoxFinder, findsOneWidget);

        // The personal bottom frame MUST live inside the same Stack as the video.
        expect(
          find.descendant(of: stackFinder, matching: videoFinder),
          findsOneWidget,
        );
        expect(
          find.descendant(of: stackFinder, matching: framePositionedFinder),
          findsOneWidget,
        );

        final canvasRect = tester.getRect(stackFinder);
        final videoRect = tester.getRect(videoFinder);
        final overlayRect = tester.getRect(frameBoxFinder);

        // No extra bottom padding/gap below the video.
        expect(videoRect.bottom, closeTo(canvasRect.bottom, 0.5));
        expect(overlayRect.bottom, closeTo(canvasRect.bottom, 0.5));
        expect(overlayRect.top, greaterThanOrEqualTo(canvasRect.top));

        // Full video container width (left: 0, right: 0), proportional 4:1 height.
        expect(overlayRect.left, closeTo(canvasRect.left, 0.5));
        expect(overlayRect.right, closeTo(canvasRect.right, 0.5));
        expect(overlayRect.width, closeTo(canvasRect.width, 0.5));
        expect(overlayRect.height, closeTo(canvasRect.width / 4.0, 1.0));
      },
    );

    testWidgets(
      'scales region/admin bottom frames across full landscape video width without overflowing bounds',
      (tester) async {
        final originalFrames = PosterFrames.list;
        addTearDown(() => PosterFrames.list = originalFrames);

        final adminFrameUrl = _makePngDataUrl(600, 800);
        PosterFrames.list = [
          const PosterFrameDef(
            id: 'none',
            name: 'No Frame',
            previewColor: Colors.grey,
          ),
          PosterFrameDef(
            id: 'admin_frame_1',
            name: 'Admin Banner',
            previewColor: Colors.blue,
            imageUrl: adminFrameUrl,
            imageWidth: 600,
            imageHeight: 800,
            isPersonalFrame: true,
            regions: const [
              {
                'type': 'text',
                'variableName': 'userName',
                'x': 20,
                'y': 82,
                'width': 60,
                'height': 10,
                'properties': {'fontColor': '#FFFFFF', 'fontSize': 18},
              },
            ],
          ),
        ];

        final tempDir = Directory.systemTemp.createTempSync('video_widget_2_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final fakeExport = _FakeVideoExportService(tempDir: tempDir);

        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          MaterialApp(
            home: FestivalVideoEditorScreen(
              title: 'Holi Video',
              videoUrl: 'https://cdn.example.test/holi.mp4',
              festivalId: 'fest-2',
              user: _sampleUser(),
              exportService: fakeExport,
              skipVideoInitForTest: true,
              previewAspectRatioOverride: 16.0 / 9.0,
              videoPlayerBuilder: (_) => const ColoredBox(color: Colors.black),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final stackFinder = find.byKey(
          const ValueKey('festival_video_canvas_stack'),
        );
        final frameBoxFinder = find.byKey(
          const ValueKey('video_admin_frame_overlay_box'),
        );

        final canvasRect = tester.getRect(stackFinder);
        final overlayRect = tester.getRect(frameBoxFinder);

        expect(overlayRect.left, closeTo(canvasRect.left, 0.5));
        expect(overlayRect.right, closeTo(canvasRect.right, 0.5));
        expect(overlayRect.width, closeTo(canvasRect.width, 0.5));
        expect(overlayRect.bottom, closeTo(canvasRect.bottom, 0.5));
        expect(overlayRect.top, greaterThanOrEqualTo(canvasRect.top - 0.5));
        expect(
          find.descendant(
            of: frameBoxFinder,
            matching: find.text('Ramesh Patel'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Download and Share merge video + bottom frame into ONE MP4, clean up temp file, and surface errors',
      (tester) async {
        final originalFrames = PosterFrames.list;
        addTearDown(() => PosterFrames.list = originalFrames);

        PosterFrames.list = [
          const PosterFrameDef(
            id: 'none',
            name: 'No Frame',
            previewColor: Colors.grey,
          ),
          const PosterFrameDef(
            id: 'admin_kesariya',
            name: 'Royal Kesariya',
            previewColor: Colors.orange,
          ),
        ];

        final tempDir = Directory.systemTemp.createTempSync('video_widget_3_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        Completer<void>? exportCompleter = Completer<void>();
        final fakeExport = _FakeVideoExportService(
          tempDir: tempDir,
          composeCompleter: () async {
            final c = exportCompleter;
            if (c != null && !c.isCompleted) {
              await c.future;
            }
          },
        );

        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          MaterialApp(
            home: FestivalVideoEditorScreen(
              title: 'Navratri Video',
              videoUrl: 'https://cdn.example.test/navratri.mp4',
              festivalId: 'fest-3',
              user: _sampleUser(),
              exportService: fakeExport,
              skipVideoInitForTest: true,
              videoPlayerBuilder: (_) => const ColoredBox(color: Colors.black),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Download and verify loading indicator while compositing
        final downloadBtnFinder = find.byKey(
          const ValueKey('video_download_button'),
        );
        await tester.ensureVisible(downloadBtnFinder);
        await tester.pumpAndSettle();
        await tester.tap(downloadBtnFinder);
        await tester.pump();
        await tester.pump();
        expect(find.text('વિડિયો બની રહ્યો છે...'), findsOneWidget);

        exportCompleter.complete();
        exportCompleter = null;
        await tester.pumpAndSettle();

        expect(fakeExport.captureCount, 1);
        expect(fakeExport.exportMergedCount, 1);
        expect(fakeExport.lastForSharing, isFalse);
        expect(fakeExport.lastCapturedBytes, isNotEmpty);
        expect(fakeExport.saveGalleryCount, 1);
        expect(fakeExport.lastSavedGalleryFile!.path.endsWith('.mp4'), isTrue);
        // Temporary merged MP4 for gallery export was cleaned up after Gal.putVideo.
        expect(fakeExport.cleanupCount, 1);
        expect(fakeExport.lastSavedGalleryFile!.existsSync(), isFalse);
        expect(
          find.text('Navratri Video framed video saved to your gallery.'),
          findsOneWidget,
        );

        // Dismiss floating SnackBar before tapping Share button underneath
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Tap Share
        final shareBtnFinder = find.byKey(const ValueKey('video_share_button'));
        await tester.ensureVisible(shareBtnFinder);
        await tester.pumpAndSettle();
        await tester.tap(shareBtnFinder);
        await tester.pumpAndSettle();

        expect(fakeExport.captureCount, 2);
        expect(fakeExport.exportMergedCount, 2);
        expect(fakeExport.lastForSharing, isTrue);
        expect(fakeExport.shareCount, 1);
        expect(fakeExport.lastSharedVideoFile!.path.endsWith('.mp4'), isTrue);

        // Verify compositor error shows SnackBar cleanly
        final failingExport = _FakeVideoExportService(
          tempDir: tempDir,
          shouldFailCompose: true,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: FestivalVideoEditorScreen(
              key: const ValueKey('fail_editor'),
              title: 'Fail Video',
              videoUrl: 'https://cdn.example.test/fail.mp4',
              festivalId: 'fest-4',
              user: _sampleUser(),
              exportService: failingExport,
              skipVideoInitForTest: true,
              videoPlayerBuilder: (_) => const ColoredBox(color: Colors.black),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final failDownloadFinder = find.byKey(
          const ValueKey('video_download_button'),
        );
        await tester.ensureVisible(failDownloadFinder);
        await tester.pumpAndSettle();
        await tester.tap(failDownloadFinder);
        await tester.pumpAndSettle();

        expect(failingExport.saveGalleryCount, 0);
        expect(
          find.textContaining('Could not download framed video:'),
          findsOneWidget,
        );
      },
    );
  });
}
