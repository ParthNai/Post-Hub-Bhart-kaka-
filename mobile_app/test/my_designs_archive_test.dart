import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/data/services/design_storage_service.dart';
import 'package:panchayat_post/features/editor/data/services/my_designs_archive_service.dart';
import 'package:panchayat_post/features/editor/data/services/poster_export_service.dart';
import 'package:panchayat_post/features/editor/presentation/screens/my_designs_screen.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 1x1 transparent PNG bytes so Image.file / Image.memory decodes cleanly.
final Uint8List _kValidPngBytes = Uint8List.fromList(<int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

class _FakeAuthService extends AuthService {
  _FakeAuthService(this._user);
  final UserProfile _user;

  @override
  Future<UserProfile?> getCurrentUser({bool refreshRemote = false}) async =>
      _user;
}

class _FakeArchiveExportService extends PosterExportService {
  final List<({String filePath, String mediaType, String filename})>
  savedToGallery = [];
  final List<({String filePath, String mediaType})> sharedMedia = [];

  @override
  Future<void> saveArchivedMediaToGallery({
    required String filePath,
    required String mediaType,
    required String filename,
  }) async {
    savedToGallery.add((
      filePath: filePath,
      mediaType: mediaType,
      filename: filename,
    ));
  }

  @override
  Future<ShareResult> shareArchivedMedia({
    required String filePath,
    required String mediaType,
    String? text,
  }) async {
    sharedMedia.add((filePath: filePath, mediaType: mediaType));
    return const ShareResult('shared', ShareResultStatus.success);
  }
}

void main() {
  late Directory tempRoot;
  late Directory myDesignsDir;
  late MyDesignsArchiveService archiveService;
  late UserProfile testUser;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tempRoot = Directory.systemTemp.createTempSync('my_designs_archive_test_');
    myDesignsDir = Directory(
      '${tempRoot.path}${Platform.pathSeparator}my_designs',
    )..createSync(recursive: true);
    archiveService = MyDesignsArchiveService(
      directoryOverridePath: myDesignsDir.path,
      externalFallbackDirsOverride: const [],
    );
    testUser = UserProfile(
      userId: 'user_42',
      fullName: 'Ramesh Patel',
      username: 'ramesh42',
      passwordHash: 'hash',
      createdAt: DateTime(2026, 1, 1),
      acceptedLegalTimestamp: DateTime(2026, 1, 1),
    );
  });

  tearDown(() {
    if (tempRoot.existsSync()) {
      tempRoot.deleteSync(recursive: true);
    }
  });

  group('MyDesignsArchiveService unit tests', () {
    test(
      'saves image bytes to my_designs/ and records index newest-first',
      () async {
        final first = await archiveService.saveImageBytes(
          bytes: _kValidPngBytes,
          filename: 'diwali_greeting',
          title: 'Diwali Greeting',
          category: 'Greeting',
          userId: 'user_42',
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        );
        final second = await archiveService.saveImageBytes(
          bytes: _kValidPngBytes,
          filename: 'holi_poster',
          title: 'Holi Poster',
          category: 'Festival Poster',
          userId: 'user_42',
          createdAt: DateTime.now().subtract(const Duration(hours: 1)),
        );

        expect(first, isNotNull);
        expect(second, isNotNull);
        expect(File(first!.filePath).existsSync(), isTrue);
        expect(first.filePath.startsWith(myDesignsDir.path), isTrue);
        expect(archiveService.revisionNotifier.value, 2);

        final loaded = await archiveService.loadSavedDesigns(userId: 'user_42');
        expect(loaded.length, 2);
        expect(loaded.first.title, 'Holi Poster');
        expect(loaded.last.title, 'Diwali Greeting');
        expect(loaded.first.fileSizeBytes, _kValidPngBytes.length);
      },
    );

    test('deletes app-owned designs at least 24 hours old', () async {
      final expired = await archiveService.saveImageBytes(
        bytes: _kValidPngBytes,
        filename: 'expired_design',
        title: 'Expired Design',
        userId: 'user_42',
        createdAt: DateTime.now().subtract(const Duration(hours: 24)),
      );
      final recent = await archiveService.saveImageBytes(
        bytes: _kValidPngBytes,
        filename: 'recent_design',
        title: 'Recent Design',
        userId: 'user_42',
        createdAt: DateTime.now().subtract(const Duration(hours: 23)),
      );

      final loaded = await archiveService.loadSavedDesigns(userId: 'user_42');

      expect(loaded.map((entry) => entry.id), contains(recent!.id));
      expect(loaded.map((entry) => entry.id), isNot(contains(expired!.id)));
      expect(File(expired.filePath).existsSync(), isFalse);
      expect(File(recent.filePath).existsSync(), isTrue);
    });

    test('copies video file with pending metadata and avoids duplicate copy inside my_designs/', () async {
      final srcVideo = File(
        '${tempRoot.path}${Platform.pathSeparator}temp_render.mp4',
      )..writeAsBytesSync(<int>[1, 2, 3, 4, 5, 6, 7, 8]);

      archiveService.setPendingExportMetadata(
        title: 'Navratri Garba Video',
        category: 'Festival Video',
        userId: 'user_42',
      );
      final saved = await archiveService.saveFileCopy(
        sourcePath: srcVideo.path,
        filename: 'navratri_garba',
        mediaType: 'video',
        createdAt: DateTime.now().subtract(const Duration(hours: 1)),
      );

      expect(saved, isNotNull);
      expect(saved!.isVideo, isTrue);
      expect(saved.title, 'Navratri Garba Video');
      expect(saved.category, 'Festival Video');
      expect(File(saved.filePath).existsSync(), isTrue);

      // Attempting saveFileCopy from a path already in my_designs/ does not create a second file.
      final filesBefore = myDesignsDir.listSync().length;
      await archiveService.saveFileCopy(
        sourcePath: saved.filePath,
        filename: 'navratri_garba',
        mediaType: 'video',
      );
      final filesAfter = myDesignsDir.listSync().length;
      expect(filesAfter, filesBefore);
    });

    test('scans my_designs/, discovers untracked files, prunes deleted files, and skips unreadable external dirs', () async {
      final saved = await archiveService.saveImageBytes(
        bytes: _kValidPngBytes,
        filename: 'to_delete_externally',
        title: 'Deleted Externally',
        userId: 'user_42',
        createdAt: DateTime.now().subtract(const Duration(hours: 1)),
      );
      File(saved!.filePath).deleteSync();

      // Add an unindexed file directly into my_designs/.
      final rawFile = File(
        '${myDesignsDir.path}${Platform.pathSeparator}design_1700000000000_ganesh_poster.png',
      )..writeAsBytesSync(_kValidPngBytes);

      final fallbackService = MyDesignsArchiveService(
        directoryOverridePath: myDesignsDir.path,
        externalFallbackDirsOverride: const [
          '/non_existent_external_pictures_dir',
        ],
      );
      final loaded = await fallbackService.loadSavedDesigns(userId: 'user_42');
      expect(loaded.length, 1);
      expect(loaded.single.filePath, rawFile.path);
      expect(loaded.single.title, 'Ganesh Poster');
    });

    test('deleteDesign removes both file on disk and SharedPreferences index entry', () async {
      final saved = await archiveService.saveImageBytes(
        bytes: _kValidPngBytes,
        filename: 'republic_day',
        title: 'Republic Day',
        userId: 'user_42',
      );
      expect(File(saved!.filePath).existsSync(), isTrue);

      await archiveService.deleteDesign(saved);
      expect(File(saved.filePath).existsSync(), isFalse);
      final loaded = await archiveService.loadSavedDesigns(userId: 'user_42');
      expect(loaded, isEmpty);
    });
  });

  group('MyDesignsScreen archive integration widget tests', () {
    testWidgets(
      'loads archived images & videos, refreshes on revisionNotifier, previews, shares, downloads without duplicate, and deletes',
      (tester) async {
        final imgEntry = await archiveService.saveImageBytes(
          bytes: _kValidPngBytes,
          filename: 'makar_sankranti',
          title: 'Makar Sankranti Poster',
          category: 'Festival Poster',
          userId: 'user_42',
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        );
        final videoSrc = File(
          '${tempRoot.path}${Platform.pathSeparator}clip.mp4',
        )..writeAsBytesSync(<int>[1, 2, 3, 4]);
        final vidEntry = await archiveService.saveFileCopy(
          sourcePath: videoSrc.path,
          filename: 'holi_reel',
          title: 'Holi Video Greeting',
          category: 'Festival Video',
          mediaType: 'video',
          userId: 'user_42',
          createdAt: DateTime.now().subtract(const Duration(hours: 1)),
        );

        final fakeExport = _FakeArchiveExportService();

        await tester.pumpWidget(
          LocaleScope(
            controller: LocaleController(initialLanguage: 'en'),
            child: MaterialApp(
              home: MyDesignsScreen(
                storageService: DesignStorageService(),
                exportService: fakeExport,
                authService: _FakeAuthService(testUser),
                archiveService: archiveService,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Both archived items appear (newest-first, video has VIDEO badge).
        expect(find.text('Holi Video Greeting'), findsOneWidget);
        expect(find.text('Makar Sankranti Poster'), findsOneWidget);
        expect(find.text('VIDEO'), findsOneWidget);

        // Simulate an editor export completing while MyDesignsScreen is mounted -> auto-refresh!
        await archiveService.saveImageBytes(
          bytes: _kValidPngBytes,
          filename: 'new_export',
          title: 'Fresh Greeting Export',
          category: 'Greeting',
          userId: 'user_42',
          createdAt: DateTime.now(),
        );
        await tester.pumpAndSettle();
        expect(find.text('Fresh Greeting Export'), findsOneWidget);

        // Tap the artwork inside the image card to open the Archived Preview modal.
        final imageCardImageFinder = find.descendant(
          of: find.byKey(ValueKey('design_card_grid_${imgEntry!.id}')),
          matching: find.byType(Image),
        );
        await tester.ensureVisible(imageCardImageFinder);
        await tester.pumpAndSettle();
        await tester.tap(imageCardImageFinder);
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey('archived_preview_dialog_${imgEntry.id}')),
          findsOneWidget,
        );

        // Re-download to gallery from preview dialog (does not duplicate file in my_designs/).
        final countBeforeDownload = myDesignsDir.listSync().length;
        await tester.tap(
          find.descendant(
            of: find.byKey(ValueKey('archived_preview_dialog_${imgEntry.id}')),
            matching: find.byIcon(Icons.file_download_outlined),
          ),
        );
        await tester.pumpAndSettle();
        expect(fakeExport.savedToGallery.length, 1);
        expect(fakeExport.savedToGallery.single.filePath, imgEntry.filePath);
        expect(myDesignsDir.listSync().length, countBeforeDownload);

        // Share via card context menu.
        await tester.ensureVisible(
          find.byKey(ValueKey('menu_btn_${vidEntry!.id}')),
        );
        await tester.tap(find.byKey(ValueKey('menu_btn_${vidEntry.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Share'));
        await tester.pumpAndSettle();
        expect(fakeExport.sharedMedia.length, 1);
        expect(fakeExport.sharedMedia.single.mediaType, 'video');
        expect(fakeExport.sharedMedia.single.filePath, vidEntry.filePath);

        // Delete image design via card context menu -> deletes local file + UI card + index.
        await tester.ensureVisible(
          find.byKey(ValueKey('menu_btn_${imgEntry.id}')),
        );
        await tester.tap(find.byKey(ValueKey('menu_btn_${imgEntry.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('delete_dialog_confirm')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(ValueKey('design_card_grid_${imgEntry.id}')),
          findsNothing,
        );
        expect(File(imgEntry.filePath).existsSync(), isFalse);
        final remaining = await archiveService.loadSavedDesigns(
          userId: 'user_42',
        );
        expect(remaining.any((e) => e.id == imgEntry.id), isFalse);
      },
    );
  });
}
