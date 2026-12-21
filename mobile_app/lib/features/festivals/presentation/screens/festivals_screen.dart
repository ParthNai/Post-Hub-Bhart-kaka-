import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:panchayat_post/core/constants/app_colors.dart';
import 'package:panchayat_post/core/localization/app_localizations.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/firebase_notification_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/core/widgets/panchayat_bottom_nav.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import 'package:panchayat_post/core/widgets/whatsapp_icon.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/presentation/screens/plain_poster_screen.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';
import 'package:panchayat_post/features/festivals/data/services/festival_service.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';
import 'package:panchayat_post/features/festivals/presentation/screens/greetings_screen.dart';
import 'package:panchayat_post/features/home/data/home_content_service.dart';
import 'package:panchayat_post/features/splash/presentation/widgets/brand_logo_widget.dart';
import 'package:panchayat_post/features/subscription/data/subscription_service.dart';
import 'package:panchayat_post/features/subscription/presentation/widgets/subscription_badges.dart';
import 'package:url_launcher/url_launcher.dart';

/// Official portal opened from the Home quick-action Website tile.
const String kClientWebsiteUrl = 'https://egrampanchayat.in/';

/// Screen 10: Festival & Upcoming Events Listing
/// Matching the approved Screen 10 UI reference image with high fidelity.
class FestivalsScreen extends StatefulWidget {
  const FestivalsScreen({
    super.key,
    this.authService,
    this.festivalService,
    this.homeContentService,
  });

  final AuthService? authService;
  final FestivalService? festivalService;
  final HomeContentService? homeContentService;

  @override
  State<FestivalsScreen> createState() => _FestivalsScreenState();
}

class _HomeCategoryItemData {
  const _HomeCategoryItemData({
    required this.imageUrl,
    required this.routeArguments,
    this.isVideo = false,
  });

  final String imageUrl;
  final Map<String, dynamic> routeArguments;
  final bool isVideo;
}

class _FestivalsScreenState extends State<FestivalsScreen>
    with WidgetsBindingObserver {
  // Static memory cache so returning to Home renders on frame 0 without flicker/lag.
  static List<Map<String, String>> _memHeroSliders = const [];
  static List<HomeSubcategorySection> _memSubcategorySections = const [];
  static List<HomeGreetingSection> _memHomeGreetings = const [];
  static bool _memShowHomeGreetingsFirst = false;
  static bool _memExploreBlocked = false;
  static List<FestivalItem> _memAdminFestivals = const [];

  late final AuthService _authService;
  late final FestivalService _festivalService;

  UserProfile? _currentUser;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _exploreScrollController = ScrollController();

  String _selectedCategory = 'all';
  bool _upcomingOnly = false;
  int _selectedNavIndex = 0; // Home / Festivals tab active (index 0)
  bool _exploreBlocked = false;

  // Hero slider state (loaded from Admin App Control / Sliders / showInHero festivals)
  final PageController _heroPageController = PageController();
  int _heroCurrentPage = 0;
  Timer? _heroTimer;
  List<Map<String, String>> _heroSliders = const [];
  List<HomeSubcategorySection> _homeSubcategorySections = const [];
  List<HomeGreetingSection> _homeGreetings = const [];
  bool _showHomeGreetingsFirst = false;
  List<FestivalItem> _adminFestivals = const [];
  bool _isLoadingSliders = false;
  bool _isLoadingFestivals = false;
  bool _isLoadingSubcategories = false;

  bool get _allowMemoryCache =>
      widget.festivalService == null && widget.homeContentService == null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _authService = widget.authService ?? AuthService();
    _festivalService = widget.festivalService ?? FestivalService();
    if (_allowMemoryCache &&
        (_memHeroSliders.isNotEmpty ||
            _memAdminFestivals.isNotEmpty ||
            _memSubcategorySections.isNotEmpty ||
            _memHomeGreetings.isNotEmpty)) {
      _heroSliders = _memHeroSliders;
      _homeSubcategorySections = _memSubcategorySections;
      _homeGreetings = _memHomeGreetings;
      _showHomeGreetingsFirst = _memShowHomeGreetingsFirst;
      _exploreBlocked = _memExploreBlocked;
      _adminFestivals = _memAdminFestivals;
    }
    _isLoadingSliders = _heroSliders.isEmpty;
    _isLoadingFestivals = _adminFestivals.isEmpty;
    _isLoadingSubcategories =
        _homeSubcategorySections.isEmpty && _homeGreetings.isEmpty;
    _loadUserProfile();
    _loadAdminFestivals();
    _startHeroAutoScroll();
    _searchController.addListener(() {
      setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        FirebaseNotificationService.instance.consumePendingNotificationTap(),
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_loadUserProfile());
      unawaited(SubscriptionService.instance.fetchLimits());
      unawaited(_loadAdminFestivals());
    }
  }

  void _applyAdminExploreData({
    required List<Map<String, dynamic>> slidersRaw,
    required List<FestivalItem> festivals,
    required HomeExploreContent? homeContent,
    required bool exploreBlocked,
    bool finishedLoading = true,
  }) {
    final mappedSliders = <Map<String, String>>[];
    final remoteConfig = AppConfigService.instance.config;
    final configHeroList = <String>[
      ...remoteConfig.heroImageUrls,
      if (remoteConfig.heroImageUrl != null &&
          remoteConfig.heroImageUrl!.isNotEmpty &&
          !remoteConfig.heroImageUrls.contains(remoteConfig.heroImageUrl))
        remoteConfig.heroImageUrl!,
    ];

    for (final rawHero in configHeroList) {
      final img = AppConfigService.instance.resolveMediaUrl(rawHero);
      if (img.isNotEmpty && !mappedSliders.any((s) => s['imageUrl'] == img)) {
        mappedSliders.add({
          'title': 'Panchayat Post',
          'imageUrl': img,
          'isAnnouncement': 'false',
          'isEditable': 'true',
        });
      }
    }

    if (configHeroList.isEmpty) {
      for (final s in slidersRaw) {
        final base = s['_resolvedBase']?.toString();
        final img = AppConfigService.instance.resolveMediaUrl(
          s['sliderImage']?.toString() ?? s['image']?.toString(),
          baseUrlOverride: base,
        );
        if (img.isNotEmpty && !mappedSliders.any((m) => m['imageUrl'] == img)) {
          mappedSliders.add({
            'title': s['title']?.toString() ?? '',
            'imageUrl': img,
            'isAnnouncement': 'false',
            'isEditable': 'true',
          });
        }
      }
    }

    for (final f in festivals) {
      if (f.showInHero && f.imageAsset.isNotEmpty) {
        if (!mappedSliders.any((s) => s['imageUrl'] == f.imageAsset)) {
          mappedSliders.add({
            'title': f.name,
            'imageUrl': f.imageAsset,
            'isAnnouncement': f.isAnnouncement ? 'true' : 'false',
            'isEditable': f.isEditable ? 'true' : 'false',
            'festivalId': f.id,
          });
        }
      }
    }

    final List<HomeSubcategorySection> subcategorySections =
        (!exploreBlocked && homeContent != null)
        ? homeContent.subcategories
        : const [];
    final List<HomeGreetingSection> homeGreetings =
        (!exploreBlocked && homeContent != null)
        ? homeContent.homeGreetings
        : const [];
    final bool showHomeGreetingsFirst = (!exploreBlocked && homeContent != null)
        ? homeContent.showHomeGreetingsFirst
        : false;

    // Prepend active landscape Festival Hero Ads from GET /api/explore data.heroAds
    if (!exploreBlocked &&
        homeContent != null &&
        homeContent.heroAds.isNotEmpty) {
      final adSlides = <Map<String, String>>[];
      for (final ad in homeContent.heroAds) {
        if (ad.imageUrl.isEmpty) continue;
        mappedSliders.removeWhere((s) => s['imageUrl'] == ad.imageUrl);
        adSlides.add({
          'title': ad.festivalName.isNotEmpty ? ad.festivalName : 'Festival',
          'description': ad.festivalDescription,
          'imageUrl': ad.imageUrl,
          'festivalId': ad.festivalId,
          'isHeroAd': 'true',
          'isEditable': 'true',
        });
      }
      mappedSliders.insertAll(0, adSlides);
    }

    if (_allowMemoryCache) {
      _memHeroSliders = mappedSliders;
      _memSubcategorySections = subcategorySections;
      _memHomeGreetings = homeGreetings;
      _memShowHomeGreetingsFirst = showHomeGreetingsFirst;
      _memExploreBlocked = exploreBlocked;
      _memAdminFestivals = festivals;
    }

    if (mounted) {
      setState(() {
        if (finishedLoading || mappedSliders.isNotEmpty) {
          _heroSliders = mappedSliders;
        }
        if (finishedLoading || subcategorySections.isNotEmpty) {
          _homeSubcategorySections = subcategorySections;
        }
        if (finishedLoading || homeGreetings.isNotEmpty) {
          _homeGreetings = homeGreetings;
          _showHomeGreetingsFirst = showHomeGreetingsFirst;
        }
        if (finishedLoading || festivals.isNotEmpty) {
          _adminFestivals = festivals;
        }
        _exploreBlocked = exploreBlocked;
        if (finishedLoading || mappedSliders.isNotEmpty) {
          _isLoadingSliders = false;
        }
        if (finishedLoading || festivals.isNotEmpty) {
          _isLoadingFestivals = false;
        }
        if (finishedLoading ||
            subcategorySections.isNotEmpty ||
            homeGreetings.isNotEmpty) {
          _isLoadingSubcategories = false;
        }
      });
    }
  }

  Future<void> _loadAdminFestivals() async {
    final homeSvc =
        widget.homeContentService ??
        HomeContentService(sessionService: SessionService());

    // 1. Instant local cache hydration (<5ms from SharedPreferences) before network calls.
    if (_allowMemoryCache &&
        _heroSliders.isEmpty &&
        _adminFestivals.isEmpty &&
        _homeSubcategorySections.isEmpty) {
      List<Map<String, dynamic>> cachedSliders = const [];
      List<FestivalItem> cachedFestivals = const [];
      HomeExploreContent? cachedHome;
      await Future.wait([
        AppConfigService.instance
            .getCachedAdminSliders()
            .then((v) => cachedSliders = v)
            .catchError((_) => const <Map<String, dynamic>>[]),
        _festivalService
            .loadCachedAdminFestivals()
            .then((v) => cachedFestivals = v)
            .catchError((_) => const <FestivalItem>[]),
        homeSvc
            .loadCached()
            .then<void>((v) => cachedHome = v)
            .catchError((_) {}),
      ]);
      if (cachedSliders.isNotEmpty ||
          cachedFestivals.isNotEmpty ||
          cachedHome != null) {
        _applyAdminExploreData(
          slidersRaw: cachedSliders,
          festivals: cachedFestivals,
          homeContent: cachedHome,
          exploreBlocked: cachedHome?.blocked ?? false,
          finishedLoading: false,
        );
      }
    }

    // 2. Refresh all remote endpoints in parallel (do not stall behind refreshConfig).
    List<Map<String, dynamic>> slidersRaw = const [];
    List<FestivalItem> festivals = const [];
    HomeExploreContent? homeContent;
    bool exploreBlocked = false;

    try {
      await Future.wait([
        AppConfigService.instance.refreshConfig().catchError((_) => false),
        AppConfigService.instance
            .fetchAdminSliders()
            .then((value) => slidersRaw = value)
            .catchError((_) => const <Map<String, dynamic>>[]),
        _festivalService
            .fetchAdminFestivals()
            .then((value) => festivals = value)
            .catchError((_) => const <FestivalItem>[]),
        homeSvc
            .load()
            .then<void>((value) {
              homeContent = value;
              exploreBlocked = value.blocked;
            })
            .catchError((_) {}),
      ]);

      _applyAdminExploreData(
        slidersRaw: slidersRaw,
        festivals: festivals,
        homeContent: homeContent,
        exploreBlocked: exploreBlocked,
        finishedLoading: true,
      );
    } finally {
      if (mounted &&
          (_isLoadingSliders ||
              _isLoadingFestivals ||
              _isLoadingSubcategories)) {
        setState(() {
          _isLoadingSliders = false;
          _isLoadingFestivals = false;
          _isLoadingSubcategories = false;
        });
      }
    }
  }

  void _startHeroAutoScroll() {
    _heroTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      if (_heroPageController.hasClients && _heroSliders.length > 1) {
        final currentPage =
            _heroPageController.page?.round() ?? _heroCurrentPage;
        _heroPageController.animateToPage(
          currentPage + 1,
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _heroTimer?.cancel();
    _heroPageController.dispose();
    _searchController.dispose();
    _exploreScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadUserProfile() async {
    final user = await _authService.getCurrentUser(refreshRemote: true);
    PosterFrames.loadPersonalFramesFromUser(user);
    if (mounted) {
      setState(() {
        _currentUser = user;
      });
    }
  }

  void _onNavTapped(int index) {
    if (index == 0) {
      setState(() => _selectedNavIndex = 0);
    } else if (index == 2) {
      _showBuyFramesSheet(context);
    } else if (index == 3) {
      Navigator.of(context).pushNamed(AppRoutes.myDesigns).then((_) {
        if (mounted) {
          setState(() => _selectedNavIndex = 0);
        }
      });
    } else if (index == 4) {
      Navigator.of(context).pushNamed(AppRoutes.profile).then((_) {
        if (mounted) {
          setState(() => _selectedNavIndex = 0);
        }
      });
    }
  }

  void _showBuyFramesSheet(BuildContext context) {
    showAdaptiveModalSheet<void>(
      context: context,
      isScrollControlled: true,
      desktopMaxWidth: 940.0,
      desktopHeightFactor: 0.86,
      backgroundColor: Colors.white,
      builder: (ctx) => _BuyFramesSheet(currentUser: _currentUser),
    );
  }

  // --- Modals and Sheets ---

  void _showUpcomingPostsSheet(BuildContext context) {
    final strings = LocaleScope.of(context).strings;
    final upcomingFestivals = FestivalService.sortNearestComingFirst(
      _festivalService
          .getUpcomingFestivals()
          .where((f) => f.isUpcoming)
          .toList(),
    );
    final isDesktop = isDesktopViewport(context);

    Widget buildSheetBody(BuildContext ctx, ScrollController? scrollController) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 18.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isDesktop) ...[
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14.0),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Row(
                    children: [
                      Icon(
                        Icons.upcoming_rounded,
                        color: Color(0xFF6D28D9),
                        size: 22.0,
                      ),
                      SizedBox(width: 8.0),
                      Flexible(
                        child: Text(
                          'Upcoming Posts',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 18.0,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textNavy,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            const Divider(),
            Expanded(
              child: upcomingFestivals.isEmpty
                  ? const Center(
                      child: Text(
                        'No upcoming posts scheduled.',
                        style: TextStyle(
                          fontSize: 14.0,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    )
                  : GridView.builder(
                      controller: scrollController,
                      padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
                      itemCount: upcomingFestivals.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: responsiveGridColumns(
                          context,
                          mobile: 2,
                          desktop: 3,
                          wideDesktop: 4,
                        ),
                        crossAxisSpacing: 12.0,
                        mainAxisSpacing: 12.0,
                        childAspectRatio: 6 / 8,
                      ),
                      itemBuilder: (context, index) {
                        return _buildFestivalGridCard(
                          strings,
                          upcomingFestivals[index],
                        );
                      },
                    ),
            ),
          ],
        ),
      );
    }

    showAdaptiveModalSheet<void>(
      context: context,
      isScrollControlled: true,
      desktopMaxWidth: 920.0,
      desktopHeightFactor: 0.85,
      backgroundColor: Colors.white,
      builder: (ctx) => isDesktop
          ? buildSheetBody(ctx, null)
          : DraggableScrollableSheet(
              initialChildSize: 0.75,
              maxChildSize: 0.95,
              minChildSize: 0.5,
              expand: false,
              builder: (_, scrollController) =>
                  buildSheetBody(ctx, scrollController),
            ),
    );
  }

  Widget _buildHeaderWhatsAppButton({double size = 36.0}) {
    return Tooltip(
      message: 'WhatsApp Support',
      child: Semantics(
        button: true,
        label: 'WhatsApp Support',
        child: GestureDetector(
          key: const ValueKey('header_whatsapp_support_btn'),
          behavior: HitTestBehavior.opaque,
          onTap: () => openWhatsAppSupport(
            uniqueId: _currentUser?.uniqueId,
            context: context,
          ),
          child: WhatsAppIcon(size: size, showShadow: true),
        ),
      ),
    );
  }

  Widget _buildTopHeader(AppStrings strings) {
    final uniqueId = _currentUser?.uniqueId?.trim() ?? '';
    final hasUniqueId = uniqueId.isNotEmpty;
    final isDesktop = isDesktopViewport(context);

    return Container(
      key: const ValueKey('festivals_top_header'),
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 24.0 : 16.0,
        vertical: isDesktop ? 14.0 : 10.0,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1.0),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (!isDesktop) ...[
            // Panchayat Post Logo (synced from Admin Panel App Icon / Logo)
            const BrandLogoWidget(width: 32.0, height: 32.0),
            const SizedBox(width: 6.0),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 72.0),
              child: const FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Panchayat',
                      style: TextStyle(
                        fontSize: 12.0,
                        fontWeight: FontWeight.w900,
                        color: AppColors.textNavy,
                        height: 1.1,
                      ),
                    ),
                    Text(
                      'Post',
                      style: TextStyle(
                        fontSize: 12.0,
                        fontWeight: FontWeight.w900,
                        color: AppColors.primaryBlue,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Vertical divider
            Container(
              height: 24.0,
              width: 1.0,
              color: const Color(0xFFCBD5E1),
              margin: const EdgeInsets.symmetric(horizontal: 10.0),
            ),
          ],

          // Page Title & Subtitle
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  strings.festivalsPageTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isDesktop ? 20.0 : 15.0,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textNavy,
                    height: 1.15,
                  ),
                ),
                Text(
                  strings.festivalsPageSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isDesktop ? 12.5 : 10.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF64748B),
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: 10.0),

          // Unique ID pill (constrained rather than flex-competing with title)
          if (hasUniqueId || isDesktop) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 110.0),
              child: GestureDetector(
                key: const ValueKey('header_unique_id_pill'),
                onTap: () {
                  if (hasUniqueId) {
                    Clipboard.setData(ClipboardData(text: '#$uniqueId'));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('User ID copied!'),
                        duration: Duration(seconds: 1),
                        backgroundColor: Color(0xFF6D28D9),
                      ),
                    );
                  }
                },
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: isDesktop ? 12.0 : 8.0,
                    vertical: isDesktop ? 6.0 : 4.0,
                  ),
                  decoration: BoxDecoration(
                    color: isDesktop
                        ? const Color(0xFFEEF2FF)
                        : const Color(0xFFEDE9FE),
                    borderRadius: BorderRadius.circular(20.0),
                    border: Border.all(
                      color: isDesktop
                          ? const Color(0xFFC7D2FE)
                          : const Color(0xFF6D28D9),
                      width: 1.0,
                    ),
                  ),
                  child: Text(
                    hasUniqueId ? 'ID: #$uniqueId' : 'ID: —',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: isDesktop ? 11.5 : 10.0,
                      fontWeight: FontWeight.w700,
                      color: isDesktop
                          ? const Color(0xFF4338CA)
                          : const Color(0xFF6D28D9),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10.0),
          ],

          // WhatsApp Support (Top-Right)
          _buildHeaderWhatsAppButton(size: 36.0),

          if (isDesktop) ...[
            const SizedBox(width: 10.0),
            InkWell(
              onTap: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('No new notifications.'),
                    duration: Duration(seconds: 2),
                  ),
                );
              },
              borderRadius: BorderRadius.circular(20.0),
              child: Container(
                width: 36.0,
                height: 36.0,
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Icon(
                  Icons.notifications_none_rounded,
                  size: 19.0,
                  color: AppColors.textNavy,
                ),
              ),
            ),
            const SizedBox(width: 8.0),
            InkWell(
              onTap: () => Navigator.of(context).pushNamed(AppRoutes.profile),
              borderRadius: BorderRadius.circular(22.0),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6.0,
                  vertical: 4.0,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(22.0),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 14.0,
                      backgroundColor: Color(0xFFE0E7FF),
                      child: Icon(
                        Icons.person_rounded,
                        size: 17.0,
                        color: Color(0xFF4F46E5),
                      ),
                    ),
                    SizedBox(width: 2.0),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16.0,
                      color: Color(0xFF64748B),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // --- Main Build ---

  @override
  Widget build(BuildContext context) {
    final strings = LocaleScope.of(context).strings;

    final query = _searchController.text.trim();
    final bool isFiltering =
        query.isNotEmpty || _selectedCategory != 'all' || _upcomingOnly;
    final displayedFestivals = isFiltering
        ? _festivalService.searchFestivals(
            query: query,
            categoryFilter: _selectedCategory,
            upcomingOnly: _upcomingOnly,
          )
        : _festivalService
              .getUpcomingFestivals()
              .where((f) => f.isToday && !f.isUpcoming)
              .toList();

    return Scaffold(
      backgroundColor: const Color(0xFFFCFCFD),
      body: DesktopNavigationShell(
        selectedIndex: _selectedNavIndex,
        uniqueId: _currentUser?.uniqueId,
        onTapOverride: _onNavTapped,
        body: SafeArea(
          child: Column(
            children: [
              // A. Header (Panchayat Post + Festivals Title + ID Pill + WhatsApp Support)
              _buildTopHeader(strings),

              // Scrollable Content
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _loadAdminFestivals,
                  color: const Color(0xFF6D28D9),
                  child: SingleChildScrollView(
                    physics: AlwaysScrollableScrollPhysics(
                      parent: kIsWeb
                          ? const ClampingScrollPhysics()
                          : const BouncingScrollPhysics(),
                    ),
                    padding: const EdgeInsets.only(bottom: 16.0),
                    child: MediaQuery.sizeOf(context).width >= 1060.0
                        ? _buildDesktopDashboardBody(
                            context,
                            strings,
                            query,
                            displayedFestivals,
                          )
                        : _buildFeedMainColumn(
                            context,
                            strings,
                            query,
                            displayedFestivals,
                          ),
                  ),
                ),
              ),

              // G. Bottom Navigation Bar (hidden on Desktop where left sidebar is active)
              if (!isDesktopViewport(context))
                _buildBottomNavigationBar(strings),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopDashboardBody(
    BuildContext context,
    AppStrings strings,
    String query,
    List<FestivalItem> displayedFestivals,
  ) {
    final allUpcoming = FestivalService.sortNearestComingFirst(
      _festivalService.getUpcomingFestivals(),
    );
    final upcomingItems = allUpcoming.where((f) => f.isUpcoming).toList();
    final trendingSource = displayedFestivals.isNotEmpty
        ? displayedFestivals
        : allUpcoming;
    final trendingItems = trendingSource.take(4).toList();
    final nextEvent = upcomingItems.isNotEmpty ? upcomingItems.first : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16.0, 12.0, 20.0, 16.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _buildFeedMainColumn(
              context,
              strings,
              query,
              displayedFestivals,
            ),
          ),
          const SizedBox(width: 18.0),
          SizedBox(
            width: 268.0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Trending 2x2 Card
                Container(
                  padding: const EdgeInsets.all(14.0),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18.0),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 3.5,
                            height: 16.0,
                            decoration: BoxDecoration(
                              color: const Color(0xFF4F46E5),
                              borderRadius: BorderRadius.circular(2.0),
                            ),
                          ),
                          const SizedBox(width: 8.0),
                          const Expanded(
                            child: Text(
                              'Trending',
                              style: TextStyle(
                                fontSize: 15.0,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textNavy,
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: () => _showUpcomingPostsSheet(context),
                            child: const Text(
                              'View More →',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF4F46E5),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12.0),
                      if (trendingItems.isEmpty && _isLoadingFestivals)
                        GridView.builder(
                          key: const ValueKey('home_trending_loader'),
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: 4,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                crossAxisSpacing: 10.0,
                                mainAxisSpacing: 10.0,
                                childAspectRatio: 0.78,
                              ),
                          itemBuilder: (_, idx) => _HomeSkeletonBox(
                            borderRadius: 14.0,
                            showLoaderIndicator: idx == 0,
                          ),
                        )
                      else if (trendingItems.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20.0),
                          child: Center(
                            child: Text(
                              'Trending posters appear here',
                              style: TextStyle(
                                fontSize: 12.0,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ),
                        )
                      else
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: trendingItems.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                crossAxisSpacing: 10.0,
                                mainAxisSpacing: 10.0,
                                childAspectRatio: 0.78,
                              ),
                          itemBuilder: (_, idx) {
                            final item = trendingItems[idx];
                            return _buildFestivalGridCard(strings, item);
                          },
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16.0),

                // Upcoming Next Event Card
                Container(
                  padding: const EdgeInsets.all(14.0),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18.0),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.calendar_month_rounded,
                            size: 18.0,
                            color: Color(0xFF4F46E5),
                          ),
                          SizedBox(width: 8.0),
                          Text(
                            'Upcoming',
                            style: TextStyle(
                              fontSize: 15.0,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textNavy,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10.0),
                      InkWell(
                        onTap: () => _showUpcomingPostsSheet(context),
                        borderRadius: BorderRadius.circular(14.0),
                        child: Container(
                          padding: const EdgeInsets.all(12.0),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFFF5F3FF), Color(0xFFEEF2FF)],
                            ),
                            borderRadius: BorderRadius.circular(14.0),
                            border: Border.all(color: const Color(0xFFDDD6FE)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38.0,
                                height: 38.0,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10.0),
                                ),
                                child: const Icon(
                                  Icons.event_available_rounded,
                                  size: 20.0,
                                  color: Color(0xFF6D28D9),
                                ),
                              ),
                              const SizedBox(width: 10.0),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Next Event',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF6D28D9),
                                      ),
                                    ),
                                    Text(
                                      nextEvent?.name ??
                                          (_isLoadingFestivals
                                              ? 'Loading next event...'
                                              : 'View Calendar'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13.0,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.textNavy,
                                      ),
                                    ),
                                    if (nextEvent != null &&
                                        nextEvent.dateDisplay.isNotEmpty)
                                      Text(
                                        nextEvent.dateDisplay,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11.0,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (nextEvent == null && _isLoadingFestivals)
                                const SizedBox(
                                  width: 16.0,
                                  height: 16.0,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.0,
                                    color: Color(0xFF6D28D9),
                                  ),
                                )
                              else
                                const Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 16.0,
                                  color: Color(0xFF6D28D9),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeedMainColumn(
    BuildContext context,
    AppStrings strings,
    String query,
    List<FestivalItem> displayedFestivals,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // A. Admin Hero Banner Section (hidden if no hero uploaded)
        _buildHeroSection(),

        // 4 Working Quick Options (Plain Page, Text, Studio, My Designs)
        _buildQuickActionOptions(context),
        const SizedBox(height: 14.0),

        // Credits & Plan Strip
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: AccountPlanChip(compact: false),
          ),
        ),

        if (_exploreBlocked ||
            (SubscriptionService
                    .instance
                    .currentStatus
                    ?.isExhaustedOrBlocked ??
                false)) ...[
          CreditsExhaustedPaywall(onRefresh: _loadAdminFestivals),
        ] else ...[
          // E. Upcoming Festivals Section
          _buildUpcomingFestivalsGridSection(strings, displayedFestivals),
          const SizedBox(height: 16.0),

          // F. Home Greetings & Category Subcategory Sections
          if (query.isEmpty) ...[
            if (_homeSubcategorySections.isEmpty &&
                _homeGreetings.isEmpty &&
                _isLoadingSubcategories)
              _buildCategorySectionsSkeleton(context)
            else if (_homeGreetings.isNotEmpty || _showHomeGreetingsFirst) ...[
              _buildHomeGreetingSections(context),
              _buildSubcategorySections(context),
            ] else ...[
              _buildSubcategorySections(context),
              _buildHomeGreetingSections(context),
            ],
            const SizedBox(height: 12.0),
          ],
        ],
      ],
    );
  }

  // --- UI Section Builders ---

  Widget _buildQuickActionOptions(BuildContext context) {
    final isDesktop = isDesktopViewport(context);
    if (isDesktop) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20.0),
        child: Row(
          children: [
            Expanded(
              child: _buildDesktopQuickActionCard(
                label: 'Text + Frame',
                subtitle: 'Custom announcement',
                preview: _buildQuickActionMiniPreview('text'),
                onTap: () =>
                    Navigator.of(context).pushNamed(AppRoutes.plainPoster),
              ),
            ),
            const SizedBox(width: 12.0),
            Expanded(
              child: _buildDesktopQuickActionCard(
                label: 'Image + Frame',
                subtitle: 'Photo poster studio',
                preview: _buildQuickActionMiniPreview('image'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PlainPosterScreen(imageMode: true),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12.0),
            Expanded(
              child: _buildDesktopQuickActionCard(
                label: 'Greetings',
                subtitle: 'Daily wishes & quotes',
                preview: _buildQuickActionMiniPreview('greetings'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const GreetingsScreen(),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12.0),
            Expanded(
              child: _buildDesktopQuickActionCard(
                label: 'Website',
                subtitle: 'Visit web portal',
                preview: _buildQuickActionMiniPreview('website'),
                onTap: () async {
                  final uri = Uri.parse(kClientWebsiteUrl);
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                },
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Row(
        children: [
          Expanded(
            child: _buildQuickActionTile(
              label: 'Text + Frame',
              preview: _buildQuickActionMiniPreview('text'),
              onTap: () =>
                  Navigator.of(context).pushNamed(AppRoutes.plainPoster),
            ),
          ),
          const SizedBox(width: 8.0),
          Expanded(
            child: _buildQuickActionTile(
              label: 'Image + Frame',
              preview: _buildQuickActionMiniPreview('image'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PlainPosterScreen(imageMode: true),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8.0),
          Expanded(
            child: _buildQuickActionTile(
              label: 'Greetings',
              preview: _buildQuickActionMiniPreview('greetings'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const GreetingsScreen(),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8.0),
          Expanded(
            child: _buildQuickActionTile(
              label: 'Website',
              preview: _buildQuickActionMiniPreview('website'),
              onTap: () async {
                final uri = Uri.parse(kClientWebsiteUrl);
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopQuickActionCard({
    required String label,
    required String subtitle,
    required Widget preview,
    required VoidCallback onTap,
  }) {
    final Color bottomStripe = switch (label) {
      'Text + Frame' => const Color(0xFF2563EB),
      'Image + Frame' => const Color(0xFF7C3AED),
      'Greetings' => const Color(0xFFF59E0B),
      _ => const Color(0xFF10B981),
    };

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.0),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16.0),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16.0),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10.0, 12.0, 10.0, 10.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 48.0,
                        height: 48.0,
                        padding: const EdgeInsets.all(2.0),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [bottomStripe, const Color(0xFF60A5FA)],
                          ),
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(2.0),
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                          ),
                          child: ClipOval(child: preview),
                        ),
                      ),
                      const SizedBox(height: 8.0),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13.0,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2.0),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(height: 3.0, color: bottomStripe),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActionMiniPreview(String kind) {
    switch (kind) {
      case 'text':
        return Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFF8FAFC), Color(0xFFE0E7FF)],
            ),
          ),
          child: Stack(
            children: [
              const Center(
                child: Padding(
                  padding: EdgeInsets.only(bottom: 8.0),
                  child: Text(
                    'Aa',
                    style: TextStyle(
                      fontSize: 21.0,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1E3A8A),
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 13.0,
                child: Container(
                  color: const Color(0xFFFEF3C7),
                  alignment: Alignment.center,
                  child: Container(
                    width: 22.0,
                    height: 2.5,
                    decoration: BoxDecoration(
                      color: const Color(0xFF3B82F6),
                      borderRadius: BorderRadius.circular(2.0),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      case 'image':
        return Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFF0F9FF), Color(0xFFDBEAFE)],
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                top: 12.0,
                right: 14.0,
                child: Container(
                  width: 9.0,
                  height: 9.0,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFBBF24),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const Positioned(
                left: 6.0,
                right: 6.0,
                bottom: 13.0,
                child: Icon(
                  Icons.landscape_rounded,
                  size: 26.0,
                  color: Color(0xFF3B82F6),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 13.0,
                child: Container(
                  color: const Color(0xFF1E3A8A).withValues(alpha: 0.12),
                  alignment: Alignment.center,
                  child: Container(
                    width: 22.0,
                    height: 2.5,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B),
                      borderRadius: BorderRadius.circular(2.0),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      case 'greetings':
        return Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFFBEB), Color(0xFFFEF3C7)],
            ),
          ),
          child: Stack(
            children: [
              const Center(
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 26.0,
                  color: Color(0xFFD97706),
                ),
              ),
              Positioned(
                top: 11.0,
                left: 13.0,
                child: Container(
                  width: 4.5,
                  height: 4.5,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFBBF24),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Positioned(
                bottom: 12.0,
                right: 13.0,
                child: Container(
                  width: 5.0,
                  height: 5.0,
                  decoration: const BoxDecoration(
                    color: Color(0xFF60A5FA),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ),
        );
      default:
        return Container(
          color: const Color(0xFFD1FAE5),
          child: const Center(
            child: Icon(
              Icons.language_rounded,
              size: 26.0,
              color: Color(0xFF059669),
            ),
          ),
        );
    }
  }

  Widget _buildQuickActionTile({
    required String label,
    required Widget preview,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 66.0,
            height: 66.0,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFACC15), Color(0xFF2563EB)],
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF2563EB).withValues(alpha: 0.14),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.all(2.0),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
              ),
              child: ClipOval(child: preview),
            ),
          ),
          const SizedBox(height: 6.0),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11.0,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1E293B),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUpcomingFestivalsGridSection(
    AppStrings strings,
    List<FestivalItem> festivals,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section Header + View Calendar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: Row(
            children: [
              Container(
                width: 4.0,
                height: 17.0,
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
                        _searchController.text.trim().isNotEmpty
                            ? 'Search Results'
                            : "Today's Posts",
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16.0,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textNavy,
                        ),
                      ),
                    ),
                    if (_isLoadingFestivals) ...[
                      const SizedBox(width: 8.0),
                      const SizedBox(
                        width: 13.0,
                        height: 13.0,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.0,
                          color: Color(0xFF7C3AED),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              GestureDetector(
                onTap: () => _showUpcomingPostsSheet(context),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Upcoming',
                      style: TextStyle(
                        fontSize: 13.0,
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
        ),
        const SizedBox(height: 12.0),

        if (festivals.isEmpty &&
            _searchController.text.trim().isEmpty &&
            _isLoadingFestivals)
          _buildTodayPostsSkeleton(context)
        else if (festivals.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24.0),
            child: Center(
              child: Column(
                children: [
                  const Icon(
                    Icons.search_off_rounded,
                    size: 40.0,
                    color: Color(0xFF94A3B8),
                  ),
                  const SizedBox(height: 8.0),
                  Text(
                    strings.noFestivalsFound,
                    style: const TextStyle(
                      fontSize: 14.0,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 10.0),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _searchController.clear();
                        _selectedCategory = 'all';
                        _upcomingOnly = false;
                      });
                    },
                    child: Text(strings.clearSearchAction),
                  ),
                ],
              ),
            ),
          )
        else if (_searchController.text.trim().isNotEmpty)
          // Search Results: 2-Column Grid
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: festivals.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: responsiveGridColumns(context),
                crossAxisSpacing: 12.0,
                mainAxisSpacing: 12.0,
                childAspectRatio: 6 / 8,
              ),
              itemBuilder: (context, index) {
                return _buildFestivalGridCard(strings, festivals[index]);
              },
            ),
          )
        else if (isDesktopViewport(context))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20.0),
            child: Wrap(
              spacing: 18.0,
              runSpacing: 14.0,
              children: [
                for (final item in festivals)
                  _buildPosterCircleTile(
                    imageUrl: item.imageAsset,
                    label: item.name,
                    circleSize: 92.0,
                    tileWidth: 100.0,
                    onTap: () => _openFestivalItem(item),
                  ),
              ],
            ),
          )
        else
          // Today's Posts: Small Rounded Circles with Name Only
          SizedBox(
            height: 108.0,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              itemCount: festivals.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14.0),
              itemBuilder: (context, index) {
                final item = festivals[index];
                return _buildPosterCircleTile(
                  imageUrl: item.imageAsset,
                  label: item.name,
                  onTap: () => _openFestivalItem(item),
                );
              },
            ),
          ),
      ],
    );
  }

  void _openFestivalItem(FestivalItem item) {
    if (item.isUpcoming || item.isFutureLocked) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18.0),
          ),
          title: const Row(
            children: [
              Icon(Icons.lock_clock_rounded, color: Color(0xFFD97706)),
              SizedBox(width: 8.0),
              Text(
                'Coming Soon',
                style: TextStyle(fontSize: 17.0, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          content: Text(
            item.dateDisplay.isNotEmpty
                ? '${item.name} will be available on ${item.dateDisplay}.'
                : '${item.name} will be available soon.',
            style: const TextStyle(fontSize: 14.0, color: Color(0xFF475569)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    Navigator.of(context).pushNamed(AppRoutes.festivalDetail, arguments: item);
  }

  Widget _buildFestivalGridCard(AppStrings strings, FestivalItem item) {
    return RepaintBoundary(
      child: InkWell(
        borderRadius: BorderRadius.circular(16.0),
        onTap: () => _openFestivalItem(item),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16.0),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16.0),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Full uncropped template preview
                Container(
                  color: const Color(0xFFF8FAFC),
                  child: item.isVideo
                      ? _AutoPlayVideoThumbnail(
                          videoUrl: item.imageAsset,
                          iconSize: 44.0,
                        )
                      : _buildAdminImage(
                          item.imageAsset,
                          width: double.infinity,
                          height: double.infinity,
                          fit: BoxFit.contain,
                          cacheWidth: 420,
                        ),
                ),

                if (item.isUpcoming)
                  Positioned(
                    top: 8.0,
                    right: 8.0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7.0,
                        vertical: 3.0,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(10.0),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.12),
                            blurRadius: 3,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.access_time_rounded,
                            size: 10.0,
                            color: Color(0xFFD97706),
                          ),
                          const SizedBox(width: 3.0),
                          Text(
                            strings.upcomingStatusBadge,
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFD97706),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // Clearly visible Date Pill Badge
                if (item.dateDisplay.isNotEmpty)
                  Positioned(
                    bottom: 8.0,
                    left: 8.0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8.0,
                        vertical: 4.0,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.82),
                        borderRadius: BorderRadius.circular(8.0),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.calendar_month_rounded,
                            size: 11.0,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 4.0),
                          Text(
                            item.dateDisplay,
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPosterCircleTile({
    required String imageUrl,
    required VoidCallback onTap,
    String? label,
    bool isLocked = false,
    double circleSize = 72.0,
    double tileWidth = 76.0,
  }) {
    final hasLabel = label != null && label.trim().isNotEmpty;
    final resolvedTileWidth = hasLabel ? tileWidth : circleSize;
    final innerImageSize = (circleSize - 9.0).clamp(40.0, 140.0);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: InkWell(
        borderRadius: BorderRadius.circular(14.0),
        onTap: onTap,
        child: SizedBox(
        width: resolvedTileWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: circleSize,
                  height: circleSize,
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFFACC15), Color(0xFF2563EB)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF2563EB).withValues(alpha: 0.14),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(2.0),
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
                    ),
                    child: ClipOval(
                      child: _buildAdminImage(
                        imageUrl,
                        width: innerImageSize,
                        height: innerImageSize,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ),
                if (isLocked)
                  const Positioned(
                    top: -2,
                    right: -2,
                    child: VipLockBadge(compact: true),
                  ),
              ],
            ),
            if (hasLabel) ...[
              const SizedBox(height: 6.0),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11.0,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                  color: Color(0xFF1E293B),
                ),
              ),
            ],
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildPosterSquareTile({
    required String imageUrl,
    required VoidCallback onTap,
    String? label,
    bool isLocked = false,
    bool isVideo = false,
    double tileSize = 72.0,
    double? tileHeight,
    double tileWidth = 76.0,
  }) {
    final hasLabel = label != null && label.trim().isNotEmpty;
    final resolvedTileWidth = hasLabel ? tileWidth : tileSize;
    final resolvedTileHeight = tileHeight ?? (tileSize * 1.25);
    final innerImageWidth = (tileSize - 6.0).clamp(40.0, 220.0);
    final innerImageHeight = (resolvedTileHeight - 6.0).clamp(50.0, 280.0);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: InkWell(
        borderRadius: BorderRadius.circular(14.0),
        onTap: onTap,
        child: SizedBox(
        width: resolvedTileWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: tileSize,
                  height: resolvedTileHeight,
                  padding: const EdgeInsets.all(3.0),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12.0),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(9.0),
                    child: (isVideo || isVideoMediaUrl(imageUrl))
                        ? SizedBox(
                            width: innerImageWidth,
                            height: innerImageHeight,
                            child: _AutoPlayVideoThumbnail(
                              videoUrl: imageUrl,
                              iconSize: 24.0,
                              compact: true,
                            ),
                          )
                        : _buildAdminImage(
                            imageUrl,
                            width: innerImageWidth,
                            height: innerImageHeight,
                            fit: BoxFit.cover,
                          ),
                  ),
                ),
                if (isLocked)
                  const Positioned(
                    top: -4,
                    right: -4,
                    child: VipLockBadge(compact: true),
                  ),
              ],
            ),
            if (hasLabel) ...[
              const SizedBox(height: 6.0),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11.0,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                  color: Color(0xFF1E293B),
                ),
              ),
            ],
          ],
        ),
      ),
      ),
    );
  }

  void _openHomeCategoryDetail(
    BuildContext context,
    _HomeCategoryItemData item,
  ) {
    Navigator.of(context)
        .pushNamed(AppRoutes.festivalDetail, arguments: item.routeArguments);
  }

  void _showCategoryItemsSheet(
    BuildContext context, {
    required String title,
    required Color accentColor,
    required List<_HomeCategoryItemData> items,
    required bool isLocked,
  }) {
    final isDesktop = isDesktopViewport(context);

    Widget buildBody(BuildContext ctx, ScrollController? scrollController) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 18.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isDesktop) ...[
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14.0),
            ],
            Row(
              children: [
                Container(
                  width: 4.0,
                  height: 18.0,
                  decoration: BoxDecoration(
                    color: accentColor,
                    borderRadius: BorderRadius.circular(2.0),
                  ),
                ),
                const SizedBox(width: 8.0),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18.0,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textNavy,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            const Divider(),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final columns = responsiveGridColumns(
                    context,
                    mobile: 2,
                    desktop: 3,
                    wideDesktop: 4,
                  );
                  const spacing = 12.0;
                  final tileWidth =
                      (constraints.maxWidth - spacing * (columns - 1)) /
                      columns;
                  return SingleChildScrollView(
                    controller: scrollController,
                    padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
                    child: Wrap(
                      spacing: spacing,
                      runSpacing: spacing,
                      children: [
                        for (final item in items)
                          SizedBox(
                            width: tileWidth,
                            height: tileWidth / (1.5 / 2.0),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16.0),
                              onTap: () {
                                Navigator.of(ctx).pop();
                                _openHomeCategoryDetail(context, item);
                              },
                              child: Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(16.0),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.04,
                                      ),
                                      blurRadius: 8,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(16.0),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      (item.isVideo ||
                                              isVideoMediaUrl(item.imageUrl))
                                          ? _AutoPlayVideoThumbnail(
                                              videoUrl: item.imageUrl,
                                              iconSize: 40.0,
                                            )
                                          : _buildAdminImage(
                                              item.imageUrl,
                                              width: double.infinity,
                                              height: double.infinity,
                                              fit: BoxFit.contain,
                                            ),
                                      if (isLocked)
                                        const Positioned(
                                          top: 8,
                                          right: 8,
                                          child: VipLockBadge(compact: true),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      );
    }

    showAdaptiveModalSheet<void>(
      context: context,
      isScrollControlled: true,
      desktopMaxWidth: 920.0,
      desktopHeightFactor: 0.85,
      backgroundColor: Colors.white,
      builder: (ctx) => isDesktop
          ? buildBody(ctx, null)
          : DraggableScrollableSheet(
              initialChildSize: 0.78,
              maxChildSize: 0.95,
              minChildSize: 0.5,
              expand: false,
              builder: (_, scrollController) =>
                  buildBody(ctx, scrollController),
            ),
    );
  }

  Widget _buildSingleLineCategorySection(
    BuildContext context, {
    required String sectionKeyId,
    required String title,
    required Color accentColor,
    required List<_HomeCategoryItemData> items,
    required bool isLocked,
  }) {
    if (items.isEmpty) {
      return const SizedBox.shrink();
    }

    final isDesktop = isDesktopViewport(context);
    final int minPerLine = isDesktop ? 5 : 4;
    final double maxCircleSize = isDesktop ? 136.0 : 72.0;
    final double minSpacing = isDesktop ? 14.0 : 10.0;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: isDesktop ? 20.0 : 16.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : MediaQuery.sizeOf(context).width - 32.0;
          final rawFit =
              ((maxWidth + minSpacing) / (maxCircleSize + minSpacing)).floor();
          final slotTarget = rawFit < minPerLine ? minPerLine : rawFit;
          final fitCount = slotTarget.clamp(1, items.length);
          final double circleSize = slotTarget > rawFit
              ? ((maxWidth - (minPerLine - 1) * minSpacing) / minPerLine).clamp(
                  52.0,
                  maxCircleSize,
                )
              : maxCircleSize;
          final hasMore = items.length > fitCount;
          final visibleItems = items.take(fitCount).toList(growable: false);
          final fillWidth = slotTarget > 1 && visibleItems.length == slotTarget;

          return Column(
            key: Key('category_section_$sectionKeyId'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 4.0,
                    height: 17.0,
                    decoration: BoxDecoration(
                      color: accentColor,
                      borderRadius: BorderRadius.circular(2.0),
                    ),
                  ),
                  const SizedBox(width: 8.0),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: isDesktop ? 17.5 : 16.0,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textNavy,
                      ),
                    ),
                  ),
                  if (hasMore)
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        key: Key('view_more_$sectionKeyId'),
                        onTap: () => _showCategoryItemsSheet(
                          context,
                          title: title,
                          accentColor: accentColor,
                          items: items,
                          isLocked: isLocked,
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'View More',
                              style: TextStyle(
                                fontSize: 13.0,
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
                    ),
                ],
              ),
              const SizedBox(height: 12.0),
              Row(
                mainAxisAlignment: fillWidth
                    ? MainAxisAlignment.spaceBetween
                    : MainAxisAlignment.start,
                children: [
                  for (var i = 0; i < visibleItems.length; i++) ...[
                    if (!fillWidth && i > 0) SizedBox(width: minSpacing),
                    _buildPosterSquareTile(
                      imageUrl: visibleItems[i].imageUrl,
                      isLocked: isLocked,
                      isVideo: visibleItems[i].isVideo,
                      tileSize: circleSize,
                      tileWidth: circleSize,
                      tileHeight: circleSize * 1.32,
                      onTap: () =>
                          _openHomeCategoryDetail(context, visibleItems[i]),
                    ),
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  List<_HomeCategoryItemData> _buildHomeCategoryItems({
    required String title,
    required List<FestivalPosterTemplate> templates,
    required bool isLocked,
    String? subCategoryId,
    String? greetingId,
  }) {
    final isGreeting = greetingId != null && greetingId.isNotEmpty;
    final festivalBaseId = isGreeting
        ? 'greeting_$greetingId'
        : 'custom_subcat_${(subCategoryId != null && subCategoryId.isNotEmpty) ? subCategoryId : title.hashCode}';

    return [
      for (var index = 0; index < templates.length; index++)
        () {
          final selected = templates[index];
          final orderedTemplates = <FestivalPosterTemplate>[
            selected,
            for (var i = 0; i < templates.length; i++)
              if (i != index) templates[i],
          ];
          final hasOnlyVideos =
              templates.isNotEmpty && templates.every((t) => t.isVideo);
          final festival = FestivalItem(
            id: festivalBaseId,
            name: title,
            nameGu: title,
            nameHi: title,
            dateDisplay: isGreeting ? 'Greeting' : '',
            category: isGreeting ? 'greetings' : 'custom',
            categoryName: title,
            imageAsset: selected.imageAsset,
            isEditable: !hasOnlyVideos,
            mediaType: hasOnlyVideos ? 'video' : 'image',
            allowBottomFrameOnly: hasOnlyVideos,
            framePosition: hasOnlyVideos ? 'bottom' : 'overlay',
            greetingId: isGreeting ? greetingId : null,
            recommendedFrameId: selected.recommendedFrameId,
            isLocked: isLocked,
            templateCount: orderedTemplates.length,
            posterTemplates: orderedTemplates,
          );
          return _HomeCategoryItemData(
            imageUrl: selected.imageAsset,
            isVideo: selected.isVideo,
            routeArguments: {
              'title': title,
              'imageAsset': selected.imageAsset,
              'mediaType': selected.mediaType,
              'isEditable': !selected.isVideo,
              'autoOpenFirstTemplate': true,
              'festival': festival,
              if (subCategoryId != null && subCategoryId.isNotEmpty)
                'subCategoryId': subCategoryId,
              if (isGreeting) 'greetingId': greetingId,
              if (selected.imageId != null && selected.imageId!.isNotEmpty)
                'imageId': selected.imageId,
              if (selected.recommendedFrameId != null &&
                  selected.recommendedFrameId!.isNotEmpty)
                'recommendedFrameId': selected.recommendedFrameId,
              if (selected.regions != null) 'regions': selected.regions,
              if (selected.photoRegion != null)
                'photoRegion': selected.photoRegion,
            },
          );
        }(),
    ];
  }

  Widget _buildSubcategorySections(BuildContext context) {
    if (_homeSubcategorySections.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final section in _homeSubcategorySections) ...[
          _buildSingleLineCategorySection(
            context,
            sectionKeyId: section.id.isNotEmpty ? section.id : section.title,
            title: section.title,
            accentColor: const Color(0xFF7C3AED),
            isLocked: section.isLocked,
            items: _buildHomeCategoryItems(
              title: section.title,
              isLocked: section.isLocked,
              subCategoryId: section.id,
              templates: [
                for (var index = 0; index < section.imageUrls.length; index++)
                  () {
                    final imgUrl = section.imageUrls[index];
                    final imgMeta = index < section.images.length
                        ? section.images[index]
                        : null;
                    final imageId = imgMeta?.imageId ?? '';
                    final subPrefix = section.id.isNotEmpty
                        ? section.id
                        : section.title.hashCode.toString();
                    final isVideoItem =
                        imgMeta?.isVideo ?? isVideoMediaUrl(imgUrl);
                    return FestivalPosterTemplate(
                      id: imageId.isNotEmpty
                          ? 'subcat_${subPrefix}_$imageId'
                          : 'subcat_${subPrefix}_$index',
                      title: section.title,
                      imageAsset: imgUrl,
                      regions: imgMeta?.regions,
                      photoRegion: imgMeta?.photoRegion,
                      imageWidth: imgMeta?.imageWidth,
                      imageHeight: imgMeta?.imageHeight,
                      imageId: imageId.isNotEmpty ? imageId : null,
                      recommendedFrameId: imgMeta?.recommendedFrameId,
                      mediaType: isVideoItem ? 'video' : 'image',
                      isEditable: !isVideoItem,
                      allowBottomFrameOnly: isVideoItem,
                      framePosition: isVideoItem ? 'bottom' : 'overlay',
                    );
                  }(),
              ],
            ),
          ),
          const SizedBox(height: 18.0),
        ],
      ],
    );
  }

  Widget _buildHomeGreetingSections(BuildContext context) {
    if (_homeGreetings.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final greeting in _homeGreetings) ...[
          _buildSingleLineCategorySection(
            context,
            sectionKeyId: greeting.id.isNotEmpty ? greeting.id : greeting.title,
            title: greeting.title,
            accentColor: const Color(0xFFDB2777),
            isLocked: greeting.isLocked,
            items: _buildHomeCategoryItems(
              title: greeting.title,
              isLocked: greeting.isLocked,
              greetingId: greeting.id,
              templates: [
                for (var index = 0; index < greeting.cards.length; index++)
                  () {
                    final card = greeting.cards[index];
                    return FestivalPosterTemplate(
                      id: card.imageId.isNotEmpty
                          ? 'greeting_${greeting.id}_${card.imageId}'
                          : 'greeting_${greeting.id}_$index',
                      title: greeting.title,
                      imageAsset: card.imageUrl,
                      regions: card.regions,
                      photoRegion: card.photoRegion,
                      greetingId: greeting.id,
                      imageId: card.imageId.isNotEmpty ? card.imageId : null,
                      recommendedFrameId: card.recommendedFrameId,
                      imageWidth: card.imageWidth,
                      imageHeight: card.imageHeight,
                      isEditable: true,
                    );
                  }(),
              ],
            ),
          ),
          const SizedBox(height: 18.0),
        ],
      ],
    );
  }

  // --- Helper: Render admin URL or local asset image ---

  Widget _buildNetworkImageWithLoader(
    String url, {
    double? width,
    double? height,
    BoxFit fit = BoxFit.cover,
    int? cacheWidth,
    double borderRadius = 8.0,
  }) {
    return Image.network(
      url,
      width: width,
      height: height,
      cacheWidth: kIsWeb ? null : cacheWidth,
      fit: fit,
      gaplessPlayback: true,
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) return child;
        return _HomeSkeletonBox(
          width: width,
          height: height,
          borderRadius: borderRadius,
          showLoaderIndicator: true,
        );
      },
      errorBuilder: (ctx, err, stack) => Container(
        width: width,
        height: height,
        color: const Color(0xFFF1F5F9),
        child: const Center(
          child: Icon(
            Icons.image_outlined,
            color: Color(0xFF94A3B8),
            size: 28,
          ),
        ),
      ),
    );
  }

  Widget _buildTodayPostsSkeleton(BuildContext context) {
    final isDesktop = isDesktopViewport(context);
    final circleSize = isDesktop ? 92.0 : 72.0;
    final count = isDesktop ? 5 : 4;
    final items = List.generate(
      count,
      (idx) => SizedBox(
        width: isDesktop ? 100.0 : circleSize,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _HomeSkeletonBox(
              width: circleSize,
              height: circleSize,
              borderRadius: circleSize / 2,
              showLoaderIndicator: idx == 0,
            ),
            const SizedBox(height: 6.0),
            const _HomeSkeletonBox(width: 60.0, height: 10.0, borderRadius: 5.0),
          ],
        ),
      ),
    );

    if (isDesktop) {
      return Padding(
        key: const ValueKey('home_today_posts_loader'),
        padding: const EdgeInsets.symmetric(horizontal: 20.0),
        child: Wrap(spacing: 18.0, runSpacing: 14.0, children: items),
      );
    }

    return SizedBox(
      key: const ValueKey('home_today_posts_loader'),
      height: 108.0,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16.0),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14.0),
        itemBuilder: (_, idx) => items[idx],
      ),
    );
  }

  Widget _buildCategorySectionsSkeleton(BuildContext context) {
    final isDesktop = isDesktopViewport(context);
    final hPad = isDesktop ? 20.0 : 16.0;
    final count = isDesktop ? 5 : 4;
    final spacing = isDesktop ? 14.0 : 10.0;

    return Padding(
      key: const ValueKey('home_categories_loader'),
      padding: EdgeInsets.symmetric(horizontal: hPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var sectionIdx = 0; sectionIdx < 2; sectionIdx++) ...[
            Row(
              children: [
                Container(
                  width: 4.0,
                  height: 17.0,
                  decoration: BoxDecoration(
                    color: const Color(0xFFDDD6FE),
                    borderRadius: BorderRadius.circular(2.0),
                  ),
                ),
                const SizedBox(width: 8.0),
                _HomeSkeletonBox(
                  width: sectionIdx == 0 ? 148.0 : 124.0,
                  height: 16.0,
                  borderRadius: 6.0,
                ),
              ],
            ),
            const SizedBox(height: 12.0),
            LayoutBuilder(
              builder: (context, constraints) {
                final maxW = constraints.maxWidth.isFinite
                    ? constraints.maxWidth
                    : MediaQuery.sizeOf(context).width - (hPad * 2);
                final tileW = ((maxW - (spacing * (count - 1))) / count).clamp(
                  56.0,
                  isDesktop ? 136.0 : 88.0,
                );
                final tileH = tileW * 1.32;
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = 0; i < count; i++)
                      _HomeSkeletonBox(
                        width: tileW,
                        height: tileH,
                        borderRadius: 12.0,
                        showLoaderIndicator: sectionIdx == 0 && i == 0,
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18.0),
          ],
        ],
      ),
    );
  }

  Widget _buildAdminImage(
    String src, {
    double? width,
    double? height,
    BoxFit fit = BoxFit.cover,
    int? cacheWidth,
  }) {
    final effectiveCacheWidth =
        cacheWidth ??
        ((width != null && width.isFinite && width > 0)
            ? (width * 2).round().clamp(120, 480)
            : null);
    final isNetwork = src.startsWith('http://') || src.startsWith('https://');
    if (isNetwork) {
      return _buildNetworkImageWithLoader(
        src,
        width: width,
        height: height,
        cacheWidth: effectiveCacheWidth,
        fit: fit,
      );
    }
    if (src.startsWith('assets/')) {
      return Image.asset(
        src,
        width: width,
        height: height,
        cacheWidth: effectiveCacheWidth,
        fit: fit,
      );
    }
    // Relative path â€” resolve via admin base URL
    final resolved = AppConfigService.instance.resolveMediaUrl(src);
    return _buildNetworkImageWithLoader(
      resolved,
      width: width,
      height: height,
      cacheWidth: effectiveCacheWidth,
      fit: fit,
    );
  }

  // --- Bottom Navigation Bar ---

  void _onHeroSlideTapped(Map<String, String> slider) {
    final festivalId = slider['festivalId']?.trim() ?? '';
    if (festivalId.isEmpty) return;

    FestivalItem? matched;
    for (final f in _adminFestivals) {
      if (f.id == festivalId) {
        matched = f;
        break;
      }
    }
    matched ??= _festivalService
        .getUpcomingFestivals()
        .where((f) => f.id == festivalId)
        .firstOrNull;

    if (matched != null) {
      _openFestivalItem(matched);
      return;
    }

    Navigator.of(context).pushNamed(
      AppRoutes.festivalDetail,
      arguments: {
        'festivalId': festivalId,
        'title': slider['title'] ?? 'Festival',
        'imageAsset': slider['imageUrl'] ?? '',
        'isEditable': slider['isEditable'] == 'true',
      },
    );
  }

  Widget _buildHeroSection() {
    if (_heroSliders.isEmpty) {
      if (!_isLoadingSliders) {
        return const SizedBox.shrink();
      }
      final isDesktop = isDesktopViewport(context);
      final heroHorizontalPad = isDesktop ? 20.0 : 12.0;
      final heroHeight = isDesktop ? 270.0 : 210.0;
      return Padding(
        key: const ValueKey('home_hero_loader'),
        padding: EdgeInsets.fromLTRB(
          heroHorizontalPad,
          6.0,
          heroHorizontalPad,
          6.0,
        ),
        child: _HomeSkeletonBox(
          height: heroHeight,
          borderRadius: 22.0,
          showLoaderIndicator: true,
          label: 'Loading featured banners...',
        ),
      );
    }

    final isDesktop = isDesktopViewport(context);
    final heroHorizontalPad = isDesktop ? 20.0 : 12.0;
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final effectiveHeroWidth =
        ((isDesktop ? viewportWidth - 520.0 : viewportWidth) -
                (heroHorizontalPad * 2))
            .clamp(240.0, 960.0);
    final hasLandscapeHeroAd = _heroSliders.any((s) => s['isHeroAd'] == 'true');
    final heroHeight = hasLandscapeHeroAd
        ? (effectiveHeroWidth * 9.0 / 16.0).clamp(210.0, 340.0)
        : (isDesktop ? 310.0 : 245.0);

    return Column(
      children: [
        const SizedBox(height: 6.0),
        SizedBox(
          height: heroHeight,
          child: Stack(
            children: [
              PageView.builder(
                controller: _heroPageController,
                itemCount: _heroSliders.length > 1 ? null : _heroSliders.length,
                onPageChanged: (index) {
                  setState(() => _heroCurrentPage = index);
                },
                itemBuilder: (context, index) {
                  final slider = _heroSliders[index % _heroSliders.length];
                  final imageUrl = slider['imageUrl'] ?? '';
                  return Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: heroHorizontalPad,
                    ),
                    child: GestureDetector(
                      onTap: () => _onHeroSlideTapped(slider),
                      child: RepaintBoundary(
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(22.0),
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFFFFFDF7), Color(0xFFF3F5FB)],
                            ),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.05),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Center(
                            child: Image.network(
                              imageUrl,
                              width: double.infinity,
                              height: double.infinity,
                              fit: BoxFit.contain,
                              cacheWidth: kIsWeb
                                  ? null
                                  : (isDesktop ? 960 : 720),
                              gaplessPlayback: true,
                              loadingBuilder:
                                  (context, child, loadingProgress) {
                                    if (loadingProgress == null) return child;
                                    return const _HomeSkeletonBox(
                                      width: double.infinity,
                                      height: double.infinity,
                                      borderRadius: 22.0,
                                      showLoaderIndicator: true,
                                    );
                                  },
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              if (isDesktop && _heroSliders.length > 1) ...[
                Positioned(
                  left: 28.0,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.9),
                      shape: const CircleBorder(),
                      elevation: 3,
                      child: IconButton(
                        tooltip: 'Previous slide',
                        icon: const Icon(
                          Icons.chevron_left_rounded,
                          color: Color(0xFF0F172A),
                        ),
                        onPressed: () {
                          _heroPageController.previousPage(
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOut,
                          );
                        },
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 28.0,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.9),
                      shape: const CircleBorder(),
                      elevation: 3,
                      child: IconButton(
                        tooltip: 'Next slide',
                        icon: const Icon(
                          Icons.chevron_right_rounded,
                          color: Color(0xFF0F172A),
                        ),
                        onPressed: () {
                          _heroPageController.nextPage(
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOut,
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (_heroSliders.length > 1) ...[
          const SizedBox(height: 10.0),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(_heroSliders.length, (index) {
              final isActive =
                  (_heroCurrentPage % _heroSliders.length) == index;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                margin: const EdgeInsets.symmetric(horizontal: 3.0),
                height: 6.0,
                width: isActive ? 20.0 : 6.0,
                decoration: BoxDecoration(
                  color: isActive
                      ? const Color(0xFF0056D2)
                      : const Color(0xFFC7D2FE),
                  borderRadius: BorderRadius.circular(3.0),
                ),
              );
            }),
          ),
        ],
        const SizedBox(height: 12.0),
      ],
    );
  }

  Widget _buildBottomNavigationBar(AppStrings strings) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20.0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 6.0),
      child: Row(
        children: [
          Expanded(
            child: _buildNavItem(
              index: 0,
              label: strings.navHome,
              icon: Icons.home_rounded,
            ),
          ),
          Expanded(
            child: _buildNavItem(
              index: 2,
              label: 'Buy Frames',
              icon: Icons.shopping_bag_outlined,
            ),
          ),
          Expanded(
            child: _buildNavItem(
              index: 3,
              label: strings.navMyDesigns,
              icon: Icons.photo_library_outlined,
            ),
          ),
          Expanded(
            child: _buildNavItem(
              index: 4,
              label: strings.navProfile,
              icon: Icons.person_outline_rounded,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem({
    required int index,
    required String label,
    required IconData icon,
  }) {
    final isSelected = _selectedNavIndex == index;
    final color = isSelected
        ? const Color(0xFF6D28D9)
        : const Color(0xFF64748B);

    return InkWell(
      onTap: () => _onNavTapped(index),
      borderRadius: BorderRadius.circular(16.0),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 6.0),
        decoration: isSelected
            ? BoxDecoration(
                color: const Color(0xFFEDE9FE),
                borderRadius: BorderRadius.circular(20.0),
              )
            : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22.0, color: color),
            const SizedBox(height: 2.0),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11.0,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
// Buy Frames Bottom Sheet
// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

String _normalizeFramePriceValue(String rawPrice) {
  return rawPrice
      .trim()
      .replaceAll('â‚¹', '')
      .replaceFirst(RegExp(r'^[\u20B9\s]+'), '')
      .trim();
}

@visibleForTesting
String buildBuyFrameOrderMessage({
  required String template,
  required Map<String, dynamic> item,
  String? uniqueId,
}) {
  final uid = uniqueId?.trim() ?? '';
  final title = (item['title']?.toString() ?? '').trim();
  final price = _normalizeFramePriceValue(item['price']?.toString() ?? '');
  final frameId = (item['_id'] ?? item['id'] ?? '').toString().trim();

  final formatted = template
      .replaceAll('â‚¹', '\u20B9')
      .replaceAll('{{frameTitle}}', title.isNotEmpty ? title : 'Custom Frame')
      .replaceAll('{{frameId}}', frameId)
      .replaceAll('{{price}}', price)
      .replaceAll('{{uniqueId}}', uid.isNotEmpty ? uid : 'N/A')
      // Never leak raw downloadable frame image URLs in WhatsApp order text.
      .replaceAll('{{imageUrl}}', '');

  return formatted
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
      .replaceAll(RegExp(r'\s+([.,!?)])'), r'$1')
      .trim();
}

@visibleForTesting
Widget buildBuyFramesSheetForTest({
  dynamic currentUser,
  Map<String, dynamic>? initialFrameStore,
}) {
  return _BuyFramesSheet(
    currentUser: currentUser,
    initialFrameStore: initialFrameStore,
  );
}

class _BuyFramesSheet extends StatefulWidget {
  const _BuyFramesSheet({this.currentUser, this.initialFrameStore});
  final dynamic currentUser; // UserProfile?
  final Map<String, dynamic>? initialFrameStore;

  @override
  State<_BuyFramesSheet> createState() => _BuyFramesSheetState();
}

class _BuyFramesSheetState extends State<_BuyFramesSheet> {
  bool _loading = true;
  String _title = 'Buy Frames';
  String _subtitle = 'Premium election & personal frames';
  String _buyButtonLabel = 'Order on WhatsApp';
  String _defaultOrderMessage =
      'Hi! I want to order "{{frameTitle}}" (\u20B9{{price}}). My ID: #{{uniqueId}}';
  String _whatsappDigits = '';
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    final initialStore = widget.initialFrameStore;
    if (initialStore != null) {
      _applyFrameStore(initialStore);
      _loading = false;
    } else {
      _loadFrameStore();
    }
  }

  Future<void> _loadFrameStore() async {
    final config = AppConfigService.instance.config;
    final fs = config.frameStore;
    if (fs != null) {
      _applyFrameStore(fs);
    } else {
      await AppConfigService.instance.refreshConfig();
      final refreshed = AppConfigService.instance.config;
      if (refreshed.frameStore != null) {
        _applyFrameStore(refreshed.frameStore!);
      } else {
        try {
          final base = AppConfigService.instance.serverBaseUrl.replaceAll(
            RegExp(r'/+$'),
            '',
          );
          final res = await http
              .get(Uri.parse('$base/api/app/frame-store'))
              .timeout(const Duration(seconds: 10));
          if (res.statusCode == 200) {
            final decoded = jsonDecode(res.body);
            if (decoded is Map<String, dynamic>) {
              final data = decoded['data'] is Map<String, dynamic>
                  ? decoded['data'] as Map<String, dynamic>
                  : decoded;
              final store = data['frameStore'] is Map<String, dynamic>
                  ? data['frameStore'] as Map<String, dynamic>
                  : data;
              _applyFrameStore(store);
            }
          }
        } catch (_) {}
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  void _applyFrameStore(Map<String, dynamic> fs) {
    _title = fs['popupTitle']?.toString() ?? 'Buy Frames';
    _subtitle =
        fs['popupSubtitle']?.toString() ?? 'Premium election & personal frames';
    _buyButtonLabel = fs['buyButtonLabel']?.toString() ?? 'Order on WhatsApp';
    _defaultOrderMessage =
        fs['defaultOrderMessage']?.toString() ?? _defaultOrderMessage;
    _whatsappDigits =
        fs['whatsappDigits']?.toString() ??
        AppConfigService.instance.config.whatsappDigits;
    final rawItems = fs['activeItems'];
    if (rawItems is List) {
      _items = rawItems
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
  }

  Future<void> _orderFrame(Map<String, dynamic> item) async {
    final uid = await resolveSupportUniqueId(
      (widget.currentUser as dynamic)?.uniqueId?.toString(),
    );
    final digits =
        (_whatsappDigits.isNotEmpty
                ? _whatsappDigits
                : AppConfigService.instance.config.whatsappDigits)
            .replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return;

    final msg = buildBuyFrameOrderMessage(
      template: _defaultOrderMessage,
      item: item,
      uniqueId: uid,
    );
    final encoded = Uri.encodeComponent(msg);

    final waUri = Uri.parse('https://wa.me/$digits?text=$encoded');
    if (await canLaunchUrl(waUri)) {
      final launched = await launchUrl(
        waUri,
        mode: LaunchMode.externalApplication,
      );
      if (launched) return;
    }

    final appUri = Uri.parse('whatsapp://send?phone=$digits&text=$encoded');
    if (await canLaunchUrl(appUri)) {
      await launchUrl(appUri, mode: LaunchMode.externalApplication);
    }
  }

  void _showFramePreviewDialog({
    required Map<String, dynamic> item,
    required String imgUrl,
    required String title,
    required String price,
    required String badge,
    required String desc,
  }) {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (badge.isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(bottom: 4),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              badge,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFD97706),
                              ),
                            ),
                          ),
                        Text(
                          title.isNotEmpty ? title : 'Frame Preview',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('btn_close_frame_preview'),
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(dialogCtx).pop(),
                  ),
                ],
              ),
            ),
            // Full Frame Image Preview
            Flexible(
              child: Container(
                constraints: const BoxConstraints(maxHeight: 420),
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                clipBehavior: Clip.antiAlias,
                child: imgUrl.isNotEmpty
                    ? InteractiveViewer(
                        minScale: 1.0,
                        maxScale: 4.0,
                        child: Image.network(
                          imgUrl,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const Center(
                            child: Icon(
                              Icons.image_outlined,
                              size: 64,
                              color: Color(0xFFCBD5E1),
                            ),
                          ),
                        ),
                      )
                    : const Center(
                        child: Icon(
                          Icons.image_outlined,
                          size: 64,
                          color: Color(0xFFCBD5E1),
                        ),
                      ),
              ),
            ),
            if (desc.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Text(
                  desc,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF64748B),
                  ),
                ),
              ),
            // Price + Order on WhatsApp Footer
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Text(
                    price.isNotEmpty ? '\u20B9$price' : 'Free',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF16A34A),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      key: const ValueKey('btn_preview_order_whatsapp'),
                      onPressed: () => _orderFrame(item),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF25D366),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.chat_rounded, size: 18),
                      label: Text(
                        _buyButtonLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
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

  @override
  Widget build(BuildContext context) {
    final isDesktop = isDesktopViewport(context);

    Widget buildBody(ScrollController? scrollCtrl) {
      return Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: isDesktop
              ? BorderRadius.circular(24)
              : const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            if (!isDesktop) ...[
              // Handle bar
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ] else
              const SizedBox(height: 18),
            // Header
            if (isDesktop)
              Container(
                margin: const EdgeInsets.fromLTRB(20, 16, 20, 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFEFF6FF), Color(0xFFE0E7FF)],
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.shopping_cart_outlined,
                        color: Color(0xFF2563EB),
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _title,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                          Text(
                            _subtitle,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF475569),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _title,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                          Text(
                            _subtitle,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 20),
            ],
            // Content
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _items.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.shopping_bag_outlined,
                            size: 48,
                            color: Color(0xFF94A3B8),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'No frames available right now.',
                            style: TextStyle(color: Color(0xFF64748B)),
                          ),
                          const SizedBox(height: 8),
                          TextButton.icon(
                            onPressed: () async {
                              final digits = AppConfigService
                                  .instance
                                  .config
                                  .whatsappDigits;
                              if (digits.isNotEmpty) {
                                final uid = await resolveSupportUniqueId(
                                  (widget.currentUser as dynamic)?.uniqueId
                                      ?.toString(),
                                );
                                final msg =
                                    'Hi! I want to enquire about personal frames. My ID: #$uid';
                                final uri = Uri.parse(
                                  'https://wa.me/$digits?text=${Uri.encodeComponent(msg)}',
                                );
                                final ok = await canLaunchUrl(uri);
                                if (ok) {
                                  await launchUrl(
                                    uri,
                                    mode: LaunchMode.externalApplication,
                                  );
                                }
                              }
                            },
                            icon: const Icon(
                              Icons.chat_rounded,
                              color: Color(0xFF25D366),
                            ),
                            label: const Text('Ask on WhatsApp'),
                          ),
                        ],
                      ),
                    )
                  : GridView.builder(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: responsiveGridColumns(
                          context,
                          mobile: 2,
                          desktop: 3,
                          wideDesktop: 4,
                        ),
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        childAspectRatio: 0.54,
                      ),
                      itemCount: _items.length,
                      itemBuilder: (ctx, i) {
                        final item = _items[i];
                        final imgUrl = AppConfigService.instance
                            .resolveMediaUrl(
                              item['imageUrl']?.toString() ?? '',
                            );
                        final title = item['title']?.toString() ?? '';
                        final rawPrice = item['price']?.toString() ?? '';
                        final price = _normalizeFramePriceValue(rawPrice);
                        final badge = item['badge']?.toString() ?? '';
                        final desc = item['description']?.toString() ?? '';

                        return Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.05),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Frame image (tap to preview full image & buy)
                              Expanded(
                                child: GestureDetector(
                                  onTap: () => _showFramePreviewDialog(
                                    item: item,
                                    imgUrl: imgUrl,
                                    title: title,
                                    price: price,
                                    badge: badge,
                                    desc: desc,
                                  ),
                                  child: ClipRRect(
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(16),
                                    ),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        Container(
                                          color: const Color(0xFFF8FAFC),
                                          child: imgUrl.isNotEmpty
                                              ? Image.network(
                                                  imgUrl,
                                                  fit: BoxFit.contain,
                                                  cacheWidth: 320,
                                                  errorBuilder: (_, _, _) =>
                                                      const Icon(
                                                        Icons.image_outlined,
                                                        size: 48,
                                                        color: Color(0xFFCBD5E1),
                                                      ),
                                                )
                                              : const Icon(
                                                  Icons.image_outlined,
                                                  size: 48,
                                                  color: Color(0xFFCBD5E1),
                                                ),
                                        ),
                                        Positioned(
                                          top: 6,
                                          right: 6,
                                          child: Container(
                                            padding: const EdgeInsets.all(4),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withValues(
                                                alpha: 0.45,
                                              ),
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(
                                              Icons.zoom_in_rounded,
                                              size: 14,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (badge.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFEF3C7),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          badge,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFFD97706),
                                          ),
                                        ),
                                      ),
                                    if (badge.isNotEmpty)
                                      const SizedBox(height: 4),
                                    Text(
                                      title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF1E293B),
                                      ),
                                    ),
                                    if (desc.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        desc,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 6),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            price.isNotEmpty
                                                ? '\u20B9$price'
                                                : 'Free',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w900,
                                              color: Color(0xFF16A34A),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          flex: 2,
                                          child: GestureDetector(
                                            onTap: () => _orderFrame(item),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 5,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF25D366),
                                                borderRadius:
                                                    BorderRadius.circular(20),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(
                                                    Icons.chat_rounded,
                                                    color: Colors.white,
                                                    size: 12,
                                                  ),
                                                  const SizedBox(width: 3),
                                                  Flexible(
                                                    child: Text(
                                                      _buyButtonLabel,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 9,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: Colors.white,
                                                      ),
                                                    ),
                                                  ),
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
                        );
                      },
                    ),
            ),
          ],
        ),
      );
    }

    if (isDesktop) {
      return buildBody(null);
    }

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      expand: false,
      builder: (ctx, scrollCtrl) => buildBody(scrollCtrl),
    );
  }
}

/// Muted, looping inline video thumbnail for Home screen preview tiles.
class _AutoPlayVideoThumbnail extends StatefulWidget {
  const _AutoPlayVideoThumbnail({
    required this.videoUrl,
    this.iconSize = 28.0,
    this.compact = false,
  });

  final String videoUrl;
  final double iconSize;
  final bool compact;

  @override
  State<_AutoPlayVideoThumbnail> createState() =>
      _AutoPlayVideoThumbnailState();
}

class _AutoPlayVideoThumbnailState extends State<_AutoPlayVideoThumbnail> {
  VideoPlayerController? _controller;
  bool _initialized = false;

  bool get _isTestEnv =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    if (!_isTestEnv) {
      _initPlayer();
    }
  }

  @override
  void didUpdateWidget(covariant _AutoPlayVideoThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoUrl != widget.videoUrl) {
      _disposeController();
      if (!_isTestEnv) {
        _initPlayer();
      }
    }
  }

  Future<void> _initPlayer() async {
    try {
      final resolved = AppConfigService.instance.resolveMediaUrl(
        widget.videoUrl,
      );
      if (resolved.isEmpty) return;
      final uri = Uri.tryParse(Uri.encodeFull(resolved));
      if (uri == null) return;

      var ctrl = VideoPlayerController.networkUrl(uri);
      try {
        await ctrl.initialize();
      } catch (_) {
        await ctrl.dispose();
        if (kIsWeb) return;
        final resp = await http.get(uri).timeout(const Duration(seconds: 20));
        final contentType =
            (resp.headers['content-type'] ?? '').toLowerCase();
        if (resp.statusCode != 200 ||
            resp.bodyBytes.isEmpty ||
            contentType.contains('text/html')) {
          return;
        }
        final tempDir = await getTemporaryDirectory();
        final file = File(
          '${tempDir.path}/thumb_vid_${resolved.hashCode.abs()}.mp4',
        );
        await file.writeAsBytes(resp.bodyBytes, flush: true);
        ctrl = VideoPlayerController.file(file);
        await ctrl.initialize();
      }

      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      await ctrl.setVolume(0.0);
      await ctrl.setLooping(true);
      await ctrl.play();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _controller = ctrl;
        _initialized = true;
      });
    } catch (_) {}
  }

  void _disposeController() {
    final old = _controller;
    _controller = null;
    _initialized = false;
    old?.dispose();
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    if (_initialized && ctrl != null && ctrl.value.isInitialized) {
      final size = ctrl.value.size;
      final w = size.width > 0 ? size.width : 300.0;
      final h = size.height > 0 ? size.height : 400.0;
      return Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: SizedBox(width: w, height: h, child: VideoPlayer(ctrl)),
            ),
          ),
          Positioned(
            right: widget.compact ? 3 : 6,
            bottom: widget.compact ? 3 : 6,
            child: Container(
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.play_arrow_rounded,
                color: Colors.white,
                size: widget.compact ? 11.0 : 14.0,
              ),
            ),
          ),
        ],
      );
    }

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: Icon(
          Icons.play_circle_fill_rounded,
          color: Colors.white,
          size: widget.iconSize,
        ),
      ),
    );
  }
}

/// Animated pulsing skeleton placeholder shown while Home sections or images load.
class _HomeSkeletonBox extends StatefulWidget {
  const _HomeSkeletonBox({
    this.width,
    this.height,
    this.borderRadius = 12.0,
    this.showLoaderIndicator = false,
    this.label,
  });

  final double? width;
  final double? height;
  final double borderRadius;
  final bool showLoaderIndicator;
  final String? label;

  @override
  State<_HomeSkeletonBox> createState() => _HomeSkeletonBoxState();
}

class _HomeSkeletonBoxState extends State<_HomeSkeletonBox>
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
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(widget.borderRadius),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          alignment: Alignment.center,
          child: child,
        );
      },
      child: !widget.showLoaderIndicator
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 22.0,
                  height: 22.0,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Color(0xFF7C3AED),
                  ),
                ),
                if (widget.label != null) ...[
                  const SizedBox(height: 10.0),
                  Text(
                    widget.label!,
                    style: const TextStyle(
                      fontSize: 12.0,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
