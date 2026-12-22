import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';
import 'package:panchayat_post/features/subscription/data/subscription_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HomeContentException implements Exception {
  const HomeContentException(this.message);

  final String message;

  @override
  String toString() => message;
}

class HomeContentService {
  HomeContentService({required this.sessionService, http.Client? httpClient})
    : _httpClient = httpClient ?? http.Client(),
      _ownsClient = httpClient == null,
      _cacheResponses = httpClient == null;

  static final Map<String, _HomeContentCacheEntry> _memoryCache = {};
  final SessionService sessionService;
  final http.Client _httpClient;
  final bool _ownsClient;
  final bool _cacheResponses;

  Future<HomeExploreContent?> loadCached() async {
    if (!_cacheResponses) return null;
    final userId = await sessionService.getUserId();
    final baseUrl = AppConfigService.instance.serverBaseUrl.replaceAll(
      RegExp(r'/+$'),
      '',
    );
    final cacheKey = '$baseUrl:${userId ?? ''}';
    final mem = _memoryCache[cacheKey];
    if (mem != null) return mem.content;

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('posthub_explore_cache_$cacheKey');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final content = HomeExploreContent.fromApiResponse(decoded);
          _memoryCache[cacheKey] = _HomeContentCacheEntry(
            cachedAt: DateTime.fromMillisecondsSinceEpoch(0),
            content: content,
          );
          return content;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<HomeExploreContent> load({bool forceRefresh = false}) async {
    final token = await sessionService.getAuthToken();
    final userId = await sessionService.getUserId();
    final baseUrl = AppConfigService.instance.serverBaseUrl.replaceAll(
      RegExp(r'/+$'),
      '',
    );
    final cacheKey = '$baseUrl:${userId ?? ''}';
    final cached = _memoryCache[cacheKey];
    if (!forceRefresh &&
        _cacheResponses &&
        cached != null &&
        DateTime.now().difference(cached.cachedAt) <
            const Duration(minutes: 3)) {
      return cached.content;
    }

    final headers = <String, String>{'Accept': 'application/json'};
    if (token != null && token.trim().isNotEmpty) {
      headers['Authorization'] = token;
    }

    final candidateBases = _cacheResponses
        ? <String>{
            baseUrl,
            ...AppConfigService.instance.candidateUrls.map(
              (u) => u.replaceAll(RegExp(r'/+$'), ''),
            ),
          }.toList()
        : <String>[baseUrl];

    http.Response? response;
    HomeContentException? lastNetworkError;
    for (final candidateBase in candidateBases) {
      final uri = Uri.parse('$candidateBase/api/explore');
      try {
        response = await _httpClient
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 12));
        lastNetworkError = null;
        break;
      } on TimeoutException {
        lastNetworkError = const HomeContentException(
          'The admin content request timed out. Check your connection and try again.',
        );
      } on http.ClientException {
        lastNetworkError = const HomeContentException(
          'Could not connect to the server. Check your connection and try again.',
        );
      }
    }
    if (response == null) {
      throw lastNetworkError ??
          const HomeContentException(
            'Could not connect to the server. Check your connection and try again.',
          );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = _readErrorMessage(response.body);
      throw HomeContentException(
        message ??
            'Could not load admin content (HTTP ${response.statusCode}).',
      );
    }

    late final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const HomeContentException(
        'The server returned an invalid admin content response.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const HomeContentException(
        'The server returned an invalid admin content response.',
      );
    }

    try {
      final content = HomeExploreContent.fromApiResponse(decoded);
      if (_cacheResponses) {
        final responseBody = response.body;
        _memoryCache[cacheKey] = _HomeContentCacheEntry(
          cachedAt: DateTime.now(),
          content: content,
        );
        unawaited(() async {
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(
              'posthub_explore_cache_$cacheKey',
              responseBody,
            );
          } catch (_) {}
        }());
      }
      return content;
    } on FormatException catch (error) {
      throw HomeContentException(
        'The server returned incomplete admin content: ${error.message}',
      );
    }
  }

  String? _readErrorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final message = decoded['message'];
        if (message is String && message.trim().isNotEmpty) {
          return message.trim();
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  void dispose() {
    if (_ownsClient) _httpClient.close();
  }
}

class _HomeContentCacheEntry {
  const _HomeContentCacheEntry({required this.cachedAt, required this.content});

  final DateTime cachedAt;
  final HomeExploreContent content;
}

class HomeExploreContent {
  const HomeExploreContent({
    required this.templates,
    required this.festivals,
    this.subcategories = const [],
    this.heroAds = const [],
    this.homeGreetings = const [],
    this.showHomeGreetingsFirst = false,
    this.blocked = false,
    this.blockReason,
  });

  final List<HomeContentTemplate> templates;
  final List<HomeContentFestival> festivals;
  final List<HomeSubcategorySection> subcategories;
  final List<HomeHeroAd> heroAds;
  final List<HomeGreetingSection> homeGreetings;
  final bool showHomeGreetingsFirst;
  final bool blocked;
  final String? blockReason;

  factory HomeExploreContent.fromApiResponse(Map<String, dynamic> response) {
    final data = response['data'];
    if (data is! Map<String, dynamic>) {
      throw const FormatException('missing data object');
    }

    final status = SubscriptionService.instance.updateFromMap(
      data['accountStatus'] ?? response['accountStatus'],
    );
    final isBlocked =
        data['blocked'] == true ||
        response['blocked'] == true ||
        (status?.blocked == true);
    final reason = (data['blockReason'] ?? response['blockReason'])?.toString();

    if (isBlocked) {
      return HomeExploreContent(
        templates: const [],
        festivals: const [],
        subcategories: const [],
        heroAds: const [],
        homeGreetings: const [],
        showHomeGreetingsFirst: false,
        blocked: true,
        blockReason: reason,
      );
    }

    return HomeExploreContent(
      templates: _parseTemplates(data['subCategories']),
      festivals: _parseFestivals(data['upComingFestivals']),
      subcategories: _parseSubcategorySections(data['subCategories']),
      heroAds: _parseHeroAds(data['heroAds']),
      homeGreetings: _parseHomeGreetings(data['greetings']),
      showHomeGreetingsFirst:
          data['showHomeGreetingsFirst'] == true ||
          response['showHomeGreetingsFirst'] == true,
      blocked: false,
      blockReason: reason,
    );
  }

  static List<HomeGreetingSection> _parseHomeGreetings(Object? value) {
    if (value is! List) return const [];
    final sections = <HomeGreetingSection>[];
    for (final item in value) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      if (map.containsKey('status') && map['status'] == false) continue;
      if (map.containsKey('isHomePage') && map['isHomePage'] == false) continue;
      final greetingId = (map['_id'] ?? map['id'] ?? '').toString().trim();
      final title =
          (map['greetingName'] ?? map['name'] ?? map['title'] ?? 'Greeting')
              .toString()
              .trim();
      final parentRegions = _parseRegionList(map['regions']);
      final parentPhotoRegion = _parseRegionMap(map['photoRegion']);
      final rawImages = map['images'];
      final cards = <HomeGreetingCard>[];
      if (rawImages is List) {
        for (final img in rawImages) {
          String rawPath = '';
          String imageId = '';
          List<dynamic>? regions = parentRegions;
          Map<String, dynamic>? photoRegion = parentPhotoRegion;
          String? recFrame;
          double? imageWidth;
          double? imageHeight;
          if (img is String) {
            rawPath = img.trim();
          } else if (img is Map) {
            final imgMap = Map<String, dynamic>.from(img);
            rawPath = (imgMap['path'] ?? imgMap['image'] ?? imgMap['url'] ?? '')
                .toString()
                .trim();
            imageId = (imgMap['_id'] ?? imgMap['id'] ?? '').toString().trim();
            final parsedImgRegions = _parseRegionList(imgMap['regions']);
            if (parsedImgRegions != null && parsedImgRegions.isNotEmpty) {
              regions = parsedImgRegions;
            }
            final parsedImgPhoto = _parseRegionMap(imgMap['photoRegion']);
            if (parsedImgPhoto != null && parsedImgPhoto.isNotEmpty) {
              photoRegion = parsedImgPhoto;
            }
            recFrame = imgMap['recommendedFrameId']?.toString();
            imageWidth =
                (imgMap['imageWidth'] as num?)?.toDouble() ??
                (imgMap['width'] as num?)?.toDouble();
            imageHeight =
                (imgMap['imageHeight'] as num?)?.toDouble() ??
                (imgMap['height'] as num?)?.toDouble();
          }
          if (rawPath.isEmpty) continue;
          final resolved = AppConfigService.instance.resolveMediaUrl(rawPath);
          if (resolved.isEmpty) continue;
          cards.add(
            HomeGreetingCard(
              imageId: imageId,
              greetingId: greetingId,
              imageUrl: resolved,
              regions: regions,
              photoRegion: photoRegion,
              recommendedFrameId: recFrame,
              imageWidth: imageWidth,
              imageHeight: imageHeight,
            ),
          );
        }
      }
      if (cards.isEmpty && map['image'] != null) {
        final resolved = AppConfigService.instance.resolveMediaUrl(
          map['image'].toString(),
        );
        if (resolved.isNotEmpty) {
          cards.add(
            HomeGreetingCard(
              imageId: greetingId,
              greetingId: greetingId,
              imageUrl: resolved,
              regions: parentRegions,
              photoRegion: parentPhotoRegion,
            ),
          );
        }
      }
      if (cards.isNotEmpty) {
        sections.add(
          HomeGreetingSection(
            id: greetingId,
            title: title.isEmpty ? 'Daily Greetings' : title,
            cards: cards,
            isRestricted: map['isRestricted'] == true,
            isLocked: map['isLocked'] == true,
          ),
        );
      }
    }
    return sections;
  }

  static List<dynamic>? _parseRegionList(Object? raw) {
    if (raw is List) return List<dynamic>.from(raw);
    if (raw is String && raw.trim().startsWith('[')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) return List<dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }

  static Map<String, dynamic>? _parseRegionMap(Object? raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }

  static List<HomeHeroAd> _parseHeroAds(Object? value) {
    if (value is! List) return const [];
    final ads = <HomeHeroAd>[];
    for (final item in value) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final rawImg = (map['heroAdImage'] ?? map['imageUrl'] ?? '')
          .toString()
          .trim();
      final resolved = AppConfigService.instance.resolveMediaUrl(rawImg);
      if (resolved.isEmpty) continue;
      ads.add(
        HomeHeroAd(
          festivalId: (map['festivalId'] ?? map['_id'] ?? map['id'] ?? '')
              .toString()
              .trim(),
          festivalName: (map['festivalName'] ?? map['title'] ?? '')
              .toString()
              .trim(),
          festivalDescription:
              (map['festivalDescription'] ?? map['description'] ?? '')
                  .toString()
                  .trim(),
          imageUrl: resolved,
          isHeroAd: map['isHeroAd'] != false,
          showInHero: map['showInHero'] != false,
        ),
      );
    }
    return ads;
  }

  static const List<String> _weekdays = [
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  ];

  static List<HomeSubcategorySection> _parseSubcategorySections(Object? value) {
    if (value is! List) return const [];
    final todayWeekday = _weekdays[DateTime.now().weekday - 1];
    final sections = <HomeSubcategorySection>[];
    for (final item in value) {
      if (item is! Map<String, dynamic>) continue;
      final itemWeekday = _string(item['weekday']).toLowerCase();
      if (itemWeekday.isNotEmpty && itemWeekday != todayWeekday) {
        continue;
      }
      final title = _string(item['subcategoryName']);
      if (title.isEmpty) continue;
      final rawPriority = item['priority'];
      final priority = rawPriority is num
          ? rawPriority.toInt()
          : (int.tryParse(rawPriority?.toString() ?? '') ?? 999999);
      final rawEntries = <({dynamic entry, bool forceVideo})>[
        if (item['images'] is List)
          for (final img in item['images'] as List)
            (entry: img, forceVideo: false),
        if (item['videos'] is List)
          for (final vid in item['videos'] as List)
            (entry: vid, forceVideo: true),
        if (item['subcategoryVideos'] is List)
          for (final vid in item['subcategoryVideos'] as List)
            (entry: vid, forceVideo: true),
      ];
      final imageUrls = <String>[];
      final images = <HomeSubcategoryImage>[];
      final seenUrls = <String>{};
      if (rawEntries.isNotEmpty) {
        for (final itemEntry in rawEntries) {
          final img = itemEntry.entry;
          String? path;
          String imageId = '';
          String? recFrame;
          List<dynamic>? regions;
          Map<String, dynamic>? photoRegion;
          double? imageWidth;
          double? imageHeight;
          String rawMediaType = itemEntry.forceVideo ? 'video' : '';
          if (img is String && img.trim().isNotEmpty) {
            path = img.trim();
          } else if (img is Map) {
            final imgMap = Map<String, dynamic>.from(img);
            final p = _string(
              imgMap['path'] ??
                  imgMap['videoUrl'] ??
                  imgMap['url'] ??
                  imgMap['image'],
            );
            if (p.isNotEmpty) path = p;
            imageId = (imgMap['_id'] ?? imgMap['id'] ?? '').toString().trim();
            recFrame = imgMap['recommendedFrameId']?.toString();
            final mt = _string(imgMap['mediaType'] ?? imgMap['type'])
                .toLowerCase();
            if (mt == 'video' || mt == 'image') {
              rawMediaType = mt;
            }
            imageWidth =
                (imgMap['imageWidth'] as num?)?.toDouble() ??
                (imgMap['width'] as num?)?.toDouble();
            imageHeight =
                (imgMap['imageHeight'] as num?)?.toDouble() ??
                (imgMap['height'] as num?)?.toDouble();
            final parsedRegions = _parseRegionList(imgMap['regions']);
            if (parsedRegions != null && parsedRegions.isNotEmpty) {
              regions = parsedRegions;
            }
            final parsedPhoto = _parseRegionMap(imgMap['photoRegion']);
            if (parsedPhoto != null && parsedPhoto.isNotEmpty) {
              photoRegion = parsedPhoto;
            }
          }
          if (path != null) {
            final resolved = AppConfigService.instance.resolveMediaUrl(path);
            if (resolved.isNotEmpty && seenUrls.add(resolved)) {
              final isVideo =
                  rawMediaType == 'video' || isVideoMediaUrl(resolved);
              imageUrls.add(resolved);
              images.add(
                HomeSubcategoryImage(
                  url: resolved,
                  imageId: imageId,
                  recommendedFrameId: recFrame,
                  regions: regions,
                  photoRegion: photoRegion,
                  imageWidth: imageWidth,
                  imageHeight: imageHeight,
                  mediaType: isVideo ? 'video' : 'image',
                ),
              );
            }
          }
        }
      }
      if (imageUrls.isNotEmpty) {
        sections.add(
          HomeSubcategorySection(
            id: (item['_id'] ?? item['id'] ?? '').toString(),
            title: title,
            priority: priority,
            imageUrls: imageUrls,
            images: images,
            isRestricted: item['isRestricted'] == true,
            isLocked: item['isLocked'] == true,
          ),
        );
      }
    }
    sections.sort((a, b) => a.priority.compareTo(b.priority));
    return sections;
  }

  static List<HomeContentTemplate> _parseTemplates(Object? value) {
    if (value is! List) {
      throw const FormatException('missing subCategories list');
    }

    final templates = <HomeContentTemplate>[];
    for (final item in value) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('invalid template item');
      }
      final title = _string(item['subcategoryName']);
      final imageUrl = _firstImagePath(item['images']);
      if (title.isNotEmpty && imageUrl != null) {
        templates.add(HomeContentTemplate(title: title, imageUrl: imageUrl));
      }
    }
    return templates;
  }

  static List<HomeContentFestival> _parseFestivals(Object? value) {
    if (value is! List) {
      throw const FormatException('missing upComingFestivals list');
    }

    final festivals = <HomeContentFestival>[];
    for (final item in value) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('invalid festival item');
      }

      final festival = item['festival'];
      final festivalData = festival is Map<String, dynamic>
          ? festival
          : const <String, dynamic>{};
      final title = _string(festivalData['festivalName']).isNotEmpty
          ? _string(festivalData['festivalName'])
          : _string(item['postName']);
      if (title.isEmpty) continue;

      festivals.add(
        HomeContentFestival(
          title: title,
          date: _string(item['postStartDate']),
          imageUrl:
              _firstImagePath(festivalData['festivalImages']) ??
              _firstImagePath(item['postImages']),
        ),
      );
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final indexed = festivals.asMap().entries.toList(growable: false);
    indexed.sort((a, b) {
      final parsedA = DateTime.tryParse(a.value.date)?.toLocal();
      final parsedB = DateTime.tryParse(b.value.date)?.toLocal();
      final dayA = parsedA != null
          ? DateTime(parsedA.year, parsedA.month, parsedA.day)
          : null;
      final dayB = parsedB != null
          ? DateTime(parsedB.year, parsedB.month, parsedB.day)
          : null;
      int bucket(DateTime? d) => d == null ? 2 : (d.isBefore(today) ? 1 : 0);
      final bA = bucket(dayA);
      final bB = bucket(dayB);
      if (bA != bB) return bA.compareTo(bB);
      if (dayA != null && dayB != null) {
        final cmp = bA == 0 ? dayA.compareTo(dayB) : dayB.compareTo(dayA);
        if (cmp != 0) return cmp;
      }
      return a.key.compareTo(b.key);
    });
    return [for (final entry in indexed) entry.value];
  }

  static String? _firstImagePath(Object? value) {
    if (value is! List) return null;
    for (final image in value) {
      if (image is String && image.trim().isNotEmpty) return image.trim();
      if (image is Map<String, dynamic>) {
        final path = _string(image['path']);
        if (path.isNotEmpty) return path;
      }
    }
    return null;
  }

  static String _string(Object? value) => value is String ? value.trim() : '';
}

class HomeContentTemplate {
  const HomeContentTemplate({required this.title, required this.imageUrl});

  final String title;
  final String imageUrl;
}

class HomeHeroAd {
  const HomeHeroAd({
    required this.festivalId,
    required this.festivalName,
    required this.festivalDescription,
    required this.imageUrl,
    this.isHeroAd = true,
    this.showInHero = true,
  });

  final String festivalId;
  final String festivalName;
  final String festivalDescription;
  final String imageUrl;
  final bool isHeroAd;
  final bool showInHero;
}

class HomeSubcategoryImage {
  const HomeSubcategoryImage({
    required this.url,
    this.imageId = '',
    this.recommendedFrameId,
    this.regions,
    this.photoRegion,
    this.imageWidth,
    this.imageHeight,
    this.mediaType = 'image',
  });

  final String url;
  final String imageId;
  final String? recommendedFrameId;
  final List<dynamic>? regions;
  final Map<String, dynamic>? photoRegion;
  final double? imageWidth;
  final double? imageHeight;
  final String mediaType;

  bool get isVideo =>
      mediaType.trim().toLowerCase() == 'video' || isVideoMediaUrl(url);
}

class HomeSubcategorySection {
  const HomeSubcategorySection({
    this.id = '',
    required this.title,
    required this.priority,
    required this.imageUrls,
    this.images = const [],
    this.isRestricted = false,
    this.isLocked = false,
  });

  final String id;
  final String title;
  final int priority;
  final List<String> imageUrls;
  final List<HomeSubcategoryImage> images;
  final bool isRestricted;
  final bool isLocked;
}

class HomeGreetingCard {
  const HomeGreetingCard({
    required this.imageId,
    required this.greetingId,
    required this.imageUrl,
    this.regions,
    this.photoRegion,
    this.recommendedFrameId,
    this.imageWidth,
    this.imageHeight,
  });

  final String imageId;
  final String greetingId;
  final String imageUrl;
  final List<dynamic>? regions;
  final Map<String, dynamic>? photoRegion;
  final String? recommendedFrameId;
  final double? imageWidth;
  final double? imageHeight;
}

class HomeGreetingSection {
  const HomeGreetingSection({
    required this.id,
    required this.title,
    required this.cards,
    this.isRestricted = false,
    this.isLocked = false,
  });

  final String id;
  final String title;
  final List<HomeGreetingCard> cards;
  final bool isRestricted;
  final bool isLocked;
}

class HomeContentFestival {
  const HomeContentFestival({
    required this.title,
    required this.date,
    required this.imageUrl,
  });

  final String title;
  final String date;
  final String? imageUrl;
}
