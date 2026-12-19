import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/data/services/my_designs_archive_service.dart';
import 'package:panchayat_post/features/editor/data/services/poster_export_service.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';
import 'package:panchayat_post/features/subscription/data/subscription_service.dart';
import 'package:panchayat_post/features/subscription/presentation/widgets/subscription_badges.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

/// Full-page editor for non-editable Festival Video posts (`mediaType == 'video'`).
/// Plays the network video in a loop, disables text/photo/sticker editing,
/// overlaps the selected bottom Frame directly over the bottom edge of the video,
/// and exports/shares ONE combined MP4 (video + overlaid bottom frame).
class FestivalVideoEditorScreen extends StatefulWidget {
  const FestivalVideoEditorScreen({
    super.key,
    required this.title,
    required this.videoUrl,
    required this.festivalId,
    this.imageId,
    this.user,
    this.recommendedFrameId,
    this.exportService,
    this.videoPlayerBuilder,
    this.previewAspectRatioOverride,
    this.skipVideoInitForTest = false,
  });

  final String title;
  final String videoUrl;
  final String festivalId;
  final String? imageId;
  final UserProfile? user;
  final String? recommendedFrameId;
  final PosterExportService? exportService;
  final Widget Function(BuildContext context)? videoPlayerBuilder;
  final double? previewAspectRatioOverride;
  final bool skipVideoInitForTest;

  @override
  State<FestivalVideoEditorScreen> createState() =>
      _FestivalVideoEditorScreenState();
}

class _FestivalVideoEditorScreenState extends State<FestivalVideoEditorScreen> {
  late final PosterExportService _exportService;
  final GlobalKey _bottomFrameKey = GlobalKey();

  VideoPlayerController? _controller;
  bool _isInitializing = true;
  String? _videoError;
  bool _isMuted = false;
  bool _showOnlyPersonal = false;
  late String _selectedFrameId;
  double _lastCanvasWidth = 360.0;
  bool _isExporting = false;
  bool _isSharing = false;
  String? _pendingDownloadRequestId;
  String? _pendingShareRequestId;
  PosterPhotoTransform _photoTransform = const PosterPhotoTransform();
  final ValueNotifier<PosterPhotoTransform> _photoTransformNotifier =
      ValueNotifier<PosterPhotoTransform>(const PosterPhotoTransform());
  final ValueNotifier<int> _framePointerCountNotifier = ValueNotifier<int>(0);
  int _framePointerCount = 0;
  UserProfile? _activeUser;

  @override
  void initState() {
    super.initState();
    _exportService = widget.exportService ?? PosterExportService();
    _activeUser = widget.user;
    if (_activeUser != null) {
      PosterFrames.loadPersonalFramesFromUser(_activeUser);
    }
    _selectedFrameId = _resolveInitialFrameId();
    if (!widget.skipVideoInitForTest) {
      _loadUserProfileIfNeeded();
      _loadRemoteFramesIfNeeded();
      _initVideo();
    } else {
      _isInitializing = false;
    }
  }

  Future<void> _loadUserProfileIfNeeded() async {
    try {
      final auth = AuthService();
      if (_activeUser == null) {
        final local = await auth.getCurrentUser(refreshRemote: false);
        if (local != null && mounted) {
          PosterFrames.loadPersonalFramesFromUser(local);
          final resolved = _resolveInitialFrameId();
          setState(() {
            _activeUser = local;
            if (_selectedFrameId == 'admin_kesariya' &&
                resolved != _selectedFrameId) {
              _selectedFrameId = resolved;
            }
          });
        }
      }
      final remote = await auth.getCurrentUser(refreshRemote: true);
      if (remote != null && mounted) {
        PosterFrames.loadPersonalFramesFromUser(remote);
        final resolved = _resolveInitialFrameId();
        setState(() {
          _activeUser = remote;
          if (_selectedFrameId == 'admin_kesariya' &&
              resolved != _selectedFrameId) {
            _selectedFrameId = resolved;
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _loadRemoteFramesIfNeeded() async {
    try {
      await Future.wait([
        PosterFrames.loadAdminFrames(),
        PosterFrames.fetchImageEditorFrames(
          festivalId: widget.festivalId.isNotEmpty ? widget.festivalId : null,
          imageId: widget.imageId,
        ),
      ]);
      if (!mounted) return;
      final resolved = _resolveInitialFrameId();
      setState(() {
        if (_selectedFrameId == 'admin_kesariya' &&
            resolved != _selectedFrameId) {
          _selectedFrameId = resolved;
        }
      });
    } catch (_) {}
  }

  String _resolveInitialFrameId() {
    final personal = PosterFrames.list.where(
      (f) => f.isPersonalFrame && f.imageUrl != null && f.imageUrl!.isNotEmpty,
    );
    if (personal.isNotEmpty) return personal.first.id;
    final rec = widget.recommendedFrameId?.trim();
    if (rec != null && rec.isNotEmpty) {
      final match = PosterFrames.list.where(
        (f) => f.id == rec || f.id == 'admin_$rec',
      );
      if (match.isNotEmpty) return match.first.id;
    }
    return 'admin_kesariya';
  }

  Future<void> _initVideo() async {
    try {
      final rawUrl = widget.videoUrl.trim();
      final resolvedUrl = rawUrl.startsWith('http://') || rawUrl.startsWith('https://')
          ? rawUrl
          : AppConfigService.instance.resolveMediaUrl(rawUrl);
      final encoded = Uri.encodeFull(resolvedUrl);
      final uri = Uri.tryParse(encoded);
      if (uri == null || resolvedUrl.isEmpty) {
        throw StateError('Invalid video URL');
      }

      VideoPlayerController ctrl = VideoPlayerController.networkUrl(uri);
      try {
        await ctrl.initialize();
      } catch (networkErr) {
        await ctrl.dispose();
        if (kIsWeb) rethrow;

        // Fallback: download to temp file and play locally when ExoPlayer
        // streaming fails (e.g., HTTP redirects, range issues, or encoding).
        final resp = await http.get(uri).timeout(const Duration(seconds: 30));
        final contentType =
            (resp.headers['content-type'] ?? '').toLowerCase();
        if (resp.statusCode != 200 ||
            resp.bodyBytes.isEmpty ||
            contentType.contains('text/html')) {
          throw StateError(
            'HTTP ${resp.statusCode} (${contentType.isEmpty ? 'unknown' : contentType}) for $resolvedUrl ($networkErr)',
          );
        }
        final tempDir = await getTemporaryDirectory();
        final file = File(
          '${tempDir.path}/preview_vid_${resolvedUrl.hashCode.abs()}.mp4',
        );
        await file.writeAsBytes(resp.bodyBytes, flush: true);
        ctrl = VideoPlayerController.file(file);
        await ctrl.initialize();
      }

      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      _controller = ctrl;
      await ctrl.setLooping(true);
      await ctrl.play();
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _videoError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _videoError = 'Could not load video: $e';
        });
      }
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    _photoTransformNotifier.dispose();
    _framePointerCountNotifier.dispose();
    super.dispose();
  }

  bool _canEditFramePhoto(PosterFrameDef frame) {
    if (frame.id == 'none') return false;
    if (frame.isPersonalFrame) {
      return frame.regions != null && frame.regions!.isNotEmpty;
    }
    return true;
  }

  void _togglePlayPause() {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    setState(() {
      if (ctrl.value.isPlaying) {
        ctrl.pause();
      } else {
        ctrl.play();
      }
    });
  }

  void _toggleMute() {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    setState(() {
      _isMuted = !_isMuted;
      ctrl.setVolume(_isMuted ? 0.0 : 1.0);
    });
  }

  double _resolveOverlayCapturePixelRatio() {
    final ctrl = _controller;
    if (ctrl != null &&
        ctrl.value.isInitialized &&
        ctrl.value.size.width > 0 &&
        _lastCanvasWidth > 0) {
      return (ctrl.value.size.width / _lastCanvasWidth).clamp(2.0, 4.0);
    }
    return 3.0;
  }

  Future<Uint8List?> _captureSelectedBottomFramePng() async {
    if (_selectedFrameId == 'none') return null;
    await WidgetsBinding.instance.endOfFrame;
    final bytes = await _exportService.captureBoundaryToBytes(
      _bottomFrameKey,
      pixelRatio: _resolveOverlayCapturePixelRatio(),
    );
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Could not render the selected bottom frame overlay.');
    }
    return bytes;
  }

  String _buildOutputBaseName() {
    final safeName = widget.title
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return '${safeName.isEmpty ? 'festival_video' : safeName}_'
        '${DateTime.now().microsecondsSinceEpoch}';
  }

  Future<void> _downloadVideo() async {
    if (_isExporting || _isSharing) return;
    final gateId = widget.imageId ?? widget.festivalId;
    final allowed = await SubscriptionService.instance.checkDownloadGate(
      context,
      imageId: gateId,
      festivalId: widget.festivalId,
    );
    if (!allowed || !mounted) return;

    _pendingDownloadRequestId ??=
        SubscriptionService.instance.generateRequestId();
    setState(() => _isExporting = true);
    final messenger = ScaffoldMessenger.of(context);

    try {
      final baseName = _buildOutputBaseName();
      final frameBytes = await _captureSelectedBottomFramePng();

      MyDesignsArchiveService.instance.setPendingExportMetadata(
        title: widget.title,
        category: 'Festival Video',
        userId: _activeUser?.userId,
      );
      await _exportService.downloadOrSaveVideo(
        videoUrl: widget.videoUrl,
        filename: baseName,
        bottomOverlayPngBytes: frameBytes,
      );

      await SubscriptionService.instance.consumeCredit(
        imageId: gateId,
        scope: 'festival_video',
        requestId: _pendingDownloadRequestId!,
      );
      _pendingDownloadRequestId = null;

      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('${widget.title} framed video saved to your gallery.'),
          backgroundColor: const Color(0xFF059669),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not download framed video: $e'),
          backgroundColor: const Color(0xFFB91C1C),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      MyDesignsArchiveService.instance.clearPendingExportMetadata();
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _shareVideo() async {
    if (_isSharing || _isExporting) return;
    final gateId = widget.imageId ?? widget.festivalId;
    final allowed = await SubscriptionService.instance.checkDownloadGate(
      context,
      imageId: gateId,
      festivalId: widget.festivalId,
    );
    if (!allowed || !mounted) return;

    _pendingShareRequestId ??=
        SubscriptionService.instance.generateRequestId();
    setState(() => _isSharing = true);
    final messenger = ScaffoldMessenger.of(context);

    try {
      final baseName = _buildOutputBaseName();
      final frameBytes = await _captureSelectedBottomFramePng();

      MyDesignsArchiveService.instance.setPendingExportMetadata(
        title: widget.title,
        category: 'Festival Video',
        userId: _activeUser?.userId,
      );
      await _exportService.exportAndShareVideo(
        videoUrl: widget.videoUrl,
        filename: baseName,
        bottomOverlayPngBytes: frameBytes,
      );

      await SubscriptionService.instance.consumeCredit(
        imageId: gateId,
        scope: 'festival_video_share',
        requestId: _pendingShareRequestId!,
      );
      _pendingShareRequestId = null;
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not share framed video: $e'),
          backgroundColor: const Color(0xFFB91C1C),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      MyDesignsArchiveService.instance.clearPendingExportMetadata();
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Widget _buildDesktopHeader(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 10.0),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          if (Navigator.of(context).canPop()) ...[
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: 'Back',
            ),
            const SizedBox(width: 6.0),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '🎬 Video Post • Bottom Frame Only',
                  style: TextStyle(
                    fontSize: 11.0,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF7C3AED),
                  ),
                ),
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1E293B),
                  ),
                ),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 165.0),
            child: const AccountPlanChip(compact: true),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allFrames = PosterFrames.list;
    final personalFrames = allFrames.where((f) => f.isPersonalFrame).toList();
    final availableFrames = _showOnlyPersonal && personalFrames.isNotEmpty
        ? personalFrames
        : allFrames;

    final selectedFrame = allFrames.firstWhere(
      (f) => f.id == _selectedFrameId,
      orElse: () => allFrames.first,
    );

    final ctrl = _controller;
    final videoAspect = widget.previewAspectRatioOverride ??
        ((ctrl != null &&
                ctrl.value.isInitialized &&
                ctrl.value.aspectRatio > 0)
            ? ctrl.value.aspectRatio
            : (6.0 / 8.0));
    final isDesktop = isDesktopViewport(context);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: isDesktop
          ? null
          : AppBar(
              backgroundColor: Colors.white,
              elevation: 0.5,
              foregroundColor: const Color(0xFF1E293B),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '🎬 Video Post • Bottom Frame Only',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF7C3AED),
                    ),
                  ),
                  Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                ],
              ),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 12.0),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 165.0),
                      child: const AccountPlanChip(compact: true),
                    ),
                  ),
                ),
              ],
            ),
      body: SafeArea(
        child: Builder(
          builder: (context) {
            final videoCanvas = LayoutBuilder(
              builder: (context, constraints) {
                final canvasWidth = constraints.maxWidth;
                _lastCanvasWidth = canvasWidth;
                final canvasHeight = canvasWidth / videoAspect;

                return AspectRatio(
                  key: const ValueKey('festival_video_aspect_ratio'),
                  aspectRatio: videoAspect,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(16.0),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.14),
                          blurRadius: 12.0,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      key: const ValueKey('festival_video_canvas_stack'),
                      fit: StackFit.expand,
                      children: [
                        if (widget.videoPlayerBuilder != null)
                          widget.videoPlayerBuilder!(context)
                        else if (_isInitializing)
                          const Center(
                            child: CircularProgressIndicator(
                              color: Colors.white,
                            ),
                          )
                        else if (_videoError != null)
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Text(
                                _videoError!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white70),
                              ),
                            ),
                          )
                        else if (ctrl != null && ctrl.value.isInitialized)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _togglePlayPause,
                            child: IgnorePointer(child: VideoPlayer(ctrl)),
                          ),

                        if (ctrl != null &&
                            ctrl.value.isInitialized &&
                            !ctrl.value.isPlaying)
                          IgnorePointer(
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.all(12.0),
                                decoration: const BoxDecoration(
                                  color: Colors.black45,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 36.0,
                                ),
                              ),
                            ),
                          ),

                        if (ctrl != null && ctrl.value.isInitialized)
                          Positioned(
                            top: 10,
                            right: 10,
                            child: GestureDetector(
                              onTap: _toggleMute,
                              child: Container(
                                padding: const EdgeInsets.all(7.0),
                                decoration: const BoxDecoration(
                                  color: Colors.black54,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  _isMuted
                                      ? Icons.volume_off_rounded
                                      : Icons.volume_up_rounded,
                                  color: Colors.white,
                                  size: 18.0,
                                ),
                              ),
                            ),
                          ),

                        const AppWatermarkOverlay(),

                        // Bottom Frame Overlaid Directly on Video (interactive photo slot)
                        if (_selectedFrameId != 'none')
                          Positioned(
                            key: const ValueKey(
                              'festival_video_bottom_frame_positioned',
                            ),
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: Listener(
                              onPointerDown: (_) {
                                _framePointerCount++;
                                _framePointerCountNotifier.value =
                                    _framePointerCount;
                              },
                              onPointerUp: (_) {
                                _framePointerCount =
                                    (_framePointerCount - 1).clamp(0, 10);
                                _framePointerCountNotifier.value =
                                    _framePointerCount;
                              },
                              onPointerCancel: (_) {
                                _framePointerCount =
                                    (_framePointerCount - 1).clamp(0, 10);
                                _framePointerCountNotifier.value =
                                    _framePointerCount;
                              },
                              child: RepaintBoundary(
                                key: _bottomFrameKey,
                                child: _buildBottomFrameOverlay(
                                  selectedFrame,
                                  canvasWidth: canvasWidth,
                                  videoHeight: canvasHeight,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            );

            final controlsColumn = <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12.0,
                  vertical: 8.0,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10.0),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 16.0,
                      color: Color(0xFF64748B),
                    ),
                    SizedBox(width: 8.0),
                    Expanded(
                      child: Text(
                        'Video editing is locked. Your bottom frame overlays directly onto the video.',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12.0),

              if (_canEditFramePhoto(selectedFrame)) ...[
                ValueListenableBuilder<PosterPhotoTransform>(
                  valueListenable: _photoTransformNotifier,
                  builder: (_, liveTransform, _) => PosterPhotoAdjustBar(
                    transform: liveTransform,
                    onChanged: (t) => _photoTransformNotifier.value = t,
                    onCommit: (t) {
                      _photoTransformNotifier.value = t;
                      if (mounted) setState(() => _photoTransform = t);
                    },
                  ),
                ),
                const SizedBox(height: 10.0),
              ],

              // 2. Frame Selector
              const Text(
                'ફ્રેમ પસંદ કરો / Choose Bottom Frame:',
                style: TextStyle(
                  fontSize: 13.0,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1E293B),
                ),
              ),
              if (personalFrames.isNotEmpty) ...[
                const SizedBox(height: 8.0),
                Wrap(
                  spacing: 8.0,
                  runSpacing: 6.0,
                  children: [
                    ChoiceChip(
                      label: const Text('All Frames'),
                      selected: !_showOnlyPersonal,
                      onSelected: (_) =>
                          setState(() => _showOnlyPersonal = false),
                    ),
                    ChoiceChip(
                      label: Text('My Frames (${personalFrames.length})'),
                      selected: _showOnlyPersonal,
                      onSelected: (_) =>
                          setState(() => _showOnlyPersonal = true),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 8.0),
              SizedBox(
                height: 136.0,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: availableFrames.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8.0),
                  itemBuilder: (context, idx) {
                    final f = availableFrames[idx];
                    final isSelected = _selectedFrameId == f.id;
                    return InkWell(
                      key: ValueKey('video_frame_option_${f.id}'),
                      borderRadius: BorderRadius.circular(12.0),
                      onTap: () => setState(() => _selectedFrameId = f.id),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 92.0,
                        padding: const EdgeInsets.all(5.0),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? const Color(0xFFF3E8FF)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(12.0),
                          border: Border.all(
                            color: isSelected
                                ? const Color(0xFF7C3AED)
                                : const Color(0xFFE2E8F0),
                            width: isSelected ? 2.0 : 1.0,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 74.0,
                              height: 80.0,
                              padding: const EdgeInsets.all(2.0),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8.0),
                                border: Border.all(
                                  color: f.previewColor.withValues(alpha: 0.45),
                                  width: 1.0,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6.0),
                                child: FrameThumbnailPreview(
                                  frame: f,
                                  user: _activeUser,
                                ),
                              ),
                            ),
                            const SizedBox(height: 5.0),
                            Text(
                              f.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 10.0,
                                height: 1.15,
                                fontWeight: isSelected
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: isSelected
                                    ? const Color(0xFF6D28D9)
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 18.0),

              // 3. Share & Download Buttons
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      key: const ValueKey('video_share_button'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF25D366),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12.0),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12.0),
                        ),
                      ),
                      onPressed:
                          (_isSharing || _isExporting) ? null : _shareVideo,
                      icon: _isSharing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.share_rounded, size: 18.0),
                      label: Text(
                        _isSharing
                            ? 'વિડિયો તૈયાર થઈ રહ્યો છે...'
                            : 'વોટ્સએપ શેર',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10.0),
                  Expanded(
                    child: ElevatedButton.icon(
                      key: const ValueKey('video_download_button'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6D28D9),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12.0),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12.0),
                        ),
                      ),
                      onPressed:
                          (_isExporting || _isSharing) ? null : _downloadVideo,
                      icon: _isExporting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.download_rounded, size: 18.0),
                      label: Text(
                        _isExporting ? 'વિડિયો બની રહ્યો છે...' : 'ડાઉનલોડ કરો',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ];

            if (isDesktopViewport(context)) {
              return DesktopStudioWorkspace(
                header: _buildDesktopHeader(context),
                canvasPane: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460.0),
                  child: SingleChildScrollView(child: videoCanvas),
                ),
                controlsPane: SingleChildScrollView(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: controlsColumn,
                  ),
                ),
              );
            }

            return ValueListenableBuilder<int>(
              valueListenable: _framePointerCountNotifier,
              builder: (_, pointerCount, child) => SingleChildScrollView(
                physics: pointerCount > 0
                    ? const NeverScrollableScrollPhysics()
                    : const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16.0, 12.0, 16.0, 24.0),
                child: child,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  videoCanvas,
                  const SizedBox(height: 14.0),
                  ...controlsColumn,
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// Renders the selected bottom Frame scaled cleanly to [canvasWidth] so it
  /// sits directly over the bottom edge of the video without shrinking.
  Widget _buildBottomFrameOverlay(
    PosterFrameDef frame, {
    required double canvasWidth,
    required double videoHeight,
  }) {
    final hasRemoteImage =
        frame.imageUrl != null && frame.imageUrl!.isNotEmpty;
    final hasRegions = frame.regions != null && frame.regions!.isNotEmpty;

    // 1. Personal image frame (no regions): span 100% of video width anchored bottom.
    if (frame.isPersonalFrame && hasRemoteImage && !hasRegions) {
      return SizedBox(
        key: const ValueKey('video_personal_frame_overlay_box'),
        width: canvasWidth,
        child: _buildResolvedFrameImage(
          frame.imageUrl!,
          width: canvasWidth,
        ),
      );
    }

    // 2. Remote admin/personal frame with designer regions or dynamic bottom row.
    if (hasRemoteImage) {
      final baseW =
          (frame.imageWidth != null && frame.imageWidth! > 0)
              ? frame.imageWidth!
              : 600.0;
      final baseH =
          (frame.imageHeight != null && frame.imageHeight! > 0)
              ? frame.imageHeight!
              : 800.0;
      final frameCanvasH = canvasWidth * (baseH / baseW);

      final clippedH = math.min(videoHeight, frameCanvasH);

      return ClipRect(
        child: SizedBox(
          key: const ValueKey('video_admin_frame_overlay_box'),
          width: canvasWidth,
          height: clippedH,
          child: OverflowBox(
            alignment: Alignment.bottomCenter,
            minWidth: canvasWidth,
            maxWidth: canvasWidth,
            minHeight: frameCanvasH,
            maxHeight: frameCanvasH,
            child: PosterFrameOverlay(
              frameId: frame.id,
              user: _activeUser,
              w: canvasWidth,
              h: frameCanvasH,
              photoTransform: _photoTransform,
              photoTransformListenable: _photoTransformNotifier,
              onPhotoTransformChanged: (t) => _photoTransformNotifier.value = t,
              onPhotoTransformEnd: (t) {
                if (mounted) setState(() => _photoTransform = t);
              },
              enableCanvasPhotoDrag: !hasRegions,
            ),
          ),
        ),
      );
    }

    // 3. Built-in frames (gold_vip, tricolor, royal_blue, cutout_leader, etc.).
    // Use standard poster proportion height scaled to container width so text & photo stay readable.
    final overlayVirtualH = math.min(
      canvasWidth * 1.35,
      math.max(videoHeight, canvasWidth * 1.15),
    );
    final isCutout = frame.id == 'cutout_leader';
    final rawFrameH = isCutout
        ? (overlayVirtualH * 0.18).clamp(44.0, 95.0)
        : (overlayVirtualH * 0.20).clamp(56.0, 110.0);
    final captureHeight = isCutout
        ? math.min(videoHeight, (rawFrameH * 1.5).clamp(65.0, 140.0))
        : math.min(videoHeight, rawFrameH + 4.0);

    return SizedBox(
      key: const ValueKey('video_builtin_frame_overlay_box'),
      width: canvasWidth,
      height: captureHeight,
      child: PosterFrameOverlay(
        frameId: frame.id,
        user: _activeUser,
        w: canvasWidth,
        h: overlayVirtualH,
        photoTransform: _photoTransform,
        photoTransformListenable: _photoTransformNotifier,
        onPhotoTransformChanged: (t) => _photoTransformNotifier.value = t,
        onPhotoTransformEnd: (t) {
          if (mounted) setState(() => _photoTransform = t);
        },
        enableCanvasPhotoDrag: true,
      ),
    );
  }

  Widget _buildResolvedFrameImage(
    String url, {
    required double width,
  }) {
    if (url.startsWith('data:')) {
      final commaIdx = url.indexOf(',');
      if (commaIdx != -1) {
        try {
          final bytes = base64Decode(url.substring(commaIdx + 1));
          return Image.memory(
            bytes,
            width: width,
            fit: BoxFit.fitWidth,
            alignment: Alignment.bottomCenter,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          );
        } catch (_) {
          return const SizedBox.shrink();
        }
      }
    }

    return Image.network(
      url,
      width: width,
      fit: BoxFit.fitWidth,
      alignment: Alignment.bottomCenter,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
  }
}
