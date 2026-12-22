import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import 'my_designs_archive_io.dart'
    if (dart.library.js_interop) 'my_designs_archive_web.dart'
    as backend;

/// Metadata record for a downloaded, saved, or shared post / greeting / video
/// stored in the app's local `my_designs/` archive.
class SavedDesignEntry {
  const SavedDesignEntry({
    required this.id,
    required this.filePath,
    required this.mediaType,
    required this.title,
    required this.category,
    required this.createdAt,
    this.userId,
    this.fileSizeBytes,
  });

  final String id;
  final String filePath;
  final String mediaType; // 'image' or 'video'
  final String title;
  final String category;
  final DateTime createdAt;
  final String? userId;
  final int? fileSizeBytes;

  bool get isVideo => mediaType.trim().toLowerCase() == 'video';

  SavedDesignEntry copyWith({
    String? id,
    String? filePath,
    String? mediaType,
    String? title,
    String? category,
    DateTime? createdAt,
    String? userId,
    int? fileSizeBytes,
  }) {
    return SavedDesignEntry(
      id: id ?? this.id,
      filePath: filePath ?? this.filePath,
      mediaType: mediaType ?? this.mediaType,
      title: title ?? this.title,
      category: category ?? this.category,
      createdAt: createdAt ?? this.createdAt,
      userId: userId ?? this.userId,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'filePath': filePath,
      'mediaType': mediaType,
      'title': title,
      'category': category,
      'createdAt': createdAt.toIso8601String(),
      if (userId != null && userId!.isNotEmpty) 'userId': userId,
      if (fileSizeBytes != null) 'fileSizeBytes': fileSizeBytes,
    };
  }

  factory SavedDesignEntry.fromJson(Map<String, dynamic> json) {
    return SavedDesignEntry(
      id: (json['id'] ?? '').toString(),
      filePath: (json['filePath'] ?? '').toString(),
      mediaType: (json['mediaType'] ?? 'image').toString(),
      title: (json['title'] ?? 'Saved Design').toString(),
      category: (json['category'] ?? 'Festival Poster').toString(),
      createdAt:
          DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      userId: json['userId']?.toString(),
      fileSizeBytes: json['fileSizeBytes'] is num
          ? (json['fileSizeBytes'] as num).toInt()
          : int.tryParse('${json['fileSizeBytes']}'),
    );
  }
}

class _PendingExportMetadata {
  const _PendingExportMetadata({
    required this.title,
    required this.category,
    this.userId,
  });

  final String title;
  final String category;
  final String? userId;
}

/// Manages local `getApplicationDocumentsDirectory()/my_designs/` copies and
/// their `SharedPreferences` JSON index for all exported/shared posts,
/// greetings, and videos.
class MyDesignsArchiveService {
  MyDesignsArchiveService({
    this.directoryOverridePath,
    this.externalFallbackDirsOverride,
  });

  static final MyDesignsArchiveService instance = MyDesignsArchiveService();
  static const String storageKey = 'user_saved_designs_archive_v1';

  /// Optional directory override for tests (instead of platform path_provider).
  final String? directoryOverridePath;

  /// Optional external Pictures directories override for tests.
  final List<String>? externalFallbackDirsOverride;

  /// Incremented whenever entries are added or removed so MyDesignsScreen
  /// automatically refreshes.
  final ValueNotifier<int> revisionNotifier = ValueNotifier<int>(0);

  _PendingExportMetadata? _pendingMetadata;

  void setPendingExportMetadata({
    required String title,
    String category = 'Festival Video',
    String? userId,
  }) {
    _pendingMetadata = _PendingExportMetadata(
      title: title,
      category: category,
      userId: userId,
    );
  }

  void clearPendingExportMetadata() {
    _pendingMetadata = null;
  }

  _PendingExportMetadata? _consumePendingMetadata() {
    final pending = _pendingMetadata;
    _pendingMetadata = null;
    return pending;
  }

  /// Resolves the active `my_designs/` directory path on IO platforms.
  Future<String?> getMyDesignsDirectoryPath() => backend
      .resolveMyDesignsDirectoryPath(overrideDirPath: directoryOverridePath);

  /// Reads raw bytes from an archived local file or Web data URI.
  Future<Uint8List?> readEntryBytes(SavedDesignEntry entry) =>
      backend.archiveReadFileBytes(entry.filePath);

  /// Creates a [VideoPlayerController] for an archived local `.mp4` (on IO) or
  /// network URL without importing `dart:io` into UI widgets.
  static VideoPlayerController? createVideoController(String path) =>
      backend.archiveCreateVideoController(path);

  /// Saves an exported image's bytes into `my_designs/` and records it in the
  /// local JSON index. Never throws on non-critical storage issues so exports
  /// remain resilient.
  Future<SavedDesignEntry?> saveImageBytes({
    required Uint8List bytes,
    required String filename,
    String extension = 'png',
    String? title,
    String category = 'Poster',
    String? userId,
    DateTime? createdAt,
  }) async {
    try {
      final now = createdAt ?? DateTime.now();
      final pending = _consumePendingMetadata();
      final resolvedTitle = _resolveTitle(
        title ?? pending?.title,
        fallbackFilename: filename,
      );
      final resolvedCategory = (title != null && category.isNotEmpty)
          ? category
          : (pending?.category ?? category);
      final resolvedUserId = userId ?? pending?.userId;

      final writeResult = await backend.archiveWriteBytesToMyDesigns(
        bytes: bytes,
        filename: filename,
        extension: extension,
        overrideDirPath: directoryOverridePath,
        timestampMs: now.millisecondsSinceEpoch,
      );
      if (writeResult == null) return null;

      return await _recordEntry(
        filePath: writeResult.path,
        mediaType: 'image',
        title: resolvedTitle,
        category: resolvedCategory,
        createdAt: now,
        userId: resolvedUserId,
        fileSizeBytes: writeResult.sizeBytes,
      );
    } catch (_) {
      return null;
    }
  }

  /// Copies an exported file (image or `.mp4` video) into `my_designs/` and
  /// records it in the local JSON index.
  Future<SavedDesignEntry?> saveFileCopy({
    required String sourcePath,
    required String filename,
    String? extension,
    String mediaType = 'video',
    String? title,
    String category = 'Festival Video',
    String? userId,
    DateTime? createdAt,
  }) async {
    try {
      final now = createdAt ?? DateTime.now();
      final pending = _consumePendingMetadata();
      final resolvedTitle = _resolveTitle(
        title ?? pending?.title,
        fallbackFilename: filename,
      );
      final resolvedCategory = (title != null && category.isNotEmpty)
          ? category
          : (pending?.category ?? category);
      final resolvedUserId = userId ?? pending?.userId;
      final ext =
          extension ??
          (mediaType == 'video'
              ? 'mp4'
              : (sourcePath.toLowerCase().endsWith('.jpg') ? 'jpg' : 'png'));

      final copyResult = await backend.archiveCopyFileToMyDesigns(
        sourcePath: sourcePath,
        filename: filename,
        extension: ext,
        overrideDirPath: directoryOverridePath,
        timestampMs: now.millisecondsSinceEpoch,
      );
      if (copyResult == null) return null;

      return await _recordEntry(
        filePath: copyResult.path,
        mediaType: mediaType,
        title: resolvedTitle,
        category: resolvedCategory,
        createdAt: now,
        userId: resolvedUserId,
        fileSizeBytes: copyResult.sizeBytes,
      );
    } catch (_) {
      return null;
    }
  }

  /// Loads all saved designs from the JSON index AND `my_designs/` directory
  /// (plus optional external gallery directories when readable), prunes
  /// missing files, and returns items sorted newest-first (`createdAt` desc).
  Future<List<SavedDesignEntry>> loadSavedDesigns({String? userId}) async {
    final prefs = await SharedPreferences.getInstance();
    final indexed = _readIndexEntries(prefs);
    final primaryDir = await getMyDesignsDirectoryPath();
    final now = DateTime.now();

    final validIndexed = <SavedDesignEntry>[];
    final knownPaths = <String>{};
    var indexChanged = false;

    for (final entry in indexed) {
      if (entry.filePath.isEmpty) {
        indexChanged = true;
        continue;
      }
      final normalizedPath = entry.filePath.replaceAll('\\', '/').toLowerCase();
      final normalizedDir = primaryDir
          ?.replaceAll('\\', '/')
          .toLowerCase()
          .replaceAll(RegExp(r'/+$'), '');
      final isAppArchive =
          entry.filePath.startsWith('data:') ||
          (normalizedDir != null &&
              normalizedDir.isNotEmpty &&
              normalizedPath.startsWith('$normalizedDir/'));
      if (isAppArchive && now.difference(entry.createdAt).inHours >= 24) {
        await backend.archiveDeleteFile(entry.filePath);
        indexChanged = true;
        continue;
      }
      final exists = await backend.archiveFileExists(entry.filePath);
      if (!exists) {
        indexChanged = true;
        continue;
      }
      validIndexed.add(entry);
      knownPaths.add(entry.filePath);
    }

    // Discover any files in my_designs/ (or permitted fallback folders) that
    // aren't yet in the JSON index (for instance after app restart or manual save).
    final scannedFiles = await backend.archiveScanDirectories(
      overrideDirPath: directoryOverridePath,
      externalFallbackDirs: externalFallbackDirsOverride,
    );

    for (final scanned in scannedFiles) {
      if (knownPaths.contains(scanned.path)) continue;
      final isFromPrimary =
          primaryDir != null && scanned.path.startsWith(primaryDir);
      if (isFromPrimary &&
          now
                  .difference(
                    DateTime.fromMillisecondsSinceEpoch(scanned.modifiedAtMs),
                  )
                  .inHours >=
              24) {
        await backend.archiveDeleteFile(scanned.path);
        indexChanged = true;
        continue;
      }
      final entry = SavedDesignEntry(
        id: 'scan_${scanned.modifiedAtMs}_${scanned.path.hashCode.abs()}',
        filePath: scanned.path,
        mediaType: scanned.mediaType,
        title: _deriveTitleFromPath(scanned.path),
        category: scanned.mediaType == 'video'
            ? 'Festival Video'
            : (isFromPrimary ? 'Saved Poster' : 'Gallery Export'),
        createdAt: DateTime.fromMillisecondsSinceEpoch(scanned.modifiedAtMs),
        userId: userId,
        fileSizeBytes: scanned.sizeBytes,
      );
      validIndexed.add(entry);
      knownPaths.add(scanned.path);
      if (isFromPrimary) {
        indexChanged = true;
      }
    }

    if (indexChanged) {
      await _writeIndexEntries(
        prefs,
        validIndexed
            .where(
              (e) =>
                  e.filePath.startsWith('data:') ||
                  primaryDir == null ||
                  e.filePath.startsWith(primaryDir) ||
                  !e.id.startsWith('scan_'),
            )
            .toList(),
      );
    }

    final normalizedUid = userId?.trim();
    final filtered = (normalizedUid == null || normalizedUid.isEmpty)
        ? validIndexed
        : validIndexed
              .where(
                (e) =>
                    e.userId == null ||
                    e.userId!.isEmpty ||
                    e.userId == normalizedUid,
              )
              .toList();

    filtered.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return filtered;
  }

  /// Deletes both the local file (if any) and its JSON index entry, then
  /// increments [revisionNotifier].
  Future<void> deleteDesign(SavedDesignEntry entry) async {
    await backend.archiveDeleteFile(entry.filePath);

    final prefs = await SharedPreferences.getInstance();
    final indexed = _readIndexEntries(prefs)
      ..removeWhere((e) => e.id == entry.id || e.filePath == entry.filePath);
    await _writeIndexEntries(prefs, indexed);
    revisionNotifier.value++;
  }

  Future<SavedDesignEntry> _recordEntry({
    required String filePath,
    required String mediaType,
    required String title,
    required String category,
    required DateTime createdAt,
    String? userId,
    int? fileSizeBytes,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final indexed = _readIndexEntries(prefs);

    // Replace existing entry if same file path is updated.
    indexed.removeWhere((e) => e.filePath == filePath);

    final entry = SavedDesignEntry(
      id: 'des_${createdAt.millisecondsSinceEpoch}_${filePath.hashCode.abs()}',
      filePath: filePath,
      mediaType: mediaType,
      title: title,
      category: category,
      createdAt: createdAt,
      userId: userId,
      fileSizeBytes: fileSizeBytes,
    );

    indexed.insert(0, entry);
    await _writeIndexEntries(prefs, indexed);
    revisionNotifier.value++;
    return entry;
  }

  List<SavedDesignEntry> _readIndexEntries(SharedPreferences prefs) {
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return <SavedDesignEntry>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <SavedDesignEntry>[];
      return decoded
          .whereType<Map>()
          .map((m) => SavedDesignEntry.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return <SavedDesignEntry>[];
    }
  }

  Future<void> _writeIndexEntries(
    SharedPreferences prefs,
    List<SavedDesignEntry> entries,
  ) async {
    final encoded = jsonEncode(entries.map((e) => e.toJson()).toList());
    await prefs.setString(storageKey, encoded);
  }

  String _resolveTitle(
    String? explicitTitle, {
    required String fallbackFilename,
  }) {
    final trimmed = explicitTitle?.trim() ?? '';
    if (trimmed.isNotEmpty) return trimmed;
    return _deriveTitleFromPath(fallbackFilename);
  }

  String _deriveTitleFromPath(String path) {
    final normalized = path.replaceAll(r'\', '/');
    var name = normalized.split('/').last;
    name = name.replaceFirst(RegExp(r'\.[a-zA-Z0-9]+$'), '');
    name = name.replaceFirst(RegExp(r'^design_\d+_'), '');
    name = name.replaceAll('_', ' ').trim();
    if (name.isEmpty) return 'Saved Design';
    return name
        .split(' ')
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + w.substring(1))
        .join(' ');
  }
}
