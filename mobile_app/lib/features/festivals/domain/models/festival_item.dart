/// Returns true if [url] points to a supported video file.
bool isVideoMediaUrl(String url) {
  final clean = url.trim().toLowerCase().split('?').first.split('#').first;
  return clean.endsWith('.mp4') ||
      clean.endsWith('.mov') ||
      clean.endsWith('.webm') ||
      clean.endsWith('.m4v');
}

/// Poster template item belonging to a festival.
class FestivalPosterTemplate {
  const FestivalPosterTemplate({
    required this.id,
    required this.title,
    required this.imageAsset,
    this.style = 'traditional',
    this.tag,
    this.recommendedFrameId,
    this.isRestricted = false,
    this.isLocked = false,
    this.regions,
    this.photoRegion,
    this.greetingId,
    this.imageId,
    this.mediaType = 'image',
    this.isEditable = true,
    this.allowBottomFrameOnly = false,
    this.framePosition = 'overlay',
    this.imageWidth,
    this.imageHeight,
  });

  final String id;
  final String title;
  final String imageAsset;
  final String style;
  final String? tag;
  final String? recommendedFrameId;
  final bool isRestricted;
  final bool isLocked;
  final List<dynamic>? regions;
  final Map<String, dynamic>? photoRegion;
  final String? greetingId;
  final String? imageId;
  final String mediaType;
  final bool isEditable;
  final bool allowBottomFrameOnly;
  final String framePosition;
  final double? imageWidth;
  final double? imageHeight;

  double get aspectRatio {
    final width = imageWidth;
    final height = imageHeight;
    if (width != null &&
        height != null &&
        width.isFinite &&
        height.isFinite &&
        width > 0 &&
        height > 0) {
      return width / height;
    }
    return 6 / 8;
  }

  bool get isVideo =>
      mediaType.toLowerCase() == 'video' || isVideoMediaUrl(imageAsset);
}

/// Popular design style model for festival posters.
class FestivalDesignStyle {
  const FestivalDesignStyle({
    required this.id,
    required this.name,
    required this.imageAsset,
  });

  final String id;
  final String name;
  final String imageAsset;
}

/// Festival and event data model for Panchayat Post Screens 10 and 11.
class FestivalItem {
  const FestivalItem({
    required this.id,
    required this.name,
    required this.nameGu,
    required this.nameHi,
    required this.dateDisplay,
    required this.category,
    required this.categoryName,
    required this.imageAsset,
    this.isUpcoming = false,
    this.isFeatured = false,
    this.description,
    this.keywords = const [],
    this.templateCount = 12,
    this.celebrationType = 'Traditional',
    this.aboutText,
    this.heroBannerAsset,
    this.posterTemplates = const [],
    this.recommendedFrameId,
    this.showInHero = false,
    this.isAnnouncement = false,
    this.isEditable = false,
    this.showAtBottom = true,
    this.isRestricted = false,
    this.isLocked = false,
    this.greetingId,
    this.mediaType = 'image',
    this.allowBottomFrameOnly = false,
    this.framePosition = 'overlay',
  });

  final String id;
  final String name;
  final String nameGu;
  final String nameHi;
  final String dateDisplay;
  final String category;
  final String categoryName;
  final String imageAsset;
  final bool isUpcoming;
  final bool isFeatured;
  final String? description;
  final List<String> keywords;
  final int templateCount;
  final String celebrationType;
  final String? aboutText;
  final String? heroBannerAsset;
  final List<FestivalPosterTemplate> posterTemplates;
  final String? recommendedFrameId;
  final bool showInHero;
  final bool isAnnouncement;
  final bool isEditable;
  final bool showAtBottom;
  final bool isRestricted;
  final bool isLocked;
  final String? greetingId;
  final String mediaType;
  final bool allowBottomFrameOnly;
  final String framePosition;

  bool get isVideo =>
      mediaType.toLowerCase() == 'video' || isVideoMediaUrl(imageAsset);

  /// True when the festival/post is scheduled for today (date-only).
  bool get isToday {
    if (dateDisplay.isEmpty) return false;
    final parsed = parseCalendarDate(dateDisplay);
    if (parsed == null) return false;
    final now = DateTime.now();
    return DateTime(parsed.year, parsed.month, parsed.day) ==
        DateTime(now.year, now.month, now.day);
  }

  static DateTime? parseCalendarDate(String rawDate) {
    final trimmed = rawDate.trim();
    if (trimmed.isEmpty) return null;

    DateTime? buildDate(int year, int month, int day) {
      if (month < 1 || month > 12 || day < 1 || day > 31) return null;
      final date = DateTime(year, month, day);
      if (date.year != year || date.month != month || date.day != day) {
        return null;
      }
      return date;
    }

    final isoDate = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(trimmed);
    if (isoDate != null) {
      return buildDate(
        int.parse(isoDate.group(1)!),
        int.parse(isoDate.group(2)!),
        int.parse(isoDate.group(3)!),
      );
    }

    final isoDateTime = DateTime.tryParse(trimmed);
    if (isoDateTime != null) {
      final local = isoDateTime.toLocal();
      return DateTime(local.year, local.month, local.day);
    }

    final dayMonthYear = RegExp(r'^(\d{1,2})[/\-](\d{1,2})[/\-](\d{2}|\d{4})$')
        .firstMatch(trimmed);
    if (dayMonthYear == null) return null;

    final yearText = dayMonthYear.group(3)!;
    final year = int.parse(yearText);
    return buildDate(
      yearText.length == 2 ? 2000 + year : year,
      int.parse(dayMonthYear.group(2)!),
      int.parse(dayMonthYear.group(1)!),
    );
  }

  /// True when the festival/post is scheduled for a future date (after today)
  /// so it should be visible as upcoming/locked until its date arrives.
  bool get isFutureLocked {
    if (dateDisplay.isEmpty) return false;
    final parsed = parseCalendarDate(dateDisplay);
    if (parsed == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final itemDay = DateTime(parsed.year, parsed.month, parsed.day);
    return itemDay.isAfter(today);
  }

  /// Check if this festival matches the search query and filters.
  bool matches({
    String query = '',
    String? categoryFilter,
    bool? upcomingOnly,
  }) {
    // 1. Category filter
    if (categoryFilter != null &&
        categoryFilter.isNotEmpty &&
        categoryFilter.toLowerCase() != 'all') {
      if (category.toLowerCase() != categoryFilter.toLowerCase()) {
        return false;
      }
    }

    // 2. Upcoming filter
    if (upcomingOnly == true && !isUpcoming) {
      return false;
    }

    // 3. Search query
    final trimmedQuery = query.trim().toLowerCase();
    if (trimmedQuery.isEmpty) {
      return true;
    }

    final inName = name.toLowerCase().contains(trimmedQuery);
    final inNameGu = nameGu.toLowerCase().contains(trimmedQuery);
    final inNameHi = nameHi.toLowerCase().contains(trimmedQuery);
    final inCategory = categoryName.toLowerCase().contains(trimmedQuery);
    final inKeywords = keywords.any(
      (k) => k.toLowerCase().contains(trimmedQuery),
    );
    final inDate = dateDisplay.toLowerCase().contains(trimmedQuery);

    return inName || inNameGu || inNameHi || inCategory || inKeywords || inDate;
  }
}
