import 'dart:async';
import 'package:flutter/material.dart';
import 'package:panchayat_post/core/constants/app_colors.dart';
import 'package:panchayat_post/core/localization/app_localizations.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/domain/models/poster_template_project.dart';
import 'package:panchayat_post/features/editor/presentation/screens/plain_poster_screen.dart';
import 'package:panchayat_post/features/festivals/data/services/festival_service.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';
import 'package:panchayat_post/features/festivals/presentation/screens/greetings_screen.dart';
import 'package:panchayat_post/features/home/data/home_content_service.dart';
import 'package:panchayat_post/features/splash/presentation/widgets/brand_logo_widget.dart';
import 'package:url_launcher/url_launcher.dart';

/// Replace this URL when the client provides the final website link.
const String kClientWebsiteUrl = 'https://panchayat.kparkit.com';

/// Screen 10: Festival & Upcoming Events Listing
/// Matching the approved Screen 10 UI reference image with high fidelity.
class FestivalsScreen extends StatefulWidget {
  const FestivalsScreen({
    super.key,
    this.authService,
    this.festivalService,
  });

  final AuthService? authService;
  final FestivalService? festivalService;

  @override
  State<FestivalsScreen> createState() => _FestivalsScreenState();
}

class _FestivalsScreenState extends State<FestivalsScreen> {
  late final AuthService _authService;
  late final FestivalService _festivalService;

  UserProfile? _currentUser;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _exploreScrollController = ScrollController();

  String _selectedCategory = 'all';
  bool _upcomingOnly = false;
  int _selectedNavIndex = 0; // Home / Festivals tab active (index 0)

  // Hero slider state (loaded from Admin App Control / Sliders / showInHero festivals)
  final PageController _heroPageController = PageController();
  int _heroCurrentPage = 0;
  Timer? _heroTimer;
  List<Map<String, String>> _heroSliders = const [];
  List<HomeSubcategorySection> _homeSubcategorySections = const [];

  @override
  void initState() {
    super.initState();
    _authService = widget.authService ?? AuthService();
    _festivalService = widget.festivalService ?? FestivalService();
    _loadUserProfile();
    _loadAdminFestivals();
    _startHeroAutoScroll();
    _searchController.addListener(() {
      setState(() {});
    });
  }

  Future<void> _loadAdminFestivals() async {
    await AppConfigService.instance.refreshConfig();
    final slidersRaw = await AppConfigService.instance.fetchAdminSliders();
    final festivals = await _festivalService.fetchAdminFestivals();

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

    List<HomeSubcategorySection> subcategorySections = const [];
    try {
      final homeContent = await HomeContentService(
        sessionService: SessionService(),
      ).load();
      subcategorySections = homeContent.subcategories;
    } catch (_) {}

    if (mounted) {
      setState(() {
        _heroSliders = mappedSliders;
        _homeSubcategorySections = subcategorySections;
      });
    }
  }

  void _startHeroAutoScroll() {
    _heroTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      if (_heroPageController.hasClients && _heroSliders.length > 1) {
        final nextPage = (_heroCurrentPage + 1) % _heroSliders.length;
        _heroPageController.animateToPage(
          nextPage,
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _heroTimer?.cancel();
    _heroPageController.dispose();
    _searchController.dispose();
    _exploreScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadUserProfile() async {
    final user = await _authService.getCurrentUser();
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
      _showAllTemplatesLibrary(context);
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

  // --- Modals and Sheets ---

  void _showUpcomingPostsSheet(BuildContext context) {
    final strings = LocaleScope.of(context).strings;
    final upcomingFestivals = _festivalService
        .getUpcomingFestivals()
        .where((f) => f.isUpcoming)
        .toList();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.0)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        minChildSize: 0.5,
        expand: false,
        builder: (_, scrollController) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Row(
                      children: [
                        Icon(Icons.upcoming_rounded,
                            color: Color(0xFF6D28D9), size: 22.0),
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
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 12.0,
                          mainAxisSpacing: 12.0,
                          childAspectRatio: 0.95,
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
        ),
      ),
    );
  }

  void _showAllTemplatesLibrary(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.0)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.8,
        maxChildSize: 0.95,
        expand: false,
        builder: (_, scrollController) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'All Festival Templates',
                      style: TextStyle(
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
              const SizedBox(height: 10.0),
              Expanded(
                child: AppConfigService.instance.config.templates.isEmpty
                    ? const Center(
                        child: Text(
                          'No templates uploaded from Admin yet.',
                          style: TextStyle(color: Color(0xFF64748B)),
                        ),
                      )
                    : GridView.count(
                        controller: scrollController,
                        crossAxisCount: 2,
                        crossAxisSpacing: 12.0,
                        mainAxisSpacing: 12.0,
                        childAspectRatio: 0.9,
                        children: AppConfigService.instance.config.templates
                            .map((tpl) => _buildTemplateItem(
                                  tpl.name,
                                  AppConfigService.instance.resolveMediaUrl(
                                    tpl.thumbnailUrl ?? tpl.backgroundImageUrl,
                                  ),
                                ))
                            .toList(),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTemplateItem(String title, String asset) {
    return GestureDetector(
      onTap: () {
        Navigator.of(context).pop();
        final project = PosterTemplateProject.createDefaultNavratriProject(
          templateId: 'tpl_${title.toLowerCase().replaceAll(' ', '_')}',
          imageAsset: asset,
          title: title,
        );
        Navigator.of(context).pushNamed(
          AppRoutes.posterEditor,
          arguments: project,
        );
      },
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14.0),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _buildAdminImage(asset, fit: BoxFit.cover),
              ),
              Container(
                color: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textNavy,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showProfileDrawer(BuildContext context) {
    final strings = LocaleScope.of(context).strings;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.0)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 22.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
            const SizedBox(height: 16.0),
            _buildAvatarWidget(size: 64.0),
            const SizedBox(height: 10.0),
            Text(
              _currentUser?.effectiveDisplayName ?? 'Rahul Patel',
              style: const TextStyle(
                fontSize: 18.0,
                fontWeight: FontWeight.w800,
                color: AppColors.textNavy,
              ),
            ),
            Text(
              '@${_currentUser?.username ?? 'rahul17'} • ${_currentUser?.villageCity ?? 'Palanpur, Gujarat'}',
              style: const TextStyle(fontSize: 13.0, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 16.0),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.edit_outlined, color: Color(0xFF6D28D9)),
              title: Text(strings.editProfileButton,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).pushNamed(AppRoutes.profileSetup);
              },
            ),
            ListTile(
              leading: const Icon(Icons.person_outline_rounded, color: Color(0xFF6D28D9)),
              title: const Text('My Profile',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).pushNamed(AppRoutes.profile);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAvatarWidget({double size = 36.0}) {
    final photoUrl = _currentUser?.profilePhotoUrl;
    final hasNetworkPhoto = photoUrl != null &&
        photoUrl.isNotEmpty &&
        (photoUrl.startsWith('http') || photoUrl.startsWith('/'));

    return GestureDetector(
      onTap: () => _showProfileDrawer(context),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFFEDE9FE),
          border: Border.all(color: const Color(0xFF6D28D9), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
          image: hasNetworkPhoto
              ? DecorationImage(
                  image: NetworkImage(
                    AppConfigService.instance.resolveMediaUrl(photoUrl),
                  ),
                  fit: BoxFit.cover,
                )
              : null,
        ),
        child: !hasNetworkPhoto
            ? Icon(
                Icons.person_rounded,
                size: size * 0.56,
                color: const Color(0xFF6D28D9),
              )
            : null,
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
      body: SafeArea(
        child: Column(
          children: [
            // A. Header (Panchayat Post + Festivals Title + Bell + Avatar)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 8.0),
              child: Row(
                children: [
                  // Panchayat Post Logo (synced from Admin Panel App Icon / Logo)
                  const BrandLogoWidget(
                    width: 32.0,
                    height: 32.0,
                  ),
                  const SizedBox(width: 5.0),
                  const Column(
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

                  // Vertical divider
                  Container(
                    height: 24.0,
                    width: 1.0,
                    color: const Color(0xFFCBD5E1),
                    margin: const EdgeInsets.symmetric(horizontal: 8.0),
                  ),

                  // Page Title & Subtitle
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          strings.festivalsPageTitle,
                          style: const TextStyle(
                            fontSize: 15.0,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textNavy,
                            height: 1.1,
                          ),
                        ),
                        Text(
                          strings.festivalsPageSubtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF64748B),
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 6.0),

                  // Profile Avatar
                  _buildAvatarWidget(size: 34.0),
                ],
              ),
            ),

            // Scrollable Content
            Expanded(
              child: RefreshIndicator(
                onRefresh: _loadAdminFestivals,
                color: const Color(0xFF6D28D9),
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                padding: const EdgeInsets.only(bottom: 12.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // A. Admin Hero Banner Section (hidden if no hero uploaded)
                    _buildHeroSection(),

                    // B. Search Bar with Filter
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
                      child: Container(
                        height: 46.0,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24.0),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.03),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            const SizedBox(width: 14.0),
                            const Icon(
                              Icons.search_rounded,
                              size: 20.0,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 10.0),
                            Expanded(
                              child: TextField(
                                controller: _searchController,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  color: AppColors.textNavy,
                                ),
                                decoration: InputDecoration(
                                  hintText: strings.searchFestivalsHint,
                                  hintStyle: const TextStyle(
                                    fontSize: 13.0,
                                    color: Color(0xFF94A3B8),
                                  ),
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                ),
                              ),
                            ),
                            if (_searchController.text.isNotEmpty)
                              GestureDetector(
                                onTap: () => _searchController.clear(),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 6.0),
                                  child: Icon(Icons.close_rounded,
                                      size: 18.0, color: Color(0xFF94A3B8)),
                                ),
                              ),
                            const SizedBox(width: 8.0),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12.0),

                    // 4 Working Quick Options (Plain Page, Text, Studio, My Designs)
                    _buildQuickActionOptions(context),
                    const SizedBox(height: 14.0),

                    // E. Upcoming Festivals Section (2-Column Grid)
                    _buildUpcomingFestivalsGridSection(strings, displayedFestivals),
                    const SizedBox(height: 16.0),

                    // F. Home Category Subcategory Sections (sorted by Priority)
                    if (query.isEmpty) ...[
                      _buildSubcategorySections(context),
                      const SizedBox(height: 12.0),
                    ],
                  ],
                ),
              ),
              ),
            ),

            // G. Bottom Navigation Bar
            _buildBottomNavigationBar(strings),
          ],
        ),
      ),
    );
  }

  // --- UI Section Builders ---

  Widget _buildQuickActionOptions(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Row(
        children: [
          Expanded(
            child: _buildQuickActionTile(
              label: 'Text + Frame',
              preview: _buildQuickActionMiniPreview('text'),
              onTap: () => Navigator.of(context).pushNamed(AppRoutes.plainPoster),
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
                child: Text(
                  '★',
                  style: TextStyle(
                    fontSize: 22.0,
                    color: Color(0xFFD97706),
                  ),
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
      AppStrings strings, List<FestivalItem> festivals) {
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
                child: Text(
                  _searchController.text.trim().isNotEmpty
                      ? 'Search Results'
                      : "Today's Posts",
                  style: const TextStyle(
                    fontSize: 16.0,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textNavy,
                  ),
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

        if (festivals.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24.0),
            child: Center(
              child: Column(
                children: [
                  const Icon(Icons.search_off_rounded, size: 40.0, color: Color(0xFF94A3B8)),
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
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12.0,
                mainAxisSpacing: 12.0,
                childAspectRatio: 0.95,
              ),
              itemBuilder: (context, index) {
                return _buildFestivalGridCard(strings, festivals[index]);
              },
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
                return InkWell(
                  borderRadius: BorderRadius.circular(14.0),
                  onTap: () => _openFestivalItem(item),
                  child: SizedBox(
                    width: 76.0,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 72.0,
                          height: 72.0,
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
                                color: const Color(0xFF2563EB)
                                    .withValues(alpha: 0.14),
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
                                item.imageAsset,
                                width: 63.0,
                                height: 63.0,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6.0),
                        Text(
                          item.name,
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
                    ),
                  ),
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
    Navigator.of(context).pushNamed(
      AppRoutes.festivalDetail,
      arguments: item,
    );
  }

  Widget _buildFestivalGridCard(AppStrings strings, FestivalItem item) {
    return InkWell(
      borderRadius: BorderRadius.circular(16.0),
      onTap: () => _openFestivalItem(item),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16.0),
          border: Border.all(color: const Color(0xFFF1F5F9)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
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
              // Full uncropped template preview
              Container(
                color: const Color(0xFFF8FAFC),
                child: _buildAdminImage(
                  item.imageAsset,
                  width: double.infinity,
                  height: double.infinity,
                  fit: BoxFit.contain,
                ),
              ),

              if (item.isUpcoming)
                Positioned(
                  top: 8.0,
                  right: 8.0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7.0, vertical: 3.0),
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
                    padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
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
    );
  }

  Widget _buildSubcategorySections(BuildContext context) {
    if (_homeSubcategorySections.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final section in _homeSubcategorySections) ...[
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
                  child: Text(
                    section.title,
                    style: const TextStyle(
                      fontSize: 16.0,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textNavy,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12.0),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: section.imageUrls.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12.0,
                mainAxisSpacing: 12.0,
                childAspectRatio: 0.95,
              ),
              itemBuilder: (context, index) {
                final imgUrl = section.imageUrls[index];
                return InkWell(
                  borderRadius: BorderRadius.circular(16.0),
                  onTap: () {
                    Navigator.of(context).pushNamed(
                      AppRoutes.festivalDetail,
                      arguments: {
                        'title': section.title,
                        'imageAsset': imgUrl,
                        'isEditable': true,
                      },
                    );
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(16.0),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16.0),
                      child: _buildAdminImage(
                        imgUrl,
                        width: double.infinity,
                        height: double.infinity,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 18.0),
        ],
      ],
    );
  }

  // --- Helper: Render admin URL or local asset image ---

  Widget _buildAdminImage(
    String src, {
    double? width,
    double? height,
    BoxFit fit = BoxFit.cover,
  }) {
    final isNetwork = src.startsWith('http://') || src.startsWith('https://');
    if (isNetwork) {
      return Image.network(
        src,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (ctx, err, stack) => Container(
          width: width,
          height: height,
          color: const Color(0xFFF1F5F9),
          child: const Center(
            child: Icon(Icons.image_outlined, color: Color(0xFF94A3B8), size: 28),
          ),
        ),
      );
    }
    if (src.startsWith('assets/')) {
      return Image.asset(
        src,
        width: width,
        height: height,
        fit: fit,
      );
    }
    // Relative path — resolve via admin base URL
    final resolved = AppConfigService.instance.resolveMediaUrl(src);
    return Image.network(
      resolved,
      width: width,
      height: height,
      fit: fit,
      errorBuilder: (ctx, err, stack) => Container(
        width: width,
        height: height,
        color: const Color(0xFFF1F5F9),
        child: const Center(
          child: Icon(Icons.image_outlined, color: Color(0xFF94A3B8), size: 28),
        ),
      ),
    );
  }

  // --- Bottom Navigation Bar ---

  Widget _buildHeroSection() {
    if (_heroSliders.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      children: [
        const SizedBox(height: 6.0),
        SizedBox(
          height: 195.0,
          child: PageView.builder(
            controller: _heroPageController,
            itemCount: _heroSliders.length,
            onPageChanged: (index) {
              setState(() => _heroCurrentPage = index);
            },
            itemBuilder: (context, index) {
              final slider = _heroSliders[index];
              final imageUrl = slider['imageUrl'] ?? '';
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22.0),
                    color: const Color(0xFFF1F5F9),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 14,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.network(
                    imageUrl,
                    width: double.infinity,
                    height: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              );
            },
          ),
        ),
        if (_heroSliders.length > 1) ...[
          const SizedBox(height: 10.0),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              _heroSliders.length,
              (index) {
                final isActive = _heroCurrentPage == index;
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
              },
            ),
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
              label: strings.navTemplates,
              icon: Icons.grid_view_rounded,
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
    final color = isSelected ? const Color(0xFF6D28D9) : const Color(0xFF64748B);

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
            Icon(
              icon,
              size: 22.0,
              color: color,
            ),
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
