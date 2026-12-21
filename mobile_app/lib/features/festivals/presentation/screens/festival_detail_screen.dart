import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:panchayat_post/core/constants/app_assets.dart';
import 'package:panchayat_post/core/widgets/panchayat_bottom_nav.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import 'package:panchayat_post/core/constants/app_colors.dart';
import 'package:panchayat_post/core/localization/app_localizations.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/background_remover_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/data/services/my_designs_archive_service.dart';
import 'package:panchayat_post/features/editor/data/services/poster_export_service.dart';
import 'package:panchayat_post/features/festivals/data/services/festival_service.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';
import 'package:panchayat_post/features/festivals/presentation/screens/festival_video_editor_screen.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';
import 'package:panchayat_post/features/subscription/data/subscription_service.dart';
import 'package:panchayat_post/features/subscription/presentation/widgets/subscription_badges.dart';

/// Screen 11: Festival Details & Poster Collection
///
/// Implements pixel-accurate layout corresponding to the approved
/// Screen 11 design reference image. Displays dynamic festival metadata,
/// hero celebration banner, about section, poster templates 2-column grid,
/// popular design styles selector, create-your-own section, and navigation.
class FestivalDetailScreen extends StatefulWidget {
  const FestivalDetailScreen({
    super.key,
    this.festival,
    this.festivalService,
    this.authService,
    this.posterExportService,
    this.imageEditorClient,
    this.authTokenProvider,
  });

  final FestivalItem? festival;
  final FestivalService? festivalService;
  final AuthService? authService;
  final PosterExportService? posterExportService;
  final http.Client? imageEditorClient;
  final Future<String?> Function()? authTokenProvider;

  @override
  State<FestivalDetailScreen> createState() => _FestivalDetailScreenState();
}

class _FestivalDetailScreenState extends State<FestivalDetailScreen> {
  late final FestivalService _festivalService;
  late final AuthService _authService;
  late final PosterExportService _posterExportService;
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _posterGridKey = GlobalKey();

  UserProfile? _currentUser;
  late FestivalItem _currentFestival;
  String? _selectedStyleFilter;
  final Map<String, String> _greetingPhotosByTemplate = {};
  final Map<String, String> _greetingOriginalPhotosByTemplate = {};
  final Map<String, String> _greetingCutoutPhotosByTemplate = {};
  final Map<String, Map<String, dynamic>> _greetingTemplateDetails = {};
  final ValueNotifier<int> _dataRevision = ValueNotifier<int>(0);
  static final Map<String, Map<String, dynamic>> _fullCategoryMemoryCache = {};
  static const String _fullCategoryPrefsPrefix = 'posthub_detail_cat_cache_';

  bool _didLoadFrames = false;
  bool _didLoadFullCategoryTemplates = false;
  bool _didLoadHeroFestival = false;
  bool _isLoadingTemplates = false;
  bool _autoOpenFirstTemplate = false;
  bool _didAutoOpen = false;
  String? _subCategoryId;
  String? _customcategoryId;
  String? _categoryId;
  String? _initialImageEditorLookupKey;

  String _templateLookupKey(FestivalPosterTemplate? template) {
    if (template == null) return '';
    final imageId = template.imageId?.trim() ?? '';
    if (imageId.isNotEmpty) return 'id:$imageId';
    return 'path:${_normalizeGreetingPath(template.imageAsset)}';
  }

  Future<void> _pickGreetingRecipientPhoto(
    String greetingPhotoKey,
    void Function(void Function()) setSheetState,
  ) async {
    await showAdaptiveModalSheet<void>(
      context: context,
      isScrollControlled: true,
      desktopMaxWidth: 460.0,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!isDesktopViewport(ctx))
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              const Text(
                "Add Person's Photo",
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16.0,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 16.0),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.camera_alt_rounded,
                    color: Color(0xFF2563EB),
                  ),
                ),
                title: const Text(
                  'કેમેરાથી ફોટો પાડો (Camera)',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _executePhotoPick(
                    ImageSource.camera,
                    greetingPhotoKey,
                    setSheetState,
                  );
                },
              ),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.photo_library_rounded,
                    color: Color(0xFF16A34A),
                  ),
                ),
                title: const Text(
                  'ગેલેરીમાંથી પસંદ કરો (Gallery)',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _executePhotoPick(
                    ImageSource.gallery,
                    greetingPhotoKey,
                    setSheetState,
                  );
                },
              ),
              if (_greetingPhotosByTemplate.containsKey(greetingPhotoKey)) ...[
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.delete_outline_rounded,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                  title: const Text(
                    'ફોટો દૂર કરો (Remove Photo)',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    setState(() {
                      _greetingPhotosByTemplate.remove(greetingPhotoKey);
                      _greetingOriginalPhotosByTemplate.remove(
                        greetingPhotoKey,
                      );
                      _greetingCutoutPhotosByTemplate.remove(greetingPhotoKey);
                    });
                    setSheetState(() {});
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _executePhotoPick(
    ImageSource source,
    String greetingPhotoKey,
    void Function(void Function()) setSheetState,
  ) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (picked == null) return;

      final bytes = await picked.readAsBytes();
      final mimeType = switch (picked.name.toLowerCase().split('.').last) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => 'image/jpeg',
      };
      final originalDataUrl = 'data:$mimeType;base64,${base64Encode(bytes)}';
      _greetingCutoutPhotosByTemplate.remove(greetingPhotoKey);
      if (!mounted) return;
      final removeBackground = await showAdaptiveModalSheet<bool>(
        context: context,
        isScrollControlled: true,
        desktopMaxWidth: 440.0,
        backgroundColor: Colors.white,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.auto_fix_high_rounded),
                  title: const Text('Remove Background'),
                  onTap: () => Navigator.of(ctx).pop(true),
                ),
                ListTile(
                  leading: const Icon(Icons.image_outlined),
                  title: const Text('Without Background Remove (Original)'),
                  onTap: () => Navigator.of(ctx).pop(false),
                ),
              ],
            ),
          ),
        ),
      );
      if (removeBackground == null || !mounted) return;

      var selectedUrl = originalDataUrl;
      if (removeBackground) {
        final photoUrls = await _removeGreetingBackground(picked, bytes);
        selectedUrl = photoUrls['cutoutUrl']!;
        _greetingOriginalPhotosByTemplate[greetingPhotoKey] =
            photoUrls['originalUrl'] ?? originalDataUrl;
        _greetingCutoutPhotosByTemplate[greetingPhotoKey] = selectedUrl;
      } else {
        _greetingOriginalPhotosByTemplate[greetingPhotoKey] = originalDataUrl;
      }
      setState(() {
        _greetingPhotosByTemplate[greetingPhotoKey] = selectedUrl;
      });
      setSheetState(() {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('⚠️ ફોટો પ્રક્રિયા કરવામાં ભૂલ: $e'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    }
  }

  Future<Map<String, String>> _removeGreetingBackground(
    XFile picked,
    Uint8List bytes,
  ) async {
    try {
      return await _uploadGreetingPhotoCutout(picked, bytes);
    } catch (apiError) {
      final localResult = await BackgroundRemoverService.instance
          .removeBackgroundOrFallback(originalBytes: bytes);
      if (localResult.removedBackground) {
        return {
          'cutoutUrl':
              'data:image/png;base64,${base64Encode(localResult.bytes)}',
        };
      }
      throw StateError(
        'Background removal failed on the server and on this device: $apiError',
      );
    }
  }

  Future<Map<String, String>> _uploadGreetingPhotoCutout(
    XFile picked,
    Uint8List bytes,
  ) async {
    final token =
        (await widget.authTokenProvider?.call() ??
                await SessionService().getAuthToken())
            ?.replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '')
            .trim();
    final request =
        http.MultipartRequest(
            'POST',
            Uri.parse(
              '${AppConfigService.instance.serverBaseUrl}/api/user/photo-cutout',
            ),
          )
          ..files.add(
            http.MultipartFile.fromBytes('photo', bytes, filename: picked.name),
          );
    if (token != null && token.isNotEmpty && !token.startsWith('session_')) {
      request.headers['Authorization'] = 'Bearer $token';
    }

    final streamedResponse =
        await (widget.imageEditorClient == null
                ? request.send()
                : widget.imageEditorClient!.send(request))
            .timeout(const Duration(seconds: 45));
    final response = await http.Response.fromStream(streamedResponse);
    final decoded = jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        decoded is Map
            ? (decoded['message']?.toString() ??
                  'Background removal failed (${response.statusCode}).')
            : 'Background removal failed (${response.statusCode}).',
      );
    }
    if (decoded is! Map) {
      throw const FormatException('Invalid background removal response.');
    }
    final data = decoded['data'] is Map
        ? Map<String, dynamic>.from(decoded['data'] as Map)
        : Map<String, dynamic>.from(decoded);
    final cutoutUrl = (data['cutoutUrl'] ?? '').toString().trim();
    if (cutoutUrl.isEmpty) {
      throw const FormatException(
        'Background removal response did not include cutoutUrl.',
      );
    }
    final originalUrl = (data['originalUrl'] ?? '').toString().trim();
    return {
      'cutoutUrl': AppConfigService.instance.resolveMediaUrl(cutoutUrl),
      if (originalUrl.isNotEmpty)
        'originalUrl': AppConfigService.instance.resolveMediaUrl(originalUrl),
    };
  }

  @override
  void initState() {
    super.initState();
    _festivalService = widget.festivalService ?? FestivalService();
    _authService = widget.authService ?? AuthService();
    _posterExportService = widget.posterExportService ?? PosterExportService();
    _currentFestival =
        widget.festival ?? _festivalService.getFeaturedFestival();
    _loadUserProfile();
  }

  bool _applyCategoryTemplatesJson(
    Map<String, dynamic> decoded,
    String subCatId,
    String greetingId,
  ) {
    final rawData = decoded['data'];
    final rawEntries = <({dynamic entry, bool forceVideo})>[];
    if (rawData is List) {
      for (final e in rawData) {
        rawEntries.add((entry: e, forceVideo: false));
      }
    } else if (rawData is Map) {
      if (rawData['images'] is List) {
        for (final e in rawData['images'] as List) {
          rawEntries.add((entry: e, forceVideo: false));
        }
      }
      if (rawData['videos'] is List) {
        for (final e in rawData['videos'] as List) {
          rawEntries.add((entry: e, forceVideo: true));
        }
      }
      if (rawData['subcategoryVideos'] is List) {
        for (final e in rawData['subcategoryVideos'] as List) {
          rawEntries.add((entry: e, forceVideo: true));
        }
      }
    }
    if (rawEntries.isEmpty && decoded['images'] is List) {
      for (final e in decoded['images'] as List) {
        rawEntries.add((entry: e, forceVideo: false));
      }
    }
    if (decoded['videos'] is List) {
      for (final e in decoded['videos'] as List) {
        rawEntries.add((entry: e, forceVideo: true));
      }
    }
    if (rawEntries.isEmpty) return false;

    final merged = List<FestivalPosterTemplate>.from(
      _currentFestival.posterTemplates,
    );
    final seenIds = merged
        .map((t) => t.imageId?.trim() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet();
    final seenPaths = merged
        .map((t) => _normalizeGreetingPath(t.imageAsset))
        .where((p) => p.isNotEmpty)
        .toSet();

    for (var i = 0; i < rawEntries.length; i++) {
      final itemEntry = rawEntries[i];
      final raw = itemEntry.entry;
      final Map<String, dynamic> map;
      if (raw is Map) {
        map = Map<String, dynamic>.from(raw);
      } else if (raw is String && raw.trim().isNotEmpty) {
        map = {'path': raw.trim()};
      } else {
        continue;
      }
      final imgId =
          (map['_id'] ?? map['imageId'] ?? map['id'] ?? '').toString().trim();
      final rawPath =
          (map['path'] ?? map['videoUrl'] ?? map['url'] ?? map['image'] ?? '')
              .toString()
              .trim();
      final resolvedUrl = AppConfigService.instance.resolveMediaUrl(rawPath);
      if (resolvedUrl.isEmpty) continue;

      final normPath = _normalizeGreetingPath(resolvedUrl);
      if ((imgId.isNotEmpty && seenIds.contains(imgId)) ||
          (normPath.isNotEmpty && seenPaths.contains(normPath))) {
        continue;
      }
      if (imgId.isNotEmpty) seenIds.add(imgId);
      if (normPath.isNotEmpty) seenPaths.add(normPath);

      final rawMt =
          (map['mediaType'] ?? map['type'] ?? '').toString().trim().toLowerCase();
      final isVideoItem =
          itemEntry.forceVideo ||
          rawMt == 'video' ||
          isVideoMediaUrl(resolvedUrl);

      final prefix = subCatId.isNotEmpty ? 'subcat_$subCatId' : 'greeting_$greetingId';
      merged.add(
        FestivalPosterTemplate(
          id: imgId.isNotEmpty ? '${prefix}_$imgId' : '${prefix}_full_$i',
          title: _currentFestival.name,
          imageAsset: resolvedUrl,
          regions: _decodeDynamicRegionList(map['regions']).isNotEmpty
              ? _decodeDynamicRegionList(map['regions'])
              : null,
          photoRegion: _decodeDynamicRegionMap(map['photoRegion']),
          greetingId: greetingId.isNotEmpty ? greetingId : null,
          imageId: imgId.isNotEmpty ? imgId : null,
          recommendedFrameId: map['recommendedFrameId']?.toString(),
          imageWidth: _readImageDimension(map, 'imageWidth', 'width'),
          imageHeight: _readImageDimension(map, 'imageHeight', 'height'),
          mediaType: isVideoItem ? 'video' : 'image',
          isEditable: !isVideoItem,
          allowBottomFrameOnly: isVideoItem,
          framePosition: isVideoItem ? 'bottom' : 'overlay',
        ),
      );
    }

    final current = _currentFestival.posterTemplates;
    final hasChanged =
        merged.length != current.length ||
        List.generate(merged.length, (i) => i).any(
          (i) => merged[i].imageAsset != current[i].imageAsset,
        );
    if (!mounted || !hasChanged) {
      return false;
    }

    setState(() {
      _currentFestival = FestivalItem(
        id: _currentFestival.id,
        name: _currentFestival.name,
        nameGu: _currentFestival.nameGu,
        nameHi: _currentFestival.nameHi,
        dateDisplay: _currentFestival.dateDisplay,
        category: _currentFestival.category,
        categoryName: _currentFestival.categoryName,
        imageAsset: _currentFestival.imageAsset,
        isUpcoming: _currentFestival.isUpcoming,
        isFeatured: _currentFestival.isFeatured,
        description: _currentFestival.description,
        keywords: _currentFestival.keywords,
        templateCount: merged.length,
        celebrationType: _currentFestival.celebrationType,
        aboutText: _currentFestival.aboutText,
        heroBannerAsset: _currentFestival.heroBannerAsset,
        recommendedFrameId: _currentFestival.recommendedFrameId,
        posterTemplates: merged,
        isAnnouncement: _currentFestival.isAnnouncement,
        isEditable: _currentFestival.isEditable,
        showInHero: _currentFestival.showInHero,
        greetingId: _currentFestival.greetingId,
        isLocked: _currentFestival.isLocked,
      );
    });
    return true;
  }

  Future<void> _loadFullCategoryTemplates() async {
    final subCatId = _subCategoryId?.trim() ?? '';
    final greetingId = _currentFestival.greetingId?.trim() ?? '';
    if (subCatId.isEmpty && greetingId.isEmpty) return;

    final cacheKey = subCatId.isNotEmpty
        ? 'subcat_$subCatId'
        : 'greeting_$greetingId';
    final useCache = widget.imageEditorClient == null;
    var hasMemCache = false;

    if (useCache) {
      final memCached = _fullCategoryMemoryCache[cacheKey];
      if (memCached != null) {
        hasMemCache = true;
        _applyCategoryTemplatesJson(memCached, subCatId, greetingId);
      } else {
        if (mounted) {
          setState(() => _isLoadingTemplates = true);
        }
        try {
          final prefs = await SharedPreferences.getInstance();
          final rawCached = prefs.getString('$_fullCategoryPrefsPrefix$cacheKey');
          if (rawCached != null && rawCached.isNotEmpty) {
            final cachedDecoded = jsonDecode(rawCached);
            if (cachedDecoded is Map<String, dynamic>) {
              _fullCategoryMemoryCache[cacheKey] = cachedDecoded;
              _applyCategoryTemplatesJson(cachedDecoded, subCatId, greetingId);
            }
          }
        } catch (_) {}
      }
    } else if (mounted) {
      setState(() => _isLoadingTemplates = true);
    }

    try {
      final base = AppConfigService.instance.serverBaseUrl.replaceAll(
        RegExp(r'/+$'),
        '',
      );
      final headers = <String, String>{
        'Accept': 'application/json',
      };
      final token = widget.authTokenProvider != null
          ? await widget.authTokenProvider!()
          : await SessionService().getAuthToken();
      if (token != null && token.trim().isNotEmpty) {
        headers['Authorization'] = token;
      }

      final client = widget.imageEditorClient ?? http.Client();
      try {
        final uri = subCatId.isNotEmpty
            ? Uri.parse('$base/api/category/subcategory')
                .replace(queryParameters: {'id': subCatId})
            : Uri.parse('$base/api/greetings')
                .replace(queryParameters: {'id': greetingId});

        final res = await client
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 10));
        if (res.statusCode != 200 || !mounted) return;

        final decoded = jsonDecode(res.body);
        if (decoded is! Map<String, dynamic>) return;

        if (useCache) {
          _fullCategoryMemoryCache[cacheKey] = decoded;
          unawaited(
            SharedPreferences.getInstance().then(
              (prefs) => prefs.setString('$_fullCategoryPrefsPrefix$cacheKey', res.body),
            ),
          );
        }

        _applyCategoryTemplatesJson(decoded, subCatId, greetingId);
      } finally {
        if (widget.imageEditorClient == null) {
          client.close();
        }
      }
    } catch (_) {
    } finally {
      if (!hasMemCache && mounted && _isLoadingTemplates) {
        setState(() => _isLoadingTemplates = false);
      }
    }
  }

  Future<void> _loadFestivalById(String festivalId) async {
    if (mounted) {
      setState(() => _isLoadingTemplates = true);
    }
    try {
      final festivals = await _festivalService.fetchAdminFestivals();
      final match = festivals.where((f) => f.id == festivalId).firstOrNull;
      if (match != null && mounted) {
        setState(() {
          _currentFestival = match;
        });
        _loadFrames();
      }
    } catch (_) {
    } finally {
      if (mounted && _isLoadingTemplates) {
        setState(() => _isLoadingTemplates = false);
      }
    }
  }

  Future<void> _loadFrames() async {
    final firstTemplate = _currentFestival.posterTemplates.isNotEmpty
        ? _currentFestival.posterTemplates.first
        : null;
    _initialImageEditorLookupKey = _templateLookupKey(firstTemplate);
    final greetingId = _currentFestival.greetingId ?? firstTemplate?.greetingId;
    final isGreeting =
        _currentFestival.category.toLowerCase() == 'greetings' ||
        _currentFestival.id.startsWith('greeting_') ||
        greetingId != null;
    if (isGreeting && (greetingId == null || greetingId.trim().isEmpty)) {
      debugPrint(
        'Greeting image-editor lookup skipped because greetingId is missing.',
      );
    }
    final imageEditorData = isGreeting
        ? (greetingId != null && greetingId.trim().isNotEmpty
              ? await PosterFrames.fetchImageEditorFrames(
                  greetingId: greetingId,
                  imageId: firstTemplate?.imageId,
                  imagePath: firstTemplate?.imageAsset,
                  httpClient: widget.imageEditorClient,
                  authTokenProvider: widget.authTokenProvider,
                )
              : null)
        : await PosterFrames.fetchImageEditorFrames(
            festivalId:
                _currentFestival.id.isNotEmpty &&
                    _currentFestival.id != 'empty_featured' &&
                    !_currentFestival.id.startsWith('custom_') &&
                    !_currentFestival.id.startsWith('subcat_')
                ? _currentFestival.id
                : null,
            categoryId: (_categoryId != null && _categoryId!.isNotEmpty)
                ? _categoryId
                : null,
            subCategoryId:
                (_subCategoryId != null && _subCategoryId!.isNotEmpty)
                ? _subCategoryId
                : null,
            customcategoryId:
                (_customcategoryId != null && _customcategoryId!.isNotEmpty)
                ? _customcategoryId
                : null,
            imageId: firstTemplate?.imageId,
            imagePath: firstTemplate?.imageAsset,
            httpClient: widget.imageEditorClient,
            authTokenProvider: widget.authTokenProvider,
          );

    if (imageEditorData != null) {
      _cacheGreetingTemplateDetails(
        imageEditorData,
        fallbackImageId: firstTemplate?.imageId,
        fallbackPath: firstTemplate?.imageAsset,
        fallbackGreetingId: greetingId,
      );
    } else {
      await PosterFrames.loadAdminFrames();
    }
    _dataRevision.value++;
    if (mounted) setState(() {});
  }

  void _cacheGreetingTemplateDetails(
    Map<String, dynamic> details, {
    String? fallbackImageId,
    String? fallbackPath,
    String? fallbackGreetingId,
  }) {
    final rawImageId =
        (details['_id'] ?? details['imageId'] ?? details['id'] ?? '')
            .toString()
            .trim();
    final imageId = rawImageId.isNotEmpty
        ? rawImageId
        : (fallbackImageId?.trim() ?? '');
    final rawPath =
        (details['path'] ?? details['image'] ?? details['url'] ?? '')
            .toString()
            .trim();
    final path = rawPath.isNotEmpty ? rawPath : (fallbackPath?.trim() ?? '');
    final rawGreetingId = (details['greetingId'] ?? fallbackGreetingId ?? '')
        .toString()
        .trim();
    if (imageId.isNotEmpty) {
      _greetingTemplateDetails['id:$imageId'] = details;
    }
    if (path.isNotEmpty) {
      _greetingTemplateDetails['path:${_normalizeGreetingPath(path)}'] =
          details;
    }
    if (imageId.isEmpty && path.isEmpty && rawGreetingId.isNotEmpty) {
      _greetingTemplateDetails['greeting:$rawGreetingId'] = details;
    }
  }

  String _normalizeGreetingPath(String path) {
    final uri = Uri.tryParse(path.trim());
    return (uri?.path ?? path.trim()).replaceFirst(RegExp(r'^/+'), '');
  }

  Map<String, dynamic>? _cachedGreetingTemplateDetails(
    FestivalPosterTemplate? template,
  ) {
    if (template == null) return null;
    final imageId = template.imageId?.trim() ?? '';
    if (imageId.isNotEmpty) {
      final byId = _greetingTemplateDetails['id:$imageId'];
      if (byId != null) return byId;
    }
    final normalizedPath = _normalizeGreetingPath(template.imageAsset);
    if (normalizedPath.isNotEmpty) {
      final byPath = _greetingTemplateDetails['path:$normalizedPath'];
      if (byPath != null) return byPath;
    }
    if (imageId.isEmpty && normalizedPath.isEmpty) {
      final gId =
          (template.greetingId ?? _currentFestival.greetingId)?.trim() ?? '';
      if (gId.isNotEmpty) {
        return _greetingTemplateDetails['greeting:$gId'];
      }
    }
    return null;
  }

  static List<dynamic> _decodeDynamicRegionList(dynamic raw) {
    if (raw is List) return List<dynamic>.from(raw);
    if (raw is String && raw.trim().startsWith('[')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) return List<dynamic>.from(decoded);
      } catch (_) {}
    }
    return const [];
  }

  static Map<String, dynamic>? _decodeDynamicRegionMap(dynamic raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }

  static bool _hasAnyTemplateRegionData(Map<String, dynamic>? details) {
    if (details == null) return false;
    if (_decodeDynamicRegionList(details['regions']).isNotEmpty) return true;
    if (_decodeDynamicRegionMap(details['photoRegion'])?.isNotEmpty == true) {
      return true;
    }
    for (final nestedKey in const ['template', 'greeting', 'image', 'data']) {
      final nested = details[nestedKey];
      if (nested is Map &&
          _hasAnyTemplateRegionData(Map<String, dynamic>.from(nested))) {
        return true;
      }
    }
    return false;
  }

  static double? _readImageDimension(
    Map<String, dynamic>? details,
    String dimensionKey,
    String fallbackKey,
  ) {
    if (details == null) return null;
    final value = details[dimensionKey] ?? details[fallbackKey];
    if (value is num && value.isFinite && value > 0) return value.toDouble();
    final parsed = double.tryParse(value?.toString().trim() ?? '');
    if (parsed != null && parsed.isFinite && parsed > 0) return parsed;
    for (final nestedKey in const ['template', 'greeting', 'image', 'data']) {
      final nested = details[nestedKey];
      if (nested is Map) {
        final nestedValue = _readImageDimension(
          Map<String, dynamic>.from(nested),
          dimensionKey,
          fallbackKey,
        );
        if (nestedValue != null) return nestedValue;
      }
    }
    return null;
  }

  List<dynamic> _mergeGreetingRegions(
    FestivalPosterTemplate? template,
    Map<String, dynamic>? details,
  ) {
    final result = <dynamic>[];
    final seenIds = <String>{};
    final seenSignatures = <String>{};

    void addRegion(
      Map<String, dynamic> region, {
      bool forceGreetingPhoto = false,
    }) {
      final normalized = Map<String, dynamic>.from(region);
      final isPhoto = forceGreetingPhoto || _isGreetingPhotoRegion(normalized);
      if (isPhoto) {
        normalized['isGreetingPhotoRegion'] = true;
      }

      final id = (normalized['id'] ?? normalized['_id'] ?? '').toString().trim();
      if (id.isNotEmpty && !seenIds.add(id)) {
        return;
      }

      final rx = (normalized['x'] as num?)?.toDouble() ?? 0.0;
      final ry = (normalized['y'] as num?)?.toDouble() ?? 0.0;
      final rw = (normalized['width'] as num?)?.toDouble() ?? 0.0;
      final rh = (normalized['height'] as num?)?.toDouble() ?? 0.0;
      final varName = _regionVariableName(normalized);
      final title = (normalized['title'] ?? normalized['label'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      final defaultText = (normalized['defaultText'] ??
              _regionData(normalized)['text'] ??
              _regionData(normalized)['value'] ??
              '')
          .toString()
          .trim();

      final signature = isPhoto
          ? 'photo|${rx.toStringAsFixed(1)}|${ry.toStringAsFixed(1)}|${rw.toStringAsFixed(1)}|${rh.toStringAsFixed(1)}'
          : 'text|${rx.toStringAsFixed(1)}|${ry.toStringAsFixed(1)}|${rw.toStringAsFixed(1)}|${rh.toStringAsFixed(1)}|$varName|$title|$defaultText';

      if (seenSignatures.add(signature)) {
        result.add(normalized);
      }
    }

    void collectFromRegionsList(dynamic rawList) {
      for (final raw in _decodeDynamicRegionList(rawList)) {
        if (raw is Map) {
          addRegion(Map<String, dynamic>.from(raw));
        }
      }
    }

    if (details != null) {
      collectFromRegionsList(details['regions']);
      for (final nestedKey in const ['template', 'greeting', 'image', 'data']) {
        final nested = details[nestedKey];
        if (nested is Map) {
          collectFromRegionsList(nested['regions']);
        }
      }
    }
    collectFromRegionsList(template?.regions);

    final rawPhotos = <dynamic>[
      template?.photoRegion,
      if (details != null) details['photoRegion'],
      if (details?['template'] is Map)
        (details!['template'] as Map)['photoRegion'],
      if (details?['greeting'] is Map)
        (details!['greeting'] as Map)['photoRegion'],
      if (details?['image'] is Map) (details!['image'] as Map)['photoRegion'],
      if (details?['data'] is Map) (details!['data'] as Map)['photoRegion'],
    ];
    for (final rawPhoto in rawPhotos) {
      final photoMap = _decodeDynamicRegionMap(rawPhoto);
      if (photoMap != null && photoMap.isNotEmpty) {
        addRegion(photoMap, forceGreetingPhoto: true);
      }
    }
    return result;
  }

  static Map<String, dynamic> _regionData(Map<String, dynamic> region) =>
      region['data'] is Map
      ? Map<String, dynamic>.from(region['data'] as Map)
      : const <String, dynamic>{};

  static String _regionVariableName(Map<String, dynamic> region) {
    final data = _regionData(region);
    return (region['variableName'] ?? data['dataType'] ?? data['type'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
  }

  static bool _isGreetingPhotoRegion(Map<String, dynamic> region) {
    final type = (region['type'] ?? '').toString().trim().toLowerCase();
    final variableName = _regionVariableName(region);
    final label = (region['title'] ?? region['label'] ?? '')
        .toString()
        .toLowerCase();
    final isBrandGraphic =
        variableName.contains('logo') ||
        variableName.contains('symbol') ||
        variableName.contains('emblem') ||
        label.contains('logo') ||
        label.contains('symbol') ||
        label.contains('emblem');
    if (isBrandGraphic) return false;
    return region['isGreetingPhotoRegion'] == true ||
        type == 'image' ||
        type == 'photo' ||
        variableName.contains('photo') ||
        variableName == 'image' ||
        variableName.contains('userimage') ||
        variableName.contains('user_image') ||
        variableName.contains('profile') ||
        variableName.contains('avatar') ||
        variableName.contains('picture') ||
        variableName.contains('portrait') ||
        label.contains('photo') ||
        label.contains('image');
  }

  Future<void> _openPosterCustomization(
    BuildContext context,
    FestivalPosterTemplate template,
  ) async {
    if (template.isVideo ||
        (_currentFestival.isVideo && !template.isEditable)) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => FestivalVideoEditorScreen(
            title: template.title.isNotEmpty
                ? template.title
                : _currentFestival.name,
            videoUrl: template.imageAsset,
            festivalId: _currentFestival.id,
            imageId: template.imageId,
            user: _currentUser,
            recommendedFrameId:
                template.recommendedFrameId ??
                _currentFestival.recommendedFrameId,
            exportService: _posterExportService,
          ),
        ),
      );
      return;
    }

    final greetingId = template.greetingId ?? _currentFestival.greetingId;
    final isGreeting =
        _currentFestival.category.toLowerCase() == 'greetings' ||
        _currentFestival.id.startsWith('greeting_') ||
        greetingId != null;
    final existing = _cachedGreetingTemplateDetails(template);
    final templateHasStyledRegions =
        (template.regions?.isNotEmpty == true) &&
        template.regions!.every(
          (r) =>
              r is! Map ||
              _isGreetingPhotoRegion(Map<String, dynamic>.from(r)) ||
              (r['properties'] is Map && (r['properties'] as Map).isNotEmpty),
        );
    final initialMergedRegions = _mergeGreetingRegions(template, existing);
    final hasMergedPhotoRegion = initialMergedRegions.any(
      (r) => r is Map && r['isGreetingPhotoRegion'] == true,
    );
    final templateHasRegions =
        (templateHasStyledRegions || template.photoRegion != null) &&
        (!isGreeting || hasMergedPhotoRegion);
    if (!templateHasRegions &&
        (!_hasAnyTemplateRegionData(existing) ||
            (isGreeting && !hasMergedPhotoRegion))) {
      Future<void> cacheDetails(Future<Map<String, dynamic>?> request) async {
        final details = await request;
        if (details == null || !mounted) return;
        _cacheGreetingTemplateDetails(
          details,
          fallbackImageId: template.imageId,
          fallbackPath: template.imageAsset,
          fallbackGreetingId: greetingId,
        );
        _dataRevision.value++;
      }

      if (isGreeting && greetingId != null && greetingId.trim().isNotEmpty) {
        unawaited(
          cacheDetails(
            PosterFrames.fetchImageEditorFrames(
              greetingId: greetingId,
              imageId: template.imageId,
              imagePath: template.imageAsset,
              httpClient: widget.imageEditorClient,
              authTokenProvider: widget.authTokenProvider,
            ),
          ),
        );
      } else if (_templateLookupKey(template) != _initialImageEditorLookupKey &&
          ((_subCategoryId != null && _subCategoryId!.isNotEmpty) ||
              (_customcategoryId != null && _customcategoryId!.isNotEmpty) ||
              (_categoryId != null && _categoryId!.isNotEmpty))) {
        unawaited(
          cacheDetails(
            PosterFrames.fetchImageEditorFrames(
              categoryId: (_categoryId != null && _categoryId!.isNotEmpty)
                  ? _categoryId
                  : null,
              subCategoryId:
                  (_subCategoryId != null && _subCategoryId!.isNotEmpty)
                  ? _subCategoryId
                  : null,
              customcategoryId:
                  (_customcategoryId != null && _customcategoryId!.isNotEmpty)
                  ? _customcategoryId
                  : null,
              imageId: template.imageId,
              imagePath: template.imageAsset,
              httpClient: widget.imageEditorClient,
              authTokenProvider: widget.authTokenProvider,
            ),
          ),
        );
      }
    }
    if (!mounted) return;
    _showPosterCustomizationSheet(this.context, template: template);
  }

  /// Universal adaptive image loader supporting network URLs and local assets safely.
  Widget _buildAdaptiveImage(
    String path, {
    BoxFit fit = BoxFit.cover,
    double? width,
    double? height,
    int? cacheWidth,
    Alignment alignment = Alignment.center,
    Widget? fallback,
  }) {
    if (path.isEmpty) {
      return fallback ?? Container(color: const Color(0xFFEDE9FE));
    }
    if (path.startsWith('http://') ||
        path.startsWith('https://') ||
        path.startsWith('data:')) {
      final resolvedWidth = width != null && width.isFinite && width > 0
          ? width
          : null;
      final resolvedHeight = height != null && height.isFinite && height > 0
          ? height
          : null;
      final resolvedCacheWidth = !kIsWeb && cacheWidth != null && cacheWidth > 0
          ? cacheWidth
          : null;
      return Image.network(
        path,
        fit: fit,
        width: resolvedWidth,
        height: resolvedHeight,
        cacheWidth: resolvedCacheWidth,
        alignment: alignment,
        gaplessPlayback: true,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return Container(
            width: resolvedWidth,
            height: resolvedHeight,
            color: const Color(0xFFF1F5F9),
            alignment: Alignment.center,
            child: const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFF94A3B8),
              ),
            ),
          );
        },
        errorBuilder: (context, error, stackTrace) =>
            fallback ?? const ColoredBox(color: Color(0xFFF1F5F9)),
      );
    }
    return Image.asset(
      path,
      fit: fit,
      width: width,
      height: height,
      cacheWidth: cacheWidth,
      alignment: alignment,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) =>
          fallback ?? Container(color: const Color(0xFFEDE9FE)),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Allow receiving FestivalItem (or Map fallback) via ModalRoute settings arguments
    final routeArgs = ModalRoute.of(context)?.settings.arguments;
    if (widget.festival == null) {
      if (routeArgs is FestivalItem) {
        _currentFestival = routeArgs;
      } else if (routeArgs is Map) {
        if (routeArgs['autoOpenFirstTemplate'] == true) {
          _autoOpenFirstTemplate = true;
        }
        final argSubCat =
            (routeArgs['subCategoryId'] ?? routeArgs['subcategoryId'])
                ?.toString()
                .trim();
        if (argSubCat != null && argSubCat.isNotEmpty) {
          _subCategoryId = argSubCat;
        }
        final argCustomCat =
            (routeArgs['customcategoryId'] ?? routeArgs['customCategoryId'])
                ?.toString()
                .trim();
        if (argCustomCat != null && argCustomCat.isNotEmpty) {
          _customcategoryId = argCustomCat;
        }
        final argCategoryId = routeArgs['categoryId']?.toString().trim();
        if (argCategoryId != null && argCategoryId.isNotEmpty) {
          _categoryId = argCategoryId;
        }
        final passedFestival = routeArgs['festival'];
        if (passedFestival is FestivalItem) {
          _currentFestival = passedFestival;
        } else {
          final routeFestivalId = (routeArgs['festivalId'] ?? '')
              .toString()
              .trim();
          final title = (routeArgs['title'] ?? routeArgs['name'] ?? 'Poster')
              .toString();
          final imageAsset = (routeArgs['imageAsset'] ?? '').toString();
          final isEditable = routeArgs['isEditable'] == true;
          if (routeFestivalId.isNotEmpty && !_didLoadHeroFestival) {
            _didLoadHeroFestival = true;
            _currentFestival = FestivalItem(
              id: routeFestivalId,
              name: title,
              nameGu: title,
              nameHi: title,
              dateDisplay: '',
              category: 'festival',
              categoryName: title,
              imageAsset: imageAsset,
              heroBannerAsset: imageAsset,
              isEditable: isEditable,
              templateCount: 0,
              posterTemplates: const [],
            );
            _loadFestivalById(routeFestivalId);
          } else if (imageAsset.isNotEmpty) {
            final argMediaType =
                routeArgs['mediaType']?.toString().trim().toLowerCase() ??
                (isVideoMediaUrl(imageAsset) ? 'video' : 'image');
            final isArgVideo = argMediaType == 'video';
            _currentFestival = FestivalItem(
              id: 'custom_${imageAsset.hashCode}',
              name: title,
              nameGu: title,
              nameHi: title,
              dateDisplay: '',
              category: routeArgs['greetingId'] != null
                  ? 'greetings'
                  : 'custom',
              categoryName: title,
              imageAsset: imageAsset,
              isEditable: !isArgVideo && isEditable,
              mediaType: isArgVideo ? 'video' : 'image',
              allowBottomFrameOnly: isArgVideo,
              framePosition: isArgVideo ? 'bottom' : 'overlay',
              greetingId: routeArgs['greetingId']?.toString(),
              templateCount: 1,
              posterTemplates: [
                FestivalPosterTemplate(
                  id: 'custom_0',
                  title: title,
                  imageAsset: imageAsset,
                  regions: routeArgs['regions'] is List
                      ? List<dynamic>.from(routeArgs['regions'] as List)
                      : null,
                  photoRegion: routeArgs['photoRegion'] is Map
                      ? Map<String, dynamic>.from(
                          routeArgs['photoRegion'] as Map,
                        )
                      : null,
                  greetingId: routeArgs['greetingId']?.toString(),
                  imageId: routeArgs['imageId']?.toString(),
                  imageWidth:
                      (routeArgs['imageWidth'] as num?)?.toDouble() ??
                      (routeArgs['width'] as num?)?.toDouble(),
                  imageHeight:
                      (routeArgs['imageHeight'] as num?)?.toDouble() ??
                      (routeArgs['height'] as num?)?.toDouble(),
                  recommendedFrameId: routeArgs['recommendedFrameId']
                      ?.toString(),
                  mediaType: isArgVideo ? 'video' : 'image',
                  isEditable: !isArgVideo && isEditable,
                  allowBottomFrameOnly: isArgVideo,
                  framePosition: isArgVideo ? 'bottom' : 'overlay',
                ),
              ],
            );
          }
        }
      }
    }
    if (!_didLoadFrames) {
      _didLoadFrames = true;
      _loadFrames();
    }
    if (!_didLoadFullCategoryTemplates) {
      _didLoadFullCategoryTemplates = true;
      _loadFullCategoryTemplates();
    }
    if (_autoOpenFirstTemplate &&
        !_didAutoOpen &&
        _currentFestival.posterTemplates.isNotEmpty) {
      _didAutoOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _openPosterCustomization(
            context,
            _currentFestival.posterTemplates.first,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _dataRevision.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadUserProfile() async {
    final profile = await _authService.getCurrentUser(refreshRemote: true);
    PosterFrames.loadPersonalFramesFromUser(profile);
    if (mounted) {
      setState(() {
        _currentUser = profile;
      });
      _dataRevision.value++;
    }
  }

  void _scrollToPosterGrid() {
    final targetContext = _posterGridKey.currentContext;
    if (targetContext != null) {
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    } else {
      _scrollController.animateTo(
        350.0,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    }
  }

  String _resolveInitialPosterFrameId({
    FestivalPosterTemplate? template,
    required bool isGreeting,
    required List<dynamic> greetingRegions,
  }) {
    final rec =
        (template?.recommendedFrameId ?? _currentFestival.recommendedFrameId)
            ?.trim();
    if (rec != null && rec.isNotEmpty) {
      final matchedRec = PosterFrames.list.where(
        (f) => f.id == rec || f.id == 'admin_$rec',
      );
      if (matchedRec.isNotEmpty) return matchedRec.first.id;
    }

    if (isGreeting) {
      return 'none';
    }

    final personal = PosterFrames.list.where(
      (f) => f.isPersonalFrame && f.imageUrl != null && f.imageUrl!.isNotEmpty,
    );
    if (personal.isNotEmpty) return personal.first.id;

    final remoteAdmin = PosterFrames.list.where(
      (f) => f.id != 'none' && f.imageUrl != null && f.imageUrl!.isNotEmpty,
    );
    if (remoteAdmin.isNotEmpty) return remoteAdmin.first.id;

    if (PosterFrames.list.any((f) => f.id == 'admin_kesariya')) {
      return 'admin_kesariya';
    }
    return PosterFrames.list.length > 1 ? PosterFrames.list[1].id : 'none';
  }

  Widget _buildPhotoAdjustBar({
    required PosterPhotoTransform transform,
    required ValueChanged<PosterPhotoTransform> onChanged,
    ValueChanged<PosterPhotoTransform>? onCommit,
  }) {
    return PosterPhotoAdjustBar(
      transform: transform,
      onChanged: onChanged,
      onCommit: onCommit,
    );
  }

  void _showPosterCustomizationSheet(
    BuildContext context, {
    FestivalPosterTemplate? template,
  }) {
    final title = template?.title ?? _currentFestival.name;
    final imageAsset = template?.imageAsset ?? _currentFestival.imageAsset;
    final isAnnouncement = _currentFestival.isAnnouncement;
    final isGreeting =
        _currentFestival.category.toLowerCase() == 'greetings' ||
        _currentFestival.category.toLowerCase() == 'greeting' ||
        _currentFestival.dateDisplay.toLowerCase() == 'greeting' ||
        _currentFestival.id.startsWith('greeting_') ||
        _currentFestival.greetingId != null ||
        template?.greetingId != null;
    final greetingPhotoKey = template?.id ?? _currentFestival.id;
    final initialGreetingRegions = _mergeGreetingRegions(
      template,
      _cachedGreetingTemplateDetails(template),
    );
    final hasExplicitRegions = initialGreetingRegions.isNotEmpty;
    var greetingRegions = List<dynamic>.from(initialGreetingRegions);

    final posterPreviewKey = GlobalKey();
    var isSavingPoster = false;
    var isSharingPoster = false;
    String? pendingRequestId;
    var showOnlyPersonalFrames = false;
    var userHasPickedFrame = false;
    final canvasPointerCountNotifier = ValueNotifier<int>(0);
    var photoTransform = const PosterPhotoTransform();
    final photoTransformNotifier = ValueNotifier<PosterPhotoTransform>(
      photoTransform,
    );
    var framePhotoTransform = const PosterPhotoTransform();
    final framePhotoTransformNotifier = ValueNotifier<PosterPhotoTransform>(
      framePhotoTransform,
    );
    var adjustFramePhoto = false;
    final greetingTextControllers = <String, TextEditingController>{};
    final greetingTextLabels = <String, String>{};
    final greetingTextKeysOrder = <String>[];
    final greetingTextNotifier = ValueNotifier<Map<String, String>>({});
    var greetingTextScale = 1.0;

    void syncGreetingTextRegions(List<dynamic> regions) {
      final nextOrder = <String>[];
      var textIdx = 0;
      for (final raw in regions) {
        if (raw is! Map) continue;
        final map = Map<String, dynamic>.from(raw);
        if (_isGreetingPhotoRegion(map)) continue;

        final idx = textIdx++;
        final key = PosterFrameOverlay.resolveRegionTextKey(map, idx);
        final label = PosterFrameOverlay.resolveRegionFieldLabel(map, idx);
        if (!nextOrder.contains(key)) {
          nextOrder.add(key);
        }
        greetingTextLabels[key] = label;
        if (!greetingTextControllers.containsKey(key)) {
          final initialText = PosterFrameOverlay.resolveInitialRegionText(
            map,
            user: _currentUser,
          );
          final ctrl = TextEditingController(text: initialText);
          greetingTextControllers[key] = ctrl;
          greetingTextNotifier.value = {
            ...greetingTextNotifier.value,
            key: initialText,
          };
        }
      }
      greetingTextKeysOrder
        ..clear()
        ..addAll(nextOrder);
    }

    syncGreetingTextRegions(greetingRegions);
    var selectedFrameId = _resolveInitialPosterFrameId(
      template: template,
      isGreeting: isGreeting,
      greetingRegions: greetingRegions,
    );

    Future<void> sharePoster(
      BuildContext sheetContext,
      void Function(void Function()) setSheetState,
    ) async {
      if (isSharingPoster || isSavingPoster) return;
      final gateId = template?.imageId ?? _currentFestival.id;
      final allowed = await SubscriptionService.instance.checkDownloadGate(
        context,
        imageId: gateId,
        festivalId: _currentFestival.id,
      );
      if (!allowed || !sheetContext.mounted) return;
      pendingRequestId ??= SubscriptionService.instance.generateRequestId();
      setSheetState(() => isSharingPoster = true);
      final messenger = ScaffoldMessenger.of(context);
      try {
        await WidgetsBinding.instance.endOfFrame;
        await Future<void>.delayed(const Duration(milliseconds: 120));
        await WidgetsBinding.instance.endOfFrame;
        final bytes = await _posterExportService.captureBoundaryToBytes(
          posterPreviewKey,
          pixelRatio: 3.0,
        );
        if (bytes == null || bytes.isEmpty) {
          throw StateError('The poster could not be rendered.');
        }
        final safeTitle = title
            .trim()
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
            .replaceAll(RegExp(r'^_+|_+$'), '');
        final filename =
            '${safeTitle.isEmpty ? 'poster_share' : safeTitle}_'
            '${DateTime.now().microsecondsSinceEpoch}';
        final savedPath = await _posterExportService.savePosterAndGetPath(
          bytes: bytes,
          filename: filename,
          format: 'png',
        );
        await MyDesignsArchiveService.instance.saveImageBytes(
          bytes: bytes,
          filename: filename,
          extension: 'png',
          title: title,
          category: isGreeting ? 'Greeting' : 'Festival Poster',
          userId: _currentUser?.userId,
        );
        await _posterExportService.sharePosterBytesOrPath(
          bytes: bytes,
          filePath: savedPath,
          filename: filename,
          format: 'png',
        );
        await SubscriptionService.instance.consumeCredit(
          imageId: gateId,
          scope: isGreeting ? 'greeting' : 'festival',
          requestId: pendingRequestId!,
        );
        pendingRequestId = null;
      } catch (error, stackTrace) {
        debugPrint('Poster share failed: $error\n$stackTrace');
        if (!mounted || !sheetContext.mounted) return;
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Could not share the poster right now. Please try again.',
            ),
            backgroundColor: Color(0xFFB91C1C),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } finally {
        if (sheetContext.mounted) {
          setSheetState(() => isSharingPoster = false);
        }
      }
    }

    Future<void> savePoster(
      BuildContext sheetContext,
      void Function(void Function()) setSheetState,
    ) async {
      if (isSavingPoster) return;
      final allowed = await SubscriptionService.instance.checkDownloadGate(
        context,
        imageId: _currentFestival.id,
        festivalId: _currentFestival.id,
      );
      if (!allowed) return;
      if (!sheetContext.mounted) return;
      pendingRequestId ??= SubscriptionService.instance.generateRequestId();
      setSheetState(() => isSavingPoster = true);
      final messenger = ScaffoldMessenger.of(context);

      try {
        await WidgetsBinding.instance.endOfFrame;
        await Future<void>.delayed(const Duration(milliseconds: 120));
        await WidgetsBinding.instance.endOfFrame;
        final bytes = await _posterExportService.captureBoundaryToBytes(
          posterPreviewKey,
          pixelRatio: 3.0,
        );
        if (bytes == null || bytes.isEmpty) {
          throw StateError('The poster could not be rendered.');
        }

        final safeTitle = title
            .trim()
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
            .replaceAll(RegExp(r'^_+|_+$'), '');
        final filename =
            '${safeTitle.isEmpty ? 'festival_poster' : safeTitle}_'
            '${DateTime.now().microsecondsSinceEpoch}';
        await _posterExportService.savePosterToGallery(
          bytes: bytes,
          filename: filename,
        );
        await MyDesignsArchiveService.instance.saveImageBytes(
          bytes: bytes,
          filename: filename,
          extension: 'png',
          title: title,
          category: isGreeting ? 'Greeting' : 'Festival Poster',
          userId: _currentUser?.userId,
        );
        await SubscriptionService.instance.consumeCredit(
          imageId: _currentFestival.id,
          scope: 'festival',
          requestId: pendingRequestId!,
        );
        pendingRequestId = null;

        if (!mounted || !sheetContext.mounted) return;
        Navigator.of(sheetContext).pop();
        messenger.showSnackBar(
          SnackBar(
            content: Text('$title poster saved to your gallery.'),
            backgroundColor: const Color(0xFF059669),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } catch (error, stackTrace) {
        debugPrint('Poster gallery save failed: $error\n$stackTrace');
        if (!mounted || !sheetContext.mounted) return;
        final message = error is UnsupportedError
            ? 'Gallery saving is available on Android and iOS.'
            : 'Could not save the poster. Check photo access and try again.';
        messenger.showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: const Color(0xFFB91C1C),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } finally {
        if (sheetContext.mounted) {
          setSheetState(() => isSavingPoster = false);
        }
      }
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => _CustomizerLifecycleHost(
          onDispose: () {
            canvasPointerCountNotifier.dispose();
            photoTransformNotifier.dispose();
            framePhotoTransformNotifier.dispose();
            greetingTextNotifier.dispose();
            for (final ctrl in greetingTextControllers.values) {
              ctrl.dispose();
            }
          },
          child: ValueListenableBuilder<int>(
            valueListenable: _dataRevision,
            builder: (ctx, _, _) => StatefulBuilder(
              builder: (ctx, setSheetState) {
                // Always merge any newly-loaded greeting regions (photoRegion & text regions)
                final mergedGreetingRegions = _mergeGreetingRegions(
                  template,
                  _cachedGreetingTemplateDetails(template),
                );
                greetingRegions = mergedGreetingRegions;
                syncGreetingTextRegions(greetingRegions);

                if (!userHasPickedFrame) {
                  selectedFrameId = _resolveInitialPosterFrameId(
                    template: template,
                    isGreeting: isGreeting || hasExplicitRegions,
                    greetingRegions: greetingRegions,
                  );
                }
                final effectiveHasGreetingPhotoRegion =
                    (isGreeting || greetingRegions.isNotEmpty) &&
                    greetingRegions.any(
                      (region) =>
                          region is Map &&
                          region['isGreetingPhotoRegion'] == true,
                    );
                final selectedFrameDefinition = PosterFrames.findById(
                  selectedFrameId,
                );
                final isPersonalFrameSelected =
                    selectedFrameId != 'none' &&
                    PosterFrames.isPersonalFrameId(selectedFrameId);
                final isLockedPersonalFrame =
                    isPersonalFrameSelected &&
                    (selectedFrameDefinition?.regions == null ||
                        selectedFrameDefinition!.regions!.isEmpty);
                final frameHasEditablePhotoRegion =
                    selectedFrameDefinition?.regions?.any((rawRegion) {
                      if (rawRegion is! Map) return false;
                      final region = Map<String, dynamic>.from(rawRegion);
                      final type = (region['type'] ?? '')
                          .toString()
                          .toLowerCase();
                      if (type != 'image' && type != 'photo') return false;
                      final variableName =
                          (region['variableName'] ??
                                  (region['data'] is Map
                                      ? (region['data'] as Map)['dataType']
                                      : null) ??
                                  '')
                              .toString()
                              .toLowerCase();
                      final title = (region['title'] ?? region['label'] ?? '')
                          .toString()
                          .toLowerCase();
                      return variableName.contains('photo') ||
                          variableName.contains('user') ||
                          variableName.contains('left') ||
                          variableName.contains('right') ||
                          variableName.startsWith('customdetails.') ||
                          title.contains('photo');
                    }) ??
                    false;
                final hasGeneratedFramePhoto =
                    selectedFrameDefinition != null &&
                    !selectedFrameDefinition.isPersonalFrame &&
                    selectedFrameDefinition.imageUrl?.isNotEmpty == true &&
                    (selectedFrameDefinition.regions?.isEmpty ?? true);
                final canAdjustFramePhoto =
                    frameHasEditablePhotoRegion || hasGeneratedFramePhoto;
                if (!canAdjustFramePhoto || isLockedPersonalFrame) {
                  adjustFramePhoto = false;
                }
                final shouldRenderSelectedFrame =
                    selectedFrameId != 'none' &&
                    (!isGreeting ||
                        !hasExplicitRegions ||
                        userHasPickedFrame ||
                        selectedFrameDefinition?.regions?.isNotEmpty == true);
                final recipientPhotoUrl =
                    _greetingPhotosByTemplate[greetingPhotoKey];

                final isDesktop = isDesktopViewport(ctx);

                return Scaffold(
                  backgroundColor: Colors.white,
                  appBar: isDesktop
                      ? null
                      : AppBar(
                          backgroundColor: Colors.white,
                          elevation: 0.5,
                          foregroundColor: AppColors.textNavy,
                          leading: IconButton(
                            icon: const Icon(Icons.arrow_back_rounded),
                            onPressed: () => Navigator.of(ctx).pop(),
                          ),
                          title: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isAnnouncement
                                    ? '📢 પરિપત્ર / જાહેરાત'
                                    : '⭐ પોસ્ટર કસ્ટમાઇઝર',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: isAnnouncement
                                      ? const Color(0xFF1D4ED8)
                                      : const Color(0xFFDB2777),
                                ),
                              ),
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textNavy,
                                ),
                              ),
                            ],
                          ),
                          actions: [
                            Padding(
                              padding: const EdgeInsets.only(right: 12.0),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 165.0,
                                  ),
                                  child: const AccountPlanChip(compact: true),
                                ),
                              ),
                            ),
                          ],
                        ),
                  body: SafeArea(
                    child: Builder(
                      builder: (context) {
                        final Widget posterCanvasWidget = isAnnouncement
                            ? Container(
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16.0),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.05,
                                      ),
                                      blurRadius: 10.0,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(16.0),
                                  child: RepaintBoundary(
                                    key: posterPreviewKey,
                                    child: AspectRatio(
                                      aspectRatio: 6 / 8,
                                      child: Container(
                                        color: Colors.white,
                                        child: _buildAdaptiveImage(
                                          imageAsset,
                                          fit: BoxFit.contain,
                                          width: double.infinity,
                                          height: double.infinity,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : Listener(
                                onPointerDown: (_) =>
                                    canvasPointerCountNotifier.value++,
                                onPointerUp: (_) =>
                                    canvasPointerCountNotifier.value =
                                        (canvasPointerCountNotifier.value - 1)
                                            .clamp(0, 10),
                                onPointerCancel: (_) =>
                                    canvasPointerCountNotifier.value =
                                        (canvasPointerCountNotifier.value - 1)
                                            .clamp(0, 10),
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final canvasWidth = constraints.maxWidth;
                                    final canvasHeight =
                                        canvasWidth / (6.0 / 8.0);

                                    return Container(
                                      width: canvasWidth,
                                      height: canvasHeight,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(
                                          16.0,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: 0.12,
                                            ),
                                            blurRadius: 12.0,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(
                                          16.0,
                                        ),
                                        child: RepaintBoundary(
                                          key: posterPreviewKey,
                                          child: Container(
                                            width: canvasWidth,
                                            height: canvasHeight,
                                            color: Colors.white,
                                            child: Stack(
                                              fit: StackFit.expand,
                                              children: [
                                                // 1. Base Festival Artwork
                                                _buildAdaptiveImage(
                                                  imageAsset,
                                                  fit: BoxFit.contain,
                                                  width: double.infinity,
                                                  height: double.infinity,
                                                ),

                                                // 2. Greeting Admin-selected regions (photo clip + editable text regions)
                                                if ((isGreeting ||
                                                        greetingRegions
                                                            .isNotEmpty) &&
                                                    greetingRegions.isNotEmpty)
                                                  ValueListenableBuilder<
                                                    Map<String, String>
                                                  >(
                                                    valueListenable:
                                                        greetingTextNotifier,
                                                    builder: (_, textValues, _) => PosterFrameOverlay(
                                                      key: ValueKey(
                                                        'greeting_regions_${template?.id ?? _currentFestival.id}',
                                                      ),
                                                      frameId:
                                                          '__regions_only__',
                                                      overrideRegions:
                                                          greetingRegions,
                                                      user: _currentUser,
                                                      w: canvasWidth,
                                                      h: canvasHeight,
                                                      regionBaseWidth:
                                                          template
                                                              ?.imageWidth ??
                                                          _readImageDimension(
                                                            _cachedGreetingTemplateDetails(
                                                              template,
                                                            ),
                                                            'imageWidth',
                                                            'width',
                                                          ) ??
                                                          600.0,
                                                      regionBaseHeight:
                                                          template
                                                              ?.imageHeight ??
                                                          _readImageDimension(
                                                            _cachedGreetingTemplateDetails(
                                                              template,
                                                            ),
                                                            'imageHeight',
                                                            'height',
                                                          ) ??
                                                          800.0,
                                                      customPhotoUrl:
                                                          recipientPhotoUrl,
                                                      customTextValues:
                                                          textValues,
                                                      customTextFontScale:
                                                          greetingTextScale,
                                                      onGreetingTextRegionPanUpdate: (regionKey, delta) {
                                                        var textIndex = 0;
                                                        for (
                                                          var index = 0;
                                                          index <
                                                              greetingRegions
                                                                  .length;
                                                          index++
                                                        ) {
                                                          final raw =
                                                              greetingRegions[index];
                                                          if (raw is! Map) {
                                                            continue;
                                                          }
                                                          final region =
                                                              Map<
                                                                String,
                                                                dynamic
                                                              >.from(raw);
                                                          final type =
                                                              region['type']
                                                                  ?.toString()
                                                                  .toLowerCase() ??
                                                              '';
                                                          if (type == 'image' ||
                                                              type == 'photo' ||
                                                              region['isGreetingPhotoRegion'] ==
                                                                  true) {
                                                            continue;
                                                          }
                                                          if (type.isNotEmpty &&
                                                              type != 'text' &&
                                                              !type.contains(
                                                                'text',
                                                              )) {
                                                            continue;
                                                          }
                                                          final currentIndex =
                                                              textIndex++;
                                                          final key =
                                                              PosterFrameOverlay.resolveRegionTextKey(
                                                                region,
                                                                currentIndex,
                                                              );
                                                          if (key !=
                                                              regionKey) {
                                                            continue;
                                                          }
                                                          final baseWidth =
                                                              (region['imageWidth']
                                                                      as num?)
                                                                  ?.toDouble() ??
                                                              600.0;
                                                          final baseHeight =
                                                              (region['imageHeight']
                                                                      as num?)
                                                                  ?.toDouble() ??
                                                              800.0;
                                                          final x =
                                                              (region['x']
                                                                      as num?)
                                                                  ?.toDouble() ??
                                                              0.0;
                                                          final y =
                                                              (region['y']
                                                                      as num?)
                                                                  ?.toDouble() ??
                                                              0.0;
                                                          final width =
                                                              (region['width']
                                                                      as num?)
                                                                  ?.toDouble() ??
                                                              0.0;
                                                          final height =
                                                              (region['height']
                                                                      as num?)
                                                                  ?.toDouble() ??
                                                              0.0;
                                                          final xUnit =
                                                              x > 100 ||
                                                                  width > 100
                                                              ? baseWidth
                                                              : 100.0;
                                                          final yUnit =
                                                              y > 100 ||
                                                                  height > 100
                                                              ? baseHeight
                                                              : 100.0;
                                                          region['x'] =
                                                              (x +
                                                                      delta.dx *
                                                                          xUnit)
                                                                  .clamp(
                                                                    0.0,
                                                                    (xUnit -
                                                                            width)
                                                                        .clamp(
                                                                          0.0,
                                                                          xUnit,
                                                                        ),
                                                                  );
                                                          region['y'] =
                                                              (y +
                                                                      delta.dy *
                                                                          yUnit)
                                                                  .clamp(
                                                                    0.0,
                                                                    (yUnit -
                                                                            height)
                                                                        .clamp(
                                                                          0.0,
                                                                          yUnit,
                                                                        ),
                                                                  );
                                                          setSheetState(() {
                                                            greetingRegions =
                                                                List<
                                                                    dynamic
                                                                  >.from(
                                                                    greetingRegions,
                                                                  )
                                                                  ..[index] =
                                                                      region;
                                                          });
                                                          break;
                                                        }
                                                      },
                                                      photoTransform:
                                                          photoTransform,
                                                      photoTransformListenable:
                                                          adjustFramePhoto
                                                          ? null
                                                          : photoTransformNotifier,
                                                      onPhotoTransformChanged:
                                                          adjustFramePhoto
                                                          ? null
                                                          : (t) =>
                                                                photoTransformNotifier
                                                                        .value =
                                                                    t,
                                                      onPhotoTransformEnd:
                                                          adjustFramePhoto
                                                          ? null
                                                          : (
                                                              t,
                                                            ) => setSheetState(
                                                              () =>
                                                                  photoTransform =
                                                                      t,
                                                            ),
                                                      enableCanvasPhotoDrag:
                                                          !adjustFramePhoto &&
                                                          effectiveHasGreetingPhotoRegion,
                                                      onTapPhoto: () =>
                                                          _pickGreetingRecipientPhoto(
                                                            greetingPhotoKey,
                                                            setSheetState,
                                                          ),
                                                      showRecipientPhotoPlaceholder:
                                                          !isSavingPoster &&
                                                          !isSharingPoster,
                                                    ),
                                                  ),

                                                // 3. Selected Personal / Admin / Designer Frame Overlay
                                                if (shouldRenderSelectedFrame)
                                                  Positioned.fill(
                                                    child: PosterFrameOverlay(
                                                      key: ValueKey(
                                                        'sheet_frame_overlay_$selectedFrameId',
                                                      ),
                                                      frameId: selectedFrameId,
                                                      user: _currentUser,
                                                      w: canvasWidth,
                                                      h: canvasHeight,
                                                      photoTransform:
                                                          isLockedPersonalFrame
                                                          ? const PosterPhotoTransform()
                                                          : isGreeting
                                                          ? framePhotoTransform
                                                          : photoTransform,
                                                      photoTransformListenable:
                                                          isLockedPersonalFrame
                                                          ? null
                                                          : isGreeting
                                                          ? adjustFramePhoto
                                                                ? framePhotoTransformNotifier
                                                                : null
                                                          : photoTransformNotifier,
                                                      onPhotoTransformChanged:
                                                          isLockedPersonalFrame
                                                          ? null
                                                          : isGreeting &&
                                                                !adjustFramePhoto
                                                          ? null
                                                          : (t) =>
                                                                (isGreeting
                                                                            ? framePhotoTransformNotifier
                                                                            : photoTransformNotifier)
                                                                        .value =
                                                                    t,
                                                      onPhotoTransformEnd:
                                                          isLockedPersonalFrame
                                                          ? null
                                                          : (
                                                              t,
                                                            ) => setSheetState(() {
                                                              if (isGreeting) {
                                                                framePhotoTransform =
                                                                    t;
                                                              } else {
                                                                photoTransform =
                                                                    t;
                                                              }
                                                            }),
                                                      enableCanvasPhotoDrag:
                                                          !isLockedPersonalFrame &&
                                                          (!isGreeting ||
                                                              adjustFramePhoto),
                                                    ),
                                                  ),

                                                const AppWatermarkOverlay(),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              );

                        final controlsWidgets = <Widget>[
                          if (isAnnouncement)
                            Container(
                              padding: const EdgeInsets.all(10.0),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF0FDF4),
                                borderRadius: BorderRadius.circular(10.0),
                                border: Border.all(
                                  color: const Color(0xFFBBF7D0),
                                ),
                              ),
                              child: const Row(
                                children: [
                                  Icon(
                                    Icons.info_outline_rounded,
                                    color: Color(0xFF16A34A),
                                    size: 18.0,
                                  ),
                                  SizedBox(width: 8.0),
                                  Expanded(
                                    child: Text(
                                      'આ સત્તાવાર પરિપત્ર છે. તેને સીધું ગ્રામજનો અને વોટ્સએપ ગ્રુપમાં શેર કરી શકો છો.',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: Color(0xFF15803D),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else ...[
                            if ((selectedFrameId != 'none' &&
                                    !isLockedPersonalFrame) ||
                                effectiveHasGreetingPhotoRegion)
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (isGreeting &&
                                      effectiveHasGreetingPhotoRegion &&
                                      canAdjustFramePhoto &&
                                      !isLockedPersonalFrame) ...[
                                    const Text(
                                      'Choose photo to adjust',
                                      style: TextStyle(
                                        fontSize: 12.0,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF475569),
                                      ),
                                    ),
                                    const SizedBox(height: 6.0),
                                    Wrap(
                                      spacing: 8.0,
                                      children: [
                                        ChoiceChip(
                                          key: const ValueKey(
                                            'greeting_adjust_target_recipient',
                                          ),
                                          label: const Text('Greeting Photo'),
                                          selected: !adjustFramePhoto,
                                          onSelected: (_) => setSheetState(
                                            () => adjustFramePhoto = false,
                                          ),
                                        ),
                                        ChoiceChip(
                                          key: const ValueKey(
                                            'greeting_adjust_target_frame',
                                          ),
                                          label: const Text('Frame Photo'),
                                          selected: adjustFramePhoto,
                                          onSelected: (_) => setSheetState(
                                            () => adjustFramePhoto = true,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6.0),
                                  ],
                                  ValueListenableBuilder<PosterPhotoTransform>(
                                    valueListenable: adjustFramePhoto
                                        ? framePhotoTransformNotifier
                                        : photoTransformNotifier,
                                    builder: (_, liveTransform, _) =>
                                        _buildPhotoAdjustBar(
                                          transform: liveTransform,
                                          onChanged: (t) {
                                            final notifier = adjustFramePhoto
                                                ? framePhotoTransformNotifier
                                                : photoTransformNotifier;
                                            notifier.value = t;
                                          },
                                          onCommit: (t) {
                                            if (adjustFramePhoto) {
                                              framePhotoTransformNotifier
                                                      .value =
                                                  t;
                                              setSheetState(
                                                () => framePhotoTransform = t,
                                              );
                                            } else {
                                              photoTransformNotifier.value = t;
                                              setSheetState(
                                                () => photoTransform = t,
                                              );
                                            }
                                          },
                                        ),
                                  ),
                                ],
                              ),

                            if (effectiveHasGreetingPhotoRegion) ...[
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      "Greeting recipient's photo",
                                      style: TextStyle(
                                        color: Color(0xFF1E293B),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    key: const ValueKey(
                                      'greeting_recipient_photo_action',
                                    ),
                                    onPressed: () =>
                                        _pickGreetingRecipientPhoto(
                                          greetingPhotoKey,
                                          setSheetState,
                                        ),
                                    icon: Icon(
                                      recipientPhotoUrl == null
                                          ? Icons.add_a_photo_outlined
                                          : Icons.edit_outlined,
                                      size: 18,
                                    ),
                                    label: Text(
                                      recipientPhotoUrl == null
                                          ? "Add Person's Photo"
                                          : "Change Photo",
                                    ),
                                  ),
                                  if (recipientPhotoUrl != null)
                                    IconButton(
                                      key: const ValueKey(
                                        'remove_greeting_recipient_photo',
                                      ),
                                      tooltip: 'Remove recipient photo',
                                      onPressed: () {
                                        setState(() {
                                          _greetingPhotosByTemplate.remove(
                                            greetingPhotoKey,
                                          );
                                          _greetingOriginalPhotosByTemplate
                                              .remove(greetingPhotoKey);
                                          _greetingCutoutPhotosByTemplate
                                              .remove(greetingPhotoKey);
                                        });
                                        setSheetState(() {});
                                      },
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: Color(0xFFDC2626),
                                      ),
                                    ),
                                ],
                              ),
                              if (recipientPhotoUrl != null) ...[
                                const SizedBox(height: 8.0),
                                Wrap(
                                  spacing: 8.0,
                                  children: [
                                    ChoiceChip(
                                      label: const Text('Original'),
                                      selected:
                                          recipientPhotoUrl ==
                                          _greetingOriginalPhotosByTemplate[greetingPhotoKey],
                                      onSelected: (_) {
                                        final original =
                                            _greetingOriginalPhotosByTemplate[greetingPhotoKey];
                                        if (original == null) return;
                                        setState(() {
                                          _greetingPhotosByTemplate[greetingPhotoKey] =
                                              original;
                                        });
                                        setSheetState(() {});
                                      },
                                    ),
                                    if (_greetingCutoutPhotosByTemplate[greetingPhotoKey] !=
                                        null)
                                      ChoiceChip(
                                        label: const Text('Remove Background'),
                                        selected:
                                            recipientPhotoUrl ==
                                            _greetingCutoutPhotosByTemplate[greetingPhotoKey],
                                        onSelected: (_) {
                                          final cutout =
                                              _greetingCutoutPhotosByTemplate[greetingPhotoKey];
                                          if (cutout == null) return;
                                          setState(() {
                                            _greetingPhotosByTemplate[greetingPhotoKey] =
                                                cutout;
                                          });
                                          setSheetState(() {});
                                        },
                                      ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 12.0),
                            ],

                            if (greetingTextKeysOrder.isNotEmpty) ...[
                              Container(
                                key: const ValueKey(
                                  'greeting_text_fields_section',
                                ),
                                margin: const EdgeInsets.only(bottom: 12.0),
                                padding: const EdgeInsets.all(12.0),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(12.0),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const Row(
                                      children: [
                                        Icon(
                                          Icons.text_fields_rounded,
                                          size: 16.0,
                                          color: Color(0xFF6D28D9),
                                        ),
                                        SizedBox(width: 6.0),
                                        Text(
                                          'Greeting Text Details',
                                          style: TextStyle(
                                            fontSize: 13.0,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.textNavy,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10.0),
                                    for (final key
                                        in greetingTextKeysOrder) ...[
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 8.0,
                                        ),
                                        child: TextField(
                                          key: ValueKey(
                                            'greeting_text_input_$key',
                                          ),
                                          controller:
                                              greetingTextControllers[key],
                                          keyboardType: TextInputType.multiline,
                                          maxLines: null,
                                          textInputAction:
                                              TextInputAction.newline,
                                          decoration: InputDecoration(
                                            labelText:
                                                greetingTextLabels[key] ??
                                                'Text',
                                            isDense: true,
                                            filled: true,
                                            fillColor: Colors.white,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 12.0,
                                                  vertical: 10.0,
                                                ),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10.0),
                                              borderSide: const BorderSide(
                                                color: Color(0xFFCBD5E1),
                                              ),
                                            ),
                                          ),
                                          onChanged: (value) {
                                            greetingTextNotifier.value = {
                                              ...greetingTextNotifier.value,
                                              key: value,
                                            };
                                          },
                                        ),
                                      ),
                                    ],
                                    if (isGreeting) ...[
                                      const SizedBox(height: 4.0),
                                      Row(
                                        children: [
                                          const Text(
                                            'Text size',
                                            style: TextStyle(
                                              fontSize: 12.0,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Expanded(
                                            child: Slider(
                                              key: const ValueKey(
                                                'greeting_text_size_slider',
                                              ),
                                              min: 0.6,
                                              max: 1.8,
                                              divisions: 12,
                                              value: greetingTextScale
                                                  .clamp(0.6, 1.8)
                                                  .toDouble(),
                                              onChanged: (value) =>
                                                  setSheetState(() {
                                                    greetingTextScale = value
                                                        .clamp(0.6, 1.8)
                                                        .toDouble();
                                                  }),
                                            ),
                                          ),
                                          Text(
                                            '${(greetingTextScale.clamp(0.6, 1.8) * 100).round()}%',
                                            style: const TextStyle(
                                              fontSize: 11.0,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],

                            // --- HORIZONTAL FRAME SELECTOR ---
                            if (PosterFrames.list.isNotEmpty) ...[
                              Builder(
                                builder: (_) {
                                  final allFrames = PosterFrames.list;
                                  final personalFrames = allFrames
                                      .where((f) => f.isPersonalFrame)
                                      .toList();
                                  final visibleFrames =
                                      showOnlyPersonalFrames &&
                                          personalFrames.isNotEmpty
                                      ? personalFrames
                                      : allFrames;
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'ફ્રેમ પસંદ કરો / Choose Frame:',
                                        style: TextStyle(
                                          fontSize: 13.0,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.textNavy,
                                        ),
                                      ),
                                      if (personalFrames.isNotEmpty) ...[
                                        const SizedBox(height: 6.0),
                                        Wrap(
                                          spacing: 8.0,
                                          runSpacing: 6.0,
                                          children: [
                                            ChoiceChip(
                                              label: const Text('All Frames'),
                                              selected: !showOnlyPersonalFrames,
                                              onSelected: (_) => setSheetState(
                                                () => showOnlyPersonalFrames =
                                                    false,
                                              ),
                                            ),
                                            ChoiceChip(
                                              label: Text(
                                                'My Frames (${personalFrames.length})',
                                              ),
                                              selected: showOnlyPersonalFrames,
                                              onSelected: (_) => setSheetState(
                                                () => showOnlyPersonalFrames =
                                                    true,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                      const SizedBox(height: 8.0),
                                      SizedBox(
                                        key: const ValueKey(
                                          'sheet_frame_selector_list',
                                        ),
                                        height: 136.0,
                                        child: ListView.separated(
                                          scrollDirection: Axis.horizontal,
                                          itemCount: visibleFrames.length,
                                          separatorBuilder: (_, _) =>
                                              const SizedBox(width: 8.0),
                                          itemBuilder: (context, idx) {
                                            final f = visibleFrames[idx];
                                            final isSelected =
                                                selectedFrameId == f.id;
                                            return InkWell(
                                              key: ValueKey(
                                                'sheet_frame_option_${f.id}',
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(12.0),
                                              onTap: () => setSheetState(() {
                                                userHasPickedFrame = true;
                                                selectedFrameId = f.id;
                                                adjustFramePhoto = false;
                                                photoTransform =
                                                    const PosterPhotoTransform();
                                                photoTransformNotifier.value =
                                                    photoTransform;
                                                framePhotoTransform =
                                                    const PosterPhotoTransform();
                                                framePhotoTransformNotifier
                                                        .value =
                                                    framePhotoTransform;
                                              }),
                                              child: AnimatedContainer(
                                                duration: const Duration(
                                                  milliseconds: 180,
                                                ),
                                                width: 92.0,
                                                padding: const EdgeInsets.all(
                                                  5.0,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: isSelected
                                                      ? const Color(0xFFF3E8FF)
                                                      : Colors.white,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        12.0,
                                                      ),
                                                  border: Border.all(
                                                    color: isSelected
                                                        ? const Color(
                                                            0xFF6D28D9,
                                                          )
                                                        : const Color(
                                                            0xFFE2E8F0,
                                                          ),
                                                    width: isSelected
                                                        ? 2.0
                                                        : 1.0,
                                                  ),
                                                ),
                                                child: Column(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  children: [
                                                    Stack(
                                                      clipBehavior: Clip.none,
                                                      children: [
                                                        Container(
                                                          width: 74.0,
                                                          height: 80.0,
                                                          padding:
                                                              const EdgeInsets.all(
                                                                2.0,
                                                              ),
                                                          decoration: BoxDecoration(
                                                            color: Colors.white,
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  8.0,
                                                                ),
                                                            border: Border.all(
                                                              color: f
                                                                  .previewColor
                                                                  .withValues(
                                                                    alpha: 0.45,
                                                                  ),
                                                              width: 1.0,
                                                            ),
                                                          ),
                                                          child: ClipRRect(
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  6.0,
                                                                ),
                                                            child: FrameThumbnailPreview(
                                                              frame: f,
                                                              user:
                                                                  _currentUser,
                                                            ),
                                                          ),
                                                        ),
                                                        if (f.isPersonalFrame)
                                                          Positioned(
                                                            top: -4.0,
                                                            left: -4.0,
                                                            child: Container(
                                                              padding:
                                                                  const EdgeInsets.symmetric(
                                                                    horizontal:
                                                                        4.0,
                                                                    vertical:
                                                                        1.0,
                                                                  ),
                                                              decoration: BoxDecoration(
                                                                color:
                                                                    const Color(
                                                                      0xFF2563EB,
                                                                    ),
                                                                borderRadius:
                                                                    BorderRadius.circular(
                                                                      6.0,
                                                                    ),
                                                              ),
                                                              child: const Text(
                                                                'Personal',
                                                                style: TextStyle(
                                                                  fontSize: 7.5,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700,
                                                                  color: Colors
                                                                      .white,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                      ],
                                                    ),
                                                    const SizedBox(height: 4.0),
                                                    Text(
                                                      f.name,
                                                      maxLines: 2,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      textAlign:
                                                          TextAlign.center,
                                                      style: TextStyle(
                                                        fontSize: 10.0,
                                                        height: 1.15,
                                                        fontWeight: isSelected
                                                            ? FontWeight.w800
                                                            : FontWeight.w600,
                                                        color: isSelected
                                                            ? const Color(
                                                                0xFF6D28D9,
                                                              )
                                                            : const Color(
                                                                0xFF475569,
                                                              ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ],
                          ],

                          const SizedBox(height: 16.0),

                          // --- ACTION BUTTONS (WhatsApp Share & Download) ---
                          Row(
                            children: [
                              // 🟢 WhatsApp Share Button
                              Expanded(
                                child: ElevatedButton.icon(
                                  key: const ValueKey(
                                    'sheet_whatsapp_share_btn',
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF25D366),
                                    foregroundColor: Colors.white,
                                    elevation: 2.0,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12.0,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12.0),
                                    ),
                                  ),
                                  icon: isSharingPoster
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.share_rounded,
                                          size: 18.0,
                                        ),
                                  label: Text(
                                    isSharingPoster
                                        ? 'શેર થઈ રહ્યું છે...'
                                        : 'વોટ્સએપ શેર',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  onPressed: (isSharingPoster || isSavingPoster)
                                      ? null
                                      : () => sharePoster(ctx, setSheetState),
                                ),
                              ),
                              const SizedBox(width: 10.0),

                              // 🟣 Download Poster Button
                              Expanded(
                                child: ElevatedButton.icon(
                                  key: const ValueKey(
                                    'sheet_download_poster_btn',
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF6D28D9),
                                    foregroundColor: Colors.white,
                                    elevation: 2.0,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12.0,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12.0),
                                    ),
                                  ),
                                  icon: isSavingPoster
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.download_rounded,
                                          size: 18.0,
                                        ),
                                  label: Text(
                                    isSavingPoster
                                        ? 'સાચવી રહ્યું છે...'
                                        : isAnnouncement
                                        ? 'પરિપત્ર ડાઉનલોડ'
                                        : 'ડાઉનલોડ કરો',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  onPressed: isSavingPoster
                                      ? null
                                      : () => savePoster(ctx, setSheetState),
                                ),
                              ),
                            ],
                          ),
                        ];

                        if (isDesktopViewport(context)) {
                          return DesktopStudioWorkspace(
                            header: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20.0,
                                vertical: 10.0,
                              ),
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                border: Border(
                                  bottom: BorderSide(color: Color(0xFFE2E8F0)),
                                ),
                              ),
                              child: Row(
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.arrow_back_rounded),
                                    tooltip: 'Back',
                                    onPressed: () => Navigator.of(ctx).pop(),
                                  ),
                                  const SizedBox(width: 6.0),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          isAnnouncement
                                              ? '📢 પરિપત્ર / જાહેરાત'
                                              : '⭐ પોસ્ટર કસ્ટમાઇઝર',
                                          style: TextStyle(
                                            fontSize: 11.0,
                                            fontWeight: FontWeight.w700,
                                            color: isAnnouncement
                                                ? const Color(0xFF1D4ED8)
                                                : const Color(0xFFDB2777),
                                          ),
                                        ),
                                        Text(
                                          title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 16.5,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.textNavy,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 165.0,
                                    ),
                                    child: const AccountPlanChip(compact: true),
                                  ),
                                ],
                              ),
                            ),
                            canvasPane: SingleChildScrollView(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 440.0,
                                ),
                                child: posterCanvasWidget,
                              ),
                            ),
                            controlsPane: SingleChildScrollView(
                              padding: const EdgeInsets.all(20.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: controlsWidgets,
                              ),
                            ),
                          );
                        }

                        return ValueListenableBuilder<int>(
                          valueListenable: canvasPointerCountNotifier,
                          builder: (context, canvasPointerCount, sheetColumn) =>
                              SingleChildScrollView(
                                physics: canvasPointerCount > 0
                                    ? const NeverScrollableScrollPhysics()
                                    : const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.fromLTRB(
                                  16.0,
                                  12.0,
                                  16.0,
                                  24.0,
                                ),
                                child: sheetColumn,
                              ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              posterCanvasWidget,
                              const SizedBox(height: 12.0),
                              ...controlsWidgets,
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  List<FestivalPosterTemplate> _getFilteredTemplates() {
    final templates = _currentFestival.posterTemplates.isNotEmpty
        ? _currentFestival.posterTemplates
        : FestivalService.navratriTemplates;

    if (_selectedStyleFilter == null || _selectedStyleFilter!.isEmpty) {
      return templates;
    }

    final filtered = templates
        .where(
          (t) => t.style.toLowerCase() == _selectedStyleFilter!.toLowerCase(),
        )
        .toList();

    return filtered.isNotEmpty ? filtered : templates;
  }

  @override
  Widget build(BuildContext context) {
    final s =
        LocaleScope.maybeOf(context)?.strings ??
        AppStrings.of(AppStrings.defaultLanguageCode);
    final isDesktop = isDesktopViewport(context);
    final isTablet = MediaQuery.of(context).size.width >= 768;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: DesktopNavigationShell(
        selectedIndex: 0,
        uniqueId: _currentUser?.uniqueId,
        maxContentWidth: 1180.0,
        body: SafeArea(
          child: Column(
            children: [
              // Top Header
              _buildTopHeader(context, s),

              // Scrollable Content
              Expanded(
                child: SingleChildScrollView(
                  controller: _scrollController,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: isDesktop
                            ? 1120.0
                            : (isTablet ? 600.0 : double.infinity),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 8.0),

                            // Breadcrumb
                            _buildBreadcrumb(s),

                            const SizedBox(height: 14.0),

                            const SizedBox(height: 8.0),

                            // Create Festival Posts Header & 2-Col Grid
                            _buildPosterCollectionSection(context, s),

                            const SizedBox(height: 16.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Bottom Navigation Bar
              _buildBottomNavBar(context, s),
            ],
          ),
        ),
      ),
    );
  }

  // 1. Top Header
  Widget _buildTopHeader(BuildContext context, AppStrings s) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 10.0),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Color(0xFFE2E8F0), width: 0.8),
        ),
      ),
      child: Row(
        children: [
          // Back button
          InkWell(
            key: const ValueKey('festival_detail_back_button'),
            borderRadius: BorderRadius.circular(20.0),
            onTap: () {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              } else {
                Navigator.of(context).pushReplacementNamed(AppRoutes.festivals);
              }
            },
            child: Container(
              padding: const EdgeInsets.all(7.0),
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: const Icon(
                Icons.chevron_left_rounded,
                size: 22.0,
                color: Color(0xFF1E293B),
              ),
            ),
          ),
          const SizedBox(width: 10.0),

          // Panchayat Post Logo
          Image.asset(
            AppAssets.panchayatLogo,
            height: 32.0,
            fit: BoxFit.contain,
          ),
          const SizedBox(width: 8.0),

          // Vertical Divider
          Container(height: 18.0, width: 1.2, color: const Color(0xFFCBD5E1)),
          const SizedBox(width: 8.0),

          // Page Title
          Expanded(
            child: Text(
              s.festivalDetailsTitle,
              key: const ValueKey('festival_detail_title'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1E293B),
              ),
            ),
          ),

          Flexible(
            fit: FlexFit.loose,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 165.0),
              child: const AccountPlanChip(compact: true),
            ),
          ),
          const SizedBox(width: 8.0),

          // User Profile Avatar
          GestureDetector(
            key: const ValueKey('festival_detail_profile_avatar'),
            onTap: () {
              Navigator.of(context).pushNamed(AppRoutes.profile);
            },
            child: Container(
              padding: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF7C3AED), width: 1.5),
              ),
              child: const CircleAvatar(
                radius: 16.0,
                backgroundColor: Color(0xFFEDE9FE),
                child: Icon(
                  Icons.person_rounded,
                  size: 18.0,
                  color: Color(0xFF7C3AED),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 2. Breadcrumb
  Widget _buildBreadcrumb(AppStrings s) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 5.0),
      decoration: BoxDecoration(
        color: const Color(0xFFF3E8FF),
        borderRadius: BorderRadius.circular(20.0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.home_rounded, size: 14.0, color: Color(0xFF7C3AED)),
          const SizedBox(width: 5.0),
          Flexible(
            child: Text(
              '${s.breadcrumbFestivals}  /  ${s.breadcrumbFestivalDetails}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF7C3AED),
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 3. Hero Celebration Banner
  Widget buildHeroBanner(BuildContext context, AppStrings s) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6D28D9).withValues(alpha: 0.24),
            blurRadius: 18.0,
            offset: const Offset(0, 8.0),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20.0),
        child: Stack(
          children: [
            // Background Gradient
            Positioned.fill(
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color(0xFF240046),
                      Color(0xFF3C096C),
                      Color(0xFF5A189A),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
              ),
            ),

            // Right side dancers artwork (without any baked-in text!)
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: isDesktopViewport(context) ? 340.0 : 210.0,
              child: ClipRRect(
                borderRadius: const BorderRadius.only(
                  topRight: Radius.circular(20.0),
                  bottomRight: Radius.circular(20.0),
                ),
                child:
                    (_currentFestival.heroBannerAsset?.isNotEmpty == true &&
                        !isVideoMediaUrl(_currentFestival.heroBannerAsset!))
                    ? _buildAdaptiveImage(
                        _currentFestival.heroBannerAsset!,
                        fit: BoxFit.cover,
                        alignment: Alignment.centerLeft,
                        fallback: const SizedBox(),
                      )
                    : const SizedBox(),
              ),
            ),

            // Left side dark gradient overlay for text readability
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      const Color(0xFF1B0033).withValues(alpha: 0.92),
                      const Color(0xFF240046).withValues(alpha: 0.70),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.55, 1.0],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                ),
              ),
            ),

            // Banner Content
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isDesktopViewport(context) ? 28.0 : 16.0,
                vertical: isDesktopViewport(context) ? 22.0 : 16.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Title: Festival Name
                  Text(
                    _currentFestival.name,
                    key: const ValueKey('festival_detail_hero_name'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24.0,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                    ),
                  ),

                  // Elegant cursive script: Celebration
                  Text(
                    'Celebration',
                    style: TextStyle(
                      color: const Color(0xFFFDE68A), // Golden Amber
                      fontSize: 22.0,
                      fontWeight: FontWeight.w700,
                      fontStyle: FontStyle.italic,
                      letterSpacing: 0.5,
                      shadows: [
                        Shadow(
                          color: Colors.black.withValues(alpha: 0.5),
                          blurRadius: 4.0,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6.0),

                  // Subtitle
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: isDesktopViewport(context) ? 480.0 : 240.0,
                    ),
                    child: Text(
                      _currentFestival.id == 'fest_featured_navratri' ||
                              _currentFestival.id == 'fest_navratri'
                          ? s.celebrateGarbaSubtitle
                          : (_currentFestival.description ??
                                s.celebrateGarbaSubtitle),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.92),
                        fontSize: 12.0,
                        height: 1.3,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10.0),

                  // Golden decorative divider
                  Container(
                    width: 220.0,
                    height: 1.2,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          const Color(0xFFFDE68A).withValues(alpha: 0.1),
                          const Color(0xFFFDE68A),
                          const Color(0xFFFDE68A).withValues(alpha: 0.1),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10.0),

                  // Metadata Badges Row: Date | Tag | Upcoming
                  Wrap(
                    spacing: 8.0,
                    runSpacing: 6.0,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      // Date
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.calendar_today_rounded,
                            size: 12.0,
                            color: Colors.white70,
                          ),
                          const SizedBox(width: 4.0),
                          Text(
                            _currentFestival.dateDisplay,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.0,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),

                      // Divider pipe
                      Text(
                        '|',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.5),
                        ),
                      ),

                      // Tag
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.label_outline_rounded,
                            size: 13.0,
                            color: Colors.white70,
                          ),
                          const SizedBox(width: 3.0),
                          Text(
                            _currentFestival.categoryName.isNotEmpty
                                ? _currentFestival.categoryName
                                : 'Festival',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.0,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),

                      // Upcoming Badge
                      if (_currentFestival.isUpcoming)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8.0,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7), // Warm yellow/amber
                            borderRadius: BorderRadius.circular(10.0),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: const [
                              Icon(
                                Icons.access_time_filled_rounded,
                                size: 11.0,
                                color: Color(0xFF92400E),
                              ),
                              SizedBox(width: 3.0),
                              Text(
                                'Upcoming',
                                style: TextStyle(
                                  color: Color(0xFF92400E),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14.0),

                  // Action Button: Explore Designs ->
                  Row(
                    children: [
                      // Explore Designs
                      Flexible(
                        child: ElevatedButton(
                          key: const ValueKey('explore_designs_button'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF7C3AED),
                            foregroundColor: Colors.white,
                            elevation: 3.0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12.0,
                              vertical: 8.0,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20.0),
                            ),
                          ),
                          onPressed: _scrollToPosterGrid,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: const [
                                Text(
                                  'Explore Designs',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.0,
                                  ),
                                ),
                                SizedBox(width: 4.0),
                                Icon(Icons.arrow_forward_rounded, size: 13.0),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 5. Create Festival Posts (2-Col Grid)
  Widget _buildPosterCollectionSection(BuildContext context, AppStrings s) {
    final templates = _getFilteredTemplates();

    return Column(
      key: _posterGridKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section Header & View All
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  Container(
                    width: 4.0,
                    height: 16.0,
                    decoration: BoxDecoration(
                      color: const Color(0xFF7C3AED),
                      borderRadius: BorderRadius.circular(2.0),
                    ),
                  ),
                  const SizedBox(width: 8.0),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            s.createFestivalPostsTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16.0,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                        ),
                        if (_isLoadingTemplates) ...[
                          const SizedBox(width: 8.0),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8.0,
                              vertical: 3.0,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF3E8FF),
                              borderRadius: BorderRadius.circular(12.0),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 11.0,
                                  height: 11.0,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.8,
                                    color: Color(0xFF7C3AED),
                                  ),
                                ),
                                SizedBox(width: 5.0),
                                Text(
                                  'Loading...',
                                  style: TextStyle(
                                    fontSize: 11.0,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF6D28D9),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8.0),
            InkWell(
              key: const ValueKey('view_all_posters_button'),
              onTap: () {
                setState(() {
                  _selectedStyleFilter = null; // Clear filter to view all
                });
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Showing all available festival templates'),
                    duration: Duration(seconds: 2),
                  ),
                );
              },
              child: Row(
                children: const [
                  Text(
                    'View All',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF6D28D9),
                    ),
                  ),
                  SizedBox(width: 2.0),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 13.0,
                    color: Color(0xFF6D28D9),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 3.0),

        // Subtitle
        Text(
          s.createFestivalPostsSubtitle,
          style: const TextStyle(fontSize: 12.0, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 12.0),

        // Keep every template card at the same 1.5:2 poster ratio.
        LayoutBuilder(
          builder: (context, constraints) {
            final columnCount = responsiveGridColumns(
              context,
              mobile: 2,
              desktop: 4,
              wideDesktop: 5,
            );
            const spacing = 10.0;
            final tileWidth =
                (constraints.maxWidth - (spacing * (columnCount - 1))) /
                columnCount;

            if (templates.isEmpty && _isLoadingTemplates) {
              return Wrap(
                key: const ValueKey('festival_templates_loader'),
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (var i = 0; i < columnCount; i++)
                    SizedBox(
                      width: tileWidth,
                      child: AspectRatio(
                        aspectRatio: 1.5 / 2.0,
                        child: _DetailTemplateSkeletonCard(showSpinner: i == 0),
                      ),
                    ),
                ],
              );
            }
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final template in templates)
                  SizedBox(
                    width: tileWidth,
                    child: AspectRatio(
                      aspectRatio: 1.5 / 2.0,
                      child: _buildPosterCard(context, template),
                    ),
                  ),
                if (_isLoadingTemplates)
                  for (var i = 0; i < 2; i++)
                    SizedBox(
                      key: i == 0
                          ? const ValueKey('festival_templates_more_loader')
                          : null,
                      width: tileWidth,
                      child: AspectRatio(
                        aspectRatio: 1.5 / 2.0,
                        child: _DetailTemplateSkeletonCard(showSpinner: i == 0),
                      ),
                    ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildPosterCard(
    BuildContext context,
    FestivalPosterTemplate template,
  ) {
    return RepaintBoundary(
      child: InkWell(
        key: ValueKey('poster_card_${template.id}'),
        borderRadius: BorderRadius.circular(14.0),
        onTap: () => _openPosterCustomization(context, template),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14.0),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14.0),
            child: Container(
              color: const Color(0xFFF8FAFC),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Full Uncropped Poster Graphic Asset (or Video Placeholder)
                  if (template.isVideo)
                    Positioned.fill(
                      child: Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xFF1E1B4B),
                              Color(0xFF4C1D95),
                              Color(0xFF7C3AED),
                            ],
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.6),
                                  width: 1.5,
                                ),
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 32,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Text(
                                'VIDEO • FRAME ONLY',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    Positioned.fill(
                      child: _buildAdaptiveImage(
                        template.imageAsset,
                        width: double.infinity,
                        height: double.infinity,
                        fit: BoxFit.contain,
                        cacheWidth: 420,
                        fallback: Container(
                          color: const Color(0xFFEDE9FE),
                          padding: const EdgeInsets.all(12.0),
                          alignment: Alignment.center,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.image_outlined,
                                size: 26.0,
                                color: Color(0xFF7C3AED),
                              ),
                              const SizedBox(height: 6.0),
                              Text(
                                template.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12.0,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF6D28D9),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  if (template.isLocked)
                    const Positioned(
                      top: 8.0,
                      right: 8.0,
                      child: VipLockBadge(compact: true),
                    ),

                  // If has recommended frame, show gold badge
                  if (template.recommendedFrameId != null &&
                      template.recommendedFrameId!.isNotEmpty)
                    Positioned(
                      top: 8.0,
                      left: 8.0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6.0,
                          vertical: 2.0,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD97706),
                          borderRadius: BorderRadius.circular(6.0),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.2),
                              blurRadius: 3,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.star_rounded,
                              size: 10,
                              color: Colors.white,
                            ),
                            SizedBox(width: 2),
                            Text(
                              'ભલામણ',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 9.0,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // Bottom right circular white button with purple forward arrow
                  Positioned(
                    bottom: 8.0,
                    right: 8.0,
                    child: Container(
                      width: 22.0,
                      height: 22.0,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.18),
                            blurRadius: 4.0,
                            offset: const Offset(0, 1.5),
                          ),
                        ],
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.arrow_forward_rounded,
                          size: 13.0,
                          color: Color(0xFF6D28D9),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Bottom Navigation Bar
  Widget _buildBottomNavBar(BuildContext context, AppStrings s) {
    return PanchayatBottomNavBar(
      selectedIndex: 0,
      uniqueId: _currentUser?.uniqueId,
      onTapOverride: (index) {
        if (index == 0) {
          Navigator.of(context)
              .pushNamedAndRemoveUntil(AppRoutes.festivals, (route) => false);
        } else if (index == 2) {
          showBuyFramesSheet(context, uniqueId: _currentUser?.uniqueId);
        } else if (index == 3) {
          Navigator.of(context).pushNamed(AppRoutes.myDesigns);
        } else if (index == 4) {
          Navigator.of(context).pushNamed(AppRoutes.profile);
        }
      },
    );
  }
}

class _CustomizerLifecycleHost extends StatefulWidget {
  const _CustomizerLifecycleHost({
    required this.onDispose,
    required this.child,
  });

  final VoidCallback onDispose;
  final Widget child;

  @override
  State<_CustomizerLifecycleHost> createState() =>
      _CustomizerLifecycleHostState();
}

class _CustomizerLifecycleHostState extends State<_CustomizerLifecycleHost> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Pulsing skeleton card shown while festival or subcategory templates load.
class _DetailTemplateSkeletonCard extends StatefulWidget {
  const _DetailTemplateSkeletonCard({this.showSpinner = true});

  final bool showSpinner;

  @override
  State<_DetailTemplateSkeletonCard> createState() =>
      _DetailTemplateSkeletonCardState();
}

class _DetailTemplateSkeletonCardState
    extends State<_DetailTemplateSkeletonCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final color = Color.lerp(
          const Color(0xFFF1F5F9),
          const Color(0xFFE2E8F0),
          _controller.value,
        )!;
        return Container(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(14.0),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          alignment: Alignment.center,
          child: child,
        );
      },
      child: widget.showSpinner
          ? const SizedBox(
              width: 24.0,
              height: 24.0,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: Color(0xFF7C3AED),
              ),
            )
          : null,
    );
  }
}
