import 'package:flutter/material.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';

class FestivalCategory {
  const FestivalCategory({
    required this.id,
    required this.name,
    this.icon,
    this.emoji,
  });

  final String id;
  final String name;
  final IconData? icon;
  final String? emoji;
}

/// Service providing live festival listings imported from the Admin Panel,
/// plus category chips and search/filtering logic. No demo data is hardcoded.
class FestivalService {
  FestivalService();

  static const List<FestivalPosterTemplate> navratriTemplates = [];

  List<FestivalItem> _cachedAdminFestivals = const [];

  /// Hydrates cached festivals from SharedPreferences/memory for instant first paint.
  Future<List<FestivalItem>> loadCachedAdminFestivals() async {
    if (_cachedAdminFestivals.isNotEmpty) return _cachedAdminFestivals;
    final rawList = await AppConfigService.instance.getCachedAdminFestivals();
    if (rawList.isEmpty) return const [];
    return _parseAndCacheAdminFestivals(rawList);
  }

  /// Fetches live festivals and their poster images from the Admin Panel (/adminapi/festival).
  Future<List<FestivalItem>> fetchAdminFestivals() async {
    final rawList = await AppConfigService.instance.fetchAdminFestivals();
    return _parseAndCacheAdminFestivals(rawList);
  }

  List<FestivalItem> _parseAndCacheAdminFestivals(
    List<Map<String, dynamic>> rawList,
  ) {
    final items = <FestivalItem>[];

    for (final raw in rawList) {
      final base = raw['_resolvedBase']?.toString();
      final id = raw['_id']?.toString() ?? raw['id']?.toString() ?? '';
      final name =
          raw['festivalName']?.toString().trim() ??
          raw['name']?.toString().trim() ??
          '';
      if (name.isEmpty) continue;

      final rawMainImg = raw['festivalImage']?.toString() ?? '';
      final mainImg = AppConfigService.instance.resolveMediaUrl(
        rawMainImg,
        baseUrlOverride: base,
      );

      final recommendedFrameId = raw['recommendedFrameId']?.toString();
      final showInHero =
          raw['showInHero'] == true || raw['showInHero'] == 'true';
      final isAnnouncement =
          (raw['categoryType']?.toString() == 'announcement') ||
          (raw['isAnnouncement'] == true) ||
          (name.contains('પરિપત્ર') || name.contains('જાહેરાત'));
      final isEditable =
          raw['isEditable'] == true || raw['isEditable'] == 'true';
      final showAtBottom =
          raw['showAtBottom'] != false && raw['showAtBottom'] != 'false';
      final isRestricted =
          raw['isRestricted'] == true || raw['isRestricted'] == 'true';
      final isLocked = raw['isLocked'] == true || raw['isLocked'] == 'true';

      final posterTemplates = <FestivalPosterTemplate>[
        if (mainImg.isNotEmpty)
          FestivalPosterTemplate(
            id: '${id}_cover',
            title: name,
            imageAsset: mainImg,
            style: 'traditional',
            recommendedFrameId: recommendedFrameId,
            isRestricted: isRestricted,
            isLocked: isLocked,
            mediaType: isVideoMediaUrl(mainImg) ? 'video' : 'image',
            isEditable: !isVideoMediaUrl(mainImg) && isEditable,
            allowBottomFrameOnly: isVideoMediaUrl(mainImg),
            framePosition: isVideoMediaUrl(mainImg) ? 'bottom' : 'overlay',
            imageWidth: (raw['width'] as num?)?.toDouble(),
            imageHeight: (raw['height'] as num?)?.toDouble(),
          ),
      ];

      final seenTemplateUrls = <String>{if (mainImg.isNotEmpty) mainImg};
      final rawMediaLists = <dynamic>[
        if (raw['festivalImages'] is List) ...(raw['festivalImages'] as List),
        if (raw['festivalMedia'] is List) ...(raw['festivalMedia'] as List),
        if (raw['festivalVideos'] is List) ...(raw['festivalVideos'] as List),
        if (raw['templates'] is List) ...(raw['templates'] as List),
      ];

      for (int i = 0; i < rawMediaLists.length; i++) {
        final entry = rawMediaLists[i];
        String? rawPath;
        String entryMediaType = '';
        bool? entryEditable;
        bool entryBottomFrameOnly = false;
        String entryFramePos = '';
        String? entryRecFrame;
        bool entryRestricted = isRestricted;
        bool entryLocked = isLocked;
        String? entryImageId;
        double? entryImageWidth;
        double? entryImageHeight;

        if (entry is String) {
          rawPath = entry;
        } else if (entry is Map) {
          final m = Map<String, dynamic>.from(entry);
          rawPath = (m['path'] ?? m['url'] ?? m['videoUrl'] ?? m['image'] ?? '')
              .toString();
          entryMediaType = (m['mediaType'] ?? '')
              .toString()
              .toLowerCase()
              .trim();
          if (m.containsKey('isEditable')) {
            entryEditable =
                m['isEditable'] == true || m['isEditable'] == 'true';
          }
          entryBottomFrameOnly =
              m['allowBottomFrameOnly'] == true ||
              m['allowBottomFrameOnly'] == 'true';
          entryFramePos = (m['framePosition'] ?? '')
              .toString()
              .toLowerCase()
              .trim();
          entryRecFrame =
              m['recommendedFrameId']?.toString() ?? recommendedFrameId;
          entryRestricted = m['isRestricted'] == true || isRestricted;
          entryLocked = m['isLocked'] == true || isLocked;
          entryImageId = (m['_id'] ?? m['id'])?.toString();
          entryImageWidth =
              (m['imageWidth'] as num?)?.toDouble() ??
              (m['width'] as num?)?.toDouble();
          entryImageHeight =
              (m['imageHeight'] as num?)?.toDouble() ??
              (m['height'] as num?)?.toDouble();
        }

        final resolved = AppConfigService.instance.resolveMediaUrl(
          rawPath,
          baseUrlOverride: base,
        );
        if (resolved.isEmpty || !seenTemplateUrls.add(resolved)) continue;
        final isVideo = entryMediaType == 'video' || isVideoMediaUrl(resolved);

        posterTemplates.add(
          FestivalPosterTemplate(
            id: entryImageId ?? '${id}_media_$i',
            title: name,
            imageAsset: resolved,
            style: 'traditional',
            recommendedFrameId: entryRecFrame,
            isRestricted: entryRestricted,
            isLocked: entryLocked,
            imageId: entryImageId,
            mediaType: isVideo ? 'video' : 'image',
            isEditable: entryEditable ?? !isVideo,
            allowBottomFrameOnly: entryBottomFrameOnly || isVideo,
            framePosition: entryFramePos.isNotEmpty
                ? entryFramePos
                : (isVideo ? 'bottom' : 'overlay'),
            imageWidth: entryImageWidth,
            imageHeight: entryImageHeight,
          ),
        );
      }

      final firstImageAsset = posterTemplates
          .where((t) => !t.isVideo)
          .map((t) => t.imageAsset)
          .firstWhere((_) => true, orElse: () => '');
      final effectiveCover = mainImg.isNotEmpty
          ? mainImg
          : (firstImageAsset.isNotEmpty
                ? firstImageAsset
                : (posterTemplates.isNotEmpty
                      ? posterTemplates.first.imageAsset
                      : ''));
      final hasOnlyVideos =
          posterTemplates.isNotEmpty && posterTemplates.every((t) => t.isVideo);

      final rawDate = raw['festivalDate']?.toString() ?? '';
      final parsedDate = rawDate.isNotEmpty ? parseFestivalDay(rawDate) : null;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final itemDay = parsedDate;
      final isFuture = itemDay != null && itemDay.isAfter(today);
      final backendDisplayDate = raw['displayDate']?.toString().trim() ?? '';
      final dateDisplay = backendDisplayDate.isNotEmpty
          ? backendDisplayDate
          : (itemDay != null
                ? '${itemDay.day.toString().padLeft(2, '0')}-${itemDay.month.toString().padLeft(2, '0')}-${(itemDay.year % 100).toString().padLeft(2, '0')}'
                : (raw['dateDisplay']?.toString() ?? ''));

      items.add(
        FestivalItem(
          id: id.isNotEmpty ? id : name.toLowerCase().replaceAll(' ', '_'),
          name: name,
          nameGu: name,
          nameHi: name,
          dateDisplay: dateDisplay,
          category: (raw['category']?.toString() ?? 'cultural').toLowerCase(),
          categoryName: raw['categoryName']?.toString() ?? 'Festival',
          imageAsset: effectiveCover,
          isUpcoming: isFuture,
          isFeatured: items.isEmpty,
          heroBannerAsset: effectiveCover,
          posterTemplates: posterTemplates,
          templateCount: posterTemplates.length,
          recommendedFrameId: recommendedFrameId,
          showInHero: showInHero,
          isAnnouncement: isAnnouncement,
          isEditable: hasOnlyVideos ? false : isEditable,
          showAtBottom: showAtBottom,
          isRestricted: isRestricted,
          isLocked: isLocked,
          mediaType: hasOnlyVideos ? 'video' : 'image',
          allowBottomFrameOnly: hasOnlyVideos,
          framePosition: hasOnlyVideos ? 'bottom' : 'overlay',
        ),
      );
    }

    final sortedItems = sortNearestComingFirst(items);
    _cachedAdminFestivals = sortedItems;
    return sortedItems;
  }

  /// Parses common festival date strings into a local calendar date (day precision).
  static DateTime? parseFestivalDay(String rawDate) =>
      FestivalItem.parseCalendarDate(rawDate);

  /// Sorts [festivals] in nearest-coming chronological order:
  /// 1) Today & future dates ascending (nearest coming date first),
  /// 2) Past dates descending (most recent first),
  /// 3) Undated items last.
  static List<FestivalItem> sortNearestComingFirst(
    List<FestivalItem> festivals, {
    DateTime? referenceNow,
  }) {
    final now = (referenceNow ?? DateTime.now()).toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final indexed = festivals.asMap().entries.toList(growable: false);
    indexed.sort((a, b) {
      final dayA = parseFestivalDay(a.value.dateDisplay);
      final dayB = parseFestivalDay(b.value.dateDisplay);
      int bucket(DateTime? d) {
        if (d == null) return 2;
        return d.isBefore(today) ? 1 : 0;
      }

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

  /// Default category chips
  List<FestivalCategory> getCategories() {
    return const [
      FestivalCategory(id: 'all', name: 'All'),
      FestivalCategory(
        id: 'hindu',
        name: 'Hindu Festivals',
        icon: Icons.temple_hindu_rounded,
      ),
      FestivalCategory(id: 'national', name: 'National Days', emoji: '🇮🇳'),
      FestivalCategory(
        id: 'religious',
        name: 'Religious Events',
        icon: Icons.volunteer_activism_rounded,
      ),
      FestivalCategory(
        id: 'cultural',
        name: 'Cultural Events',
        icon: Icons.theater_comedy_rounded,
      ),
    ];
  }

  /// Design style filters (UI metadata only, no demo image assets)
  List<FestivalDesignStyle> getDesignStyles() {
    return const [
      FestivalDesignStyle(
        id: 'traditional',
        name: 'Traditional',
        imageAsset: '',
      ),
      FestivalDesignStyle(id: 'modern', name: 'Modern', imageAsset: ''),
      FestivalDesignStyle(id: 'devotional', name: 'Devotional', imageAsset: ''),
      FestivalDesignStyle(
        id: 'event',
        name: 'Event Announcement',
        imageAsset: '',
      ),
    ];
  }

  /// Returns the first admin-uploaded festival if available, or an empty placeholder.
  FestivalItem getFeaturedFestival() {
    if (_cachedAdminFestivals.isNotEmpty) {
      return _cachedAdminFestivals.first;
    }
    return const FestivalItem(
      id: 'empty_featured',
      name: 'Festivals',
      nameGu: 'તહેવારો',
      nameHi: 'त्यौहार',
      dateDisplay: '',
      category: 'all',
      categoryName: 'Festival',
      imageAsset: '',
      isUpcoming: true,
      isFeatured: true,
      posterTemplates: [],
      templateCount: 0,
    );
  }

  /// Returns only live admin-imported upcoming festivals in nearest-coming order.
  List<FestivalItem> getUpcomingFestivals() =>
      sortNearestComingFirst(_cachedAdminFestivals);

  /// Returns only live admin-imported festivals.
  List<FestivalItem> getExploreAllFestivals() => _cachedAdminFestivals;

  /// Filter and search across admin-imported festivals.
  List<FestivalItem> searchFestivals({
    String query = '',
    String? categoryFilter,
    bool? upcomingOnly,
  }) {
    final filtered = _cachedAdminFestivals.where((f) {
      return f.matches(
        query: query,
        categoryFilter: categoryFilter,
        upcomingOnly: upcomingOnly,
      );
    }).toList();
    return sortNearestComingFirst(filtered);
  }
}
