import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

const List<String> _imageExtensions = <String>[
  '.png',
  '.jpg',
  '.jpeg',
  '.webp',
];

const List<String> _videoExtensions = <String>[
  '.mp4',
  '.mov',
  '.webm',
  '.m4v',
];

/// Resolves the app-internal `my_designs` directory path under
/// `getApplicationDocumentsDirectory()`. Returns `null` if unavailable
/// (e.g. in unit tests where `path_provider` is not registered and no
/// [overrideDirPath] was supplied).
Future<String?> resolveMyDesignsDirectoryPath({String? overrideDirPath}) async {
  try {
    final String basePath;
    if (overrideDirPath != null && overrideDirPath.trim().isNotEmpty) {
      basePath = overrideDirPath.trim();
    } else {
      final docsDir = await getApplicationDocumentsDirectory().timeout(
        const Duration(milliseconds: 500),
      );
      basePath = '${docsDir.path}${Platform.pathSeparator}my_designs';
    }
    final dir = Directory(basePath);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir.path;
  } on MissingPluginException {
    return null;
  } catch (_) {
    return null;
  }
}

String _sanitizeFilePart(String raw) {
  final cleaned = raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\.(png|jpg|jpeg|webp|mp4|mov|webm)$'), '')
      .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');
  if (cleaned.isEmpty) return 'poster';
  return cleaned.length > 48 ? cleaned.substring(0, 48) : cleaned;
}

String _normalizeExtension(String extension, String defaultExt) {
  var ext = extension.trim().toLowerCase();
  if (ext.startsWith('.')) ext = ext.substring(1);
  return ext.isEmpty ? defaultExt : ext;
}

String _mediaTypeForExtension(String path) {
  final lower = path.toLowerCase();
  for (final ext in _videoExtensions) {
    if (lower.endsWith(ext)) return 'video';
  }
  for (final ext in _imageExtensions) {
    if (lower.endsWith(ext)) return 'image';
  }
  return '';
}

Future<({String path, int sizeBytes})?> archiveWriteBytesToMyDesigns({
  required Uint8List bytes,
  required String filename,
  required String extension,
  String? overrideDirPath,
  int? timestampMs,
}) async {
  final dirPath =
      await resolveMyDesignsDirectoryPath(overrideDirPath: overrideDirPath);
  if (dirPath == null || bytes.isEmpty) return null;

  final ts = timestampMs ?? DateTime.now().millisecondsSinceEpoch;
  final safeName = _sanitizeFilePart(filename);
  final ext = _normalizeExtension(extension, 'png');
  final targetPath =
      '$dirPath${Platform.pathSeparator}design_${ts}_$safeName.$ext';

  final file = File(targetPath);
  file.writeAsBytesSync(bytes, flush: true);
  return (path: file.path, sizeBytes: bytes.length);
}

Future<({String path, int sizeBytes})?> archiveCopyFileToMyDesigns({
  required String sourcePath,
  required String filename,
  required String extension,
  String? overrideDirPath,
  int? timestampMs,
}) async {
  final src = File(sourcePath);
  if (!src.existsSync()) return null;

  final dirPath =
      await resolveMyDesignsDirectoryPath(overrideDirPath: overrideDirPath);
  if (dirPath == null) return null;

  // Do not duplicate a file that is already stored inside my_designs/.
  final normalizedSource = src.absolute.path;
  final normalizedDir = Directory(dirPath).absolute.path;
  if (normalizedSource.startsWith(normalizedDir)) {
    final len = src.lengthSync();
    return (path: src.path, sizeBytes: len);
  }

  final ts = timestampMs ?? DateTime.now().millisecondsSinceEpoch;
  final safeName = _sanitizeFilePart(filename);
  final ext = _normalizeExtension(
    extension,
    sourcePath.toLowerCase().endsWith('.mp4') ? 'mp4' : 'png',
  );
  final targetPath =
      '$dirPath${Platform.pathSeparator}design_${ts}_$safeName.$ext';

  final copied = src.copySync(targetPath);
  final sizeBytes = copied.lengthSync();
  return (path: copied.path, sizeBytes: sizeBytes);
}

Future<List<({String path, int modifiedAtMs, int sizeBytes, String mediaType})>>
    archiveScanDirectories({
  String? overrideDirPath,
  List<String>? externalFallbackDirs,
}) async {
  final results =
      <({String path, int modifiedAtMs, int sizeBytes, String mediaType})>[];
  final seenPaths = <String>{};

  Future<void> scanDir(String dirPath, {required bool filterByPrefix}) async {
    try {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) return;
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final mediaType = _mediaTypeForExtension(entity.path);
        if (mediaType.isEmpty) continue;
        final lowerName =
            entity.uri.pathSegments.lastOrNull?.toLowerCase() ?? '';
        if (filterByPrefix &&
            !(lowerName.startsWith('design_') ||
                lowerName.startsWith('panchayat_') ||
                lowerName.startsWith('festival_') ||
                lowerName.startsWith('greeting_') ||
                lowerName.startsWith('poster_'))) {
          continue;
        }
        final canonical = entity.absolute.path;
        if (!seenPaths.add(canonical)) continue;
        try {
          final stat = entity.statSync();
          if (stat.size <= 0) continue;
          results.add((
            path: entity.path,
            modifiedAtMs: stat.modified.millisecondsSinceEpoch,
            sizeBytes: stat.size,
            mediaType: mediaType,
          ));
        } catch (_) {
          // Ignore unreadable file stat errors.
        }
      }
    } catch (_) {
      // Scoped storage / permission denied on external directories is optional.
    }
  }

  final primaryDir =
      await resolveMyDesignsDirectoryPath(overrideDirPath: overrideDirPath);
  if (primaryDir != null) {
    await scanDir(primaryDir, filterByPrefix: false);
  }

  final fallbacks = externalFallbackDirs ??
      (Platform.isAndroid
          ? const <String>[
              '/storage/emulated/0/Pictures/Panchayat Post',
              '/storage/emulated/0/Movies/Panchayat Post',
              '/storage/emulated/0/Pictures',
            ]
          : const <String>[]);

  for (final dirPath in fallbacks) {
    final filterByPrefix =
        dirPath.endsWith('/Pictures') || dirPath.endsWith(r'\Pictures');
    await scanDir(dirPath, filterByPrefix: filterByPrefix);
  }

  return results;
}

Future<bool> archiveFileExists(String path) async {
  if (path.isEmpty) return false;
  if (path.startsWith('data:') || path.startsWith('http')) return true;
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}

Future<void> archiveDeleteFile(String path) async {
  if (path.isEmpty || path.startsWith('data:') || path.startsWith('http')) {
    return;
  }
  try {
    final file = File(path);
    if (file.existsSync()) {
      file.deleteSync();
    }
  } catch (_) {
    // Best-effort local file cleanup.
  }
}

Future<Uint8List?> archiveReadFileBytes(String path) async {
  if (path.isEmpty || path.startsWith('data:') || path.startsWith('http')) {
    return null;
  }
  try {
    final file = File(path);
    if (!await file.exists()) return null;
    return await file.readAsBytes();
  } catch (_) {
    return null;
  }
}

VideoPlayerController? archiveCreateVideoController(String path) {
  if (path.isEmpty) return null;
  if (path.startsWith('http://') || path.startsWith('https://')) {
    return VideoPlayerController.networkUrl(Uri.parse(path));
  }
  final file = File(path);
  if (!file.existsSync()) return null;
  return VideoPlayerController.file(file);
}
