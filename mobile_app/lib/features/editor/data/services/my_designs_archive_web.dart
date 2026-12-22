import 'dart:convert';
import 'dart:typed_data';

import 'package:video_player/video_player.dart';

/// Web implementation of the My Designs archive storage helpers.
/// Files cannot be written to an OS filesystem on Web, so exported images
/// under 2 MB are stored as data URLs in the SharedPreferences index.
Future<String?> resolveMyDesignsDirectoryPath({String? overrideDirPath}) async =>
    null;

String _mimeForExtension(String extension) {
  final ext = extension.trim().toLowerCase().replaceFirst('.', '');
  switch (ext) {
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'webp':
      return 'image/webp';
    case 'png':
    default:
      return 'image/png';
  }
}

Future<({String path, int sizeBytes})?> archiveWriteBytesToMyDesigns({
  required Uint8List bytes,
  required String filename,
  required String extension,
  String? overrideDirPath,
  int? timestampMs,
}) async {
  // Keep Web SharedPreferences storage well below browser quota (~5 MB).
  if (bytes.isEmpty || bytes.length > 2 * 1024 * 1024) return null;
  final mime = _mimeForExtension(extension);
  final dataUri = 'data:$mime;base64,${base64Encode(bytes)}';
  return (path: dataUri, sizeBytes: bytes.length);
}

Future<({String path, int sizeBytes})?> archiveCopyFileToMyDesigns({
  required String sourcePath,
  required String filename,
  required String extension,
  String? overrideDirPath,
  int? timestampMs,
}) async =>
    null;

Future<List<({String path, int modifiedAtMs, int sizeBytes, String mediaType})>>
    archiveScanDirectories({
  String? overrideDirPath,
  List<String>? externalFallbackDirs,
}) async =>
        const [];

Future<bool> archiveFileExists(String path) async =>
    path.startsWith('data:') || path.startsWith('http');

Future<void> archiveDeleteFile(String path) async {}

Future<Uint8List?> archiveReadFileBytes(String path) async {
  if (!path.startsWith('data:')) return null;
  final comma = path.indexOf(',');
  if (comma <= 0 || comma >= path.length - 1) return null;
  try {
    return base64Decode(path.substring(comma + 1));
  } catch (_) {
    return null;
  }
}

VideoPlayerController? archiveCreateVideoController(String path) {
  if (path.startsWith('http://') || path.startsWith('https://')) {
    return VideoPlayerController.networkUrl(Uri.parse(path));
  }
  return null;
}
