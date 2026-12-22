import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Web implementation of poster image capture, browser download, and sharing.
class PosterExportService {
  PosterExportService({http.Client? httpClient})
    : _httpClient = httpClient ?? http.Client();

  final http.Client _httpClient;

  static String _mimeTypeForFormat(String format) {
    switch (format.toLowerCase().replaceAll('.', '')) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'pdf':
        return 'application/pdf';
      default:
        return 'image/png';
    }
  }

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
    await savePosterAndGetPath(
      bytes: bytes,
      filename: filename,
      format: 'png',
    );
  }

  Future<String> savePosterAndGetPath({
    required Uint8List bytes,
    required String filename,
    String format = 'png',
  }) async {
    final sanitizedFormat = format.toLowerCase().replaceAll('.', '');
    final fullName = '$filename.$sanitizedFormat';
    final xFile = XFile.fromData(
      bytes,
      name: fullName,
      mimeType: _mimeTypeForFormat(sanitizedFormat),
    );
    await xFile.saveTo(fullName);
    return fullName;
  }

  Future<ShareResult> sharePosterBytesOrPath({
    Uint8List? bytes,
    String? filePath,
    String filename = 'poster',
    String format = 'png',
    String? text,
    String? platform,
  }) async {
    final caption = text?.trim();
    if (bytes == null || bytes.isEmpty) {
      throw StateError('No poster image available to share on Web.');
    }
    final sanitizedFormat = format.toLowerCase().replaceAll('.', '');
    final fullName = '$filename.$sanitizedFormat';
    final xFile = XFile.fromData(
      bytes,
      name: fullName,
      mimeType: _mimeTypeForFormat(sanitizedFormat),
    );
    try {
      return await SharePlus.instance.share(
        ShareParams(
          files: [xFile],
          text: (caption != null && caption.isNotEmpty) ? caption : null,
        ),
      );
    } catch (_) {
      // Desktop browsers may not support Web Share API with files; download instead.
      await xFile.saveTo(fullName);
      return const ShareResult(
        'downloaded',
        ShareResultStatus.success,
      );
    }
  }

  Future<void> downloadOrSaveVideo({
    required String videoUrl,
    required String filename,
    Uint8List? bottomOverlayPngBytes,
  }) async {
    try {
      final res = await _httpClient
          .get(Uri.parse(videoUrl))
          .timeout(const Duration(seconds: 60));
      if (res.statusCode >= 200 &&
          res.statusCode < 300 &&
          res.bodyBytes.isNotEmpty) {
        final fullName = '$filename.mp4';
        await XFile.fromData(
          res.bodyBytes,
          name: fullName,
          mimeType: 'video/mp4',
        ).saveTo(fullName);
        return;
      }
    } catch (_) {}
    await launchUrl(
      Uri.parse(videoUrl),
      mode: LaunchMode.externalApplication,
    );
  }

  Future<ShareResult> exportAndShareVideo({
    required String videoUrl,
    required String filename,
    Uint8List? bottomOverlayPngBytes,
    String? text,
  }) async {
    final caption = text?.trim();
    try {
      return await SharePlus.instance.share(
        ShareParams(
          uri: Uri.parse(videoUrl),
          text: (caption != null && caption.isNotEmpty) ? caption : null,
        ),
      );
    } catch (_) {
      await downloadOrSaveVideo(
        videoUrl: videoUrl,
        filename: filename,
        bottomOverlayPngBytes: bottomOverlayPngBytes,
      );
      return const ShareResult('downloaded', ShareResultStatus.success);
    }
  }

  /// Re-saves an already-archived image or data URL on Web without creating
  /// a duplicate entry in `my_designs/`.
  Future<void> saveArchivedMediaToGallery({
    required String filePath,
    required String mediaType,
    required String filename,
  }) async {
    if (filePath.startsWith('data:')) {
      final comma = filePath.indexOf(',');
      if (comma > 0 && comma < filePath.length - 1) {
        final bytes = base64Decode(filePath.substring(comma + 1));
        await savePosterToGallery(bytes: bytes, filename: filename);
        return;
      }
    }
    if (filePath.startsWith('http')) {
      await launchUrl(
        Uri.parse(filePath),
        mode: LaunchMode.externalApplication,
      );
    }
  }

  /// Shares an already-archived image or data URL on Web.
  Future<ShareResult> shareArchivedMedia({
    required String filePath,
    required String mediaType,
    String? text,
  }) async {
    if (filePath.startsWith('data:')) {
      final comma = filePath.indexOf(',');
      if (comma > 0 && comma < filePath.length - 1) {
        final bytes = base64Decode(filePath.substring(comma + 1));
        return sharePosterBytesOrPath(
          bytes: bytes,
          filePath: filePath,
          filename: 'design',
          format: mediaType.toLowerCase() == 'video' ? 'mp4' : 'png',
          text: text,
        );
      }
    }
    final caption = text?.trim();
    return SharePlus.instance.share(
      ShareParams(
        text: (caption != null && caption.isNotEmpty) ? caption : filePath,
      ),
    );
  }
}
