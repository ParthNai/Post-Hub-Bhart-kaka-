import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';

/// Renders a miniature live preview of a [PosterFrameDef] for horizontal frame pickers
/// instead of a generic placeholder icon.
class FrameThumbnailPreview extends StatelessWidget {
  const FrameThumbnailPreview({super.key, required this.frame, this.user});

  final PosterFrameDef frame;
  final UserProfile? user;

  @override
  Widget build(BuildContext context) {
    if (frame.id == 'none') {
      return Center(
        child: Icon(Icons.block_rounded, size: 20.0, color: frame.previewColor),
      );
    }

    final thumbUrl = frame.thumbnailUrl ?? frame.imageUrl;
    final baseW = (frame.imageWidth != null && frame.imageWidth! > 0)
        ? frame.imageWidth!
        : 180.0;
    final baseH = (frame.imageHeight != null && frame.imageHeight! > 0)
        ? frame.imageHeight!
        : 240.0;
    final aspect = (baseW / baseH).clamp(0.4, 2.5);
    const previewW = 180.0;
    final previewH = previewW / aspect;

    final miniLiveFrame = IgnorePointer(
      child: FittedBox(
        fit: BoxFit.contain,
        child: Container(
          width: previewW,
          height: previewH,
          color: Colors.white,
          child: PosterFrameOverlay(
            frameId: frame.id,
            user: user,
            w: previewW,
            h: previewH,
          ),
        ),
      ),
    );

    if (thumbUrl != null && thumbUrl.isNotEmpty) {
      return Container(
        color: Colors.white,
        alignment: Alignment.center,
        child: Image.network(
          thumbUrl,
          fit: BoxFit.contain,
          width: double.infinity,
          height: double.infinity,
          cacheWidth: 260,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => miniLiveFrame,
        ),
      );
    }

    return miniLiveFrame;
  }
}

/// Reusable poster frame definition metadata.
class PosterFrameDef {
  const PosterFrameDef({
    required this.id,
    required this.name,
    required this.previewColor,
    this.badgeText,
    this.imageUrl,
    this.thumbnailUrl,
    this.regions,
    this.imageHeight,
    this.imageWidth,
    this.isPersonalFrame = false,
  });

  final String id;
  final String name;
  final Color previewColor;
  final String? badgeText;
  final String? imageUrl;
  final String? thumbnailUrl;
  final List<dynamic>? regions;
  final double? imageHeight;
  final double? imageWidth;
  final bool isPersonalFrame;
}

/// Available backend-provided frames, plus the no-frame option.
class PosterFrames {
  static List<PosterFrameDef> list = [
    const PosterFrameDef(
      id: 'none',
      name: 'No Frame',
      previewColor: Color(0xFF94A3B8),
      badgeText: 'Clean',
    ),
  ];

  static bool _isLoadingAdminFrames = false;

  static void _sortPersonalFirst() {
    final noneFrames = list.where((f) => f.id == 'none').toList();
    final personalFrames = list
        .where((f) => f.id != 'none' && f.isPersonalFrame)
        .toList();
    final otherFrames = list
        .where((f) => f.id != 'none' && !f.isPersonalFrame)
        .toList();
    list = [...noneFrames, ...personalFrames, ...otherFrames];
  }

  static void addAdminFrames(Iterable<PosterFrameDef> frames) {
    final existingIds = list.map((frame) => frame.id).toSet();
    final existingPaths = list
        .map((frame) => frame.imageUrl?.trim() ?? '')
        .where((path) => path.isNotEmpty)
        .toSet();
    final uniqueFrames = <PosterFrameDef>[];
    for (final frame in frames) {
      final path = frame.imageUrl?.trim() ?? '';
      if (frame.id.isNotEmpty &&
          existingIds.add(frame.id) &&
          (path.isEmpty || existingPaths.add(path))) {
        uniqueFrames.add(frame);
      }
    }
    list.insertAll(1, uniqueFrames);
    _sortPersonalFirst();
  }

  /// Parses raw frame objects from `/api/imageeditor`, `/api/notification/resolve`,
  /// or `user.personalFrames` and registers them into [PosterFrames.list].
  static List<PosterFrameDef> mergeRemoteFrames(
    Iterable<dynamic> rawFrames, {
    bool forcePersonal = false,
  }) {
    final parsed = <PosterFrameDef>[];
    final seenIds = <String>{};
    final seenPaths = <String>{};
    for (final raw in rawFrames) {
      if (raw is! Map) continue;
      final f = Map<String, dynamic>.from(raw);
      final base = f['_resolvedBase']?.toString();
      final id = (f['id'] ?? f['_id'] ?? '').toString().trim();
      final path = (f['path'] ?? f['image'] ?? '').toString().trim();
      if (id.isEmpty || path.isEmpty) continue;
      final isPersonal = forcePersonal || f['isPersonalFrame'] == true;
      final name =
          (f['frameName'] ??
                  f['name'] ??
                  f['title'] ??
                  (isPersonal ? 'Personal Frame' : 'Custom Frame'))
              .toString()
              .trim();
      final fullUrl = AppConfigService.instance.resolveMediaUrl(
        path,
        baseUrlOverride: base,
      );
      if (fullUrl.isEmpty || !seenIds.add(id) || !seenPaths.add(fullUrl)) {
        continue;
      }
      final rawThumb = (f['thumbnailUrl'] ?? f['iconUrl'] ?? '')
          .toString()
          .trim();
      final thumbUrl = rawThumb.isNotEmpty
          ? AppConfigService.instance.resolveMediaUrl(
              rawThumb,
              baseUrlOverride: base,
            )
          : fullUrl;
      final regions = f['regions'] as List<dynamic>?;
      final imgH = (f['imageHeight'] as num?)?.toDouble() ?? 800.0;
      final imgW = (f['imageWidth'] as num?)?.toDouble() ?? 600.0;

      parsed.add(
        PosterFrameDef(
          id: id,
          name: name.isNotEmpty ? name : 'Personal Frame',
          previewColor: isPersonal
              ? const Color(0xFF2563EB)
              : const Color(0xFFF59E0B),
          badgeText: isPersonal ? 'Personal' : 'Admin',
          imageUrl: fullUrl,
          thumbnailUrl: thumbUrl.isNotEmpty ? thumbUrl : fullUrl,
          regions: regions,
          imageHeight: imgH,
          imageWidth: imgW,
          isPersonalFrame: isPersonal,
        ),
      );
    }

    if (parsed.isNotEmpty) {
      final parsedIds = parsed.map((e) => e.id).toSet();
      final parsedPaths = parsed.map((e) => e.imageUrl).toSet();
      list.removeWhere(
        (existing) =>
            parsedIds.contains(existing.id) ||
            (existing.imageUrl != null &&
                parsedPaths.contains(existing.imageUrl)),
      );
      final personal = parsed.where((e) => e.isPersonalFrame).toList();
      final others = parsed.where((e) => !e.isPersonalFrame).toList();
      list.insertAll(1, [...personal, ...others]);
      _sortPersonalFirst();
    }
    return parsed;
  }

  /// Removes all user-scoped personal frames from [PosterFrames.list].
  static void clearPersonalFrames() {
    list.removeWhere((f) => f.isPersonalFrame);
  }

  /// Replaces all personal frames in [PosterFrames.list] with [rawFrames].
  /// Passing an empty iterable clears any previous user's personal frames.
  static List<PosterFrameDef> replacePersonalFrames(
    Iterable<dynamic> rawFrames,
  ) {
    clearPersonalFrames();
    final items = rawFrames.toList(growable: false);
    if (items.isEmpty) return const [];
    return mergeRemoteFrames(items, forcePersonal: true);
  }

  /// Registers any personal frames stored on the signed-in [UserProfile],
  /// replacing any previous user's personal frames (even when empty).
  static void loadPersonalFramesFromUser(UserProfile? user) {
    replacePersonalFrames(user?.personalFrames ?? const []);
  }

  /// Loads personal + global frames from `GET /api/imageeditor`.
  static Future<Map<String, dynamic>?> fetchImageEditorFrames({
    String? festivalId,
    String? categoryId,
    String? subCategoryId,
    String? greetingId,
    String? customcategoryId,
    String? imageId,
    String? imagePath,
    http.Client? httpClient,
    Future<String?> Function()? authTokenProvider,
  }) async {
    try {
      final base = AppConfigService.instance.serverBaseUrl.replaceAll(
        RegExp(r'/+$'),
        '',
      );
      final params = <String, String>{
        if (festivalId != null && festivalId.isNotEmpty)
          'festivalId': festivalId,
        if (categoryId != null && categoryId.isNotEmpty)
          'categoryId': categoryId,
        if (subCategoryId != null && subCategoryId.isNotEmpty)
          'subCategoryId': subCategoryId,
        if (greetingId != null && greetingId.isNotEmpty)
          'greetingId': greetingId,
        if (customcategoryId != null && customcategoryId.isNotEmpty)
          'customcategoryId': customcategoryId,
        if (imageId != null && imageId.isNotEmpty) 'imageId': imageId,
      };
      final uri = Uri.parse('$base/api/imageeditor')
          .replace(queryParameters: params.isEmpty ? null : params);
      final jwt =
          (await authTokenProvider?.call() ??
                  await SessionService().getAuthToken())
              ?.replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '')
              .trim();
      final hasJwt =
          jwt != null && jwt.isNotEmpty && !jwt.startsWith('session_');
      Future<http.Response> sendWithAuth(String? authHeaderValue) {
        final headers = <String, String>{
          'Accept': 'application/json',
          'Cache-Control': 'no-cache, no-store, must-revalidate',
          'Pragma': 'no-cache',
          if (authHeaderValue != null && authHeaderValue.isNotEmpty)
            'Authorization': authHeaderValue,
        };
        return (httpClient == null
                ? http.get(uri, headers: headers)
                : httpClient.get(uri, headers: headers))
            .timeout(const Duration(seconds: 6));
      }

      var res = await sendWithAuth(hasJwt ? 'Bearer $jwt' : null);
      if ((res.statusCode == 401 || res.statusCode == 400) && hasJwt) {
        res = await sendWithAuth(jwt);
      }
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['data'] is Map) {
          final data = Map<String, dynamic>.from(decoded['data'] as Map);
          final personal = data['personalFrames'] as List<dynamic>? ?? const [];
          final allFrames = data['frames'] as List<dynamic>? ?? const [];
          replacePersonalFrames(personal);
          if (allFrames.isNotEmpty) {
            mergeRemoteFrames(allFrames);
          }
          final rawMatched = _findImageEditorTemplate(
            data,
            imageId ?? '',
            imagePath ?? '',
          );
          if (!_hasNonEmptyRegionData(rawMatched) &&
              greetingId != null &&
              greetingId.isNotEmpty) {
            final greetingFallback = await _fetchGreetingFallbackDetails(
              base: base,
              greetingId: greetingId,
              imageId: imageId ?? '',
              imagePath: imagePath ?? '',
              jwt: jwt,
              httpClient: httpClient,
            );
            if (greetingFallback != null) {
              return greetingFallback;
            }
          }
          return rawMatched ?? data;
        }
      } else {
        debugPrint(
          'Image editor returned HTTP ${res.statusCode} for ${uri.query}.',
        );
      }
      if (greetingId != null && greetingId.isNotEmpty) {
        final greetingFallback = await _fetchGreetingFallbackDetails(
          base: base,
          greetingId: greetingId,
          imageId: imageId ?? '',
          imagePath: imagePath ?? '',
          jwt: jwt,
          httpClient: httpClient,
        );
        if (greetingFallback != null) {
          return greetingFallback;
        }
      }
    } catch (error) {
      debugPrint('Image editor request failed: $error');
    }
    return null;
  }

  static dynamic _decodeMaybeJson(dynamic raw) {
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
        try {
          return jsonDecode(trimmed);
        } catch (_) {}
      }
    }
    return raw;
  }

  static bool _hasNonEmptyRegionData(Map<String, dynamic>? map) {
    if (map == null) return false;
    final reg = _decodeMaybeJson(map['regions']);
    if (reg is List && reg.isNotEmpty) return true;
    final photo = _decodeMaybeJson(map['photoRegion']);
    if (photo is Map && photo.isNotEmpty) return true;
    return false;
  }

  static Future<Map<String, dynamic>?> _fetchGreetingFallbackDetails({
    required String base,
    required String greetingId,
    required String imageId,
    required String imagePath,
    required String? jwt,
    http.Client? httpClient,
  }) async {
    try {
      final uri = Uri.parse('$base/api/greetings')
          .replace(queryParameters: {'id': greetingId});
      final hasJwt =
          jwt != null && jwt.isNotEmpty && !jwt.startsWith('session_');
      Future<http.Response> sendReq(String? authHeader) {
        final headers = <String, String>{
          'Accept': 'application/json',
          'Cache-Control': 'no-cache, no-store, must-revalidate',
          'Pragma': 'no-cache',
          if (authHeader != null && authHeader.isNotEmpty)
            'Authorization': authHeader,
        };
        return (httpClient == null
                ? http.get(uri, headers: headers)
                : httpClient.get(uri, headers: headers))
            .timeout(const Duration(seconds: 6));
      }

      var res = await sendReq(hasJwt ? 'Bearer $jwt' : null);
      if ((res.statusCode == 401 || res.statusCode == 400) && hasJwt) {
        res = await sendReq(jwt);
      }
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      final data = decoded is Map && decoded['data'] != null
          ? decoded['data']
          : decoded;
      final matched = _findImageEditorTemplate(data, imageId, imagePath);
      if (_hasNonEmptyRegionData(matched)) {
        if (data is Map) {
          final parent = Map<String, dynamic>.from(data);
          return <String, dynamic>{
            ...matched!,
            if (!_hasNonEmptyRegionData({'regions': matched['regions']}) &&
                parent['regions'] != null)
              'regions': parent['regions'],
            if (matched['photoRegion'] == null && parent['photoRegion'] != null)
              'photoRegion': parent['photoRegion'],
          };
        }
        return matched;
      }
      if (data is Map) {
        final parentMap = Map<String, dynamic>.from(data);
        if (_hasNonEmptyRegionData(parentMap)) {
          return parentMap;
        }
      }
    } catch (_) {}
    return null;
  }

  static Map<String, dynamic>? _findImageEditorTemplate(
    dynamic value,
    String imageId,
    String imagePath,
  ) {
    String normalizePath(String path) {
      final uri = Uri.tryParse(path.trim());
      return (uri?.path ?? path.trim()).replaceFirst(RegExp(r'^/+'), '');
    }

    Map<String, dynamic>? visit(dynamic node) {
      if (node is List) {
        for (final child in node) {
          final match = visit(child);
          if (match != null) return match;
        }
        return null;
      }
      if (node is! Map) return null;

      final map = Map<String, dynamic>.from(node);
      final candidateId = (map['_id'] ?? map['imageId'] ?? map['id'])
          ?.toString();
      final candidatePath = (map['path'] ?? map['image'] ?? map['url'])
          ?.toString()
          .trim();
      final regionsDecoded = _decodeMaybeJson(map['regions']);
      final photoDecoded = _decodeMaybeJson(map['photoRegion']);
      final hasRegionData =
          (regionsDecoded is List && regionsDecoded.isNotEmpty) ||
          (photoDecoded is Map && photoDecoded.isNotEmpty);
      final matchesId = imageId.isNotEmpty && candidateId == imageId;
      final matchesPath =
          imagePath.isNotEmpty &&
          candidatePath != null &&
          normalizePath(candidatePath) == normalizePath(imagePath);
      if (hasRegionData && (matchesId || matchesPath)) {
        final out = Map<String, dynamic>.from(map);
        if (regionsDecoded != null) out['regions'] = regionsDecoded;
        if (photoDecoded != null) out['photoRegion'] = photoDecoded;
        return out;
      }

      for (final child in map.values) {
        final match = visit(child);
        if (match != null) return match;
      }
      return null;
    }

    return visit(value);
  }

  /// Dynamically loads new frames uploaded by Admin via backend API
  static Future<void> loadAdminFrames() async {
    if (_isLoadingAdminFrames) return;
    _isLoadingAdminFrames = true;

    try {
      final rawList = await AppConfigService.instance.fetchAdminFrames();
      if (rawList.isEmpty) return;

      final fetched = <PosterFrameDef>[];
      for (final f in rawList) {
        final base = f['_resolvedBase']?.toString();
        final id = f['id']?.toString() ?? f['_id']?.toString() ?? '';
        final name = f['frameName']?.toString() ?? 'Custom Frame';
        final path = f['path']?.toString() ?? '';
        if (id.isEmpty || path.isEmpty) continue;
        final fullUrl = AppConfigService.instance.resolveMediaUrl(
          path,
          baseUrlOverride: base,
        );
        final rawUpdated = f['updatedAt']?.toString() ?? '';
        final cacheTag = rawUpdated.isNotEmpty
            ? rawUpdated.hashCode.abs().toString()
            : '${DateTime.now().millisecondsSinceEpoch ~/ 30000}';
        final bustedUrl = fullUrl.contains('?')
            ? '$fullUrl&v=$cacheTag'
            : '$fullUrl?v=$cacheTag';
        final regions = f['regions'] as List<dynamic>?;
        final imgH = (f['imageHeight'] as num?)?.toDouble() ?? 708.0;
        final imgW = (f['imageWidth'] as num?)?.toDouble() ?? 708.0;

        fetched.add(
          PosterFrameDef(
            id: id,
            name: name,
            previewColor: const Color(0xFFF59E0B),
            badgeText: 'Admin',
            imageUrl: bustedUrl,
            regions: regions,
            imageHeight: imgH,
            imageWidth: imgW,
          ),
        );
      }

      if (fetched.isNotEmpty) {
        addAdminFrames(fetched);
      }
    } catch (_) {
      // Offline fallback
    } finally {
      _isLoadingAdminFrames = false;
    }
  }

  /// Resolves a registered frame definition by id, prefixed id, or name.
  static PosterFrameDef? findById(String frameId) {
    if (frameId.isEmpty || frameId == 'none') return null;
    for (final f in list) {
      if (f.id == frameId ||
          f.id == 'admin_$frameId' ||
          'admin_${f.id}' == frameId ||
          (f.name.isNotEmpty &&
              f.name.toLowerCase() == frameId.toLowerCase())) {
        return f;
      }
    }
    return null;
  }

  /// Returns `true` when [frameId] refers to a non-editable user personal frame.
  static bool isPersonalFrameId(String frameId) {
    return findById(frameId)?.isPersonalFrame == true;
  }
}

/// Adjustable zoom, pan, rotation, and horizontal mirror state for user photos.
class PosterPhotoTransform {
  const PosterPhotoTransform({
    this.scale = 1.0,
    this.offset = Offset.zero,
    this.rotation = 0.0,
    this.isMirrored = false,
  });

  static const double minScale = 0.2;
  static const double maxScale = 5.0;

  final double scale;
  final Offset offset;
  final double rotation;
  final bool isMirrored;

  bool get isIdentity =>
      (scale - 1.0).abs() < 0.001 &&
      offset.distance < 0.5 &&
      rotation.abs() < 0.001 &&
      !isMirrored;

  PosterPhotoTransform copyWith({
    double? scale,
    Offset? offset,
    double? rotation,
    bool? isMirrored,
  }) {
    return PosterPhotoTransform(
      scale: scale ?? this.scale,
      offset: offset ?? this.offset,
      rotation: rotation ?? this.rotation,
      isMirrored: isMirrored ?? this.isMirrored,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PosterPhotoTransform &&
      other.scale == scale &&
      other.offset == offset &&
      other.rotation == rotation &&
      other.isMirrored == isMirrored;

  @override
  int get hashCode => Object.hash(scale, offset, rotation, isMirrored);
}

/// Shared toolbar for resizing (`20%`–`500%`), mirroring, and resetting a user photo.
class PosterPhotoAdjustBar extends StatelessWidget {
  const PosterPhotoAdjustBar({
    super.key,
    required this.transform,
    required this.onChanged,
    this.onCommit,
    this.isCanvasDragEnabled,
    this.onToggleCanvasDrag,
  });

  final PosterPhotoTransform transform;
  final ValueChanged<PosterPhotoTransform> onChanged;
  final ValueChanged<PosterPhotoTransform>? onCommit;
  final bool? isCanvasDragEnabled;
  final VoidCallback? onToggleCanvasDrag;

  @override
  Widget build(BuildContext context) {
    final commit = onCommit ?? onChanged;
    final scale = transform.scale.clamp(
      PosterPhotoTransform.minScale,
      PosterPhotoTransform.maxScale,
    );
    final zoomPct = (scale * 100).round();

    void stepZoom(double delta) {
      final nextScale = (scale + delta).clamp(
        PosterPhotoTransform.minScale,
        PosterPhotoTransform.maxScale,
      );
      commit(transform.copyWith(scale: nextScale));
    }

    return Container(
      key: const ValueKey('sheet_photo_adjust_bar'),
      margin: const EdgeInsets.only(bottom: 10.0),
      padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 8.0),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12.0),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.photo_size_select_large_rounded,
                size: 15.0,
                color: Color(0xFF6D28D9),
              ),
              const SizedBox(width: 6.0),
              const Expanded(
                child: Text(
                  'Adjust Photo',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.0,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1E293B),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 7.0,
                  vertical: 2.0,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDE9FE),
                  borderRadius: BorderRadius.circular(8.0),
                ),
                child: Text(
                  '$zoomPct%',
                  key: const ValueKey('sheet_photo_zoom_percent'),
                  style: const TextStyle(
                    fontSize: 11.0,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF6D28D9),
                  ),
                ),
              ),
              if (!transform.isIdentity) ...[
                const SizedBox(width: 6.0),
                InkWell(
                  key: const ValueKey('sheet_photo_reset_btn'),
                  borderRadius: BorderRadius.circular(8.0),
                  onTap: () => commit(const PosterPhotoTransform()),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 6.0,
                      vertical: 2.0,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.restart_alt_rounded,
                          size: 14.0,
                          color: Color(0xFF6D28D9),
                        ),
                        SizedBox(width: 2.0),
                        Text(
                          'Reset',
                          style: TextStyle(
                            fontSize: 11.0,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF6D28D9),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6.0),
          Wrap(
            spacing: 8.0,
            runSpacing: 6.0,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Material(
                color: transform.isMirrored
                    ? const Color(0xFF6D28D9)
                    : Colors.white,
                borderRadius: BorderRadius.circular(8.0),
                child: InkWell(
                  key: const ValueKey('sheet_photo_mirror_btn'),
                  borderRadius: BorderRadius.circular(8.0),
                  onTap: () => commit(
                    transform.copyWith(isMirrored: !transform.isMirrored),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8.0,
                      vertical: 4.0,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8.0),
                      border: Border.all(
                        color: transform.isMirrored
                            ? const Color(0xFF6D28D9)
                            : const Color(0xFFCBD5E1),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.flip_rounded,
                          size: 13.0,
                          color: transform.isMirrored
                              ? Colors.white
                              : const Color(0xFF334155),
                        ),
                        const SizedBox(width: 4.0),
                        Text(
                          'Mirror',
                          style: TextStyle(
                            fontSize: 11.0,
                            fontWeight: FontWeight.w700,
                            color: transform.isMirrored
                                ? Colors.white
                                : const Color(0xFF334155),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (onToggleCanvasDrag != null)
                Material(
                  color: (isCanvasDragEnabled ?? false)
                      ? const Color(0xFF2563EB)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(8.0),
                  child: InkWell(
                    key: const ValueKey('plain_move_frame_photo_btn'),
                    borderRadius: BorderRadius.circular(8.0),
                    onTap: onToggleCanvasDrag,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8.0,
                        vertical: 4.0,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8.0),
                        border: Border.all(
                          color: (isCanvasDragEnabled ?? false)
                              ? const Color(0xFF2563EB)
                              : const Color(0xFFCBD5E1),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.open_with_rounded,
                            size: 13.0,
                            color: (isCanvasDragEnabled ?? false)
                                ? Colors.white
                                : const Color(0xFF334155),
                          ),
                          const SizedBox(width: 4.0),
                          Text(
                            (isCanvasDragEnabled ?? false)
                                ? 'Moving Photo'
                                : 'Move Photo',
                            style: TextStyle(
                              fontSize: 11.0,
                              fontWeight: FontWeight.w700,
                              color: (isCanvasDragEnabled ?? false)
                                  ? Colors.white
                                  : const Color(0xFF334155),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Row(
            children: [
              IconButton(
                key: const ValueKey('sheet_photo_zoom_out_btn'),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                tooltip: 'Zoom Out',
                onPressed: scale > PosterPhotoTransform.minScale + 0.01
                    ? () => stepZoom(-0.15)
                    : null,
                icon: const Icon(Icons.zoom_out_rounded, size: 20.0),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3.0,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 7.0,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 14.0,
                    ),
                  ),
                  child: Slider(
                    key: const ValueKey('sheet_photo_zoom_slider'),
                    value: scale,
                    min: PosterPhotoTransform.minScale,
                    max: PosterPhotoTransform.maxScale,
                    activeColor: const Color(0xFF6D28D9),
                    inactiveColor: const Color(0xFFCBD5E1),
                    onChanged: (value) =>
                        onChanged(transform.copyWith(scale: value)),
                    onChangeEnd: (value) =>
                        commit(transform.copyWith(scale: value)),
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('sheet_photo_zoom_in_btn'),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                tooltip: 'Zoom In',
                onPressed: scale < PosterPhotoTransform.maxScale - 0.01
                    ? () => stepZoom(0.15)
                    : null,
                icon: const Icon(Icons.zoom_in_rounded, size: 20.0),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Pixel-perfect visual frame overlay rendering on the poster canvas.
/// Supports both built-in Panchayat & VIP designer frames and admin-uploaded image frames.
class PosterFrameOverlay extends StatelessWidget {
  static final int _sessionFrameRevision =
      DateTime.now().millisecondsSinceEpoch ~/ 60000;

  const PosterFrameOverlay({
    super.key,
    required this.frameId,
    this.user,
    required this.w,
    required this.h,
    this.regionBaseWidth = 600.0,
    this.regionBaseHeight = 800.0,
    this.adminImageUrl,
    this.customPhotoUrl,
    this.onTapPhoto,
    this.overrideRegions,
    this.showRecipientPhotoPlaceholder = true,
    this.customTextValues,
    this.photoTransform = const PosterPhotoTransform(),
    this.photoTransformListenable,
    this.onPhotoTransformChanged,
    this.onPhotoTransformEnd,
    this.enableCanvasPhotoDrag = false,
    this.customTextFontScale = 1.0,
    this.onGreetingTextRegionPanUpdate,
  });

  final String frameId;
  final UserProfile? user;
  final double w;
  final double h;
  final double regionBaseWidth;
  final double regionBaseHeight;
  final String? adminImageUrl;
  final String? customPhotoUrl;
  final VoidCallback? onTapPhoto;
  final List<dynamic>? overrideRegions;
  final bool showRecipientPhotoPlaceholder;
  final Map<String, String>? customTextValues;
  final PosterPhotoTransform photoTransform;
  final ValueListenable<PosterPhotoTransform>? photoTransformListenable;
  final ValueChanged<PosterPhotoTransform>? onPhotoTransformChanged;
  final ValueChanged<PosterPhotoTransform>? onPhotoTransformEnd;
  final bool enableCanvasPhotoDrag;
  final double customTextFontScale;
  final void Function(String regionKey, Offset normalizedDelta)?
  onGreetingTextRegionPanUpdate;

  static final Map<String, Uint8List> _decodedBytesCache =
      <String, Uint8List>{};
  static const int _maxCachedDataImages = 16;

  static Uint8List? _decodeCachedBytes(String url) {
    final cached = _decodedBytesCache.remove(url);
    if (cached != null) {
      _decodedBytesCache[url] = cached;
      return cached;
    }
    try {
      final cleanBase64 = url.contains(',') ? url.split(',').last : url;
      final clean = cleanBase64.replaceAll(RegExp(r'\s+'), '');
      final bytes = base64Decode(clean);
      if (_decodedBytesCache.length >= _maxCachedDataImages) {
        _decodedBytesCache.remove(_decodedBytesCache.keys.first);
      }
      _decodedBytesCache[url] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (frameId == 'none') return const SizedBox.shrink();
    if (frameId == '__regions_only__' && overrideRegions != null) {
      return _wrapInteractiveCanvas(
        Stack(
          clipBehavior: Clip.none,
          children: buildRegionWidgets(
            overrideRegions!,
            baseWidth: regionBaseWidth,
            baseHeight: regionBaseHeight,
          ),
        ),
      );
    }

    // Check if this frame is an admin image frame (via explicit adminImageUrl or lookup in list)
    final matchedDef =
        PosterFrames.findById(frameId) ??
        const PosterFrameDef(
          id: '',
          name: '',
          previewColor: Colors.transparent,
        );

    final effectiveAdminImage = adminImageUrl ?? matchedDef.imageUrl;

    if (effectiveAdminImage != null && effectiveAdminImage.isNotEmpty) {
      return _wrapInteractiveCanvas(_buildAdminImageFrame(effectiveAdminImage));
    }

    final Widget frameWidget;
    switch (frameId) {
      case 'cutout_leader':
        frameWidget = _buildCutoutLeaderFrame();
        break;
      case 'gold_vip':
        frameWidget = Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: _buildGoldVipFrameLayers(),
        );
        break;
      case 'tricolor':
      case 'admin_tricolor':
        frameWidget = Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: _buildTricolorFrameLayers(),
        );
        break;
      case 'royal_blue':
      case 'admin_sarpanch':
        frameWidget = Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: _buildRoyalBlueFrameLayers(),
        );
        break;
      case 'kesariya_ribbon':
      case 'admin_kesariya':
        frameWidget = Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: _buildKesariyaRibbonFrameLayers(),
        );
        break;
      case 'dark_glass':
        frameWidget = Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: _buildDarkGlassFrameLayers(),
        );
        break;
      default:
        frameWidget = Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: _buildGoldVipFrameLayers(),
        );
        break;
    }
    return _wrapInteractiveCanvas(frameWidget);
  }

  bool get _isLockedPersonalFrame {
    if (frameId == '__regions_only__') return false;
    final def = PosterFrames.findById(frameId);
    if (def == null || !def.isPersonalFrame) return false;
    return def.regions == null || def.regions!.isEmpty;
  }

  Widget _wrapInteractiveCanvas(Widget child) {
    if (!enableCanvasPhotoDrag ||
        (onPhotoTransformChanged == null && photoTransformListenable == null)) {
      return child;
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: _PosterPhotoGestureSurface(
            width: w,
            height: h,
            transform: photoTransform,
            transformListenable: photoTransformListenable,
            onChanged: onPhotoTransformChanged ?? (_) {},
            onChangeEnd: onPhotoTransformEnd,
            child: const SizedBox.expand(),
          ),
        ),
        child,
      ],
    );
  }

  String get _displayName {
    final fromFrame = user?.getFrameOrDetailString(const [
      'userName',
      'name',
      'fullName',
    ]);
    if (fromFrame != null && fromFrame.isNotEmpty) return fromFrame;
    return user?.fullName.trim() ?? '';
  }

  String get _designation {
    final designation = user?.getFrameOrDetailString(const [
      'designation',
      'occupation',
    ]);
    if (designation != null && designation.isNotEmpty) return designation;
    return user?.postTitle ?? '';
  }

  String get _phone {
    return user?.effectiveMobile ?? '';
  }

  double get _scale => (w / 340.0).clamp(0.6, 1.8);

  String? get _effectivePhotoUrl => user?.resolveRegionImageUrl('userPhoto');

  String? get _rightPhotoUrl => user?.rightSidePhotoUrl;

  static bool _isValidImageUrl(String? url) {
    final clean = url?.trim();
    if (clean == null || clean.isEmpty) return false;
    final lower = clean.toLowerCase();
    return lower != 'null' && lower != 'undefined' && lower != 'none';
  }

  Widget _buildResolvedImage(
    String? url, {
    required BoxFit fit,
    required Widget fallback,
    Alignment alignment = Alignment.center,
  }) {
    if (!_isValidImageUrl(url)) return fallback;
    final cleanUrl = url!.trim();

    final resolved = cleanUrl.startsWith('data:')
        ? cleanUrl
        : AppConfigService.instance.resolveMediaUrl(cleanUrl);

    if (resolved.startsWith('http://') || resolved.startsWith('https://')) {
      return Image.network(
        resolved,
        key: ValueKey(resolved),
        fit: fit,
        alignment: alignment,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback,
      );
    }

    if (url.startsWith('data:image') ||
        url.startsWith('data:') ||
        url.length > 200) {
      final bytes = _decodeCachedBytes(url);
      if (bytes == null) return fallback;
      return Image.memory(
        bytes,
        key: ValueKey('mem_${bytes.length}_${url.hashCode}'),
        fit: fit,
        alignment: alignment,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback,
      );
    }

    return Image.asset(
      url,
      fit: fit,
      alignment: alignment,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => fallback,
    );
  }

  Widget _buildPhoneRow(
    String phone, {
    required TextStyle style,
    Color? iconColor,
    double? iconSize,
    double gap = 3.0,
    MainAxisAlignment mainAxisAlignment = MainAxisAlignment.start,
  }) {
    final effectiveSize = iconSize ?? ((style.fontSize ?? 11.0) * 0.95);
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: mainAxisAlignment,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(
          Icons.phone_rounded,
          color: iconColor ?? style.color,
          size: effectiveSize,
          shadows: style.shadows,
        ),
        SizedBox(width: gap),
        Flexible(
          child: Text(
            phone,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
      ],
    );
  }

  // 0. Transparent Background Cutout Leader Frame (Signature Indian Panchayat / Sarpanch Style)
  Widget _buildCutoutLeaderFrame() {
    final frameH = (h * 0.18).clamp(44.0, 95.0);
    final cutoutH = (frameH * 1.5).clamp(65.0, 140.0);
    final cutoutW = cutoutH * 0.75;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Bottom Frame Banner
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: frameH,
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    Color(0xFFEA580C),
                    Color(0xFF9A3412),
                    Color(0xFF7C2D12),
                  ],
                ),
                border: const Border(
                  top: BorderSide(color: Color(0xFFFDE047), width: 2.5),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 8.0,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              padding: EdgeInsets.only(
                left: cutoutW + 10.0 * _scale,
                right: 12.0 * _scale,
                top: 4.0 * _scale,
                bottom: 4.0 * _scale,
              ),
              child: LayoutBuilder(
                builder: (context, textConstraints) => FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: textConstraints.maxWidth.isFinite
                          ? textConstraints.maxWidth
                          : w,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                _displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: (frameH * 0.23).clamp(11.0, 15.5),
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.2,
                                  shadows: const [
                                    Shadow(
                                      color: Colors.black45,
                                      blurRadius: 4,
                                      offset: Offset(0, 1),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            SizedBox(width: 4.0 * _scale),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5.0,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFDE047),
                                borderRadius: BorderRadius.circular(4.0),
                              ),
                              child: const Text(
                                'સરપંચ',
                                style: TextStyle(
                                  color: Color(0xFF7C2D12),
                                  fontWeight: FontWeight.w800,
                                  fontSize: 8.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          _designation,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: const Color(0xFFFEF08A),
                            fontSize: (frameH * 0.17).clamp(8.5, 12.0),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (_phone.isNotEmpty)
                          _buildPhoneRow(
                            _phone,
                            gap: 3.0 * _scale,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: (frameH * 0.16).clamp(8.0, 11.0),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),

        // Transparent Background Cutout User Portrait rising above the banner
        Positioned(
          bottom: 0,
          left: 10.0 * _scale,
          width: cutoutW,
          height: cutoutH,
          child: _buildCutoutPhoto(cutoutW, cutoutH),
        ),
      ],
    );
  }

  Widget _buildCutoutPhoto(double w, double h) {
    final photo = _wrapMirrorTransform(
      _buildResolvedImage(
        _effectivePhotoUrl,
        fit: BoxFit.contain,
        alignment: Alignment.bottomCenter,
        fallback: _fallbackCutoutAvatar(h),
      ),
    );
    final shaded = ShaderMask(
      shaderCallback: (Rect bounds) {
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black,
            Colors.black,
            Colors.black,
            Colors.transparent,
          ],
          stops: [0.0, 0.70, 0.90, 1.0],
        ).createShader(bounds);
      },
      blendMode: BlendMode.dstIn,
      child: SizedBox(
        width: w,
        height: h,
        child: Align(alignment: Alignment.bottomCenter, child: photo),
      ),
    );

    return _wrapPhotoGesture(_wrapFreeTransform(shaded), w, h);
  }

  Widget _fallbackCutoutAvatar(double h) {
    return Container(
      width: h * 0.65,
      height: h * 0.85,
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16.0),
      ),
      child: Center(
        child: Icon(
          Icons.person_rounded,
          size: h * 0.45,
          color: Colors.white70,
        ),
      ),
    );
  }

  List<Widget> _buildBottomBannerWithFloatingPhoto({
    required double frameH,
    required double photoSize,
    required Widget banner,
    double horizontalPadding = 8.0,
    double verticalPadding = 3.0,
    double topInset = 0.0,
    double bottomInset = 0.0,
    double containerBottom = 0.0,
    double containerHorizontal = 0.0,
  }) {
    return [
      Positioned(
        bottom: containerBottom,
        left: containerHorizontal,
        right: containerHorizontal,
        height: frameH,
        child: IgnorePointer(child: banner),
      ),
      Positioned(
        bottom: containerBottom + bottomInset,
        left: containerHorizontal,
        height: frameH - topInset - bottomInset,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding * _scale,
            vertical: verticalPadding * _scale,
          ),
          child: Center(child: _buildCircularPhoto(photoSize)),
        ),
      ),
    ];
  }

  // 1. VIP Gold Panchayat Frame
  List<Widget> _buildGoldVipFrameLayers() {
    final frameH = (h * 0.20).clamp(46.0, 110.0);
    final photoSize = frameH * 0.74;

    return _withClipSafeGoldVip(frameH, photoSize);
  }

  List<Widget> _withClipSafeGoldVip(double frameH, double photoSize) {
    final banner = Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
        ),
        border: const Border(
          top: BorderSide(color: Color(0xFFF59E0B), width: 3.0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 10.0,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      padding: EdgeInsets.symmetric(
        horizontal: 8.0 * _scale,
        vertical: 3.0 * _scale,
      ),
      child: Row(
        children: [
          // User Photo spacer (photo floats in separate Positioned layer for free movement)
          SizedBox(width: photoSize, height: photoSize),
          SizedBox(width: 8.0 * _scale),

          // User Info Column
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: const Color(0xFFFDE047),
                          fontSize: (frameH * 0.22).clamp(10.0, 15.0),
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
                          shadows: const [
                            Shadow(color: Colors.black87, blurRadius: 4.0),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(width: 3.0 * _scale),
                    Icon(
                      Icons.stars_rounded,
                      color: const Color(0xFFF59E0B),
                      size: (frameH * 0.20).clamp(10.0, 14.0),
                    ),
                  ],
                ),
                Text(
                  _designation,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: (frameH * 0.17).clamp(8.0, 11.5),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.phone_in_talk_rounded,
                      color: const Color(0xFFFDE68A),
                      size: (frameH * 0.16).clamp(8.0, 11.0),
                    ),
                    SizedBox(width: 3.0 * _scale),
                    Flexible(
                      child: Text(
                        _phone,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: const Color(0xFFFEF08A),
                          fontSize: (frameH * 0.16).clamp(8.0, 11.0),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Panchayat Emblem Icon / Dynamic Admin Logo (hidden when missing)
          Builder(
            builder: (context) {
              final config = AppConfigService.instance.config;
              final logoUrl = config.logoUrl ?? config.appIconUrl;
              if (!_isValidImageUrl(logoUrl)) return const SizedBox.shrink();
              final fullUrl = logoUrl!.trim().startsWith('http')
                  ? logoUrl.trim()
                  : '${AppConfigService.instance.serverBaseUrl}${logoUrl.trim()}';
              return Padding(
                padding: EdgeInsets.only(left: 4.0 * _scale),
                child: Container(
                  width: (frameH * 0.38).clamp(24.0, 36.0),
                  height: (frameH * 0.38).clamp(24.0, 36.0),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.18),
                    border: Border.all(
                      color: const Color(0xFFF59E0B),
                      width: 1.2,
                    ),
                  ),
                  child: ClipOval(
                    child: Image.network(
                      fullUrl,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
    return _buildBottomBannerWithFloatingPhoto(
      frameH: frameH,
      photoSize: photoSize,
      topInset: 3.0,
      banner: banner,
    );
  }

  // 2. Tricolor Bharat Pride Frame
  List<Widget> _buildTricolorFrameLayers() {
    final frameH = (h * 0.20).clamp(46.0, 110.0);
    final photoSize = frameH * 0.72;

    final banner = Column(
      children: [
        // Saffron top stripe
        Container(height: 3.0 * _scale, color: const Color(0xFFFF9933)),
        Expanded(
          child: Container(
            color: Colors.white,
            padding: EdgeInsets.symmetric(
              horizontal: 8.0 * _scale,
              vertical: 2.0 * _scale,
            ),
            child: Row(
              children: [
                SizedBox(width: photoSize, height: photoSize),
                SizedBox(width: 8.0 * _scale),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: const Color(0xFF000080),
                          fontSize: (frameH * 0.22).clamp(10.0, 15.0),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        _designation,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: const Color(0xFF334155),
                          fontSize: (frameH * 0.17).clamp(8.0, 11.5),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.call,
                            color: const Color(0xFF138808),
                            size: (frameH * 0.16).clamp(8.0, 11.0),
                          ),
                          SizedBox(width: 3.0 * _scale),
                          Flexible(
                            child: Text(
                              _phone,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: const Color(0xFF138808),
                                fontSize: (frameH * 0.16).clamp(8.0, 11.0),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.flag_rounded,
                  color: const Color(0xFFFF9933),
                  size: (frameH * 0.28).clamp(16.0, 24.0),
                ),
              ],
            ),
          ),
        ),
        // Green bottom stripe
        Container(height: 3.0 * _scale, color: const Color(0xFF138808)),
      ],
    );
    return _buildBottomBannerWithFloatingPhoto(
      frameH: frameH,
      photoSize: photoSize,
      verticalPadding: 2.0,
      topInset: 3.0 * _scale,
      bottomInset: 3.0 * _scale,
      banner: banner,
    );
  }

  // 3. Royal Blue Executive Frame
  List<Widget> _buildRoyalBlueFrameLayers() {
    final frameH = (h * 0.20).clamp(46.0, 110.0);
    final photoSize = frameH * 0.74;

    final banner = Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1D4ED8), Color(0xFF172554)],
        ),
        border: Border(top: BorderSide(color: Color(0xFF60A5FA), width: 2.5)),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: 8.0 * _scale,
        vertical: 3.0 * _scale,
      ),
      child: Row(
        children: [
          SizedBox(width: photoSize, height: photoSize),
          SizedBox(width: 8.0 * _scale),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: (frameH * 0.22).clamp(10.0, 15.0),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    SizedBox(width: 3.0 * _scale),
                    Icon(
                      Icons.verified,
                      color: const Color(0xFF38BDF8),
                      size: (frameH * 0.18).clamp(10.0, 14.0),
                    ),
                  ],
                ),
                Text(
                  _designation,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: const Color(0xFF93C5FD),
                    fontSize: (frameH * 0.17).clamp(8.0, 11.5),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (_phone.isNotEmpty)
                  _buildPhoneRow(
                    _phone,
                    gap: 3.0 * _scale,
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: (frameH * 0.16).clamp(8.0, 11.0),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return _buildBottomBannerWithFloatingPhoto(
      frameH: frameH,
      photoSize: photoSize,
      topInset: 2.5,
      banner: banner,
    );
  }

  // 4. Kesariya Festive Ribbon Frame
  List<Widget> _buildKesariyaRibbonFrameLayers() {
    final frameH = (h * 0.20).clamp(46.0, 110.0);
    final photoSize = frameH * 0.74;

    final banner = Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFEA580C), Color(0xFF9A3412)],
        ),
        border: Border(top: BorderSide(color: Color(0xFFFDE047), width: 2.5)),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: 8.0 * _scale,
        vertical: 3.0 * _scale,
      ),
      child: Row(
        children: [
          SizedBox(width: photoSize, height: photoSize),
          SizedBox(width: 8.0 * _scale),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: const Color(0xFFFEF08A),
                      fontSize: (frameH * 0.22).clamp(10.0, 15.0),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    _designation,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: (frameH * 0.17).clamp(8.0, 11.5),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_phone.isNotEmpty)
                    _buildPhoneRow(
                      _phone,
                      gap: 3.0 * _scale,
                      style: TextStyle(
                        color: const Color(0xFFFEF08A),
                        fontSize: (frameH * 0.16).clamp(8.0, 11.0),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ),
          ),
          Icon(
            Icons.festival_rounded,
            color: const Color(0xFFFDE047),
            size: (frameH * 0.28).clamp(16.0, 24.0),
          ),
        ],
      ),
    );
    return _buildBottomBannerWithFloatingPhoto(
      frameH: frameH,
      photoSize: photoSize,
      topInset: 2.5,
      banner: banner,
    );
  }

  // 5. Dark Glass Frame
  List<Widget> _buildDarkGlassFrameLayers() {
    final frameH = (h * 0.19).clamp(44.0, 105.0);
    final photoSize = frameH * 0.72;

    final banner = Container(
      decoration: BoxDecoration(
        color: const Color(0xEB0F172A),
        border: Border(
          top: BorderSide(
            color: Colors.white.withValues(alpha: 0.15),
            width: 1.2,
          ),
        ),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: 10.0 * _scale,
        vertical: 3.0 * _scale,
      ),
      child: Row(
        children: [
          SizedBox(width: photoSize, height: photoSize),
          SizedBox(width: 8.0 * _scale),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: (frameH * 0.22).clamp(10.0, 15.0),
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  _designation,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: (frameH * 0.17).clamp(8.0, 11.5),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (_phone.isNotEmpty)
                  _buildPhoneRow(
                    _phone,
                    gap: 3.0 * _scale,
                    style: TextStyle(
                      color: const Color(0xFF38BDF8),
                      fontSize: (frameH * 0.16).clamp(8.0, 11.0),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return _buildBottomBannerWithFloatingPhoto(
      frameH: frameH,
      photoSize: photoSize,
      horizontalPadding: 10.0,
      topInset: 1.2,
      banner: banner,
    );
  }

  // Admin image frame overlay
  Widget _buildAdminImageFrame([String? overrideImageUrl]) {
    // Check if the admin frame has custom designer regions configured
    final currentDef = PosterFrames.list.firstWhere(
      (f) =>
          f.id == frameId ||
          f.id == 'admin_$frameId' ||
          'admin_${f.id}' == frameId ||
          (f.name.isNotEmpty && f.name.toLowerCase() == frameId.toLowerCase()),
      orElse: () => PosterFrames.list.firstWhere(
        (f) => f.imageUrl != null && f.imageUrl!.isNotEmpty,
        orElse: () => const PosterFrameDef(
          id: 'none',
          name: 'None',
          previewColor: Colors.grey,
        ),
      ),
    );

    var effectiveImage =
        overrideImageUrl ?? adminImageUrl ?? currentDef.imageUrl;
    if (effectiveImage != null &&
        (effectiveImage.startsWith('http://') ||
            effectiveImage.startsWith('https://'))) {
      if (!effectiveImage.contains('v=')) {
        final sep = effectiveImage.contains('?') ? '&' : '?';
        effectiveImage = '$effectiveImage${sep}v=$_sessionFrameRevision';
      }
    }

    final regions = currentDef.regions;
    if (regions != null && regions.isNotEmpty) {
      final imgW = currentDef.imageWidth ?? 600.0;
      final imgH = currentDef.imageHeight ?? 800.0;
      final regionLayers = buildRegionWidgets(
        regions,
        baseWidth: imgW,
        baseHeight: imgH,
      );

      return _wrapInteractiveCanvas(
        Stack(
          clipBehavior: Clip.none,
          children: [
            // 1. The Transparent Admin Frame Graphic Overlay
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: _buildResolvedImage(
                    effectiveImage,
                    fit: BoxFit.fill,
                    fallback: const SizedBox.shrink(),
                  ),
                ),
              ),
            ),

            // 2. Image & Text Regions
            ...regionLayers,
          ],
        ),
      );
    }

    // Personal frames with empty regions are pre-designed full-bleed transparent PNGs:
    // overlay them cleanly without drawing dynamic text/photo regions over them.
    if (currentDef.isPersonalFrame) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: _buildResolvedImage(
                effectiveImage,
                fit: BoxFit.fitWidth,
                alignment: Alignment.bottomCenter,
                fallback: const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      );
    }

    final frameH = (h * 0.16).clamp(42.0, 85.0);
    final photoSize = (frameH * 1.05).clamp(44.0, 80.0);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // 1. The Full Transparent Admin Frame Graphic Overlay
        Positioned.fill(
          child: IgnorePointer(
            child: _buildResolvedImage(
              effectiveImage,
              fit: BoxFit.fill,
              fallback: const SizedBox.shrink(),
            ),
          ),
        ),

        // 2. Dynamic Leader Info & Photo Overlay at Bottom of Canvas
        Positioned(
          bottom: 6.0 * _scale,
          left: 14.0 * _scale,
          right: 14.0 * _scale,
          height: frameH,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildCircularPhoto(photoSize),
              SizedBox(width: 10.0 * _scale),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: (frameH * 0.24).clamp(11.0, 16.0),
                        fontWeight: FontWeight.w900,
                        shadows: const [
                          Shadow(
                            color: Colors.black,
                            blurRadius: 4,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 2.0 * _scale),
                    Text(
                      _designation,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: const Color(0xFFFEF08A),
                        fontSize: (frameH * 0.18).clamp(9.0, 12.0),
                        fontWeight: FontWeight.w700,
                        shadows: const [
                          Shadow(
                            color: Colors.black,
                            blurRadius: 4,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (_rightPhotoUrl != null && _rightPhotoUrl!.isNotEmpty) ...[
                SizedBox(width: 8.0 * _scale),
                _buildCircularPhoto(photoSize, imageUrl: _rightPhotoUrl),
              ] else if (_phone.isNotEmpty)
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 7.0 * _scale,
                    vertical: 3.0 * _scale,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(6.0),
                    border: Border.all(
                      color: const Color(0xFFFBBF24),
                      width: 1.0,
                    ),
                  ),
                  child: _buildPhoneRow(
                    _phone,
                    iconColor: const Color(0xFFFBBF24),
                    gap: 3.0 * _scale,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: (frameH * 0.16).clamp(8.5, 11.0),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Resolves a stable key identifying a text region in [regions].
  static String resolveRegionTextKey(Map<String, dynamic> region, int index) {
    final id = (region['id'] ?? region['_id'] ?? '').toString().trim();
    if (id.isNotEmpty) return id;
    final rawVar = region['variableName']?.toString().trim() ?? '';
    if (rawVar.isNotEmpty) return rawVar;
    final dataMap = region['data'] is Map
        ? Map<String, dynamic>.from(region['data'] as Map)
        : const <String, dynamic>{};
    final dataType = (dataMap['dataType'] ?? dataMap['type'] ?? '')
        .toString()
        .trim();
    if (dataType.isNotEmpty) return dataType;
    return 'text_$index';
  }

  /// Resolves a human-friendly field label for a text region input control.
  static String resolveRegionFieldLabel(
    Map<String, dynamic> region,
    int index,
  ) {
    final title = (region['title'] ?? region['label'] ?? '').toString().trim();
    if (title.isNotEmpty) return title;
    final rawVar = region['variableName']?.toString().trim() ?? '';
    final dataMap = region['data'] is Map
        ? Map<String, dynamic>.from(region['data'] as Map)
        : const <String, dynamic>{};
    final dataType = (dataMap['dataType'] ?? dataMap['type'] ?? '')
        .toString()
        .trim();
    final key = (rawVar.isNotEmpty ? rawVar : dataType)
        .replaceFirst(RegExp(r'^customDetails\.', caseSensitive: false), '')
        .trim();
    if (key.isEmpty) return 'Text ${index + 1}';
    switch (key.toLowerCase()) {
      case 'name':
      case 'username':
      case 'fullname':
        return 'Name';
      case 'mobile':
      case 'phone':
      case 'number':
        return 'Mobile Number';
      case 'occupation':
      case 'designation':
      case 'post':
      case 'role':
        return 'Designation / Occupation';
      case 'village':
      case 'panchayat':
        return 'Village / Panchayat';
      case 'taluka':
        return 'Taluka';
      case 'district':
        return 'District';
      case 'businessname':
      case 'business':
        return 'Business Name';
      case 'posttext':
      case 'slogan':
      case 'text':
        return 'Greeting Message';
      default:
        return key
            .replaceAll('_', ' ')
            .replaceAllMapped(
              RegExp(r'([a-z])([A-Z])'),
              (m) => '${m[1]} ${m[2]}',
            )
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
            .join(' ');
    }
  }

  static bool _isMobileRegion(String vName, String rTitle) {
    return vName == 'mobile' ||
        vName == 'number' ||
        vName == 'phone' ||
        vName == 'whatsapp' ||
        vName == 'contact' ||
        vName.contains('mobile') ||
        vName.contains('phone') ||
        vName.contains('whatsapp') ||
        vName.contains('contact') ||
        rTitle.contains('mobile') ||
        rTitle.contains('number') ||
        rTitle.contains('phone') ||
        rTitle.contains('whatsapp') ||
        rTitle.contains('contact');
  }

  /// Resolves the initial string value for a text region from [user] or `defaultText`.
  static String resolveInitialRegionText(
    Map<String, dynamic> region, {
    UserProfile? user,
  }) {
    final dataMap = region['data'] is Map
        ? Map<String, dynamic>.from(region['data'] as Map)
        : const <String, dynamic>{};
    final rawVar = region['variableName']?.toString().trim() ?? '';
    final dataType = (dataMap['dataType'] ?? dataMap['type'] ?? '')
        .toString()
        .trim();
    final rTitle = region['title']?.toString().toLowerCase() ?? '';
    final effectiveVar = rawVar.isNotEmpty ? rawVar : dataType;
    final vName = effectiveVar.toLowerCase();
    final defaultText =
        (region['defaultText'] ?? dataMap['text'] ?? dataMap['value'] ?? '')
            .toString();

    final customKey = effectiveVar.toLowerCase().startsWith('customdetails.')
        ? effectiveVar.substring('customDetails.'.length)
        : null;
    if (customKey != null && customKey.isNotEmpty) {
      return user?.getFrameOrDetailString([customKey, effectiveVar]) ??
          defaultText;
    }

    if (vName == 'uniqueid' || vName == 'id') {
      return user?.uniqueId != null ? '#${user!.uniqueId}' : defaultText;
    }
    if (vName == 'username' ||
        vName == 'name' ||
        vName == 'fullname' ||
        rTitle.contains('name') ||
        vName.contains('user')) {
      final fromFrame =
          user?.frameData?['userName']?.toString().trim() ??
          user?.getFrameOrDetailString(const ['userName']);
      if (fromFrame != null && fromFrame.isNotEmpty) return fromFrame;
      final fromProfile = user?.fullName.trim() ?? '';
      if (fromProfile.isNotEmpty) return fromProfile;
      return defaultText;
    }
    if (vName == 'occupation' ||
        vName == 'designation' ||
        vName == 'post' ||
        vName == 'role' ||
        rTitle.contains('designation') ||
        rTitle.contains('post') ||
        rTitle.contains('occupation')) {
      final fromDetail = user?.getFrameOrDetailString(const [
        'designation',
        'customDetails.designation',
      ]);
      if (fromDetail != null && fromDetail.isNotEmpty) return fromDetail;
      if (user?.postTitle != null && user!.postTitle!.isNotEmpty) {
        return user.postTitle!;
      }
      return defaultText;
    }
    if (vName == 'businessname' ||
        vName == 'business' ||
        rTitle.contains('business')) {
      return user?.getFrameOrDetailString(const [
            'businessName',
            'business',
            'shopName',
            'company',
          ]) ??
          defaultText;
    }
    if (vName == 'taluka' || rTitle.contains('taluka')) {
      return (user?.taluka?.trim().isNotEmpty == true
              ? user!.taluka!
              : user?.getFrameOrDetailString(const ['taluka'])) ??
          defaultText;
    }
    if (vName == 'district' || rTitle.contains('district')) {
      return (user?.district?.trim().isNotEmpty == true
              ? user!.district!
              : user?.getFrameOrDetailString(const ['district'])) ??
          defaultText;
    }
    if (_isMobileRegion(vName, rTitle)) {
      final specific = effectiveVar.isNotEmpty
          ? user?.getFrameOrDetailString([
              effectiveVar,
              if (rawVar.isNotEmpty) rawVar,
              if (dataType.isNotEmpty) dataType,
            ])
          : null;
      if (specific != null && specific.trim().isNotEmpty) {
        final normalized = UserProfile.normalizeLocalPhone(specific);
        if (normalized.isNotEmpty) return normalized;
      }
      final resolvedMobile = user?.effectiveMobile ?? '';
      if (resolvedMobile.isNotEmpty) return resolvedMobile;
      return UserProfile.normalizeLocalPhone(defaultText);
    }
    if (vName == 'village' ||
        vName == 'panchayat' ||
        rTitle.contains('village') ||
        rTitle.contains('panchayat')) {
      return user?.effectiveVillage ??
          (defaultText.isNotEmpty ? defaultText : 'ગ્રામ પંચાયત');
    }
    if (vName == 'state') {
      return user?.state ??
          user?.getFrameOrDetailString(const ['state']) ??
          defaultText;
    }
    if (vName == 'posttext' ||
        vName.contains('slogan') ||
        vName.contains('text')) {
      if (defaultText.isNotEmpty) return defaultText;
      final fromFrame =
          user?.frameData?['userName']?.toString().trim() ??
          user?.getFrameOrDetailString(const ['userName']);
      if (fromFrame != null && fromFrame.isNotEmpty) return fromFrame;
      final fromProfile = user?.fullName.trim() ?? '';
      if (fromProfile.isNotEmpty) return fromProfile;
      final fromDisplay = user?.effectiveDisplayName.trim() ?? '';
      if (fromDisplay.isNotEmpty) return fromDisplay;
      return '';
    }
    if (vName == 'email') {
      return user?.getFrameOrDetailString(const ['email']) ?? defaultText;
    }
    return (effectiveVar.isNotEmpty
            ? user?.getFrameOrDetailString([
                effectiveVar,
                if (rawVar.isNotEmpty) rawVar,
                if (dataType.isNotEmpty) dataType,
              ])
            : null) ??
        (defaultText.isNotEmpty
            ? defaultText
            : (region['title']?.toString() ?? ''));
  }

  /// Renders admin-configured image & text regions on top of any `w × h` canvas.
  /// Used by both [PosterFrameOverlay] and Greeting templates (`regions` / `photoRegion`).
  List<Widget> buildRegionWidgets(
    List<dynamic> regions, {
    double baseWidth = 600.0,
    double baseHeight = 800.0,
  }) {
    final imgW = baseWidth;
    final imgH = baseHeight;

    double parseVal(dynamic v, double total, double baseSize) {
      final n = _parseDouble(v) ?? 0.0;
      if (baseSize > 100 && n > 100) {
        return (n / baseSize) * total;
      }
      return (n / 100.0) * total;
    }

    final imageWidgets = <Widget>[];
    final textWidgets = <Widget>[];
    var textRegionIndex = 0;

    for (final r in regions) {
      if (r is! Map) continue;
      final map = r.cast<String, dynamic>();
      final dataMap = map['data'] is Map
          ? Map<String, dynamic>.from(map['data'] as Map)
          : const <String, dynamic>{};
      final dataType = (dataMap['dataType'] ?? dataMap['type'] ?? '')
          .toString()
          .trim();
      final rawVar = map['variableName']?.toString().trim() ?? '';
      final effectiveVar = rawVar.isNotEmpty ? rawVar : dataType;
      final vName = effectiveVar.toLowerCase();
      final rType = map['type']?.toString().toLowerCase() ?? '';
      final rTitle = map['title']?.toString().toLowerCase() ?? '';
      final isBrandGraphic =
          vName.contains('logo') ||
          vName.contains('symbol') ||
          vName.contains('emblem') ||
          rTitle.contains('logo') ||
          rTitle.contains('symbol') ||
          rTitle.contains('emblem');
      final isGreetingPhotoRegion =
          map['isGreetingPhotoRegion'] == true ||
          (frameId == '__regions_only__' &&
              !isBrandGraphic &&
              (rType == 'image' ||
                  rType == 'photo' ||
                  vName.contains('photo') ||
                  vName == 'image' ||
                  vName.contains('userimage') ||
                  vName.contains('user_image') ||
                  vName.contains('profile') ||
                  vName.contains('avatar') ||
                  vName.contains('picture') ||
                  vName.contains('portrait') ||
                  rTitle.contains('photo') ||
                  rTitle.contains('image')));

      final rx = parseVal(map['x'], w, imgW);
      final ry = parseVal(map['y'], h, imgH);
      final rw = parseVal(map['width'], w, imgW);
      final rh = parseVal(map['height'], h, imgH);

      if (rw <= 0 || rh <= 0) continue;

      final rawProps = PosterFrames._decodeMaybeJson(map['properties']);
      final props = rawProps is Map
          ? Map<String, dynamic>.from(rawProps)
          : const <String, dynamic>{};

      final isImage =
          rType == 'image' ||
          rType == 'photo' ||
          vName.contains('photo') ||
          vName.contains('logo') ||
          vName.contains('symbol') ||
          vName.contains('emblem') ||
          rTitle.contains('photo') ||
          rTitle.contains('logo') ||
          rTitle.contains('symbol') ||
          rTitle.contains('emblem') ||
          isGreetingPhotoRegion;

      if (isImage) {
        final regionShape =
            (props['photoShape'] ?? map['shape'] ?? props['shape'] ?? '')
                .toString()
                .toLowerCase()
                .trim();
        final fitStr = props['fit']?.toString().toLowerCase().trim() ?? '';
        final photoFit = isGreetingPhotoRegion
            ? (fitStr == 'contain' ? BoxFit.contain : BoxFit.cover)
            : (fitStr == 'cover' ? BoxFit.cover : BoxFit.contain);
        final rawBorderW = (props['borderWidth'] as num?)?.toDouble() ?? 0.0;
        final baseDesignWidth = imgW > 100 ? imgW : 600.0;
        final scaledBorderW = rawBorderW > 0
            ? ((rawBorderW / baseDesignWidth) * w).clamp(1.0, 12.0)
            : 0.0;
        final borderColor = _parseColor(props['borderColor']);
        final polygonPoints = _parsePolygonPercentPoints(
          map,
          props,
          imgW: imgW,
          imgH: imgH,
        );

        if (isGreetingPhotoRegion) {
          imageWidgets.add(
            Positioned(
              left: rx,
              top: ry,
              width: rw,
              height: rh,
              child: _buildRegionPhoto(
                rw,
                rh,
                imageUrl: customPhotoUrl,
                shape: regionShape,
                fit: photoFit,
                polygonPoints: polygonPoints,
                borderWidth: scaledBorderW,
                borderColor: borderColor,
                isRecipientPhotoSlot: true,
                onTapPhoto: onTapPhoto,
                showRecipientPhotoPlaceholder: showRecipientPhotoPlaceholder,
              ),
            ),
          );
          continue;
        }

        if (vName.contains('logo') ||
            vName.contains('panchayat') ||
            vName.contains('emblem') ||
            rTitle.contains('logo') ||
            rTitle.contains('emblem')) {
          final logoUrl =
              user?.resolveRegionImageUrl(
                rawVar.isNotEmpty ? rawVar : 'party_logo',
              ) ??
              user?.partyLogoUrl ??
              map['image']?.toString();
          if (!_isValidImageUrl(logoUrl)) continue;
          imageWidgets.add(
            Positioned(
              left: rx,
              top: ry,
              width: rw,
              height: rh,
              child: _buildRegionLogo(rw, rh, logoUrl),
            ),
          );
        } else if (vName.contains('symbol') ||
            vName.contains('party') ||
            vName.contains('election') ||
            rTitle.contains('symbol')) {
          final symbolUrl =
              user?.resolveRegionImageUrl(
                rawVar.isNotEmpty ? rawVar : 'party_logo',
              ) ??
              user?.partyLogoUrl ??
              map['image']?.toString();
          if (!_isValidImageUrl(symbolUrl)) continue;
          imageWidgets.add(
            Positioned(
              left: rx,
              top: ry,
              width: rw,
              height: rh,
              child: _buildRegionPartySymbol(rw, rh, symbolUrl),
            ),
          );
        } else if (vName.contains('right') || rTitle.contains('right')) {
          imageWidgets.add(
            Positioned(
              left: rx,
              top: ry,
              width: rw,
              height: rh,
              child: _buildRegionPhoto(
                rw,
                rh,
                imageUrl:
                    user?.resolveRegionImageUrl(
                      rawVar.isNotEmpty ? rawVar : 'right_side_photo',
                    ) ??
                    _rightPhotoUrl ??
                    _effectivePhotoUrl,
                shape: regionShape,
                fit: photoFit,
                polygonPoints: polygonPoints,
              ),
            ),
          );
        } else {
          final resolvedImageUrl = user?.resolveRegionImageUrl(rawVar);
          final isPhotoSlot =
              vName == 'userphoto' ||
              vName.contains('left') ||
              vName.contains('photo') ||
              rTitle.contains('left') ||
              rTitle.contains('photo') ||
              rawVar.toLowerCase().startsWith('customdetails.') ||
              resolvedImageUrl != null;

          if (isPhotoSlot) {
            imageWidgets.add(
              Positioned(
                left: rx,
                top: ry,
                width: rw,
                height: rh,
                child: _buildRegionPhoto(
                  rw,
                  rh,
                  imageUrl: resolvedImageUrl,
                  shape: regionShape,
                  fit: photoFit,
                  polygonPoints: polygonPoints,
                ),
              ),
            );
          } else {
            imageWidgets.add(
              Positioned(
                left: rx,
                top: ry,
                width: rw,
                height: rh,
                child: _buildRegionGenericImage(
                  rw,
                  rh,
                  map['image']?.toString(),
                ),
              ),
            );
          }
        }
      } else {
        final regionIdx = textRegionIndex++;
        final regionKey = resolveRegionTextKey(map, regionIdx);
        String textValue =
            customTextValues?[regionKey] ??
            customTextValues?[rawVar] ??
            customTextValues?[dataType] ??
            customTextValues?[effectiveVar] ??
            resolveInitialRegionText(map, user: user);

        Color defaultColor = frameId == '__regions_only__'
            ? const Color(0xFF111827)
            : Colors.white;
        if (frameId != '__regions_only__' &&
            (vName == 'designation' ||
                vName == 'occupation' ||
                vName == 'post' ||
                vName == 'role' ||
                vName == 'taluka' ||
                vName == 'district' ||
                vName == 'village' ||
                vName == 'panchayat' ||
                rTitle.contains('designation') ||
                rTitle.contains('post') ||
                rTitle.contains('taluka') ||
                rTitle.contains('district') ||
                rTitle.contains('village') ||
                rTitle.contains('panchayat'))) {
          defaultColor = const Color(0xFFFEF08A);
        }

        final fontColor =
            _parseColor(
              props['fontColor'] ?? map['fontColor'] ?? props['color'],
            ) ??
            defaultColor;
        final rawFontSize = _parseDouble(props['fontSize'] ?? map['fontSize']);
        final baseDesignWidth = imgW > 100 ? imgW : 600.0;
        final isGreetingTextRegion = frameId == '__regions_only__';
        final fontRefWidth =
            (isGreetingTextRegion &&
                rawFontSize != null &&
                rawFontSize <= 80 &&
                baseDesignWidth > 600.0)
            ? 600.0
            : baseDesignWidth;
        final fontSize =
            (rawFontSize != null && rawFontSize > 0
                ? ((rawFontSize / fontRefWidth) * w).clamp(7.0, 140.0)
                : (rh * 0.55).clamp(8.0, 22.0)) *
            customTextFontScale.clamp(0.6, 1.8);

        final fontWeight = _parseFontWeight(
          props['fontWeight'] ?? map['fontWeight'],
          fallback: frameId == '__regions_only__'
              ? FontWeight.w600
              : FontWeight.w800,
        );
        final fontFamily = _resolveFontFamily(
          (props['fontFamily'] ?? map['fontFamily'])?.toString().trim(),
        );
        final fontStyle =
            (props['fontStyle'] ?? map['fontStyle'])
                    ?.toString()
                    .toLowerCase()
                    .trim() ==
                'italic'
            ? FontStyle.italic
            : FontStyle.normal;
        final letterSpacing = _parseDouble(
          props['letterSpacing'] ?? map['letterSpacing'],
        );

        final rawAlign =
            props['textAlign']?.toString().toLowerCase().trim() ?? 'left';
        final TextAlign textAlign;
        final Alignment boxAlign;
        if (rawAlign == 'center') {
          textAlign = TextAlign.center;
          boxAlign = Alignment.center;
        } else if (rawAlign == 'right') {
          textAlign = TextAlign.right;
          boxAlign = Alignment.centerRight;
        } else {
          textAlign = TextAlign.left;
          boxAlign = Alignment.centerLeft;
        }

        final rawShadow = props['textShadow'];
        final hasShadow = props.containsKey('textShadow')
            ? (rawShadow == true ||
                  rawShadow == 'true' ||
                  rawShadow is Map ||
                  (rawShadow is String &&
                      rawShadow.trim().isNotEmpty &&
                      rawShadow.trim().toLowerCase() != 'none' &&
                      rawShadow.trim().toLowerCase() != 'false'))
            : true;
        List<Shadow>? shadows;
        if (rawShadow is Map) {
          shadows = [
            Shadow(
              color: _parseColor(rawShadow['color']) ?? Colors.black,
              blurRadius: (rawShadow['blur'] as num?)?.toDouble() ?? 4.0,
              offset: Offset(
                (rawShadow['offsetX'] as num?)?.toDouble() ?? 0.0,
                (rawShadow['offsetY'] as num?)?.toDouble() ?? 1.0,
              ),
            ),
          ];
        } else if (hasShadow) {
          shadows = const [
            Shadow(color: Colors.black, blurRadius: 4, offset: Offset(0, 1)),
          ];
        }

        final strokeWidth =
            _parseDouble(props['strokeWidth'] ?? map['strokeWidth']) ?? 0.0;
        final strokeColor = _parseColor(
          props['strokeColor'] ?? map['strokeColor'],
        );

        final baseStyle = TextStyle(
          color: fontColor,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontFamily: (fontFamily != null && fontFamily.isNotEmpty)
              ? fontFamily
              : null,
          fontStyle: fontStyle,
          letterSpacing: letterSpacing,
          height: isGreetingTextRegion ? 1.12 : null,
          shadows: shadows,
        );

        final isNameOrDesignationRegion =
            vName == 'username' ||
            vName == 'name' ||
            vName.contains('designation') ||
            vName.contains('occupation') ||
            rTitle.contains('designation') ||
            rTitle.contains('occupation') ||
            rTitle.contains('name');
        final int? maxLines = isGreetingTextRegion || isNameOrDesignationRegion
            ? null
            : (rh >= fontSize * 2.2 ? 3 : 1);
        final textOverflow = isGreetingTextRegion || isNameOrDesignationRegion
            ? TextOverflow.clip
            : TextOverflow.ellipsis;

        Widget textChild = Text(
          textValue,
          maxLines: maxLines,
          softWrap: maxLines == null,
          overflow: textOverflow,
          textAlign: textAlign,
          style: baseStyle,
        );

        if (strokeWidth > 0 && strokeColor != null) {
          final scaledStroke = ((strokeWidth / baseDesignWidth) * w).clamp(
            0.8,
            6.0,
          );
          textChild = Stack(
            alignment: boxAlign,
            children: [
              Text(
                textValue,
                maxLines: maxLines,
                softWrap: maxLines == null,
                overflow: textOverflow,
                textAlign: textAlign,
                style: baseStyle.copyWith(
                  color: null,
                  shadows: null,
                  foreground: Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = scaledStroke
                    ..color = strokeColor,
                ),
              ),
              textChild,
            ],
          );
        }

        final isMobileRegion = _isMobileRegion(vName, rTitle);
        final trimmedTextValue = textValue.trim();
        final showMobileIcon = isMobileRegion && trimmedTextValue.isNotEmpty;
        final shouldScaleDown =
            (isGreetingTextRegion &&
                (rawFontSize == null || rawFontSize <= 0)) ||
            (!isGreetingTextRegion &&
                (isNameOrDesignationRegion || showMobileIcon));

        Widget contentChild = textChild;
        if (showMobileIcon) {
          final rowAlignment = rawAlign == 'center'
              ? MainAxisAlignment.center
              : (rawAlign == 'right'
                    ? MainAxisAlignment.end
                    : MainAxisAlignment.start);
          contentChild = Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: rowAlignment,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                Icons.phone_rounded,
                color: fontColor,
                size: (fontSize * 0.92).clamp(7.0, 48.0),
                shadows: shadows,
              ),
              SizedBox(width: (fontSize * 0.32).clamp(2.5, 8.0)),
              shouldScaleDown ? textChild : Flexible(child: textChild),
            ],
          );
        }

        final textPolygonPoints = _parsePolygonPercentPoints(
          map,
          props,
          imgW: imgW,
          imgH: imgH,
        );
        final alignedText = Align(alignment: boxAlign, child: contentChild);
        final fittedText = shouldScaleDown
            ? FittedBox(
                fit: BoxFit.scaleDown,
                alignment: boxAlign,
                child: showMobileIcon
                    ? contentChild
                    : SizedBox(width: rw, child: alignedText),
              )
            : alignedText;
        final textRegionChild =
            (textPolygonPoints != null && textPolygonPoints.length >= 3)
            ? ClipPath(
                clipper: _PolygonPercentClipper(textPolygonPoints),
                child: fittedText,
              )
            : fittedText;

        textWidgets.add(
          Positioned(
            left: rx,
            top: ry,
            width: rw,
            height: rh,
            child:
                onGreetingTextRegionPanUpdate == null || !isGreetingTextRegion
                ? IgnorePointer(child: textRegionChild)
                : GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onPanUpdate: (details) => onGreetingTextRegionPanUpdate!(
                      regionKey,
                      Offset(details.delta.dx / w, details.delta.dy / h),
                    ),
                    child: textRegionChild,
                  ),
          ),
        );
      }
    }

    return [...imageWidgets, ...textWidgets];
  }

  /// Parses polygon points in `0..100`% local box coordinates from either
  /// `properties['localPolygon']` or `region['polygon']` (canvas-relative).
  static List<Offset>? _parsePolygonPercentPoints(
    Map<String, dynamic> region,
    Map<String, dynamic> props, {
    double imgW = 600.0,
    double imgH = 800.0,
  }) {
    final shape =
        (props['photoShape'] ?? region['shape'] ?? props['shape'] ?? '')
            .toString()
            .toLowerCase()
            .trim();
    final clipMode = (region['clipMode'] ?? props['clipMode'] ?? '')
        .toString()
        .toLowerCase()
        .trim();

    List<Offset> extractPoints(dynamic raw) {
      if (raw is! List) return const [];
      final pts = <Offset>[];
      for (final item in raw) {
        if (item is Map) {
          final x = (item['x'] as num?)?.toDouble();
          final y = (item['y'] as num?)?.toDouble();
          if (x != null && y != null) {
            pts.add(Offset(x, y));
          }
        }
      }
      return pts;
    }

    final localRaw = props['localPolygon'] ?? region['localPolygon'];
    final localPts = extractPoints(localRaw);
    if (localPts.length >= 3) {
      return localPts;
    }

    final canvasRaw = region['polygon'] ?? props['polygon'];
    final canvasPts = extractPoints(canvasRaw);
    if (canvasPts.length >= 3) {
      final rawX = (region['x'] as num?)?.toDouble() ?? 0.0;
      final rawY = (region['y'] as num?)?.toDouble() ?? 0.0;
      final rawW = (region['width'] as num?)?.toDouble() ?? 0.0;
      final rawH = (region['height'] as num?)?.toDouble() ?? 0.0;
      if (rawW > 0 && rawH > 0) {
        // Convert canvas-space coords to 0..100% relative to region bounds
        final rxPct = (imgW > 100 && rawX > 100) ? (rawX / imgW) * 100.0 : rawX;
        final ryPct = (imgH > 100 && rawY > 100) ? (rawY / imgH) * 100.0 : rawY;
        final rwPct = (imgW > 100 && rawW > 100) ? (rawW / imgW) * 100.0 : rawW;
        final rhPct = (imgH > 100 && rawH > 100) ? (rawH / imgH) * 100.0 : rawH;
        if (rwPct > 0 && rhPct > 0) {
          return canvasPts
              .map(
                (pt) => Offset(
                  ((pt.dx - rxPct) / rwPct) * 100.0,
                  ((pt.dy - ryPct) / rhPct) * 100.0,
                ),
              )
              .toList();
        }
      }
      if (shape == 'polygon' || clipMode == 'polygon') {
        return canvasPts;
      }
    }
    return null;
  }

  Widget _buildRegionPhoto(
    double width,
    double height, {
    String? imageUrl,
    String shape = '',
    BoxFit fit = BoxFit.contain,
    List<Offset>? polygonPoints,
    double borderWidth = 0.0,
    Color? borderColor,
    bool isRecipientPhotoSlot = false,
    VoidCallback? onTapPhoto,
    bool showRecipientPhotoPlaceholder = true,
  }) {
    final BorderRadius radius;
    switch (shape) {
      case 'circle':
        radius = BorderRadius.circular((width < height ? width : height) / 2);
        break;
      case 'square':
        radius = BorderRadius.zero;
        break;
      case 'rounded':
      case 'rounded_square':
        radius = BorderRadius.circular(12.0);
        break;
      default:
        radius = BorderRadius.circular(width == height ? width / 2 : 8.0);
        break;
    }

    final hasRecipientPhoto = imageUrl != null && imageUrl.isNotEmpty;

    Widget imageContent;
    if (isRecipientPhotoSlot &&
        !hasRecipientPhoto &&
        showRecipientPhotoPlaceholder) {
      imageContent = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTapPhoto,
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.add_a_photo_outlined,
                color: Color(0xFF64748B),
                size: 18,
              ),
              SizedBox(height: 2),
              Text(
                "Add Person's Photo",
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Color(0xFF475569),
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    } else if (isRecipientPhotoSlot && !hasRecipientPhoto) {
      imageContent = const SizedBox.shrink();
    } else if (isRecipientPhotoSlot && hasRecipientPhoto) {
      // Gesture and free transforms are both constrained to this photo region.
      // The clip below prevents the image from spilling into the template.
      imageContent = _wrapFreeTransform(
        SizedBox(
          width: width,
          height: height,
          child: _buildWithLiveTransform(
            _buildResolvedImage(
              imageUrl,
              fit: fit,
              fallback: _fallbackAvatar(),
            ),
            (transform, staticChild) {
              if (!transform.isMirrored) return staticChild;
              return Transform(
                alignment: Alignment.center,
                transform: Matrix4.diagonal3Values(-1.0, 1.0, 1.0),
                child: staticChild,
              );
            },
          ),
        ),
      );
    } else {
      final resolvedUrl = imageUrl ?? _effectivePhotoUrl;
      imageContent = _wrapFreeTransform(
        SizedBox(
          width: width,
          height: height,
          child: _wrapMirrorTransform(
            _buildResolvedImage(
              resolvedUrl,
              fit: fit,
              fallback: _fallbackAvatar(),
            ),
          ),
        ),
      );
    }

    if (!isRecipientPhotoSlot) {
      final resolvedUrl = imageUrl ?? _effectivePhotoUrl;
      final basePhoto = SizedBox(
        width: width,
        height: height,
        child: _wrapMirrorTransform(
          _buildResolvedImage(
            resolvedUrl,
            fit: fit,
            fallback: _fallbackAvatar(),
          ),
        ),
      );
      return _wrapPhotoGesture(
        _wrapFreeTransform(basePhoto),
        width,
        height,
      );
    }

    final clippedContent = (polygonPoints != null && polygonPoints.length >= 3)
        ? ClipPath(
            clipBehavior: Clip.hardEdge,
            clipper: _PolygonPercentClipper(polygonPoints),
            child: imageContent,
          )
        : shape == 'circle'
        ? ClipOval(clipBehavior: Clip.hardEdge, child: imageContent)
        : shape == 'square'
        ? ClipRect(clipBehavior: Clip.hardEdge, child: imageContent)
        : ClipRRect(
            clipBehavior: Clip.hardEdge,
            borderRadius: radius,
            child: imageContent,
          );

    final borderedContent =
        (borderWidth > 0 &&
            borderColor != null &&
            (!isRecipientPhotoSlot ||
                hasRecipientPhoto ||
                showRecipientPhotoPlaceholder))
        ? CustomPaint(
            foregroundPainter: _PhotoShapeBorderPainter(
              shape: shape,
              borderRadius: radius,
              polygonPoints: polygonPoints,
              borderColor: borderColor,
              borderWidth: borderWidth,
            ),
            child: clippedContent,
          )
        : clippedContent;

    final sized = SizedBox(
      width: width,
      height: height,
      child: borderedContent,
    );
    return _wrapPhotoGesture(sized, width, height);
  }

  Widget _buildRegionLogo(double width, double height, String? defaultImage) {
    if (!_isValidImageUrl(defaultImage)) return const SizedBox.shrink();
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      child: _buildResolvedImage(
        defaultImage,
        fit: BoxFit.contain,
        fallback: const SizedBox.shrink(),
      ),
    );
  }

  Widget _buildRegionPartySymbol(
    double width,
    double height,
    String? defaultImage,
  ) {
    if (!_isValidImageUrl(defaultImage)) return const SizedBox.shrink();
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      child: _buildResolvedImage(
        defaultImage,
        fit: BoxFit.contain,
        fallback: const SizedBox.shrink(),
      ),
    );
  }

  Widget _buildRegionGenericImage(
    double width,
    double height,
    String? defaultImage,
  ) {
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      child: _buildResolvedImage(
        defaultImage,
        fit: BoxFit.contain,
        fallback: const SizedBox.shrink(),
      ),
    );
  }

  static double? _parseDouble(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.isFinite ? v.toDouble() : null;
    final parsed = double.tryParse(v.toString().trim());
    return (parsed != null && parsed.isFinite) ? parsed : null;
  }

  static String? _resolveFontFamily(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    const mapping = <String, String>{
      'akhand': 'Akhand',
      'baloobhai2-regular': 'BalooBhai2-Regular',
      'baloobhai2': 'BalooBhai2-Regular',
      'hindvadodara-regular': 'HindVadodara-Regular',
      'hindvadodara': 'HindVadodara-Regular',
      'muktavaani-regular': 'MuktaVaani-Regular',
      'muktavaani': 'MuktaVaani-Regular',
      'notosansgujarati-regular': 'NotoSansGujarati-Regular',
      'notosansgujarati': 'NotoSansGujarati-Regular',
      'notoserifgujarati-regular': 'NotoSerifGujarati-Regular',
      'notoserifgujarati': 'NotoSerifGujarati-Regular',
      'rasa-regular': 'Rasa-Regular',
      'rasa': 'Rasa-Regular',
      'poppins': 'Poppins',
      'poppins-regular': 'Poppins',
      'roboto': 'Roboto',
      'roboto-regular': 'Roboto',
      'montserrat': 'Montserrat',
      'oswald': 'Oswald',
      'playfair display': 'Playfair Display',
      'arial': 'Arial',
    };
    return mapping[trimmed.toLowerCase()] ?? trimmed;
  }

  static FontWeight _parseFontWeight(
    dynamic w, {
    FontWeight fallback = FontWeight.w800,
  }) {
    if (w == null) return fallback;
    if (w is num) {
      final idx = ((w.toInt() ~/ 100) - 1).clamp(0, 8);
      return FontWeight.values[idx];
    }
    final s = w.toString().trim().toLowerCase();
    final parsed = int.tryParse(s);
    if (parsed != null) {
      final idx = ((parsed ~/ 100) - 1).clamp(0, 8);
      return FontWeight.values[idx];
    }
    if (s == 'bold') return FontWeight.w700;
    if (s == 'normal' || s == 'regular') return FontWeight.w400;
    return FontWeight.w800;
  }

  static Color? _parseColor(dynamic c) {
    if (c == null) return null;
    final s = c.toString().trim();
    if (s.startsWith('#')) {
      final hex = s.replaceFirst('#', '');
      if (hex.length == 6) return Color(int.parse('FF$hex', radix: 16));
      if (hex.length == 8) return Color(int.parse(hex, radix: 16));
    }
    return null;
  }

  Widget _buildWithLiveTransform(
    Widget child,
    Widget Function(PosterPhotoTransform transform, Widget staticChild) builder,
  ) {
    final listenable = photoTransformListenable;
    if (listenable == null) {
      return builder(photoTransform, child);
    }
    return ValueListenableBuilder<PosterPhotoTransform>(
      valueListenable: listenable,
      child: child,
      builder: (_, transform, staticChild) => builder(transform, staticChild!),
    );
  }

  /// Flips the user photo horizontally around its center when mirrored.
  Widget _wrapMirrorTransform(Widget child) {
    if (_isLockedPersonalFrame) return child;
    return _buildWithLiveTransform(child, (transform, staticChild) {
      if (!transform.isMirrored) return staticChild;
      return Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(-1.0, 1.0, 1.0),
        child: staticChild,
      );
    });
  }

  /// Applies position, rotation, and scale outside the shape mask so the photo
  /// can move and resize freely anywhere across the poster canvas.
  Widget _wrapFreeTransform(Widget child) {
    if (_isLockedPersonalFrame) return child;
    final cachedLayer = RepaintBoundary(child: child);
    return _buildWithLiveTransform(cachedLayer, (transform, staticChild) {
      if (transform.isIdentity) return staticChild;
      return Transform.translate(
        offset: transform.offset,
        child: Transform.rotate(
          angle: transform.rotation,
          alignment: Alignment.center,
          child: Transform.scale(
            scale: transform.scale,
            alignment: Alignment.center,
            child: staticChild,
          ),
        ),
      );
    });
  }

  Widget _wrapPhotoGesture(Widget child, double width, double height) {
    if (_isLockedPersonalFrame ||
        (onPhotoTransformChanged == null && photoTransformListenable == null)) {
      return child;
    }
    return _PosterPhotoGestureSurface(
      width: width,
      height: height,
      transform: photoTransform,
      transformListenable: photoTransformListenable,
      onChanged: onPhotoTransformChanged ?? (_) {},
      onChangeEnd: onPhotoTransformEnd,
      child: child,
    );
  }

  Widget _buildCircularPhoto(double size, {String? imageUrl}) {
    final resolvedUrl = imageUrl ?? _effectivePhotoUrl;
    final clipped = Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: Colors.transparent,
        shape: BoxShape.circle,
      ),
      child: ClipOval(
        clipBehavior: Clip.hardEdge,
        child: _wrapFreeTransform(
          SizedBox(
            width: size,
            height: size,
            child: _wrapMirrorTransform(
              _buildResolvedImage(
                resolvedUrl,
                fit: BoxFit.cover,
                fallback: _fallbackAvatar(),
              ),
            ),
          ),
        ),
      ),
    );
    return _wrapPhotoGesture(clipped, size, size);
  }

  Widget _fallbackAvatar() {
    return Center(
      child: Icon(
        Icons.person_rounded,
        color: Colors.white70,
        size: (w * 0.055).clamp(16.0, 30.0),
      ),
    );
  }
}

class _PosterPhotoGestureSurface extends StatefulWidget {
  const _PosterPhotoGestureSurface({
    required this.width,
    required this.height,
    required this.transform,
    this.transformListenable,
    required this.onChanged,
    this.onChangeEnd,
    required this.child,
  });

  final double width;
  final double height;
  final PosterPhotoTransform transform;
  final ValueListenable<PosterPhotoTransform>? transformListenable;
  final ValueChanged<PosterPhotoTransform> onChanged;
  final ValueChanged<PosterPhotoTransform>? onChangeEnd;
  final Widget child;

  @override
  State<_PosterPhotoGestureSurface> createState() =>
      _PosterPhotoGestureSurfaceState();
}

class _PosterPhotoGestureSurfaceState
    extends State<_PosterPhotoGestureSurface> {
  Offset? _startFocal;
  Offset _startOffset = Offset.zero;
  double _startScale = 1.0;
  double _baseScale = 1.0;
  double _startRotation = 0.0;
  double _baseRotation = 0.0;
  int _lastPointerCount = 0;
  PosterPhotoTransform? _latestTransform;

  PosterPhotoTransform get _currentTransform =>
      widget.transformListenable?.value ?? widget.transform;

  void _onScaleStart(ScaleStartDetails details) {
    final current = _currentTransform;
    _latestTransform = current;
    _startFocal = details.focalPoint;
    _startOffset = current.offset;
    _startScale = current.scale;
    _baseScale = 1.0;
    _startRotation = current.rotation;
    _baseRotation = 0.0;
    _lastPointerCount = details.pointerCount;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (_startFocal == null) return;
    final current = _currentTransform;
    if (details.pointerCount != _lastPointerCount) {
      // Re-anchor smoothly when fingers are added/lifted mid-gesture.
      _startFocal = details.focalPoint;
      _startOffset = current.offset;
      _startScale = current.scale;
      _baseScale = details.scale == 0.0 ? 1.0 : details.scale;
      _startRotation = current.rotation;
      _baseRotation = details.rotation;
      _lastPointerCount = details.pointerCount;
      return;
    }

    final rawOffset = _startOffset + (details.focalPoint - _startFocal!);
    final clampedOffset = Offset(
      rawOffset.dx.clamp(-widget.width * 3, widget.width * 3).toDouble(),
      rawOffset.dy.clamp(-widget.height * 3, widget.height * 3).toDouble(),
    );

    final baseScale = _baseScale == 0.0 ? 1.0 : _baseScale;
    final nextScale = details.pointerCount >= 2
        ? (_startScale * (details.scale / baseScale))
              .clamp(
                PosterPhotoTransform.minScale,
                PosterPhotoTransform.maxScale,
              )
              .toDouble()
        : current.scale;

    final nextRotation = details.pointerCount >= 2
        ? _startRotation + (details.rotation - _baseRotation)
        : current.rotation;

    final nextTransform = current.copyWith(
      offset: clampedOffset,
      scale: nextScale,
      rotation: nextRotation,
    );
    _latestTransform = nextTransform;
    widget.onChanged(nextTransform);
  }

  void _onScaleEnd(ScaleEndDetails _) {
    final committed = _latestTransform;
    _startFocal = null;
    _lastPointerCount = 0;
    _latestTransform = null;
    if (committed != null) {
      widget.onChangeEnd?.call(committed);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: <Type, GestureRecognizerFactory>{
        ScaleGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<ScaleGestureRecognizer>(
              ScaleGestureRecognizer.new,
              (ScaleGestureRecognizer instance) {
                instance.gestureSettings = const DeviceGestureSettings(
                  touchSlop: 1.0,
                );
                instance.onStart = _onScaleStart;
                instance.onUpdate = _onScaleUpdate;
                instance.onEnd = _onScaleEnd;
              },
            ),
        DoubleTapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<DoubleTapGestureRecognizer>(
              DoubleTapGestureRecognizer.new,
              (DoubleTapGestureRecognizer instance) {
                instance.onDoubleTap = () {
                  const reset = PosterPhotoTransform();
                  widget.onChanged(reset);
                  widget.onChangeEnd?.call(reset);
                };
              },
            ),
      },
      child: widget.child,
    );
  }
}

class _PhotoShapeBorderPainter extends CustomPainter {
  const _PhotoShapeBorderPainter({
    required this.shape,
    required this.borderRadius,
    required this.polygonPoints,
    required this.borderColor,
    required this.borderWidth,
  });

  final String shape;
  final BorderRadius borderRadius;
  final List<Offset>? polygonPoints;
  final Color borderColor;
  final double borderWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (borderWidth <= 0) return;
    final paint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = borderWidth
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final inset = borderWidth / 2.0;
    if (polygonPoints != null && polygonPoints!.length >= 3) {
      final path = Path()
        ..moveTo(
          (polygonPoints!.first.dx / 100.0) * size.width,
          (polygonPoints!.first.dy / 100.0) * size.height,
        );
      for (var i = 1; i < polygonPoints!.length; i++) {
        path.lineTo(
          (polygonPoints![i].dx / 100.0) * size.width,
          (polygonPoints![i].dy / 100.0) * size.height,
        );
      }
      path.close();
      canvas.drawPath(path, paint);
    } else if (shape == 'circle') {
      canvas.drawOval(
        Rect.fromLTWH(
          inset,
          inset,
          (size.width - borderWidth).clamp(0.0, size.width),
          (size.height - borderWidth).clamp(0.0, size.height),
        ),
        paint,
      );
    } else if (shape == 'square') {
      canvas.drawRect(
        Rect.fromLTWH(
          inset,
          inset,
          (size.width - borderWidth).clamp(0.0, size.width),
          (size.height - borderWidth).clamp(0.0, size.height),
        ),
        paint,
      );
    } else {
      canvas.drawRRect(
        borderRadius.toRRect(
          Rect.fromLTWH(
            inset,
            inset,
            (size.width - borderWidth).clamp(0.0, size.width),
            (size.height - borderWidth).clamp(0.0, size.height),
          ),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PhotoShapeBorderPainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.borderWidth != borderWidth ||
      oldDelegate.polygonPoints != polygonPoints;
}

class _PolygonPercentClipper extends CustomClipper<Path> {
  const _PolygonPercentClipper(this.points);

  /// Points in normalized `0..100` percentage coordinates relative to the region box.
  final List<Offset> points;

  @override
  Path getClip(Size size) {
    final path = Path();
    if (points.length < 3) {
      path.addRect(Rect.fromLTWH(0, 0, size.width, size.height));
      return path;
    }
    path.moveTo(
      (points.first.dx / 100.0) * size.width,
      (points.first.dy / 100.0) * size.height,
    );
    for (var i = 1; i < points.length; i++) {
      path.lineTo(
        (points[i].dx / 100.0) * size.width,
        (points[i].dy / 100.0) * size.height,
      );
    }
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant _PolygonPercentClipper oldClipper) {
    if (oldClipper.points.length != points.length) return true;
    for (var i = 0; i < points.length; i++) {
      if (oldClipper.points[i] != points[i]) return true;
    }
    return false;
  }
}
