import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:panchayat_post/core/constants/app_colors.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _GreetingImageItem {
  const _GreetingImageItem({
    required this.url,
    required this.greetingId,
    required this.imageId,
    this.regions,
    this.photoRegion,
    this.imageWidth,
    this.imageHeight,
  });

  final String url;
  final String greetingId;
  final String imageId;
  final List<dynamic>? regions;
  final Map<String, dynamic>? photoRegion;
  final double? imageWidth;
  final double? imageHeight;
}

class _GreetingCategoryItem {
  const _GreetingCategoryItem({
    required this.id,
    required this.name,
    required this.images,
  });

  final String id;
  final String name;
  final List<_GreetingImageItem> images;
}

/// Displays Greeting categories from Admin (`/adminapi/greetings`)
/// and all greeting poster templates for each sub-option.
class GreetingsScreen extends StatefulWidget {
  const GreetingsScreen({super.key, this.httpClient, this.authTokenProvider});

  @visibleForTesting
  final http.Client? httpClient;
  @visibleForTesting
  final Future<String?> Function()? authTokenProvider;

  @override
  State<GreetingsScreen> createState() => _GreetingsScreenState();
}

class _GreetingsScreenState extends State<GreetingsScreen> {
  static final Map<String, List<_GreetingCategoryItem>> _memoryCache = {};
  late final http.Client _httpClient;
  bool _ownsHttpClient = false;
  int _selectedDesktopTemplateIndex = 0;
  bool _isLoading = true;
  String _selectedGreetingId = '';
  List<_GreetingCategoryItem> _greetings = const [];

  @override
  void initState() {
    super.initState();
    _httpClient = widget.httpClient ?? http.Client();
    _ownsHttpClient = widget.httpClient == null;
    _loadGreetings();
  }

  @override
  void dispose() {
    if (_ownsHttpClient) _httpClient.close();
    super.dispose();
  }

  List<Map<String, dynamic>> _extractCardMaps(dynamic value) {
    if (value is List) {
      return value
          .map((item) {
            if (item is Map) return Map<String, dynamic>.from(item);
            if (item is String && item.trim().isNotEmpty) {
              return <String, dynamic>{'path': item};
            }
            return null;
          })
          .whereType<Map<String, dynamic>>()
          .toList();
    }
    if (value is! Map) return const [];

    final map = Map<String, dynamic>.from(value);
    for (final key in const [
      'data',
      'greetings',
      'images',
      'templates',
      'results',
    ]) {
      final nested = map[key];
      if (nested is List) return _extractCardMaps(nested);
      if (nested is Map) {
        final nestedCards = _extractCardMaps(nested);
        if (nestedCards.isNotEmpty) return nestedCards;
      }
    }
    if (map['path'] != null || map['image'] != null || map['url'] != null) {
      return [map];
    }
    return const [];
  }

  Future<Map<String, String>> _apiHeaders() async {
    final token =
        (await widget.authTokenProvider?.call() ??
                await SessionService().getAuthToken())
            ?.replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '')
            .trim();
    return {
      'Accept': 'application/json',
      'Cache-Control': 'no-cache, no-store, must-revalidate',
      'Pragma': 'no-cache',
      if (token != null && token.isNotEmpty && !token.startsWith('session_'))
        'Authorization': 'Bearer $token',
    };
  }

  Future<List<Map<String, dynamic>>> _getGreetingCards(
    String base,
    String greetingId,
  ) async {
    final apiUri = Uri.parse('$base/api/greetings')
        .replace(queryParameters: {'id': greetingId});
    try {
      final response = await _httpClient
          .get(apiUri, headers: await _apiHeaders())
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final cards = _extractCardMaps(jsonDecode(response.body));
        if (cards.isNotEmpty) return cards;
      } else {
        debugPrint(
          'Greeting cards API returned HTTP ${response.statusCode}; using the admin image list.',
        );
      }
    } catch (error) {
      debugPrint(
        'Greeting cards API request failed; using the admin image list: $error',
      );
    }

    final legacyUri = Uri.parse(
      '$base/adminapi/greetings/getimages?id=$greetingId',
    );
    final response = await _httpClient
        .get(
          legacyUri,
          headers: const {
            'Accept': 'application/json',
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
          },
        )
        .timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) {
      debugPrint(
        'Admin greeting image list returned HTTP ${response.statusCode}.',
      );
      return const [];
    }
    return _extractCardMaps(jsonDecode(response.body));
  }

  Map<String, dynamic>? _findImageEditorCard(
    dynamic value,
    String imageId,
    String imagePath,
  ) {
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
      final hasRegionData =
          map.containsKey('regions') || map.containsKey('photoRegion');
      final candidatePath = (map['path'] ?? map['image'] ?? map['url'])
          ?.toString()
          .trim();
      final matchesId = imageId.isNotEmpty && candidateId == imageId;
      final matchesPath =
          imagePath.isNotEmpty &&
          candidatePath != null &&
          _normalizeMediaPath(candidatePath) == _normalizeMediaPath(imagePath);
      if (hasRegionData && (matchesId || matchesPath)) return map;

      for (final child in map.values) {
        final match = visit(child);
        if (match != null) return match;
      }
      return null;
    }

    return visit(value);
  }

  String _normalizeMediaPath(String path) {
    final uri = Uri.tryParse(path.trim());
    return (uri?.path ?? path.trim()).replaceFirst(RegExp(r'^/+'), '');
  }

  Future<Map<String, dynamic>?> _fetchImageEditorCard(
    String base,
    String greetingId,
    String imageId,
    String imagePath,
  ) async {
    final uri = Uri.parse('$base/api/imageeditor').replace(
      queryParameters: {
        'greetingId': greetingId,
        if (imageId.isNotEmpty) 'imageId': imageId,
      },
    );
    final token =
        (await widget.authTokenProvider?.call() ??
                await SessionService().getAuthToken())
            ?.replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '')
            .trim();
    final hasJwt =
        token != null && token.isNotEmpty && !token.startsWith('session_');
    Future<http.Response> sendReq(String? authVal) {
      return _httpClient
          .get(
            uri,
            headers: {
              'Accept': 'application/json',
              'Cache-Control': 'no-cache, no-store, must-revalidate',
              'Pragma': 'no-cache',
              if (authVal != null && authVal.isNotEmpty)
                'Authorization': authVal,
            },
          )
          .timeout(const Duration(seconds: 6));
    }

    var response = await sendReq(hasJwt ? 'Bearer $token' : null);
    if ((response.statusCode == 401 || response.statusCode == 400) && hasJwt) {
      response = await sendReq(token);
    }
    if (response.statusCode != 200) {
      debugPrint(
        'Greeting image editor returned HTTP ${response.statusCode} for $imageId.',
      );
      return null;
    }
    return _findImageEditorCard(jsonDecode(response.body), imageId, imagePath);
  }

  List<dynamic>? _decodeRegionList(dynamic raw) {
    if (raw is List) return List<dynamic>.from(raw);
    if (raw is String && raw.trim().startsWith('[')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          return List<dynamic>.from(decoded);
        }
      } catch (_) {}
    }
    return null;
  }

  Map<String, dynamic>? _decodeRegionMap(dynamic raw) {
    if (raw is Map && raw.isNotEmpty) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map && decoded.isNotEmpty) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }
    return null;
  }

  double? _parseDimension(dynamic raw) {
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw?.toString().trim() ?? '');
  }

  Future<_GreetingImageItem?> _buildGreetingImageItem(
    String base,
    String fallbackGreetingId,
    Map<String, dynamic> card,
  ) async {
    final imageId = (card['_id'] ?? card['imageId'] ?? card['id'] ?? '')
        .toString()
        .trim();
    final greetingId = (card['greetingId'] ?? fallbackGreetingId)
        .toString()
        .trim();

    final path = (card['path'] ?? card['image'] ?? card['url'] ?? '')
        .toString()
        .trim();
    Map<String, dynamic>? editorCard;
    final cardRegions = _decodeRegionList(card['regions']);
    final cardPhotoRegion = _decodeRegionMap(card['photoRegion']);
    final explicitlyHasNoRegions =
        card.containsKey('regions') &&
        cardRegions?.isEmpty == true &&
        cardPhotoRegion == null;
    if (!explicitlyHasNoRegions &&
        (cardRegions == null || cardPhotoRegion == null) &&
        path.isNotEmpty) {
      editorCard = await _fetchImageEditorCard(base, greetingId, imageId, path);
    }

    final resolved = AppConfigService.instance.resolveMediaUrl(path);
    if (resolved.isEmpty) return null;

    final rawReg = card['regions'] ?? editorCard?['regions'];
    final regions =
        _decodeRegionList(rawReg) ?? _decodeRegionList(editorCard?['regions']);
    final rawPhotoReg = card['photoRegion'] ?? editorCard?['photoRegion'];
    final photoRegion =
        _decodeRegionMap(rawPhotoReg) ??
        _decodeRegionMap(editorCard?['photoRegion']);
    final imageWidth =
        _parseDimension(card['imageWidth']) ??
        _parseDimension(card['width']) ??
        _parseDimension(editorCard?['imageWidth']) ??
        _parseDimension(editorCard?['width']);
    final imageHeight =
        _parseDimension(card['imageHeight']) ??
        _parseDimension(card['height']) ??
        _parseDimension(editorCard?['imageHeight']) ??
        _parseDimension(editorCard?['height']);
    final resolvedImageId = imageId.isNotEmpty
        ? imageId
        : (editorCard?['_id'] ?? editorCard?['imageId'] ?? editorCard?['id'])
                  ?.toString()
                  .trim() ??
              '';

    return _GreetingImageItem(
      url: resolved,
      greetingId: greetingId,
      imageId: resolvedImageId,
      regions: regions,
      photoRegion: photoRegion,
      imageWidth: imageWidth,
      imageHeight: imageHeight,
    );
  }

  void _applyLoadedGreetings(List<_GreetingCategoryItem> loaded) {
    if (!mounted) return;
    setState(() {
      _greetings = loaded;
      if (loaded.isNotEmpty &&
          !loaded.any((g) => g.id == _selectedGreetingId)) {
        final nonEmpty = loaded.where((g) => g.images.isNotEmpty);
        _selectedGreetingId =
            nonEmpty.isNotEmpty ? nonEmpty.first.id : loaded.first.id;
      }
      _isLoading = false;
    });
  }

  Future<void> _loadGreetings() async {
    final base = AppConfigService.instance.serverBaseUrl.replaceAll(
      RegExp(r'/+$'),
      '',
    );
    final useCache = widget.httpClient == null;
    if (useCache) {
      final cachedMem = _memoryCache[base];
      if (cachedMem != null && cachedMem.isNotEmpty) {
        _applyLoadedGreetings(cachedMem);
      } else {
        try {
          final prefs = await SharedPreferences.getInstance();
          final rawCached = prefs.getString('posthub_greetings_cache_$base');
          if (rawCached != null && rawCached.isNotEmpty) {
            final list = jsonDecode(rawCached);
            if (list is List) {
              final restored = list
                  .whereType<Map>()
                  .map((m) {
                    final imgs = (m['images'] as List? ?? const [])
                        .whereType<Map>()
                        .map(
                          (im) => _GreetingImageItem(
                            url: im['url']?.toString() ?? '',
                            greetingId: im['greetingId']?.toString() ?? '',
                            imageId: im['imageId']?.toString() ?? '',
                            regions: im['regions'] as List<dynamic>?,
                            photoRegion: im['photoRegion'] is Map
                                ? Map<String, dynamic>.from(
                                    im['photoRegion'] as Map,
                                  )
                                : null,
                            imageWidth: (im['imageWidth'] as num?)?.toDouble(),
                            imageHeight:
                                (im['imageHeight'] as num?)?.toDouble(),
                          ),
                        )
                        .where((im) => im.url.isNotEmpty)
                        .toList();
                    return _GreetingCategoryItem(
                      id: m['id']?.toString() ?? '',
                      name: m['name']?.toString() ?? '',
                      images: imgs,
                    );
                  })
                  .where((c) => c.id.isNotEmpty && c.name.isNotEmpty)
                  .toList();
              if (restored.isNotEmpty) {
                _memoryCache[base] = restored;
                _applyLoadedGreetings(restored);
              }
            }
          }
        } catch (_) {}
      }
    }

    try {
      final res = await _httpClient
          .get(
            Uri.parse('$base/adminapi/greetings'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final list = decoded is Map && decoded['data'] is List
            ? decoded['data'] as List
            : const [];

        final entries = <({String id, String name})>[];
        for (final raw in list) {
          if (raw is! Map) continue;
          final id = (raw['id'] ?? raw['_id'] ?? '').toString();
          final name = (raw['greetingName'] ?? '').toString().trim();
          if (id.isNotEmpty && name.isNotEmpty) {
            entries.add((id: id, name: name));
          }
        }

        // Fetch all greeting category card lists in parallel instead of sequentially.
        final loaded = await Future.wait(
          entries.map((entry) async {
            final rawCards = await _getGreetingCards(base, entry.id);
            final builtItems = await Future.wait(
              rawCards.map(
                (card) => _buildGreetingImageItem(base, entry.id, card),
              ),
            );
            final images = builtItems.whereType<_GreetingImageItem>().toList();
            return _GreetingCategoryItem(
              id: entry.id,
              name: entry.name,
              images: images,
            );
          }),
        );

        if (useCache) {
          _memoryCache[base] = loaded;
          try {
            final prefs = await SharedPreferences.getInstance();
            final serialized = loaded
                .map(
                  (c) => {
                    'id': c.id,
                    'name': c.name,
                    'images': c.images
                        .map(
                          (im) => {
                            'url': im.url,
                            'greetingId': im.greetingId,
                            'imageId': im.imageId,
                            'regions': im.regions,
                            'photoRegion': im.photoRegion,
                            'imageWidth': im.imageWidth,
                            'imageHeight': im.imageHeight,
                          },
                        )
                        .toList(),
                  },
                )
                .toList();
            await prefs.setString(
              'posthub_greetings_cache_$base',
              jsonEncode(serialized),
            );
          } catch (_) {}
        }

        _applyLoadedGreetings(loaded);
        return;
      }
    } catch (e) {
      debugPrint('Failed to load greetings: $e');
    }
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  FestivalItem _buildGreetingFestivalItem(
    ({
      String greetingId,
      String title,
      _GreetingImageItem image,
      List<_GreetingImageItem> groupImages,
    }) item,
  ) {
    final orderedImages = <_GreetingImageItem>[
      item.image,
      ...item.groupImages.where((u) => u.url != item.image.url),
    ];
    return FestivalItem(
      id: 'greeting_${item.greetingId}',
      greetingId: item.image.greetingId,
      name: item.title,
      nameGu: item.title,
      nameHi: item.title,
      dateDisplay: 'Greeting',
      category: 'greetings',
      categoryName: 'Greetings',
      imageAsset: item.image.url,
      isEditable: true,
      templateCount: orderedImages.length,
      posterTemplates: [
        for (var i = 0; i < orderedImages.length; i++)
          FestivalPosterTemplate(
            id: orderedImages[i].imageId.isNotEmpty
                ? 'greeting_${item.greetingId}_${orderedImages[i].imageId}'
                : 'greeting_${item.greetingId}_$i',
            title: item.title,
            imageAsset: orderedImages[i].url,
            regions: orderedImages[i].regions,
            photoRegion: orderedImages[i].photoRegion,
            greetingId: orderedImages[i].greetingId,
            imageId: orderedImages[i].imageId,
            imageWidth: orderedImages[i].imageWidth,
            imageHeight: orderedImages[i].imageHeight,
          ),
      ],
    );
  }

  void _openDesktopGreetingEditor(
    ({
      String greetingId,
      String title,
      _GreetingImageItem image,
      List<_GreetingImageItem> groupImages,
    }) item,
  ) {
    Navigator.of(context).pushNamed(
      AppRoutes.festivalDetail,
      arguments: <String, dynamic>{
        'title': item.title,
        'imageAsset': item.image.url,
        'mediaType': 'image',
        'isEditable': true,
        'autoOpenFirstTemplate': true,
        'greetingId': item.image.greetingId,
        'imageId': item.image.imageId,
        'festival': _buildGreetingFestivalItem(item),
        if (item.image.regions != null) 'regions': item.image.regions,
        if (item.image.photoRegion != null)
          'photoRegion': item.image.photoRegion,
        if (item.image.imageWidth != null) 'imageWidth': item.image.imageWidth,
        if (item.image.imageHeight != null)
          'imageHeight': item.image.imageHeight,
      },
    );
  }

  Widget _buildGreetingNetworkImage(
    String url, {
    required BoxFit fit,
    int? cacheWidth,
    double errorIconSize = 24.0,
  }) {
    return Image.network(
      url,
      fit: fit,
      cacheWidth: kIsWeb ? null : cacheWidth,
      gaplessPlayback: true,
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) return child;
        return const ColoredBox(
          color: Color(0xFFF1F5F9),
          child: Center(
            child: SizedBox(
              width: 20.0,
              height: 20.0,
              child: CircularProgressIndicator(
                strokeWidth: 2.0,
                color: Color(0xFF7C3AED),
              ),
            ),
          ),
        );
      },
      errorBuilder: (_, _, _) => Center(
        child: Icon(
          Icons.image_not_supported_outlined,
          size: errorIconSize,
          color: const Color(0xFF94A3B8),
        ),
      ),
    );
  }

  Widget _buildDesktopGreetingsBody(
    BuildContext context,
    List<({
      String greetingId,
      String title,
      _GreetingImageItem image,
      List<_GreetingImageItem> groupImages,
    })> templates,
  ) {
    final safeIdx = templates.isEmpty
        ? 0
        : _selectedDesktopTemplateIndex.clamp(0, templates.length - 1);
    final selectedItem = templates.isNotEmpty ? templates[safeIdx] : null;

    return DesktopStudioWorkspace(
      controlsFirst: true,
      useFloatingCards: true,
      sidebarWidth: 480.0,
      controlsPane: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16.0, 14.0, 16.0, 10.0),
            child: Row(
              children: [
                if (Navigator.of(context).canPop()) ...[
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded, size: 20.0),
                    tooltip: 'Back',
                  ),
                  const SizedBox(width: 4.0),
                ],
                const Expanded(
                  child: Text(
                    'Greetings',
                    style: TextStyle(
                      fontSize: 18.0,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textNavy,
                    ),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: selectedItem == null
                      ? null
                      : () => _openDesktopGreetingEditor(selectedItem),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6D28D9),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18.0),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12.0,
                      vertical: 8.0,
                    ),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 15.0),
                  label: const Text(
                    'Download',
                    style: TextStyle(fontSize: 12.0, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 6.0),
                OutlinedButton.icon(
                  onPressed: selectedItem == null
                      ? null
                      : () => _openDesktopGreetingEditor(selectedItem),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF4F46E5),
                    side: const BorderSide(color: Color(0xFFC7D2FE)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18.0),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10.0,
                      vertical: 8.0,
                    ),
                  ),
                  icon: const Icon(Icons.share_rounded, size: 15.0),
                  label: const Text(
                    'Share',
                    style: TextStyle(fontSize: 12.0, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          if (_greetings.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16.0, 2.0, 16.0, 10.0),
              child: Wrap(
                spacing: 8.0,
                runSpacing: 8.0,
                children: _greetings.map((category) {
                  final id = category.id;
                  final selected = _selectedGreetingId == id;
                  return MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () => setState(() {
                        _selectedGreetingId = id;
                        _selectedDesktopTemplateIndex = 0;
                      }),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14.0,
                          vertical: 7.0,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? const Color(0xFF6D28D9)
                              : const Color(0xFFF3E8FF),
                          borderRadius: BorderRadius.circular(20.0),
                        ),
                        child: Text(
                          category.name,
                          style: TextStyle(
                            fontSize: 12.0,
                            fontWeight: FontWeight.w700,
                            color: selected
                                ? Colors.white
                                : const Color(0xFF4C1D95),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          Expanded(
            child: templates.isEmpty
                ? const Center(
                    child: Text(
                      'No greeting templates uploaded yet.',
                      style: TextStyle(
                        fontSize: 14.0,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16.0, 4.0, 16.0, 12.0),
                    itemCount: templates.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 12.0,
                          mainAxisSpacing: 12.0,
                          childAspectRatio: 0.85,
                        ),
                    itemBuilder: (context, index) {
                      final item = templates[index];
                      final isSelected = index == safeIdx;
                      return InkWell(
                        borderRadius: BorderRadius.circular(14.0),
                        onTap: () => setState(
                          () => _selectedDesktopTemplateIndex = index,
                        ),
                        onDoubleTap: () => _openDesktopGreetingEditor(item),
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(14.0),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF6D28D9)
                                  : const Color(0xFFE2E8F0),
                              width: isSelected ? 2.2 : 1.0,
                            ),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12.0),
                                child: _buildGreetingNetworkImage(
                                  item.image.url,
                                  fit: BoxFit.cover,
                                  cacheWidth: 420,
                                ),
                              ),
                              if (isSelected)
                                Positioned(
                                  right: 8.0,
                                  bottom: 8.0,
                                  child: InkWell(
                                    onTap: () =>
                                        _openDesktopGreetingEditor(item),
                                    borderRadius: BorderRadius.circular(14.0),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8.0,
                                        vertical: 4.0,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF6D28D9),
                                        borderRadius: BorderRadius.circular(
                                          14.0,
                                        ),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.add_a_photo_outlined,
                                            size: 12.0,
                                            color: Colors.white,
                                          ),
                                          SizedBox(width: 4.0),
                                          Text(
                                            'Edit',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ],
                                      ),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 14.0),
            child: SizedBox(
              height: 46.0,
              child: FilledButton.icon(
                onPressed: selectedItem == null
                    ? null
                    : () => _openDesktopGreetingEditor(selectedItem),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF7C3AED),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14.0),
                  ),
                ),
                icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                label: const Text(
                  'Generate Design',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                ),
              ),
            ),
          ),
        ],
      ),
      canvasPane: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.visibility_outlined,
                size: 18.0,
                color: Color(0xFF4F46E5),
              ),
              const SizedBox(width: 8.0),
              const Expanded(
                child: Text(
                  'Live Preview',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    setState(() => _selectedDesktopTemplateIndex = 0),
                icon: const Icon(Icons.refresh_rounded, size: 16.0),
                label: const Text(
                  'Reset',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF4338CA),
                  side: const BorderSide(color: Color(0xFFC7D2FE)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18.0),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12.0,
                    vertical: 8.0,
                  ),
                ),
              ),
              if (selectedItem != null) ...[
                const SizedBox(width: 8.0),
                FilledButton.icon(
                  onPressed: () => _openDesktopGreetingEditor(selectedItem),
                  icon: const Icon(Icons.add_a_photo_outlined, size: 15.0),
                  label: const Text(
                    'Add Photo & Edit',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF6D28D9),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18.0),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12.0,
                      vertical: 8.0,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12.0),
          Expanded(
            child: selectedItem == null
                ? const Center(
                    child: Text(
                      'Select a greeting template to preview',
                      style: TextStyle(
                        fontSize: 14.0,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  )
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460.0),
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(18.0),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18.0),
                          child: _buildGreetingNetworkImage(
                            selectedItem.image.url,
                            fit: BoxFit.contain,
                            cacheWidth: 720,
                            errorIconSize: 48,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleGroups = _greetings
        .where((g) => g.id == _selectedGreetingId)
        .toList();

    final templates =
        <
          ({
            String greetingId,
            String title,
            _GreetingImageItem image,
            List<_GreetingImageItem> groupImages,
          })
        >[];
    for (final g in visibleGroups) {
      for (final img in g.images) {
        templates.add((
          greetingId: g.id,
          title: g.name,
          image: img,
          groupImages: g.images,
        ));
      }
    }

    final isDesktop = isDesktopViewport(context);

    return Scaffold(
      backgroundColor: const Color(0xFFF3F5FB),
      appBar: isDesktop
          ? null
          : AppBar(
              backgroundColor: Colors.white,
              elevation: 0.5,
              foregroundColor: AppColors.textNavy,
              title: const Text(
                'Greetings',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
              ),
            ),
      body: DesktopNavigationShell(
        selectedIndex: -1,
        activeRouteName: AppRoutes.greetings,
        topBar: isDesktop
            ? const DesktopTopHeaderBar(
                title: 'Greetings',
                subtitle: 'Daily wishes, quotes & community greeting templates',
              )
            : null,
        body: isDesktop
            ? (_isLoading
                ? const Center(child: CircularProgressIndicator())
                : _buildDesktopGreetingsBody(context, templates))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _isLoading
                        ? const Center(child: CircularProgressIndicator())
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                        if (_greetings.isNotEmpty)
                          if (isDesktop)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                20.0,
                                16.0,
                                20.0,
                                4.0,
                              ),
                              child: Wrap(
                                spacing: 8.0,
                                runSpacing: 8.0,
                                children: _greetings.map((category) {
                                  final id = category.id;
                                  final selected = _selectedGreetingId == id;
                                  return MouseRegion(
                                    cursor: SystemMouseCursors.click,
                                    child: GestureDetector(
                                      onTap: () => setState(
                                        () => _selectedGreetingId = id,
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16.0,
                                          vertical: 8.0,
                                        ),
                                        decoration: BoxDecoration(
                                          color: selected
                                              ? const Color(0xFF6D28D9)
                                              : const Color(0xFFF3E8FF),
                                          borderRadius: BorderRadius.circular(
                                            20.0,
                                          ),
                                        ),
                                        child: Text(
                                          category.name,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: selected
                                                ? Colors.white
                                                : const Color(0xFF4C1D95),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            )
                          else
                            SizedBox(
                              height: 52.0,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16.0,
                                  vertical: 8.0,
                                ),
                                itemCount: _greetings.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 8.0),
                                itemBuilder: (context, index) {
                                  final category = _greetings[index];
                                  final id = category.id;
                                  final label = category.name;
                                  final selected = _selectedGreetingId == id;
                                  return GestureDetector(
                                    onTap: () => setState(
                                      () => _selectedGreetingId = id,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14.0,
                                        vertical: 7.0,
                                      ),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? const Color(0xFF6D28D9)
                                            : const Color(0xFFF3E8FF),
                                        borderRadius: BorderRadius.circular(
                                          20.0,
                                        ),
                                      ),
                                      child: Text(
                                        label,
                                        style: TextStyle(
                                          fontSize: 12.0,
                                          fontWeight: FontWeight.w700,
                                          color: selected
                                              ? Colors.white
                                              : const Color(0xFF4C1D95),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                        Expanded(
                          child: templates.isEmpty
                              ? const Center(
                                  child: Text(
                                    'No greeting templates uploaded yet.',
                                    style: TextStyle(
                                      fontSize: 14.0,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                )
                              : GridView.builder(
                                  padding: EdgeInsets.all(
                                    isDesktop ? 20.0 : 16.0,
                                  ),
                                  itemCount: templates.length,
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: responsiveGridColumns(
                                          context,
                                          mobile: 2,
                                          desktop: 4,
                                          wideDesktop: 5,
                                        ),
                                        crossAxisSpacing: isDesktop
                                            ? 16.0
                                            : 12.0,
                                        mainAxisSpacing: isDesktop
                                            ? 16.0
                                            : 12.0,
                                        childAspectRatio: 1.5 / 2.0,
                                      ),
                            itemBuilder: (context, index) {
                              final item = templates[index];
                              return InkWell(
                                borderRadius: BorderRadius.circular(16.0),
                                onTap: () {
                                  Navigator.of(context).pushNamed(
                                    AppRoutes.festivalDetail,
                                    arguments: _buildGreetingFestivalItem(item),
                                  );
                                },
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(16.0),
                                    border: Border.all(
                                      color: const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(16.0),
                                    child: _buildGreetingNetworkImage(
                                      item.image.url,
                                      fit: BoxFit.contain,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
