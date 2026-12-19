import 'dart:convert';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:panchayat_post/core/constants/app_assets.dart';
import 'package:panchayat_post/core/platform/platform_file_helper.dart';
import 'package:panchayat_post/core/widgets/panchayat_bottom_nav.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import 'package:panchayat_post/core/localization/app_localizations.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/data/services/design_storage_service.dart';
import 'package:panchayat_post/features/editor/data/services/my_designs_archive_service.dart';
import 'package:panchayat_post/features/editor/data/services/poster_export_service.dart';
import 'package:panchayat_post/features/editor/domain/models/poster_template_project.dart';
import 'package:panchayat_post/features/subscription/data/subscription_service.dart';
import 'package:video_player/video_player.dart';

/// Screen 14: My Designs (મારા ડિઝાઇન્સ) — Saved Posters Library
/// Completely redesigned to accurately match the approved Screen 14 UI reference.
class MyDesignsScreen extends StatefulWidget {
  const MyDesignsScreen({
    super.key,
    this.storageService,
    this.exportService,
    this.authService,
    this.archiveService,
    this.initialDesigns,
  });

  final DesignStorageService? storageService;
  final PosterExportService? exportService;
  final AuthService? authService;
  final MyDesignsArchiveService? archiveService;
  final List<PosterTemplateProject>? initialDesigns;

  @override
  State<MyDesignsScreen> createState() => _MyDesignsScreenState();
}

class _MyDesignsScreenState extends State<MyDesignsScreen> {
  late DesignStorageService _storageService;
  late PosterExportService _exportService;
  late AuthService _authService;
  late MyDesignsArchiveService _archiveService;

  UserProfile? _currentUser;
  List<PosterTemplateProject> _allDesigns = [];
  final Map<String, SavedDesignEntry> _archivedEntriesById = {};
  final Map<String, Uint8List> _decodedDataUriCache = {};
  bool _isLoading = true;

  // Filter & View State
  String _selectedCategory = 'All Designs';
  bool _isGridView = true;
  String _currentSort = 'Recently Created';

  final List<String> _categories = const [
    'All Designs',
    'Festivals',
    'Panchayat',
    'Business',
    'Other',
    'Favorites',
  ];

  @override
  void initState() {
    super.initState();
    _storageService = widget.storageService ?? DesignStorageService();
    _exportService = widget.exportService ?? PosterExportService();
    _authService = widget.authService ?? AuthService();
    _archiveService = widget.archiveService ?? MyDesignsArchiveService.instance;
    _archiveService.revisionNotifier.addListener(_onArchiveChanged);

    _loadData();
  }

  @override
  void dispose() {
    _archiveService.revisionNotifier.removeListener(_onArchiveChanged);
    super.dispose();
  }

  void _onArchiveChanged() {
    if (mounted) {
      _loadData();
    }
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final user = await _authService.getCurrentUser();
    final effectiveUsername = user?.username ?? 'default_user';
    final effectiveUserId = (user?.userId.isNotEmpty ?? false)
        ? user!.userId
        : user?.username;

    List<PosterTemplateProject> designs;
    final archivedMap = <String, SavedDesignEntry>{};

    if (widget.initialDesigns != null) {
      designs = List.from(widget.initialDesigns!);
    } else {
      final projectDesigns = await _storageService.seedSampleDesignsIfEmpty(
        effectiveUsername,
      );
      final archivedEntries = await _archiveService.loadSavedDesigns(
        userId: effectiveUserId,
      );

      final archivedProjects = <PosterTemplateProject>[];
      for (final entry in archivedEntries) {
        archivedMap[entry.id] = entry;
        archivedProjects.add(
          PosterTemplateProject(
            id: entry.id,
            templateId: entry.isVideo ? 'archived_video' : 'archived_image',
            title: entry.title,
            backgroundAsset: entry.filePath,
            previewAsset: entry.filePath,
            updatedAt: entry.createdAt,
            createdAt: entry.createdAt,
            userId: entry.userId ?? effectiveUsername,
            category: entry.category,
            status: 'exported',
            fileSizeBytes: entry.fileSizeBytes,
            lastExportedPath: entry.filePath,
            lastExportedAt: entry.createdAt,
          ),
        );
      }

      final seenIds = <String>{};
      designs = <PosterTemplateProject>[];
      for (final p in archivedProjects) {
        if (seenIds.add(p.id)) designs.add(p);
      }
      for (final p in projectDesigns) {
        if (seenIds.add(p.id)) designs.add(p);
      }
      designs.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }

    if (mounted) {
      setState(() {
        _currentUser = user;
        _archivedEntriesById
          ..clear()
          ..addAll(archivedMap);
        _allDesigns = designs;
        _isLoading = false;
      });
    }
  }

  // --- FILTERING & SORTING LOGIC ---
  List<PosterTemplateProject> get _filteredAndSortedDesigns {
    var result = List<PosterTemplateProject>.from(_allDesigns);

    // 1. Filter by category
    if (_selectedCategory == 'Favorites') {
      result = result.where((d) => d.isFavorite).toList();
    } else if (_selectedCategory != 'All Designs') {
      result = result.where((d) {
        final cat = d.category.toLowerCase();
        final sel = _selectedCategory.toLowerCase();
        final singularSel = sel.endsWith('s')
            ? sel.substring(0, sel.length - 1)
            : sel;
        if (sel == 'other') {
          return !cat.contains('festival') &&
              !cat.contains('panchayat') &&
              !cat.contains('business');
        }
        return cat.contains(sel) ||
            cat.contains(singularSel) ||
            sel.contains(cat);
      }).toList();
    }

    // 2. Sort
    switch (_currentSort) {
      case 'Oldest First':
        result.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        break;
      case 'Name A–Z':
        result.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
        break;
      case 'Name Z–A':
        result.sort(
          (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()),
        );
        break;
      case 'Favorites First':
        result.sort((a, b) {
          if (a.isFavorite && !b.isFavorite) return -1;
          if (!a.isFavorite && b.isFavorite) return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
      case 'Recently Updated':
        result.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        break;
      case 'Recently Created':
      default:
        result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        break;
    }

    return result;
  }

  // --- METRIC CALCULATIONS ---
  int get _totalDesignsCount => _allDesigns.length;

  int get _favoritesCount => _allDesigns.where((d) => d.isFavorite).length;

  int get _recentCreatedCount {
    if (_allDesigns.isEmpty) return 0;
    final now = DateTime.now();
    final count = _allDesigns.where((d) {
      final diff = now.difference(d.createdAt).inDays;
      return diff <= 60 ||
          (d.createdAt.year == now.year && d.createdAt.month == now.month);
    }).length;
    return count > 0 ? count : _allDesigns.length;
  }

  // --- ACTIONS: FAVORITE, DUPLICATE, DELETE, SHARE, DOWNLOAD ---
  Future<void> _toggleFavorite(PosterTemplateProject design) async {
    final updated = await _storageService.toggleFavorite(design.id);
    if (updated != null && mounted) {
      setState(() {
        final idx = _allDesigns.indexWhere((d) => d.id == design.id);
        if (idx >= 0) {
          _allDesigns[idx] = updated;
        }
      });
    }
  }

  Future<void> _duplicateDesign(
    PosterTemplateProject design,
    AppStrings s,
  ) async {
    final copy = await _storageService.duplicateDesign(
      design,
      userId: _currentUser?.username ?? design.userId,
    );

    if (mounted) {
      setState(() {
        _allDesigns.insert(0, copy);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${s.duplicateCreatedSuccess} (${copy.title})'),
          backgroundColor: const Color(0xFF6D28D9),
        ),
      );
    }
  }

  void _confirmDelete(PosterTemplateProject design, AppStrings s) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          s.deleteConfirmTitle,
          key: const ValueKey('delete_dialog_title'),
        ),
        content: Text(s.deleteConfirmMessage),
        actions: [
          TextButton(
            key: const ValueKey('delete_dialog_cancel'),
            child: Text(s.cancelAction),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          ElevatedButton(
            key: const ValueKey('delete_dialog_confirm'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            child: Text(
              s.confirmDeleteAction,
              style: const TextStyle(color: Colors.white),
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              final archived = _archivedEntriesById[design.id];
              if (archived != null) {
                await _archiveService.deleteDesign(archived);
              }
              await _storageService.deleteDesign(design.id);
              if (mounted) {
                setState(() {
                  _archivedEntriesById.remove(design.id);
                  _allDesigns.removeWhere((d) => d.id == design.id);
                });
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Design deleted successfully')),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  Future<void> _openDesign(
    PosterTemplateProject design, {
    bool preferPreview = false,
  }) async {
    final archived = _archivedEntriesById[design.id];
    if (archived != null) {
      await _openArchivedPreviewModal(design, archived);
      return;
    }
    final route = preferPreview
        ? AppRoutes.posterPreview
        : AppRoutes.posterEditor;
    await Navigator.of(context).pushNamed(route, arguments: design);
    if (mounted) {
      await _loadData();
    }
  }

  Future<void> _openArchivedPreviewModal(
    PosterTemplateProject design,
    SavedDesignEntry entry,
  ) async {
    final s =
        LocaleScope.maybeOf(context)?.strings ??
        AppStrings.of(AppStrings.defaultLanguageCode);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        key: ValueKey('archived_preview_dialog_${entry.id}'),
        insetPadding: const EdgeInsets.all(16.0),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.0),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520.0, maxHeight: 680.0),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16.0,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                          const SizedBox(height: 2.0),
                          Text(
                            '${entry.category} • ${_formatDesignDate(entry.createdAt)}',
                            style: const TextStyle(
                              fontSize: 12.0,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(dialogContext).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 12.0),
                Flexible(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 6 / 8,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14.0),
                        child: Container(
                          color: const Color(0xFF0F172A),
                          alignment: Alignment.center,
                          child: entry.isVideo
                              ? _ArchivedVideoPlayerWidget(
                                  filePath: entry.filePath,
                                  title: entry.title,
                                )
                              : InteractiveViewer(
                                  minScale: 0.8,
                                  maxScale: 4.0,
                                  child: _buildDesignThumbnail(
                                    design,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14.0),
                Wrap(
                  spacing: 10.0,
                  runSpacing: 8.0,
                  alignment: WrapAlignment.end,
                  children: [
                    TextButton.icon(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: Color(0xFFDC2626),
                      ),
                      label: Text(
                        s.deleteMenu,
                        style: const TextStyle(color: Color(0xFFDC2626)),
                      ),
                      onPressed: () {
                        Navigator.of(dialogContext).pop();
                        _confirmDelete(design, s);
                      },
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.share_outlined, size: 18.0),
                      label: Text(s.shareMenu),
                      onPressed: () {
                        Navigator.of(dialogContext).pop();
                        _shareDesign(design);
                      },
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6D28D9),
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(
                        Icons.file_download_outlined,
                        size: 18.0,
                      ),
                      label: Text(s.downloadMenu),
                      onPressed: () {
                        Navigator.of(dialogContext).pop();
                        _downloadDesign(design);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _shareDesign(PosterTemplateProject design) async {
    final archived = _archivedEntriesById[design.id];
    try {
      final subscriptions = SubscriptionService.instance;
      if (!await subscriptions.checkDownloadGate(context, imageId: design.id)) {
        return;
      }
      if (archived != null) {
        await _exportService.shareArchivedMedia(
          filePath: archived.filePath,
          mediaType: archived.mediaType,
        );
      } else {
        await _exportService.sharePosterBytesOrPath(
          filePath: design.backgroundAsset,
        );
      }
      await subscriptions.consumeCredit(
        imageId: design.id,
        scope: 'share',
        requestId: subscriptions.generateRequestId(),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not share ${design.title}: $e'),
          backgroundColor: const Color(0xFFB91C1C),
        ),
      );
    }
  }

  Future<void> _downloadDesign(PosterTemplateProject design) async {
    final archived = _archivedEntriesById[design.id];
    if (archived == null) {
      await Navigator.of(context)
          .pushNamed(AppRoutes.exportPoster, arguments: design);
      if (mounted) await _loadData();
      return;
    }

    try {
      final subscriptions = SubscriptionService.instance;
      if (!await subscriptions.checkDownloadGate(context, imageId: design.id)) {
        return;
      }
      await _exportService.saveArchivedMediaToGallery(
        filePath: archived.filePath,
        mediaType: archived.mediaType,
        filename: archived.id,
      );
      await subscriptions.consumeCredit(
        imageId: design.id,
        scope: 'download',
        requestId: subscriptions.generateRequestId(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Downloaded ${design.title} to device gallery'),
          backgroundColor: const Color(0xFF16A34A),
        ),
      );
    } on UnsupportedError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.message ?? 'Saving to gallery is supported on mobile.',
          ),
          backgroundColor: const Color(0xFFB91C1C),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not download ${design.title}: $e'),
          backgroundColor: const Color(0xFFB91C1C),
        ),
      );
    }
  }

  // --- MODALS: FILTER, SORT ---

  void _openSortModal() {
    showAdaptiveModalSheet<void>(
      context: context,
      isScrollControlled: false,
      desktopMaxWidth: 440.0,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isDesktopViewport(ctx)) ...[
                Center(
                  child: Container(
                    width: 40.0,
                    height: 4.0,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2.0),
                    ),
                  ),
                ),
                const SizedBox(height: 16.0),
              ],
              const Text(
                'Sort Designs By',
                style: TextStyle(
                  fontSize: 16.0,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 12.0),
              for (final sortOption in [
                'Recently Created',
                'Oldest First',
                'Name A–Z',
                'Name Z–A',
                'Favorites First',
                'Recently Updated',
              ])
                ListTile(
                  title: Text(
                    sortOption,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  trailing: _currentSort == sortOption
                      ? const Icon(
                          Icons.check_rounded,
                          color: Color(0xFF6D28D9),
                        )
                      : null,
                  onTap: () {
                    setState(() => _currentSort = sortOption);
                    Navigator.of(ctx).pop();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  // --- 3. Category Filter Chips ---

  // --- MAIN BUILD ---

  @override
  Widget build(BuildContext context) {
    final s =
        LocaleScope.maybeOf(context)?.strings ??
        AppStrings.of(AppStrings.defaultLanguageCode);

    final displayDesigns = _filteredAndSortedDesigns;
    final isDesktop = isDesktopViewport(context);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7FC),
      body: DesktopNavigationShell(
        selectedIndex: 3,
        uniqueId: _currentUser?.uniqueId,
        topBar: isDesktop
            ? DesktopTopHeaderBar(
                title: 'મારા ડિઝાઇન્સ',
                subtitle: 'તમારી બધી રચનાત્મક ડિઝાઇન્સ એક જગ્યાએ',
                uniqueId: _currentUser?.uniqueId,
              )
            : null,
        body: SafeArea(
          child: Column(
            children: [
              // 1. Redesigned Premium Header (mobile)
              if (!isDesktop) _buildHeader(s),

              // Scrollable Content
              Expanded(
                child: _isLoading
                    ? const Center(
                        child: CircularProgressIndicator(
                          valueColor: AlwaysStoppedAnimation(Color(0xFF6D28D9)),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadData,
                        color: const Color(0xFF6D28D9),
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(
                            parent: BouncingScrollPhysics(),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 16.0),

                              // 2. Summary Metric Cards Row
                              _buildSummaryCardsRow(s),
                              const SizedBox(height: 16.0),

                              // 3. Category Filter Chips (+ desktop view/sort controls)
                              if (isDesktop)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16.0,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: _buildCategoryFilters(
                                          s,
                                          horizontalPadding: 0.0,
                                        ),
                                      ),
                                      const SizedBox(width: 12.0),
                                      ..._buildViewSortControls(),
                                    ],
                                  ),
                                )
                              else
                                _buildCategoryFilters(s),
                              const SizedBox(height: 18.0),

                              // 5. Gallery Toolbar (Heading + mobile toggles)
                              _buildGalleryToolbar(
                                s,
                                showControls: !isDesktop,
                              ),
                              const SizedBox(height: 14.0),

                              // 6. Posters Display (Grid or List or Empty)
                              if (displayDesigns.isEmpty)
                                _buildEmptyState(s)
                              else ...[
                                if (_isGridView)
                                  _buildPosterGrid(displayDesigns, s)
                                else
                                  _buildPosterList(displayDesigns, s),

                                const SizedBox(height: 18.0),

                                // 7. Create New Design Bottom Banner
                                _buildCreationBanner(s),
                              ],
                              const SizedBox(height: 18.0),
                            ],
                          ),
                        ),
                      ),
              ),

              // 8. Modern Pill Bottom Navigation Bar
              const PanchayatBottomNavBar(selectedIndex: 3),
            ],
          ),
        ),
      ),
    );
  }

  // --- 1. Redesigned Premium Header ---

  Widget _buildHeader(AppStrings s) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 10.0),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Color(0xFFF1F5F9), width: 1.0),
        ),
      ),
      child: Row(
        children: [
          // A. Original Logo (Strict: NO text beside it)
          Container(
            width: 40.0,
            height: 40.0,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: ClipOval(
              child: Image.asset(
                AppAssets.panchayatLogo,
                fit: BoxFit.contain,
                errorBuilder: (_, error, stackTrace) => const Icon(
                  Icons.account_balance,
                  color: Color(0xFFEA580C),
                  size: 22.0,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12.0),

          // B. Page Title & Subtitle
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'મારા ડિઝાઇન્સ',
                  key: ValueKey('my_designs_page_title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18.5,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF1E293B),
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 1.0),
                const Text(
                  'તમારી બધી રચનાત્મક ડિઝાઇન્સ એક જગ્યાએ',
                  key: ValueKey('my_designs_page_subtitle'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.2,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8.0),

          // D. User Profile Avatar
          GestureDetector(
            key: const ValueKey('my_designs_profile_avatar'),
            onTap: () => Navigator.of(context).pushNamed(AppRoutes.profile),
            child: Container(
              padding: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF7C3AED), width: 1.5),
              ),
              child: const CircleAvatar(
                radius: 17.0,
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

  // --- 2. Summary Metric Cards Row ---

  Widget _buildSummaryCardsRow(AppStrings s) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Row(
        children: [
          // Total Designs Card
          Expanded(
            child: _buildMetricCard(
              key: 'metric_total_designs',
              icon: Icons.photo_library_outlined,
              value: '$_totalDesignsCount',
              label: 'Total Designs',
            ),
          ),
          const SizedBox(width: 10.0),

          // Recently Created Card
          Expanded(
            child: _buildMetricCard(
              key: 'metric_recently_created',
              icon: Icons.calendar_month_outlined,
              value: '$_recentCreatedCount',
              label: 'Recently Created',
            ),
          ),
          const SizedBox(width: 10.0),

          // Favorites Card
          Expanded(
            child: _buildMetricCard(
              key: 'metric_favorites',
              icon: Icons.favorite_outline_rounded,
              value: '$_favoritesCount',
              label: 'Favorites',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCard({
    required String key,
    required IconData icon,
    required String value,
    required String label,
  }) {
    return Container(
      key: ValueKey(key),
      padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 12.0),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: const Color(0xFFEDE9FE)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6D28D9).withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(icon, size: 26.0, color: const Color(0xFF6D28D9)),
          const SizedBox(width: 8.0),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    style: const TextStyle(
                      fontSize: 18.0,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                ),
                const SizedBox(height: 1.0),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 10.2,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- 3. Category Filter Chips ---

  Widget _buildCategoryFilters(
    AppStrings s, {
    double horizontalPadding = 16.0,
  }) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: Row(
        children: _categories.map((category) {
          final isSelected = _selectedCategory == category;
          final icon = _getCategoryIcon(category);

          return Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: InkWell(
              key: ValueKey('chip_category_$category'),
              borderRadius: BorderRadius.circular(22.0),
              onTap: () => setState(() => _selectedCategory = category),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14.0,
                  vertical: 8.0,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF6D28D9)
                      : const Color(0xFFF3E8FF),
                  borderRadius: BorderRadius.circular(22.0),
                  border: Border.all(
                    color: isSelected
                        ? const Color(0xFF6D28D9)
                        : const Color(0xFFEDE9FE),
                  ),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: const Color(0xFF6D28D9)
                                .withValues(alpha: 0.25),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 15.0,
                      color: isSelected
                          ? Colors.white
                          : const Color(0xFF6D28D9),
                    ),
                    const SizedBox(width: 6.0),
                    Text(
                      category,
                      style: TextStyle(
                        fontSize: 12.0,
                        fontWeight: FontWeight.w700,
                        color: isSelected
                            ? Colors.white
                            : const Color(0xFF6D28D9),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  IconData _getCategoryIcon(String category) {
    switch (category) {
      case 'All Designs':
        return Icons.grid_view_rounded;
      case 'Festivals':
        return Icons.star_outline_rounded;
      case 'Panchayat':
        return Icons.account_balance_outlined;
      case 'Business':
        return Icons.business_center_outlined;
      case 'Other':
        return Icons.more_horiz_rounded;
      case 'Favorites':
        return Icons.favorite_rounded;
      default:
        return Icons.tag_rounded;
    }
  }

  // --- 5. Gallery Toolbar (Heading + View Mode Toggles + Sort) ---

  List<Widget> _buildViewSortControls() {
    return [
      // Grid View Toggle
      InkWell(
        key: const ValueKey('toggle_grid_view'),
        borderRadius: BorderRadius.circular(12.0),
        onTap: () => setState(() => _isGridView = true),
        child: Container(
          width: 36.0,
          height: 36.0,
          decoration: BoxDecoration(
            color: _isGridView
                ? const Color(0xFF6D28D9)
                : const Color(0xFFF3E8FF),
            borderRadius: BorderRadius.circular(12.0),
          ),
          alignment: Alignment.center,
          child: Icon(
            Icons.grid_view_rounded,
            size: 18.0,
            color: _isGridView ? Colors.white : const Color(0xFF6D28D9),
          ),
        ),
      ),
      const SizedBox(width: 8.0),

      // List View Toggle
      InkWell(
        key: const ValueKey('toggle_list_view'),
        borderRadius: BorderRadius.circular(12.0),
        onTap: () => setState(() => _isGridView = false),
        child: Container(
          width: 36.0,
          height: 36.0,
          decoration: BoxDecoration(
            color: !_isGridView
                ? const Color(0xFF6D28D9)
                : const Color(0xFFF3E8FF),
            borderRadius: BorderRadius.circular(12.0),
          ),
          alignment: Alignment.center,
          child: Icon(
            Icons.format_list_bulleted_rounded,
            size: 18.0,
            color: !_isGridView ? Colors.white : const Color(0xFF6D28D9),
          ),
        ),
      ),
      const SizedBox(width: 8.0),

      // Sort Button
      InkWell(
        key: const ValueKey('button_sort_designs'),
        borderRadius: BorderRadius.circular(12.0),
        onTap: _openSortModal,
        child: Container(
          width: 36.0,
          height: 36.0,
          decoration: BoxDecoration(
            color: const Color(0xFFF3E8FF),
            borderRadius: BorderRadius.circular(12.0),
          ),
          alignment: Alignment.center,
          child: const Icon(
            Icons.swap_vert_rounded,
            size: 18.0,
            color: Color(0xFF6D28D9),
          ),
        ),
      ),
    ];
  }

  Widget _buildGalleryToolbar(AppStrings s, {bool showControls = true}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Row(
        children: [
          // Vertical Indicator
          Container(
            width: 3.5,
            height: 18.0,
            decoration: BoxDecoration(
              color: const Color(0xFF6D28D9),
              borderRadius: BorderRadius.circular(2.0),
            ),
          ),
          const SizedBox(width: 8.0),

          // Section Heading
          const Expanded(
            child: Text(
              'Your Creations',
              style: TextStyle(
                fontSize: 17.0,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1E293B),
              ),
            ),
          ),

          if (showControls) ..._buildViewSortControls(),
        ],
      ),
    );
  }

  // --- 6A. Poster Grid (2 Columns) ---

  Widget _buildPosterGrid(List<PosterTemplateProject> designs, AppStrings s) {
    final columns = responsiveGridColumns(
      context,
      mobile: 2,
      desktop: 4,
      wideDesktop: 5,
    );
    final screenWidth = MediaQuery.sizeOf(context).width;
    final gridWidth = (screenWidth - 32.0).clamp(
      0.0,
      isDesktopViewport(context) ? 1120.0 : screenWidth,
    );
    final cardWidth = (gridWidth - (columns - 1) * 12.0) / columns;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: designs.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: 12.0,
          mainAxisSpacing: 14.0,
          mainAxisExtent: (cardWidth - 16.0) * (8 / 6) + 92.0,
        ),
        itemBuilder: (context, index) {
          final design = designs[index];
          return _buildPosterGridCard(design, s);
        },
      ),
    );
  }

  Widget _buildPosterGridCard(PosterTemplateProject design, AppStrings s) {
    return Container(
      key: ValueKey('design_card_grid_${design.id}'),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18.0),
        border: Border.all(color: const Color(0xFFF1F5F9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Dedicated Poster Image Container (Entire artwork visible)
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InkWell(
              borderRadius: BorderRadius.circular(14.0),
              onTap: () => _openDesign(design),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14.0),
                child: AspectRatio(
                  aspectRatio: 6 / 8,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildDesignThumbnail(design),

                      // Top-right Favorite Heart Button
                      Positioned(
                        top: 6.0,
                        right: 6.0,
                        child: InkWell(
                          key: ValueKey('favorite_btn_${design.id}'),
                          borderRadius: BorderRadius.circular(15.0),
                          onTap: () => _toggleFavorite(design),
                          child: Container(
                            width: 30.0,
                            height: 30.0,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.92),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.12),
                                  blurRadius: 4,
                                  offset: const Offset(0, 1),
                                ),
                              ],
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              design.isFavorite
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              size: 16.0,
                              color: const Color(0xFF6D28D9),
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

          // 2. Design Title
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10.0),
            child: Text(
              design.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.0,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1E293B),
              ),
            ),
          ),
          const SizedBox(height: 5.0),

          // 3. Category Tag + 3-Dots Menu
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6.0,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3E8FF),
                      borderRadius: BorderRadius.circular(8.0),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _getCategoryIcon(design.category),
                          size: 11.0,
                          color: const Color(0xFF6D28D9),
                        ),
                        const SizedBox(width: 3.5),
                        Flexible(
                          child: Text(
                            design.category,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF6D28D9),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4.0),
                _buildCardContextMenu(design, s),
              ],
            ),
          ),
          const SizedBox(height: 5.0),

          // 4. Creation Date
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10.0),
            child: Row(
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 11.0,
                  color: Color(0xFF64748B),
                ),
                const SizedBox(width: 4.0),
                Expanded(
                  child: Text(
                    _formatDesignDate(design.createdAt),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- 6B. Poster List View ---

  Widget _buildPosterList(List<PosterTemplateProject> designs, AppStrings s) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: designs.length,
        separatorBuilder: (context, index) => const SizedBox(height: 10.0),
        itemBuilder: (context, index) {
          final design = designs[index];

          return InkWell(
            key: ValueKey('design_card_list_${design.id}'),
            borderRadius: BorderRadius.circular(16.0),
            onTap: () => _openDesign(design),
            child: Container(
              padding: const EdgeInsets.all(8.0),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16.0),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  // Thumbnail
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12.0),
                    child: SizedBox(
                      width: 52.0,
                      child: AspectRatio(
                        aspectRatio: 6 / 8,
                        child: _buildDesignThumbnail(design, compact: true),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12.0),

                  // Title & Details
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          design.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.0,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 4.0),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6.0,
                                vertical: 2.0,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF3E8FF),
                                borderRadius: BorderRadius.circular(8.0),
                              ),
                              child: Text(
                                design.category,
                                style: const TextStyle(
                                  fontSize: 10.0,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF6D28D9),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8.0),
                            Text(
                              _formatDesignDate(design.createdAt),
                              style: const TextStyle(
                                fontSize: 11.0,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Favorite Button
                  IconButton(
                    icon: Icon(
                      design.isFavorite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: const Color(0xFF6D28D9),
                      size: 20.0,
                    ),
                    onPressed: () => _toggleFavorite(design),
                  ),

                  // 3-Dots Menu
                  _buildCardContextMenu(design, s),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // --- Context Menu (3-Dots) ---

  Widget _buildCardContextMenu(PosterTemplateProject design, AppStrings s) {
    final isArchived = _archivedEntriesById.containsKey(design.id);
    return SizedBox(
      width: 24.0,
      height: 24.0,
      child: PopupMenuButton<String>(
        key: ValueKey('menu_btn_${design.id}'),
        icon: const Icon(
          Icons.more_vert_rounded,
          size: 18.0,
          color: Color(0xFF6D28D9),
        ),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 140.0),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12.0),
        ),
        itemBuilder: (context) => [
          if (!isArchived)
            PopupMenuItem(
              value: 'edit',
              child: Row(
                children: [
                  const Icon(
                    Icons.edit_outlined,
                    size: 16.0,
                    color: Color(0xFF6D28D9),
                  ),
                  const SizedBox(width: 8.0),
                  Text(
                    s.editDesignMenu,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          PopupMenuItem(
            value: 'preview',
            child: Row(
              children: [
                const Icon(
                  Icons.visibility_outlined,
                  size: 16.0,
                  color: Color(0xFF6D28D9),
                ),
                const SizedBox(width: 8.0),
                Text(
                  s.previewMenu,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (!isArchived)
            PopupMenuItem(
              value: 'duplicate',
              child: Row(
                children: [
                  const Icon(
                    Icons.copy_rounded,
                    size: 16.0,
                    color: Color(0xFF6D28D9),
                  ),
                  const SizedBox(width: 8.0),
                  Text(
                    s.duplicateMenu,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          PopupMenuItem(
            value: 'download',
            child: Row(
              children: [
                const Icon(
                  Icons.file_download_outlined,
                  size: 16.0,
                  color: Color(0xFF6D28D9),
                ),
                const SizedBox(width: 8.0),
                Text(
                  s.downloadMenu,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          PopupMenuItem(
            value: 'share',
            child: Row(
              children: [
                const Icon(
                  Icons.share_outlined,
                  size: 16.0,
                  color: Color(0xFF6D28D9),
                ),
                const SizedBox(width: 8.0),
                Text(
                  s.shareMenu,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const PopupMenuDivider(),
          PopupMenuItem(
            value: 'delete',
            child: Row(
              children: [
                const Icon(
                  Icons.delete_outline_rounded,
                  size: 16.0,
                  color: Color(0xFFDC2626),
                ),
                const SizedBox(width: 8.0),
                Text(
                  s.deleteMenu,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFDC2626),
                  ),
                ),
              ],
            ),
          ),
        ],
        onSelected: (value) {
          switch (value) {
            case 'edit':
              _openDesign(design);
              break;
            case 'preview':
              _openDesign(design, preferPreview: true);
              break;
            case 'duplicate':
              _duplicateDesign(design, s);
              break;
            case 'download':
              _downloadDesign(design);
              break;
            case 'share':
              _shareDesign(design);
              break;
            case 'delete':
              _confirmDelete(design, s);
              break;
          }
        },
      ),
    );
  }

  String _formatDesignDate(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  // --- 7. Create New Design Bottom Banner ---

  Widget _buildCreationBanner(AppStrings s) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16.0),
      padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 12.0),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFF1F5FD), Color(0xFFF3E8FF)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(20.0),
        border: Border.all(color: const Color(0xFFEDE9FE)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6D28D9).withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          // 3D Folder / Posters Illustration
          const Icon(
            Icons.folder_special_rounded,
            size: 40.0,
            color: Color(0xFF6D28D9),
          ),
          const SizedBox(width: 12.0),

          // Text Column
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'નવું ડિઝાઇન બનાવો',
                  style: TextStyle(
                    fontSize: 15.0,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF1E293B),
                  ),
                ),
                SizedBox(height: 2.0),
                Text(
                  'તમે નવી પોસ્ટર બનાવવા માંગો છો?',
                  style: TextStyle(
                    fontSize: 11.2,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8.0),

          // "+ નવી ડિઝાઇન" Action Button
          InkWell(
            key: const ValueKey('banner_create_first_poster_btn'),
            borderRadius: BorderRadius.circular(20.0),
            onTap: () => Navigator.of(context).pushNamed(AppRoutes.festivals),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 12.0,
                vertical: 8.5,
              ),
              decoration: BoxDecoration(
                color: const Color(0xFF6D28D9),
                borderRadius: BorderRadius.circular(20.0),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF6D28D9).withValues(alpha: 0.30),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded, size: 16.0, color: Colors.white),
                  SizedBox(width: 3.0),
                  Text(
                    'નવી ડિઝાઇન',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- Empty State ---

  Widget _buildEmptyState(AppStrings s) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 36.0),
      child: Center(
        child: Column(
          children: [
            Image.asset(
              AppAssets.myDesignEmptyBox,
              height: 100.0,
              fit: BoxFit.contain,
              errorBuilder: (_, error, stackTrace) => const Icon(
                Icons.inventory_2_outlined,
                size: 64.0,
                color: Color(0xFF6D28D9),
              ),
            ),
            const SizedBox(height: 16.0),
            Text(
              s.noDesignsYetTitle,
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1E293B),
              ),
            ),
            const SizedBox(height: 4.0),
            Text(
              s.noDesignsYetSubtitle,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 18.0),
            ElevatedButton(
              key: const ValueKey('empty_create_first_poster_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF6D28D9),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24.0,
                  vertical: 12.0,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24.0),
                ),
              ),
              child: Text(
                s.createFirstPosterButton,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              onPressed: () =>
                  Navigator.of(context).pushNamed(AppRoutes.festivals),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesignThumbnail(
    PosterTemplateProject design, {
    BoxFit fit = BoxFit.contain,
    bool compact = false,
  }) {
    final archived = _archivedEntriesById[design.id];
    if (archived != null && archived.isVideo) {
      return Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF312E81), Color(0xFF6D28D9)],
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(
              Icons.play_circle_fill_rounded,
              color: Colors.white,
              size: compact ? 30.0 : 42.0,
            ),
            if (!compact)
              Positioned(
                top: 8.0,
                left: 8.0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7.0,
                    vertical: 3.0,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(6.0),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.videocam_rounded,
                        size: 11.0,
                        color: Colors.white,
                      ),
                      SizedBox(width: 3.0),
                      Text(
                        'VIDEO',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    }

    Widget fallback() => Container(
      color: const Color(0xFFEDE9FE),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(6.0),
      child: Text(
        design.title,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: compact ? 10.0 : 12.0,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF6D28D9),
        ),
      ),
    );

    final source = (design.previewAsset ?? design.backgroundAsset).trim();
    if (source.isEmpty) return fallback();

    if (source.startsWith('data:')) {
      final bytes = _decodedDataUriCache.putIfAbsent(source, () {
        final comma = source.indexOf(',');
        if (comma <= 0 || comma >= source.length - 1) return Uint8List(0);
        try {
          return base64Decode(source.substring(comma + 1));
        } catch (_) {
          return Uint8List(0);
        }
      });
      if (bytes.isEmpty) return fallback();
      return Image.memory(
        bytes,
        fit: fit,
        errorBuilder: (_, _, _) => fallback(),
      );
    }

    if (source.startsWith('http://') || source.startsWith('https://')) {
      return CachedNetworkImage(
        imageUrl: source,
        fit: fit,
        memCacheWidth: 360,
        memCacheHeight: 480,
        placeholder: (_, _) => const ColoredBox(color: Color(0xFFEDE9FE)),
        errorWidget: (_, _, _) => fallback(),
      );
    }

    if (source.startsWith('assets/')) {
      return Image.asset(
        source,
        fit: fit,
        errorBuilder: (_, _, _) => fallback(),
      );
    }

    return buildLocalFileImage(source, fit: fit, fallbackBuilder: fallback);
  }
}

class _ArchivedVideoPlayerWidget extends StatefulWidget {
  const _ArchivedVideoPlayerWidget({
    required this.filePath,
    required this.title,
  });

  final String filePath;
  final String title;

  @override
  State<_ArchivedVideoPlayerWidget> createState() =>
      _ArchivedVideoPlayerWidgetState();
}

class _ArchivedVideoPlayerWidgetState
    extends State<_ArchivedVideoPlayerWidget> {
  VideoPlayerController? _controller;
  bool _isReady = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initController();
  }

  Future<void> _initController() async {
    try {
      final controller = MyDesignsArchiveService.createVideoController(
        widget.filePath,
      );
      if (controller == null) {
        if (mounted) {
          setState(() => _error = 'Video file unavailable for preview.');
        }
        return;
      }
      _controller = controller;
      await controller.initialize();
      await controller.setLooping(true);
      await controller.play();
      if (mounted) setState(() => _isReady = true);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not play video: $e');
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.videocam_outlined,
              color: Colors.white70,
              size: 42.0,
            ),
            const SizedBox(height: 8.0),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13.0),
            ),
          ],
        ),
      );
    }
    if (!_isReady || _controller == null) {
      return const Padding(
        padding: EdgeInsets.all(32.0),
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        IgnorePointer(
          child: AspectRatio(
            aspectRatio: _controller!.value.aspectRatio > 0
                ? _controller!.value.aspectRatio
                : 9 / 16,
            child: VideoPlayer(_controller!),
          ),
        ),
        IconButton(
          iconSize: 48.0,
          color: Colors.white.withValues(alpha: 0.85),
          icon: Icon(
            _controller!.value.isPlaying
                ? Icons.pause_circle_filled_rounded
                : Icons.play_circle_fill_rounded,
          ),
          onPressed: () {
            setState(() {
              if (_controller!.value.isPlaying) {
                _controller!.pause();
              } else {
                _controller!.play();
              }
            });
          },
        ),
      ],
    );
  }
}
