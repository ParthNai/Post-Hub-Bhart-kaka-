import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'my_designs_archive_service.dart';

typedef VideoCompositorCallback =
    Future<File> Function({
      required String videoPath,
      required String overlayPngPath,
      required String outputPath,
    });

/// Real poster image and framed video export/sharing service.
class PosterExportService {
  PosterExportService({
    http.Client? httpClient,
    this.videoCompositor,
    this.exportDirectoryResolver,
    this.tempDirectoryResolver,
  }) : _httpClient = httpClient ?? http.Client();

  static const MethodChannel _videoCompositorChannel = MethodChannel(
    'com.panchayatpost/video_compositor',
  );

  final http.Client _httpClient;
  final VideoCompositorCallback? videoCompositor;
  final Directory Function()? exportDirectoryResolver;
  final Directory Function()? tempDirectoryResolver;

  /// Captures the widget subtree wrapped with [repaintBoundaryKey] as image bytes.
  Future<Uint8List?> captureBoundaryToBytes(
    GlobalKey repaintBoundaryKey, {
    double pixelRatio = 2.0,
  }) async {
    await WidgetsBinding.instance.endOfFrame;
    final boundary =
        repaintBoundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;

    if (boundary == null) return null;

    final image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      final ByteData? byteData = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      return byteData?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  Future<void> savePosterToGallery({
    required Uint8List bytes,
    required String filename,
  }) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      throw UnsupportedError(
        'Saving to the device gallery is available on Android and iOS.',
      );
    }

    await Gal.putImageBytes(bytes, name: filename);
  }

  /// Writes raw image bytes to the local file system with the requested filename and format.
  Future<File> savePosterToFile({
    required Uint8List bytes,
    required String filename,
    required String format,
  }) async {
    final Directory directory = await _getExportDirectory();
    final sanitizedFormat = format.toLowerCase().replaceAll('.', '');
    final filePath = '${directory.path}/$filename.$sanitizedFormat';
    final file = File(filePath);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// Cross-platform helper returning the saved path string for screens.
  Future<String> savePosterAndGetPath({
    required Uint8List bytes,
    required String filename,
    String format = 'png',
  }) async {
    final file = await savePosterToFile(
      bytes: bytes,
      filename: filename,
      format: format,
    );
    return file.path;
  }

  /// Shares the given poster file via native device sharing or app-specific target.
  Future<ShareResult> sharePosterFile({
    required File file,
    String? text,
    String? platform,
  }) async {
    final xFile = XFile(file.path, mimeType: 'image/png');
    final caption = text?.trim();

    return SharePlus.instance.share(
      ShareParams(
        files: [xFile],
        text: (caption != null && caption.isNotEmpty) ? caption : null,
      ),
    );
  }

  /// Cross-platform helper sharing by existing path or image bytes.
  Future<ShareResult> sharePosterBytesOrPath({
    Uint8List? bytes,
    String? filePath,
    String filename = 'poster',
    String format = 'png',
    String? text,
    String? platform,
  }) async {
    if (filePath != null && filePath.isNotEmpty) {
      final existing = File(filePath);
      if (existing.existsSync() || bytes == null) {
        return sharePosterFile(
          file: existing,
          text: text,
          platform: platform,
        );
      }
    }
    if (bytes == null || bytes.isEmpty) {
      throw StateError('No poster bytes available to share.');
    }
    final tempDir = await _getTempDirectory();
    final sanitizedFormat = format.toLowerCase().replaceAll('.', '');
    final tempFile = File('${tempDir.path}/$filename.$sanitizedFormat');
    await tempFile.writeAsBytes(bytes, flush: true);
    return sharePosterFile(
      file: tempFile,
      text: text,
      platform: platform,
    );
  }

  /// Downloads a remote MP4 video to a local file in [targetDirectory] (or temp).
  Future<File> downloadVideoToFile({
    required String videoUrl,
    required String filename,
    Directory? targetDirectory,
  }) async {
    final res = await _httpClient
        .get(Uri.parse(videoUrl))
        .timeout(const Duration(seconds: 60));
    if (res.statusCode < 200 || res.statusCode >= 300 || res.bodyBytes.isEmpty) {
      throw StateError('Failed to download video (HTTP ${res.statusCode}).');
    }
    final directory = targetDirectory ?? await _getTempDirectory();
    if (!directory.existsSync()) {
      directory.createSync(recursive: true);
    }
    final filePath = '${directory.path}/$filename.mp4';
    final file = File(filePath);
    await file.writeAsBytes(res.bodyBytes, flush: true);
    return file;
  }

  /// Composites a transparent PNG [overlayPngPath] over the bottom edge of
  /// [videoPath] without altering the video height/duration and keeping audio.
  Future<File> composeVideoWithBottomOverlay({
    required String videoPath,
    required String overlayPngPath,
    required String outputPath,
  }) async {
    final customCompositor = videoCompositor;
    if (customCompositor != null) {
      return customCompositor(
        videoPath: videoPath,
        overlayPngPath: overlayPngPath,
        outputPath: outputPath,
      );
    }

    final resultPath = await _videoCompositorChannel
        .invokeMethod<String>('composeBottomFrame', <String, dynamic>{
          'videoPath': videoPath,
          'overlayPngPath': overlayPngPath,
          'outputPath': outputPath,
        });
    final resolvedPath = (resultPath != null && resultPath.isNotEmpty)
        ? resultPath
        : outputPath;
    final outputFile = File(resolvedPath);
    if (!outputFile.existsSync() || outputFile.lengthSync() == 0) {
      throw StateError('Merged video output was not created.');
    }
    return outputFile;
  }

  /// Downloads [videoUrl], optionally composites [bottomOverlayPngBytes] onto the
  /// bottom of the video into one merged MP4, and cleans up intermediate files.
  Future<File> exportMergedVideoFile({
    required String videoUrl,
    required String filename,
    Uint8List? bottomOverlayPngBytes,
    bool forSharing = false,
  }) async {
    final tempDir = await _getTempDirectory();
    if (!tempDir.existsSync()) {
      tempDir.createSync(recursive: true);
    }

    final rawVideoFile = await downloadVideoToFile(
      videoUrl: videoUrl,
      filename: '${filename}_raw',
      targetDirectory: tempDir,
    );

    if (bottomOverlayPngBytes == null || bottomOverlayPngBytes.isEmpty) {
      if (forSharing) {
        final shareFile = await _copyToShareCache(rawVideoFile, filename);
        await cleanupTempFile(rawVideoFile);
        return shareFile;
      }
      return rawVideoFile;
    }

    final overlayFile = File('${tempDir.path}/${filename}_overlay.png');
    await overlayFile.writeAsBytes(bottomOverlayPngBytes, flush: true);

    try {
      final outDir = forSharing ? await _getShareCacheDirectory() : tempDir;
      if (!outDir.existsSync()) {
        outDir.createSync(recursive: true);
      }
      final outputPath = '${outDir.path}/$filename.mp4';
      return await composeVideoWithBottomOverlay(
        videoPath: rawVideoFile.path,
        overlayPngPath: overlayFile.path,
        outputPath: outputPath,
      );
    } finally {
      await cleanupTempFile(rawVideoFile);
      await cleanupTempFile(overlayFile);
    }
  }

  /// Cross-platform helper exporting and saving a video cleanly.
  Future<void> downloadOrSaveVideo({
    required String videoUrl,
    required String filename,
    Uint8List? bottomOverlayPngBytes,
  }) async {
    File? mergedFile;
    try {
      mergedFile = await exportMergedVideoFile(
        videoUrl: videoUrl,
        filename: filename,
        bottomOverlayPngBytes: bottomOverlayPngBytes,
        forSharing: false,
      );
      await MyDesignsArchiveService.instance.saveFileCopy(
        sourcePath: mergedFile.path,
        filename: filename,
        extension: 'mp4',
        mediaType: 'video',
      );
      await saveVideoToGallery(file: mergedFile);
    } finally {
      await cleanupTempFile(mergedFile);
    }
  }

  /// Cross-platform helper exporting and sharing a video cleanly, saving a
  /// copy in `my_designs/` before opening the system Share sheet.
  Future<ShareResult> exportAndShareVideo({
    required String videoUrl,
    required String filename,
    Uint8List? bottomOverlayPngBytes,
    String? text,
  }) async {
    final mergedFile = await exportMergedVideoFile(
      videoUrl: videoUrl,
      filename: filename,
      bottomOverlayPngBytes: bottomOverlayPngBytes,
      forSharing: true,
    );
    await MyDesignsArchiveService.instance.saveFileCopy(
      sourcePath: mergedFile.path,
      filename: filename,
      extension: 'mp4',
      mediaType: 'video',
    );
    return shareVideoFile(videoFile: mergedFile, text: text);
  }

  /// Re-saves an already-archived image or video file to the device gallery
  /// without creating a duplicate entry in `my_designs/`.
  Future<void> saveArchivedMediaToGallery({
    required String filePath,
    required String mediaType,
    required String filename,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('Saved design file not found', filePath);
    }
    if (mediaType.toLowerCase() == 'video') {
      await saveVideoToGallery(file: file);
      return;
    }
    final bytes = await file.readAsBytes();
    await savePosterToGallery(bytes: bytes, filename: filename);
  }

  /// Shares an already-archived image or video file via the system share sheet.
  Future<ShareResult> shareArchivedMedia({
    required String filePath,
    required String mediaType,
    String? text,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('Saved design file not found', filePath);
    }
    if (mediaType.toLowerCase() == 'video') {
      return shareVideoFile(videoFile: file, text: text);
    }
    return sharePosterFile(file: file, text: text);
  }

  /// Saves a local video file to the device gallery.
  Future<void> saveVideoToGallery({required File file}) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      throw UnsupportedError(
        'Saving videos to the device gallery is available on Android and iOS.',
      );
    }
    await Gal.putVideo(file.path);
  }

  /// Shares a single combined MP4 video file via the native share sheet.
  Future<ShareResult> shareVideoFile({
    required File videoFile,
    String? text,
  }) async {
    final caption = text?.trim();
    return SharePlus.instance.share(
      ShareParams(
        files: [XFile(videoFile.path, mimeType: 'video/mp4')],
        text: (caption != null && caption.isNotEmpty) ? caption : null,
      ),
    );
  }

  Future<void> cleanupTempFile(File? file) async {
    if (file == null) return;
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  Future<File> _copyToShareCache(File source, String filename) async {
    final cacheDir = await _getShareCacheDirectory();
    if (!cacheDir.existsSync()) {
      cacheDir.createSync(recursive: true);
    }
    final targetPath = '${cacheDir.path}/$filename.mp4';
    return source.copy(targetPath);
  }

  Future<Directory> _getShareCacheDirectory() async {
    final tempDir = await _getTempDirectory();
    final cacheDir = Directory('${tempDir.path}/video_share_cache');
    if (cacheDir.existsSync()) {
      final cutoff = DateTime.now().subtract(const Duration(minutes: 10));
      for (final entity in cacheDir.listSync()) {
        if (entity is File) {
          try {
            if (entity.lastModifiedSync().isBefore(cutoff)) {
              entity.deleteSync();
            }
          } catch (_) {}
        }
      }
    }
    return cacheDir;
  }

  Future<Directory> _getTempDirectory() async {
    final custom = tempDirectoryResolver?.call();
    if (custom != null) return custom;
    try {
      return await getTemporaryDirectory();
    } catch (_) {
      return Directory.systemTemp;
    }
  }

  Future<Directory> _getExportDirectory() async {
    final custom = exportDirectoryResolver?.call();
    if (custom != null) return custom;
    try {
      return await getApplicationDocumentsDirectory();
    } catch (_) {
      return Directory.systemTemp;
    }
  }
}
