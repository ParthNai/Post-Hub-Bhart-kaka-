import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:panchayat_post/core/constants/app_colors.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';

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
  late final http.Client _httpClient;
  bool _ownsHttpClient = false;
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

  Future<void> _loadGreetings() async {
    try {
      final base = AppConfigService.instance.serverBaseUrl.replaceAll(
        RegExp(r'/+$'),
        '',
      );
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

        final loaded = <_GreetingCategoryItem>[];
        for (final raw in list) {
          if (raw is! Map) continue;
          final id = (raw['id'] ?? raw['_id'] ?? '').toString();
          final name = (raw['greetingName'] ?? '').toString().trim();
          if (id.isEmpty || name.isEmpty) continue;

          final rawCards = await _getGreetingCards(base, id);
          final builtItems = await Future.wait(
            rawCards.map((card) => _buildGreetingImageItem(base, id, card)),
          );
          final images = builtItems.whereType<_GreetingImageItem>().toList();
          loaded.add(_GreetingCategoryItem(id: id, name: name, images: images));
        }

        if (mounted) {
          setState(() {
            _greetings = loaded;
            if (loaded.isNotEmpty &&
                !loaded.any((g) => g.id == _selectedGreetingId)) {
              final nonEmpty = loaded.where((g) => g.images.isNotEmpty);
              _selectedGreetingId = nonEmpty.isNotEmpty
                  ? nonEmpty.first.id
                  : loaded.first.id;
            }
            _isLoading = false;
          });
        }
        return;
      }
    } catch (e) {
      debugPrint('Failed to load greetings: $e');
    }
    if (mounted) {
      setState(() => _isLoading = false);
    }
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

    return Scaffold(
      backgroundColor: const Color(0xFFFCFCFD),
      appBar: AppBar(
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
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_greetings.isNotEmpty)
                    SizedBox(
                      height: 52.0,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16.0,
                          vertical: 8.0,
                        ),
                        itemCount: _greetings.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8.0),
                        itemBuilder: (context, index) {
                          final category = _greetings[index];
                          final id = category.id;
                          final label = category.name;
                          final selected = _selectedGreetingId == id;
                          return GestureDetector(
                            onTap: () =>
                                setState(() => _selectedGreetingId = id),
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
                            padding: const EdgeInsets.all(16.0),
                            itemCount: templates.length,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: responsiveGridColumns(
                                    context,
                                    mobile: 2,
                                    desktop: 4,
                                    wideDesktop: 5,
                                  ),
                                  crossAxisSpacing: 12.0,
                                  mainAxisSpacing: 12.0,
                                  childAspectRatio: 1.5 / 2.0,
                                ),
                            itemBuilder: (context, index) {
                              final item = templates[index];
                              return InkWell(
                                borderRadius: BorderRadius.circular(16.0),
                                onTap: () {
                                  final orderedImages = <_GreetingImageItem>[
                                    item.image,
                                    ...item.groupImages.where(
                                      (u) => u.url != item.image.url,
                                    ),
                                  ];
                                  final festivalItem = FestivalItem(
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
                                      for (
                                        var i = 0;
                                        i < orderedImages.length;
                                        i++
                                      )
                                        FestivalPosterTemplate(
                                          id:
                                              orderedImages[i]
                                                  .imageId
                                                  .isNotEmpty
                                              ? 'greeting_${item.greetingId}_${orderedImages[i].imageId}'
                                              : 'greeting_${item.greetingId}_$i',
                                          title: item.title,
                                          imageAsset: orderedImages[i].url,
                                          regions: orderedImages[i].regions,
                                          photoRegion:
                                              orderedImages[i].photoRegion,
                                          greetingId:
                                              orderedImages[i].greetingId,
                                          imageId: orderedImages[i].imageId,
                                          imageWidth:
                                              orderedImages[i].imageWidth,
                                          imageHeight:
                                              orderedImages[i].imageHeight,
                                        ),
                                    ],
                                  );
                                  Navigator.of(context).pushNamed(
                                    AppRoutes.festivalDetail,
                                    arguments: festivalItem,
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
                                    child: Image.network(
                                      item.image.url,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, _, _) => const Center(
                                        child: Icon(
                                          Icons.image_not_supported_outlined,
                                          color: Color(0xFF94A3B8),
                                        ),
                                      ),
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
    );
  }
}
