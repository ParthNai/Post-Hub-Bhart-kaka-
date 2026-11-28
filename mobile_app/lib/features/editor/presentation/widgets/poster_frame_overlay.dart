import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';

/// Reusable poster frame definition metadata.
class PosterFrameDef {
  const PosterFrameDef({
    required this.id,
    required this.name,
    required this.previewColor,
    this.badgeText,
    this.imageUrl,
    this.regions,
    this.imageHeight,
    this.imageWidth,
  });

  final String id;
  final String name;
  final Color previewColor;
  final String? badgeText;
  final String? imageUrl;
  final List<dynamic>? regions;
  final double? imageHeight;
  final double? imageWidth;
}

/// Available built-in and designer poster frames.
class PosterFrames {
  static List<PosterFrameDef> list = [
    const PosterFrameDef(
      id: 'none',
      name: 'No Frame',
      previewColor: Color(0xFF94A3B8),
      badgeText: 'Clean',
    ),
    const PosterFrameDef(
      id: 'admin_kesariya',
      name: 'Royal Kesariya',
      previewColor: Color(0xFFEAB308),
      badgeText: 'Admin',
    ),
    const PosterFrameDef(
      id: 'admin_tricolor',
      name: 'Tricolor Leader',
      previewColor: Color(0xFFFF9933),
      badgeText: 'National',
    ),
    const PosterFrameDef(
      id: 'admin_sarpanch',
      name: 'Gram Panchayat VIP',
      previewColor: Color(0xFF2563EB),
      badgeText: 'VIP',
    ),
    const PosterFrameDef(
      id: 'cutout_leader',
      name: 'Cutout Leader',
      previewColor: Color(0xFFEA580C),
      badgeText: 'Trending',
    ),
    const PosterFrameDef(
      id: 'gold_vip',
      name: 'VIP Gold',
      previewColor: Color(0xFFEAB308),
      badgeText: 'Popular',
    ),
    const PosterFrameDef(
      id: 'tricolor',
      name: 'Tricolor Bharat',
      previewColor: Color(0xFFFF9933),
      badgeText: 'National',
    ),
    const PosterFrameDef(
      id: 'royal_blue',
      name: 'Royal Executive',
      previewColor: Color(0xFF2563EB),
      badgeText: 'Leader',
    ),
    const PosterFrameDef(
      id: 'kesariya_ribbon',
      name: 'Kesariya Festive',
      previewColor: Color(0xFFEA580C),
      badgeText: 'Festive',
    ),
    const PosterFrameDef(
      id: 'dark_glass',
      name: 'Dark Glass',
      previewColor: Color(0xFF0F172A),
      badgeText: 'Modern',
    ),
  ];

  static bool _isLoadingAdminFrames = false;

  static void addAdminFrames(Iterable<PosterFrameDef> frames) {
    final existingIds = list.map((frame) => frame.id).toSet();
    final uniqueFrames = <PosterFrameDef>[];
    for (final frame in frames) {
      if (frame.id.isNotEmpty && existingIds.add(frame.id)) {
        uniqueFrames.add(frame);
      }
    }
    list.insertAll(1, uniqueFrames);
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

        fetched.add(PosterFrameDef(
          id: id,
          name: name,
          previewColor: const Color(0xFFF59E0B),
          badgeText: 'Admin',
          imageUrl: bustedUrl,
          regions: regions,
          imageHeight: imgH,
          imageWidth: imgW,
        ));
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
}

/// Pixel-perfect visual frame overlay rendering on the poster canvas.
/// Supports both built-in Panchayat & VIP designer frames and admin-uploaded image frames.
class PosterFrameOverlay extends StatelessWidget {
  const PosterFrameOverlay({
    super.key,
    required this.frameId,
    this.user,
    required this.w,
    required this.h,
    this.adminImageUrl,
    this.customPhotoUrl,
    this.onTapPhoto,
  });

  final String frameId;
  final UserProfile? user;
  final double w;
  final double h;
  final String? adminImageUrl;
  final String? customPhotoUrl;
  final VoidCallback? onTapPhoto;

  @override
  Widget build(BuildContext context) {
    if (frameId == 'none') return const SizedBox.shrink();

    // Check if this frame is an admin image frame (via explicit adminImageUrl or lookup in list)
    final matchedDef = PosterFrames.list.firstWhere(
      (f) =>
          f.id == frameId ||
          f.id == 'admin_$frameId' ||
          'admin_${f.id}' == frameId ||
          (f.name.isNotEmpty && f.name.toLowerCase() == frameId.toLowerCase()),
      orElse: () => PosterFrames.list.firstWhere(
        (f) => f.imageUrl != null && f.imageUrl!.isNotEmpty,
        orElse: () => const PosterFrameDef(id: '', name: '', previewColor: Colors.transparent),
      ),
    );

    final effectiveAdminImage = adminImageUrl ?? matchedDef.imageUrl;

    if (effectiveAdminImage != null && effectiveAdminImage.isNotEmpty) {
      return _buildAdminImageFrame(effectiveAdminImage);
    }

    switch (frameId) {
      case 'cutout_leader':
        return _buildCutoutLeaderFrame();
      case 'gold_vip':
        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [_buildGoldVipFrame()],
        );
      case 'tricolor':
        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [_buildTricolorFrame()],
        );
      case 'royal_blue':
        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [_buildRoyalBlueFrame()],
        );
      case 'kesariya_ribbon':
        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [_buildKesariyaRibbonFrame()],
        );
      case 'dark_glass':
        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [_buildDarkGlassFrame()],
        );
      default:
        final firstAdminFrame = PosterFrames.list.firstWhere(
          (f) => f.imageUrl != null && f.imageUrl!.isNotEmpty,
          orElse: () => const PosterFrameDef(id: 'none', name: 'None', previewColor: Colors.transparent),
        );
        if (firstAdminFrame.imageUrl != null && firstAdminFrame.imageUrl!.isNotEmpty) {
          return _buildAdminImageFrame(firstAdminFrame.imageUrl);
        }
        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [_buildGoldVipFrame()],
        );
    }
  }

  String get _displayName =>
      user?.effectiveDisplayName.isNotEmpty == true
          ? user!.effectiveDisplayName
          : 'રાહુલ પટેલ';

  String get _designation {
    if (user?.postTitle != null && user!.postTitle!.isNotEmpty) {
      return user!.postTitle!;
    }
    if (user?.villageCity != null && user!.villageCity!.isNotEmpty) {
      return 'સરપંચ - ${user!.villageCity}';
    }
    return 'સરપંચ - ગ્રામ પંચાયત';
  }

  String get _phone {
    final raw = user?.username ?? '';
    if (raw.length == 10 && int.tryParse(raw) != null) {
      return '+91 $raw';
    }
    return '+91 98765 43210';
  }

  double get _scale => (w / 340.0).clamp(0.6, 1.8);

  String? get _effectivePhotoUrl {
    if (customPhotoUrl != null && customPhotoUrl!.isNotEmpty) {
      return customPhotoUrl;
    }
    return user?.leftSidePhotoUrl ?? user?.profilePhotoUrl;
  }

  String? get _rightPhotoUrl => user?.rightSidePhotoUrl;

  Widget _buildResolvedImage(
    String? url, {
    required BoxFit fit,
    required Widget fallback,
    Alignment alignment = Alignment.center,
  }) {
    if (url == null || url.isEmpty) return fallback;

    final resolved = (url.startsWith('http://') || url.startsWith('https://') || url.startsWith('data:'))
        ? url
        : AppConfigService.instance.resolveMediaUrl(url);

    if (resolved.startsWith('http://') || resolved.startsWith('https://')) {
      return Image.network(
        resolved,
        fit: fit,
        alignment: alignment,
        errorBuilder: (_, _, _) => fallback,
      );
    }

    if (url.startsWith('data:image') || url.startsWith('data:') || url.length > 200) {
      try {
        final cleanBase64 = url.contains(',') ? url.split(',').last : url;
        final clean = cleanBase64.replaceAll(RegExp(r'\s+'), '');
        final bytes = base64Decode(clean);
        return Image.memory(
          bytes,
          fit: fit,
          alignment: alignment,
          errorBuilder: (_, _, _) => fallback,
        );
      } catch (_) {
        return fallback;
      }
    }

    return Image.asset(
      url,
      fit: fit,
      alignment: alignment,
      errorBuilder: (_, _, _) => fallback,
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
          child: Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [Color(0xFFEA580C), Color(0xFF9A3412), Color(0xFF7C2D12)],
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
                            Shadow(color: Colors.black45, blurRadius: 4, offset: Offset(0, 1)),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(width: 4.0 * _scale),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5.0, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFDE047),
                        borderRadius: BorderRadius.circular(4.0),
                      ),
                      child: const Text(
                        'સરપંચ',
                        style: TextStyle(color: Color(0xFF7C2D12), fontWeight: FontWeight.w800, fontSize: 8.5),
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
                Text(
                  _phone,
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
    final photo = ShaderMask(
      shaderCallback: (Rect bounds) {
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black, Colors.black, Colors.black, Colors.transparent],
          stops: [0.0, 0.70, 0.90, 1.0],
        ).createShader(bounds);
      },
      blendMode: BlendMode.dstIn,
      child: Container(
        alignment: Alignment.bottomCenter,
        child: _buildResolvedImage(
          _effectivePhotoUrl,
          fit: BoxFit.contain,
          alignment: Alignment.bottomCenter,
          fallback: _fallbackCutoutAvatar(h),
        ),
      ),
    );

    if (onTapPhoto != null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTapPhoto,
        child: Stack(
          alignment: Alignment.bottomCenter,
          children: [
            photo,
            Positioned(
              top: 6,
              right: 6,
              child: Container(
                padding: const EdgeInsets.all(4.0),
                decoration: const BoxDecoration(
                  color: Color(0xFFEA580C),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 1)),
                  ],
                ),
                child: const Icon(Icons.camera_alt_rounded, size: 12.0, color: Colors.white),
              ),
            ),
          ],
        ),
      );
    }

    return photo;
  }

  Widget _fallbackCutoutAvatar(double h) {
    return Container(
      width: h * 0.65,
      height: h * 0.85,
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: const Color(0xFFFDE047), width: 1.5),
      ),
      child: Center(
        child: Icon(Icons.person_rounded, size: h * 0.45, color: Colors.white70),
      ),
    );
  }

  // 1. VIP Gold Panchayat Frame
  Widget _buildGoldVipFrame() {
    final frameH = (h * 0.20).clamp(46.0, 110.0);
    final photoSize = frameH * 0.74;

    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      height: frameH,
      child: Container(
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
        padding: EdgeInsets.symmetric(horizontal: 8.0 * _scale, vertical: 3.0 * _scale),
        child: Row(
          children: [
            // User Photo badge
            _buildCircularPhoto(photoSize, const Color(0xFFF59E0B)),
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
                      Icon(Icons.stars_rounded, color: const Color(0xFFF59E0B), size: (frameH * 0.20).clamp(10.0, 14.0)),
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
                      Icon(Icons.phone_in_talk_rounded, color: const Color(0xFFFDE68A), size: (frameH * 0.16).clamp(8.0, 11.0)),
                      SizedBox(width: 3.0 * _scale),
                      Text(
                        _phone,
                        style: TextStyle(
                          color: const Color(0xFFFEF08A),
                          fontSize: (frameH * 0.16).clamp(8.0, 11.0),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Panchayat Emblem Icon / Dynamic Admin Logo
            Padding(
              padding: EdgeInsets.only(left: 4.0 * _scale),
              child: Container(
                width: (frameH * 0.38).clamp(24.0, 36.0),
                height: (frameH * 0.38).clamp(24.0, 36.0),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.18),
                  border: Border.all(color: const Color(0xFFF59E0B), width: 1.2),
                ),
                child: ClipOval(
                  child: Builder(
                    builder: (context) {
                      final config = AppConfigService.instance.config;
                      final logoUrl = config.logoUrl ?? config.appIconUrl;
                      if (logoUrl != null && logoUrl.isNotEmpty) {
                        final fullUrl = logoUrl.startsWith('http')
                            ? logoUrl
                            : '${AppConfigService.instance.serverBaseUrl}$logoUrl';
                        return Image.network(
                          fullUrl,
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) => Icon(
                            Icons.account_balance_rounded,
                            color: const Color(0xFFFDE047),
                            size: (frameH * 0.24).clamp(14.0, 22.0),
                          ),
                        );
                      }
                      return Icon(
                        Icons.account_balance_rounded,
                        color: const Color(0xFFFDE047),
                        size: (frameH * 0.24).clamp(14.0, 22.0),
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 2. Tricolor Bharat Pride Frame
  Widget _buildTricolorFrame() {
    final frameH = (h * 0.20).clamp(46.0, 110.0);
    final photoSize = frameH * 0.72;

    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      height: frameH,
      child: Column(
        children: [
          // Saffron top stripe
          Container(height: 3.0 * _scale, color: const Color(0xFFFF9933)),
          Expanded(
            child: Container(
              color: Colors.white,
              padding: EdgeInsets.symmetric(horizontal: 8.0 * _scale, vertical: 2.0 * _scale),
              child: Row(
                children: [
                  _buildCircularPhoto(photoSize, const Color(0xFF000080)),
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
                            Icon(Icons.call, color: const Color(0xFF138808), size: (frameH * 0.16).clamp(8.0, 11.0)),
                            SizedBox(width: 3.0 * _scale),
                            Text(
                              _phone,
                              style: TextStyle(
                                color: const Color(0xFF138808),
                                fontSize: (frameH * 0.16).clamp(8.0, 11.0),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.flag_rounded, color: const Color(0xFFFF9933), size: (frameH * 0.28).clamp(16.0, 24.0)),
                ],
              ),
            ),
          ),
          // Green bottom stripe
          Container(height: 3.0 * _scale, color: const Color(0xFF138808)),
        ],
      ),
    );
  }

  // 3. Royal Blue Executive Frame
  Widget _buildRoyalBlueFrame() {
    final frameH = (h * 0.20).clamp(46.0, 110.0);
    final photoSize = frameH * 0.74;

    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      height: frameH,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1D4ED8), Color(0xFF172554)],
          ),
          border: Border(
            top: BorderSide(color: Color(0xFF60A5FA), width: 2.5),
          ),
        ),
        padding: EdgeInsets.symmetric(horizontal: 8.0 * _scale, vertical: 3.0 * _scale),
        child: Row(
          children: [
            _buildCircularPhoto(photoSize, const Color(0xFF60A5FA)),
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
                      Icon(Icons.verified, color: const Color(0xFF38BDF8), size: (frameH * 0.18).clamp(10.0, 14.0)),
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
                  Text(
                    _phone,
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
      ),
    );
  }

  // 4. Kesariya Festive Ribbon Frame
  Widget _buildKesariyaRibbonFrame() {
    final frameH = (h * 0.20).clamp(46.0, 110.0);
    final photoSize = frameH * 0.74;

    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      height: frameH,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFEA580C), Color(0xFF9A3412)],
          ),
          border: Border(
            top: BorderSide(color: Color(0xFFFDE047), width: 2.5),
          ),
        ),
        padding: EdgeInsets.symmetric(horizontal: 8.0 * _scale, vertical: 3.0 * _scale),
        child: Row(
          children: [
            _buildCircularPhoto(photoSize, const Color(0xFFFDE047)),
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
                  Text(
                    _phone,
                    style: TextStyle(
                      color: const Color(0xFFFEF08A),
                      fontSize: (frameH * 0.16).clamp(8.0, 11.0),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.festival_rounded, color: const Color(0xFFFDE047), size: (frameH * 0.28).clamp(16.0, 24.0)),
          ],
        ),
      ),
    );
  }

  // 5. Dark Glass Frame
  Widget _buildDarkGlassFrame() {
    final frameH = (h * 0.19).clamp(44.0, 105.0);
    final photoSize = frameH * 0.72;

    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      height: frameH,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xEB0F172A),
          border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.15), width: 1.2),
          ),
        ),
        padding: EdgeInsets.symmetric(horizontal: 10.0 * _scale, vertical: 3.0 * _scale),
        child: Row(
          children: [
            _buildCircularPhoto(photoSize, Colors.white38),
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
                  Text(
                    _phone,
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
      ),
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
        orElse: () => const PosterFrameDef(id: 'none', name: 'None', previewColor: Colors.grey),
      ),
    );

    var effectiveImage = overrideImageUrl ?? adminImageUrl ?? currentDef.imageUrl;
    if (effectiveImage != null && (effectiveImage.startsWith('http://') || effectiveImage.startsWith('https://'))) {
      if (!effectiveImage.contains('v=')) {
        final sep = effectiveImage.contains('?') ? '&' : '?';
        effectiveImage = '$effectiveImage${sep}v=${DateTime.now().millisecondsSinceEpoch ~/ 30000}';
      }
    }

    final regions = currentDef.regions;
    if (regions != null && regions.isNotEmpty) {
      final imgW = currentDef.imageWidth ?? 100.0;
      final imgH = currentDef.imageHeight ?? 100.0;

      double parseVal(dynamic v, double total, double baseSize) {
        final n = (v as num?)?.toDouble() ?? 0.0;
        if (baseSize > 100 && n > 100) {
          return (n / baseSize) * total;
        }
        return (n / 100.0) * total;
      }

      final imageWidgets = <Widget>[];
      final textWidgets = <Widget>[];

      for (final r in regions) {
        if (r is! Map) continue;
        final map = r.cast<String, dynamic>();
        final vName = map['variableName']?.toString().toLowerCase() ?? '';
        final rType = map['type']?.toString().toLowerCase() ?? '';
        final rTitle = map['title']?.toString().toLowerCase() ?? '';

        final rx = parseVal(map['x'], w, imgW);
        final ry = parseVal(map['y'], h, imgH);
        final rw = parseVal(map['width'], w, imgW);
        final rh = parseVal(map['height'], h, imgH);

        if (rw <= 0 || rh <= 0) continue;

        // Check if image region
        final isImage = rType == 'image' ||
            vName.contains('photo') ||
            vName.contains('logo') ||
            vName.contains('symbol') ||
            rTitle.contains('photo') ||
            rTitle.contains('logo');

        if (isImage) {
          final rawVar = map['variableName']?.toString().trim() ?? '';
          final customKey = rawVar.toLowerCase().startsWith('customdetails.')
              ? rawVar.substring('customDetails.'.length)
              : null;
          final customKeyUrl = customKey != null
              ? user?.getDetailString([customKey])
              : null;
          final regionShape = (map['shape'] ??
                  map['properties']?['shape'] ??
                  '')
              .toString()
              .toLowerCase()
              .trim();

          if (customKeyUrl != null && customKeyUrl.isNotEmpty) {
            imageWidgets.add(
              Positioned(
                left: rx,
                top: ry,
                width: rw,
                height: rh,
                child: _buildRegionPhoto(
                  rw,
                  rh,
                  imageUrl: customKeyUrl,
                  shape: regionShape,
                ),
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
                  imageUrl: _rightPhotoUrl ?? _effectivePhotoUrl,
                  shape: regionShape,
                ),
              ),
            );
          } else if (vName == 'userphoto' ||
              vName.contains('left') ||
              vName.contains('photo') ||
              rTitle.contains('left') ||
              rTitle.contains('photo')) {
            // 1. User / Left Photo
            imageWidgets.add(
              Positioned(
                left: rx,
                top: ry,
                width: rw,
                height: rh,
                child: _buildRegionPhoto(rw, rh, shape: regionShape),
              ),
            );
          } else if (vName.contains('logo') || vName.contains('panchayat') || rTitle.contains('logo')) {
            // 2. Panchayat / Party Logo
            imageWidgets.add(
              Positioned(
                left: rx,
                top: ry,
                width: rw,
                height: rh,
                child: _buildRegionLogo(
                  rw,
                  rh,
                  user?.partyLogoUrl ?? map['image']?.toString(),
                ),
              ),
            );
          } else if (vName.contains('symbol') || vName.contains('party') || vName.contains('election') || rTitle.contains('symbol')) {
            // 3. Party Symbol / Election Logo
            imageWidgets.add(
              Positioned(
                left: rx,
                top: ry,
                width: rw,
                height: rh,
                child: _buildRegionPartySymbol(
                  rw,
                  rh,
                  user?.partyLogoUrl ?? map['image']?.toString(),
                ),
              ),
            );
          } else {
            // 4. Other Graphic Image
            imageWidgets.add(
              Positioned(
                left: rx,
                top: ry,
                width: rw,
                height: rh,
                child: _buildRegionGenericImage(rw, rh, map['image']?.toString()),
              ),
            );
          }
        } else {
          // Text region (Name, Post / Designation, Mobile / Number, Village, Post Text / Slogan, Email)
          String textValue = '';
          Color defaultColor = Colors.white;

          if (vName == 'username' || vName == 'name' || rTitle.contains('name') || vName.contains('user')) {
            textValue = _displayName;
            defaultColor = Colors.white;
          } else if (vName == 'designation' || vName == 'post' || vName == 'role' || rTitle.contains('designation') || rTitle.contains('post')) {
            textValue = _designation;
            defaultColor = const Color(0xFFFEF08A);
          } else if (vName == 'mobile' || vName == 'number' || vName == 'phone' || rTitle.contains('mobile') || rTitle.contains('number')) {
            textValue = _phone;
            defaultColor = Colors.white;
          } else if (vName == 'village' || vName == 'panchayat' || rTitle.contains('village') || rTitle.contains('panchayat')) {
            textValue = user?.villageCity?.isNotEmpty == true ? user!.villageCity! : 'ગ્રામ પંચાયત';
            defaultColor = const Color(0xFFFEF08A);
          } else if (vName == 'posttext' || vName.contains('slogan') || vName.contains('text')) {
            textValue = map['defaultText']?.toString() ?? 'જય શ્રી રામ';
            defaultColor = Colors.white;
          } else if (vName == 'email') {
            textValue = map['defaultText']?.toString() ?? '';
            defaultColor = Colors.white;
          } else {
            textValue = map['title']?.toString() ?? '';
          }

          final fontColor = _parseColor(map['properties']?['fontColor']) ?? defaultColor;
          final fontSize = (rh * 0.55).clamp(8.0, 22.0);

          textWidgets.add(
            Positioned(
              left: rx,
              top: ry,
              width: rw,
              height: rh,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  textValue,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fontColor,
                    fontSize: fontSize,
                    fontWeight: FontWeight.w800,
                    shadows: const [
                      Shadow(color: Colors.black, blurRadius: 4, offset: Offset(0, 1)),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
      }

      return Stack(
        clipBehavior: Clip.none,
        children: [
          // 1. The Transparent Admin Frame Graphic Overlay
          Positioned.fill(
            child: IgnorePointer(
              child: _buildResolvedImage(
                effectiveImage,
                fit: BoxFit.fill,
                fallback: const SizedBox.shrink(),
              ),
            ),
          ),

          // 2. Image Regions (User Photo, Logos - ON TOP of frame graphic)
          ...imageWidgets,

          // 3. Text Regions (In front of frame graphic)
          ...textWidgets,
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
              _buildCircularPhoto(photoSize, const Color(0xFFFBBF24)),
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
                          Shadow(color: Colors.black, blurRadius: 4, offset: Offset(0, 1)),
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
                          Shadow(color: Colors.black, blurRadius: 4, offset: Offset(0, 1)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (_rightPhotoUrl != null && _rightPhotoUrl!.isNotEmpty) ...[
                SizedBox(width: 8.0 * _scale),
                _buildCircularPhoto(
                  photoSize,
                  const Color(0xFFFBBF24),
                  imageUrl: _rightPhotoUrl,
                ),
              ] else
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 7.0 * _scale, vertical: 3.0 * _scale),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(6.0),
                    border: Border.all(color: const Color(0xFFFBBF24), width: 1.0),
                  ),
                  child: Text(
                    _phone,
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

  Widget _buildRegionPhoto(
    double width,
    double height, {
    String? imageUrl,
    String shape = '',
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
        radius = BorderRadius.circular(10.0);
        break;
      default:
        radius = BorderRadius.circular(width == height ? width / 2 : 8.0);
        break;
    }

    final photo = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: radius,
      ),
      clipBehavior: Clip.antiAlias,
      child: _buildResolvedImage(
        imageUrl ?? _effectivePhotoUrl,
        fit: BoxFit.cover,
        fallback: _fallbackAvatar(),
      ),
    );

    if (onTapPhoto != null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTapPhoto,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            photo,
            if (_effectivePhotoUrl != null && _effectivePhotoUrl!.isNotEmpty)
              Positioned(
                bottom: 2,
                right: 2,
                child: Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: const BoxDecoration(
                    color: Color(0xFF2563EB),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(color: Colors.black26, blurRadius: 3),
                    ],
                  ),
                  child: const Icon(Icons.camera_alt, size: 9.0, color: Colors.white),
                ),
              ),
          ],
        ),
      );
    }
    return photo;
  }

  Widget _buildRegionLogo(double width, double height, String? defaultImage) {
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      child: _buildResolvedImage(
        defaultImage,
        fit: BoxFit.contain,
        fallback: Icon(
          Icons.account_balance_rounded,
          color: const Color(0xFFFDE047),
          size: (width < height ? width : height) * 0.7,
        ),
      ),
    );
  }

  Widget _buildRegionPartySymbol(double width, double height, String? defaultImage) {
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      child: _buildResolvedImage(
        defaultImage,
        fit: BoxFit.contain,
        fallback: Icon(
          Icons.how_to_vote_rounded,
          color: const Color(0xFFF97316),
          size: (width < height ? width : height) * 0.7,
        ),
      ),
    );
  }

  Widget _buildRegionGenericImage(double width, double height, String? defaultImage) {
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

  Widget _buildCircularPhoto(double size, Color ringColor, {String? imageUrl}) {
    final resolvedUrl = imageUrl ?? _effectivePhotoUrl;
    final photo = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ringColor, width: 2.0),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 6.0,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipOval(
        child: _buildResolvedImage(
          resolvedUrl,
          fit: BoxFit.cover,
          fallback: _fallbackAvatar(),
        ),
      ),
    );

    if (onTapPhoto != null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTapPhoto,
        child: Stack(
          alignment: Alignment.center,
          children: [
            photo,
            Positioned(
              bottom: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.all(3.0),
                decoration: BoxDecoration(
                  color: ringColor,
                  shape: BoxShape.circle,
                  boxShadow: const [
                    BoxShadow(color: Colors.black26, blurRadius: 3),
                  ],
                ),
                child: const Icon(Icons.camera_alt_rounded, size: 10.0, color: Colors.white),
              ),
            ),
          ],
        ),
      );
    }

    return photo;
  }

  Widget _fallbackAvatar() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        border: Border.all(
          color: const Color(0xFFFDE047).withValues(alpha: 0.6),
          width: 1.5,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.add_a_photo_rounded,
              color: const Color(0xFFFDE047),
              size: (w * 0.055).clamp(16.0, 30.0),
            ),
            const SizedBox(height: 3.0),
            Text(
              'ફોટો ઉમેરો',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: (w * 0.026).clamp(8.0, 11.5),
                shadows: const [
                  Shadow(color: Colors.black, blurRadius: 3),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
