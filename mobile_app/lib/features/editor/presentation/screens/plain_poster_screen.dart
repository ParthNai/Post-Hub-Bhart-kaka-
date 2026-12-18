import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/data/services/my_designs_archive_service.dart';
import 'package:panchayat_post/features/editor/data/services/poster_export_service.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';
import 'package:panchayat_post/features/subscription/data/subscription_service.dart';
import 'package:panchayat_post/features/subscription/presentation/widgets/subscription_badges.dart';

/// Plain Page / Custom Text Poster Maker:
/// Lets users pick a page background color, write any text, apply their
/// personal/admin frame + photo, and download or share the finished poster.
class PlainPosterScreen extends StatefulWidget {
  const PlainPosterScreen({
    super.key,
    this.initialHeadline = '',
    this.initialBody = '',
    this.imageMode = false,
  });

  final String initialHeadline;
  final String initialBody;
  final bool imageMode;

  @override
  State<PlainPosterScreen> createState() => _PlainPosterScreenState();
}

enum _SelectedPlainTextTarget { none, headline, body }

class _PlainPosterScreenState extends State<PlainPosterScreen> {
  final GlobalKey _canvasKey = GlobalKey();
  final AuthService _authService = AuthService();
  final PosterExportService _exportService = PosterExportService();

  late final TextEditingController _headlineController;
  late final TextEditingController _bodyController;

  UserProfile? _currentUser;
  Uint8List? _backgroundImageBytes;
  final TransformationController _imageTransformController =
      TransformationController();
  Offset _headlineOffset = Offset.zero;
  Offset _bodyOffset = Offset.zero;
  double _headlineScale = 1.0;
  double _bodyScale = 1.0;
  _SelectedPlainTextTarget _selectedTextTarget = _SelectedPlainTextTarget.none;
  Offset? _gestureStartFocal;
  Offset _gestureStartOffset = Offset.zero;
  double _gestureStartScale = 1.0;
  double _gestureBaseScale = 1.0;
  int _lastPointerCount = 0;
  int _canvasPointerCount = 0;
  final ValueNotifier<int> _canvasPointerCountNotifier = ValueNotifier<int>(0);
  PosterPhotoTransform _photoTransform = const PosterPhotoTransform();
  final ValueNotifier<PosterPhotoTransform> _photoTransformNotifier =
      ValueNotifier<PosterPhotoTransform>(const PosterPhotoTransform());
  bool _adjustFramePhotoOnCanvas = false;
  String _selectedFrameId = 'none';
  Color _pageColor = const Color(0xFFFFFFFF);
  Color _textColor = const Color(0xFF0F172A);
  double _fontSize = 22.0;
  TextAlign _textAlign = TextAlign.center;
  bool _isSaving = false;
  bool _isSharing = false;

  static const List<Color> _pageColors = [
    Color(0xFFFFFFFF), // White
    Color(0xFFFFFBEB), // Cream
    Color(0xFFFEF3C7), // Warm Yellow
    Color(0xFFFFEDD5), // Light Saffron
    Color(0xFFE0F2FE), // Sky Blue
    Color(0xFFEDE9FE), // Soft Purple
    Color(0xFFDCFCE7), // Mint Green
    Color(0xFFFCE7F3), // Soft Pink
    Color(0xFF1E3A8A), // Royal Blue
    Color(0xFF0F172A), // Deep Navy
    Color(0xFF7F1D1D), // Maroon
    Color(0xFF065F46), // Emerald
  ];

  static const List<Color> _textColors = [
    Color(0xFF0F172A),
    Color(0xFFFFFFFF),
    Color(0xFF1D4ED8),
    Color(0xFFB91C1C),
    Color(0xFF6D28D9),
    Color(0xFFD97706),
    Color(0xFF15803D),
  ];

  @override
  void initState() {
    super.initState();
    _headlineController = TextEditingController(text: widget.initialHeadline);
    _bodyController = TextEditingController(text: widget.initialBody);

    final firstAdminFrame = PosterFrames.list.firstWhere(
      (f) => f.imageUrl != null && f.imageUrl!.isNotEmpty,
      orElse: () => PosterFrames.list.firstWhere(
        (f) => f.id != 'none',
        orElse: () => PosterFrames.list.first,
      ),
    );
    _selectedFrameId = firstAdminFrame.id;

    _loadUser();
  }

  Future<void> _loadUser() async {
    final results = await Future.wait([
      _authService.getCurrentUser(),
      PosterFrames.loadAdminFrames(),
      PosterFrames.fetchImageEditorFrames(),
    ]);
    final user = results[0] as UserProfile?;
    PosterFrames.loadPersonalFramesFromUser(user);
    if (mounted) {
      setState(() {
        _currentUser = user;
        final currentSelected = PosterFrames.list.firstWhere(
          (f) => f.id == _selectedFrameId,
          orElse: () => PosterFrames.list.first,
        );
        final firstPersonal = PosterFrames.list.where(
          (f) =>
              f.isPersonalFrame && f.imageUrl != null && f.imageUrl!.isNotEmpty,
        );
        if (_selectedFrameId != 'none' && firstPersonal.isNotEmpty) {
          _selectedFrameId = firstPersonal.first.id;
          _adjustFramePhotoOnCanvas = false;
          _photoTransform = const PosterPhotoTransform();
          _photoTransformNotifier.value = _photoTransform;
        } else if (_selectedFrameId != 'none' &&
            (currentSelected.imageUrl == null ||
                currentSelected.imageUrl!.isEmpty)) {
          final firstAdmin = PosterFrames.list.firstWhere(
            (f) => f.imageUrl != null && f.imageUrl!.isNotEmpty,
            orElse: () => currentSelected,
          );
          if (firstAdmin.imageUrl != null && firstAdmin.imageUrl!.isNotEmpty) {
            _selectedFrameId = firstAdmin.id;
          }
        }
      });
    }
  }

  @override
  void dispose() {
    _canvasPointerCountNotifier.dispose();
    _photoTransformNotifier.dispose();
    _imageTransformController.dispose();
    _headlineController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _pickBackgroundImage() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 90,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (mounted) {
        setState(() {
          _backgroundImageBytes = bytes;
          _imageTransformController.value = Matrix4.identity();
        });
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not pick image: $e')));
    }
  }

  Future<Uint8List?> _capturePoster() async {
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await WidgetsBinding.instance.endOfFrame;
    return _exportService.captureBoundaryToBytes(_canvasKey, pixelRatio: 3.0);
  }

  String? _pendingDownloadRequestId;
  String? _pendingShareRequestId;

  Future<void> _downloadPoster() async {
    if (_isSaving) return;
    final allowed = await SubscriptionService.instance.checkDownloadGate(
      context,
    );
    if (!allowed) return;
    if (!mounted) return;
    _pendingDownloadRequestId ??= SubscriptionService.instance
        .generateRequestId();
    setState(() => _isSaving = true);
    try {
      final bytes = await _capturePoster();
      if (bytes == null || bytes.isEmpty) {
        throw StateError('Failed to render poster');
      }
      final filename = 'plain_poster_${DateTime.now().microsecondsSinceEpoch}';
      await _exportService.savePosterToGallery(
        bytes: bytes,
        filename: filename,
      );
      final rawHeadline = _headlineController.text.trim();
      final designTitle = rawHeadline.isNotEmpty
          ? rawHeadline
          : (widget.imageMode ? 'Photo Poster' : 'Plain Poster');
      await MyDesignsArchiveService.instance.saveImageBytes(
        bytes: bytes,
        filename: filename,
        extension: 'png',
        title: designTitle,
        category: widget.imageMode ? 'Photo Poster' : 'Plain Poster',
        userId: _currentUser?.userId,
      );
      await SubscriptionService.instance.consumeCredit(
        scope: 'plain_poster',
        requestId: _pendingDownloadRequestId!,
      );
      _pendingDownloadRequestId = null;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Poster saved to your gallery!'),
          backgroundColor: Color(0xFF059669),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save poster: $e'),
          backgroundColor: const Color(0xFFB91C1C),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _sharePoster() async {
    if (_isSharing) return;
    final allowed = await SubscriptionService.instance.checkDownloadGate(
      context,
    );
    if (!allowed) return;
    if (!mounted) return;
    _pendingShareRequestId ??= SubscriptionService.instance.generateRequestId();
    setState(() => _isSharing = true);
    try {
      final bytes = await _capturePoster();
      if (bytes == null || bytes.isEmpty) {
        throw StateError('Failed to render poster');
      }
      final shareFilename = 'poster_${DateTime.now().millisecondsSinceEpoch}';
      await _exportService.sharePosterBytesOrPath(
        bytes: bytes,
        filename: shareFilename,
        format: 'png',
      );
      final rawHeadline = _headlineController.text.trim();
      final designTitle = rawHeadline.isNotEmpty
          ? rawHeadline
          : (widget.imageMode ? 'Photo Poster' : 'Plain Poster');
      await MyDesignsArchiveService.instance.saveImageBytes(
        bytes: bytes,
        filename: shareFilename,
        extension: 'png',
        title: designTitle,
        category: widget.imageMode ? 'Photo Poster' : 'Plain Poster',
        userId: _currentUser?.userId,
      );
      await SubscriptionService.instance.consumeCredit(
        scope: 'plain_poster_share',
        requestId: _pendingShareRequestId!,
      );
      _pendingShareRequestId = null;
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not share poster: $e')));
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Offset _clampTextOffset(
    Offset candidate,
    double canvasWidth,
    double canvasHeight,
  ) {
    return Offset(
      candidate.dx.clamp(-canvasWidth * 0.48, canvasWidth * 0.48),
      candidate.dy.clamp(-canvasHeight * 0.48, canvasHeight * 0.52),
    );
  }

  void _beginTextGesture(
    _SelectedPlainTextTarget target,
    ScaleStartDetails details,
  ) {
    _gestureStartFocal = details.focalPoint;
    _gestureStartOffset = target == _SelectedPlainTextTarget.headline
        ? _headlineOffset
        : _bodyOffset;
    _gestureStartScale = target == _SelectedPlainTextTarget.headline
        ? _headlineScale
        : _bodyScale;
    _gestureBaseScale = 1.0;
    _lastPointerCount = details.pointerCount;
    if (_selectedTextTarget != target) {
      setState(() => _selectedTextTarget = target);
    }
  }

  void _updateTextGesture(
    _SelectedPlainTextTarget target,
    ScaleUpdateDetails details,
    double canvasWidth,
    double canvasHeight,
  ) {
    if (_gestureStartFocal == null) return;
    if (details.pointerCount != _lastPointerCount) {
      // Re-anchor smoothly when transitioning between 1-finger drag and 2-finger pinch.
      _gestureStartFocal = details.focalPoint;
      _gestureStartOffset = target == _SelectedPlainTextTarget.headline
          ? _headlineOffset
          : _bodyOffset;
      _gestureStartScale = target == _SelectedPlainTextTarget.headline
          ? _headlineScale
          : _bodyScale;
      _gestureBaseScale = details.scale == 0.0 ? 1.0 : details.scale;
      _lastPointerCount = details.pointerCount;
      return;
    }

    final baseScale = _gestureBaseScale == 0.0 ? 1.0 : _gestureBaseScale;
    final relativeScale = details.scale / baseScale;
    final nextOffset = _clampTextOffset(
      _gestureStartOffset + (details.focalPoint - _gestureStartFocal!),
      canvasWidth,
      canvasHeight,
    );
    final nextScale = (_gestureStartScale * relativeScale).clamp(0.4, 3.5);

    setState(() {
      if (target == _SelectedPlainTextTarget.headline) {
        _headlineOffset = nextOffset;
        _headlineScale = nextScale;
      } else if (target == _SelectedPlainTextTarget.body) {
        _bodyOffset = nextOffset;
        _bodyScale = nextScale;
      }
    });
  }

  void _endTextGesture() {
    _gestureStartFocal = null;
    _lastPointerCount = 0;
  }

  GestureRecognizerFactoryWithHandlers<ScaleGestureRecognizer>
  _scaleGestureFactory(
    _SelectedPlainTextTarget Function() resolveTarget,
    double canvasWidth,
    double canvasHeight,
  ) {
    return GestureRecognizerFactoryWithHandlers<ScaleGestureRecognizer>(
      ScaleGestureRecognizer.new,
      (ScaleGestureRecognizer instance) {
        instance.gestureSettings = const DeviceGestureSettings(touchSlop: 1.0);
        instance.onStart = (details) =>
            _beginTextGesture(resolveTarget(), details);
        instance.onUpdate = (details) => _updateTextGesture(
          resolveTarget(),
          details,
          canvasWidth,
          canvasHeight,
        );
        instance.onEnd = (_) => _endTextGesture();
      },
    );
  }

  Widget _buildDraggablePosterText({
    required _SelectedPlainTextTarget target,
    required Key boxKey,
    required Offset offset,
    required double scale,
    required double maxWidth,
    required double canvasWidth,
    required double canvasHeight,
    required Widget child,
  }) {
    final isSelected =
        !_isSaving && !_isSharing && _selectedTextTarget == target;
    final alignX = _textAlign == TextAlign.left
        ? Alignment.centerLeft
        : _textAlign == TextAlign.right
        ? Alignment.centerRight
        : Alignment.center;

    return Align(
      alignment: alignX,
      child: Transform.translate(
        offset: offset,
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.center,
          child: Listener(
            onPointerDown: (_) {
              if (_canvasPointerCount == 0 && _selectedTextTarget != target) {
                setState(() => _selectedTextTarget = target);
              }
            },
            child: RawGestureDetector(
              key: boxKey,
              behavior: HitTestBehavior.opaque,
              gestures: <Type, GestureRecognizerFactory>{
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                      TapGestureRecognizer.new,
                      (TapGestureRecognizer instance) {
                        instance.onTap = () {
                          setState(() => _selectedTextTarget = target);
                        };
                      },
                    ),
                ScaleGestureRecognizer: _scaleGestureFactory(
                  () => target,
                  canvasWidth,
                  canvasHeight,
                ),
              },
              child: Container(
                constraints: BoxConstraints(maxWidth: maxWidth),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10.0,
                  vertical: 6.0,
                ),
                decoration: isSelected
                    ? BoxDecoration(
                        color: const Color(0xFF6D28D9).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10.0),
                        border: Border.all(
                          color: const Color(0xFF6D28D9),
                          width: 1.6,
                        ),
                      )
                    : null,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    child,
                    if (isSelected)
                      Positioned(
                        top: -14.0,
                        right: -6.0,
                        child: Container(
                          key: ValueKey(
                            'plain_text_selected_badge_${target.name}',
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6.0,
                            vertical: 2.0,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF6D28D9),
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.open_with_rounded,
                                size: 10.0,
                                color: Colors.white,
                              ),
                              SizedBox(width: 3.0),
                              Text(
                                'Move',
                                style: TextStyle(
                                  fontSize: 9.0,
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
        ),
      ),
    );
  }

  Widget _buildStudioTopHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16.0, 14.0, 16.0, 10.0),
      child: Row(
        children: [
          if (Navigator.of(context).canPop()) ...[
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded, size: 20.0),
              tooltip: 'Back',
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xFFF8FAFC),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
            ),
            const SizedBox(width: 10.0),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.imageMode ? 'Image with Frame' : 'Text with Frame',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                    color: Color(0xFF0F172A),
                  ),
                ),
                Text(
                  widget.imageMode
                      ? 'Add your image with beautiful frame'
                      : 'Add your text with beautiful frame',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _isSharing ? null : _sharePoster,
            icon: const Icon(Icons.share_rounded, size: 19.0),
            tooltip: 'Share',
          ),
          const SizedBox(width: 4.0),
          ElevatedButton.icon(
            onPressed: _isSaving ? null : _downloadPoster,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF6D28D9),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 9,
              ),
            ),
            icon: _isSaving
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.download_rounded, size: 16),
            label: const Text(
              'Download',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }

  void _resetDesktopStudio() {
    setState(() {
      _headlineController.text = widget.initialHeadline;
      _bodyController.text = widget.initialBody;
      _backgroundImageBytes = null;
      _imageTransformController.value = Matrix4.identity();
      _headlineOffset = Offset.zero;
      _bodyOffset = Offset.zero;
      _headlineScale = 1.0;
      _bodyScale = 1.0;
      _selectedTextTarget = _SelectedPlainTextTarget.none;
      _selectedFrameId = 'none';
      _pageColor = const Color(0xFFFFFFFF);
      _textColor = const Color(0xFF0F172A);
      _fontSize = 22.0;
      _textAlign = TextAlign.center;
      _photoTransform = const PosterPhotoTransform();
      _photoTransformNotifier.value = _photoTransform;
    });
  }

  @override
  Widget build(BuildContext context) {
    final frames = PosterFrames.list;
    final isDesktop = isDesktopViewport(context);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: isDesktop
          ? null
          : AppBar(
              backgroundColor: Colors.white,
              elevation: 0.5,
              foregroundColor: const Color(0xFF0F172A),
              title: Text(
                widget.imageMode ? 'Image with Frame' : 'Text with Frame',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              actions: [
                IconButton(
                  onPressed: _isSharing ? null : _sharePoster,
                  icon: const Icon(Icons.share_rounded),
                  tooltip: 'Share',
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 10.0),
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : _downloadPoster,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF6D28D9),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    icon: _isSaving
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.download_rounded, size: 17),
                    label: const Text(
                      'Download',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
      body: Builder(
        builder: (context) {

          final canvasWidget = Listener(
            onPointerDown: (_) {
              _canvasPointerCount++;
              _canvasPointerCountNotifier.value = _canvasPointerCount;
            },
            onPointerUp: (_) {
              _canvasPointerCount = (_canvasPointerCount - 1).clamp(0, 10);
              _canvasPointerCountNotifier.value = _canvasPointerCount;
            },
            onPointerCancel: (_) {
              _canvasPointerCount = (_canvasPointerCount - 1).clamp(0, 10);
              _canvasPointerCountNotifier.value = _canvasPointerCount;
            },
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.maxWidth;
                const double aspectRatio = 6.0 / 8.0;
                final canvasHeight = size / aspectRatio;
                return Container(
                  decoration: BoxDecoration(
                    color: _pageColor,
                    borderRadius: BorderRadius.circular(16.0),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.10),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16.0),
                    child: RepaintBoundary(
                      key: _canvasKey,
                      child: Container(
                        width: size,
                        height: canvasHeight,
                        color: _pageColor,
                        child: RawGestureDetector(
                          behavior: HitTestBehavior.translucent,
                          gestures: <Type, GestureRecognizerFactory>{
                            TapGestureRecognizer:
                                GestureRecognizerFactoryWithHandlers<
                                  TapGestureRecognizer
                                >(TapGestureRecognizer.new, (
                                  TapGestureRecognizer instance,
                                ) {
                                  instance.onTap = () {
                                    if (_selectedTextTarget !=
                                        _SelectedPlainTextTarget.none) {
                                      setState(
                                        () => _selectedTextTarget =
                                            _SelectedPlainTextTarget.none,
                                      );
                                    }
                                  };
                                }),
                            if (_selectedTextTarget !=
                                _SelectedPlainTextTarget.none)
                              ScaleGestureRecognizer: _scaleGestureFactory(
                                () => _selectedTextTarget,
                                size,
                                canvasHeight,
                              ),
                          },
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              // 1. Zoomable & Pannable Background Image
                              if (_backgroundImageBytes != null)
                                IgnorePointer(
                                  ignoring:
                                      _selectedTextTarget !=
                                          _SelectedPlainTextTarget.none ||
                                      _adjustFramePhotoOnCanvas,
                                  child: InteractiveViewer(
                                    transformationController:
                                        _imageTransformController,
                                    minScale: 0.4,
                                    maxScale: 4.0,
                                    boundaryMargin: EdgeInsets.all(size * 2),
                                    panEnabled: true,
                                    scaleEnabled: true,
                                    child: Image.memory(
                                      _backgroundImageBytes!,
                                      fit: BoxFit.contain,
                                      gaplessPlayback: true,
                                      width: size,
                                      height: canvasHeight,
                                    ),
                                  ),
                                ),

                              // 2. Frame Overlay (interactive for user's photo unless personal frame, text, or BG pan takes priority)
                              Positioned.fill(
                                child: Builder(
                                  builder: (context) {
                                    final selectedDef = PosterFrames.findById(
                                      _selectedFrameId,
                                    );
                                    final isLockedPersonalFrame =
                                        _selectedFrameId != 'none' &&
                                        (selectedDef?.isPersonalFrame == true) &&
                                        (selectedDef?.regions == null ||
                                            selectedDef!.regions!.isEmpty);
                                    return IgnorePointer(
                                      ignoring:
                                          isLockedPersonalFrame ||
                                          _selectedTextTarget !=
                                              _SelectedPlainTextTarget.none ||
                                          (_backgroundImageBytes != null &&
                                              !_adjustFramePhotoOnCanvas),
                                      child: PosterFrameOverlay(
                                        key: ValueKey(
                                          'plain_overlay_$_selectedFrameId',
                                        ),
                                        frameId: _selectedFrameId,
                                        user: _currentUser,
                                        w: size,
                                        h: canvasHeight,
                                        photoTransform: isLockedPersonalFrame
                                            ? const PosterPhotoTransform()
                                            : _photoTransform,
                                        photoTransformListenable:
                                            isLockedPersonalFrame
                                            ? null
                                            : _photoTransformNotifier,
                                        onPhotoTransformChanged:
                                            isLockedPersonalFrame
                                            ? null
                                            : (t) =>
                                                  _photoTransformNotifier
                                                          .value =
                                                      t,
                                        onPhotoTransformEnd:
                                            isLockedPersonalFrame
                                            ? null
                                            : (t) {
                                                if (mounted) {
                                                  setState(
                                                    () => _photoTransform = t,
                                                  );
                                                }
                                              },
                                      ),
                                    );
                                  },
                                ),
                              ),

                              // 3. Empty Canvas Hint (when no text & no image yet)
                              if (_headlineController.text.trim().isEmpty &&
                                  _bodyController.text.trim().isEmpty &&
                                  _backgroundImageBytes == null)
                                IgnorePointer(
                                  child: Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      22.0,
                                      24.0,
                                      22.0,
                                      size * 0.22,
                                    ),
                                    child: Center(
                                      child: Text(
                                        widget.imageMode
                                            ? 'Tap "Choose Background Image" below'
                                            : 'Write your message below...',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 16.0,
                                          fontWeight: FontWeight.w600,
                                          color: _textColor.withValues(
                                            alpha: 0.35,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                              // 4. Tap-to-Select & Draggable Text Layers
                              if (_headlineController.text.trim().isNotEmpty ||
                                  _bodyController.text.trim().isNotEmpty)
                                Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    18.0,
                                    20.0,
                                    18.0,
                                    size * 0.22,
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (_headlineController.text
                                          .trim()
                                          .isNotEmpty)
                                        _buildDraggablePosterText(
                                          target:
                                              _SelectedPlainTextTarget.headline,
                                          boxKey: const ValueKey(
                                            'plain_text_box_headline',
                                          ),
                                          offset: _headlineOffset,
                                          scale: _headlineScale,
                                          maxWidth: size - 36.0,
                                          canvasWidth: size,
                                          canvasHeight: canvasHeight,
                                          child: Text(
                                            _headlineController.text.trim(),
                                            textAlign: _textAlign,
                                            style: TextStyle(
                                              fontSize: _fontSize,
                                              fontWeight: FontWeight.w900,
                                              color: _textColor,
                                              height: 1.25,
                                              shadows:
                                                  _backgroundImageBytes != null
                                                  ? [
                                                      Shadow(
                                                        color: Colors.black
                                                            .withValues(
                                                              alpha: 0.45,
                                                            ),
                                                        blurRadius: 6,
                                                      ),
                                                    ]
                                                  : null,
                                            ),
                                          ),
                                        ),
                                      if (_headlineController.text
                                              .trim()
                                              .isNotEmpty &&
                                          _bodyController.text
                                              .trim()
                                              .isNotEmpty)
                                        const SizedBox(height: 10.0),
                                      if (_bodyController.text
                                          .trim()
                                          .isNotEmpty)
                                        _buildDraggablePosterText(
                                          target: _SelectedPlainTextTarget.body,
                                          boxKey: const ValueKey(
                                            'plain_text_box_body',
                                          ),
                                          offset: _bodyOffset,
                                          scale: _bodyScale,
                                          maxWidth: size - 36.0,
                                          canvasWidth: size,
                                          canvasHeight: canvasHeight,
                                          child: Text(
                                            _bodyController.text.trim(),
                                            textAlign: _textAlign,
                                            style: TextStyle(
                                              fontSize: (_fontSize * 0.68)
                                                  .clamp(13.0, 22.0),
                                              fontWeight: FontWeight.w600,
                                              color: _textColor.withValues(
                                                alpha: 0.92,
                                              ),
                                              height: 1.4,
                                              shadows:
                                                  _backgroundImageBytes != null
                                                  ? [
                                                      Shadow(
                                                        color: Colors.black
                                                            .withValues(
                                                              alpha: 0.45,
                                                            ),
                                                        blurRadius: 6,
                                                      ),
                                                    ]
                                                  : null,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              const AppWatermarkOverlay(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          );

          final controlsWidgets = <Widget>[
            if (_selectedFrameId != 'none' &&
                (!(PosterFrames.findById(_selectedFrameId)?.isPersonalFrame ==
                        true) ||
                    (PosterFrames.findById(_selectedFrameId)
                            ?.regions
                            ?.isNotEmpty ==
                        true)))
              ValueListenableBuilder<PosterPhotoTransform>(
                valueListenable: _photoTransformNotifier,
                builder: (_, liveTransform, _) => PosterPhotoAdjustBar(
                  transform: liveTransform,
                  onChanged: (t) => _photoTransformNotifier.value = t,
                  onCommit: (t) {
                    _photoTransformNotifier.value = t;
                    setState(() => _photoTransform = t);
                  },
                  isCanvasDragEnabled: _backgroundImageBytes != null
                      ? _adjustFramePhotoOnCanvas
                      : null,
                  onToggleCanvasDrag: _backgroundImageBytes != null
                      ? () {
                          setState(() {
                            _adjustFramePhotoOnCanvas =
                                !_adjustFramePhotoOnCanvas;
                            if (_adjustFramePhotoOnCanvas) {
                              _selectedTextTarget =
                                  _SelectedPlainTextTarget.none;
                            }
                          });
                        }
                      : null,
                ),
              ),
            const SizedBox(height: 4.0),

            if (widget.imageMode || _backgroundImageBytes != null) ...[
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _pickBackgroundImage,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12.0),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12.0),
                        ),
                      ),
                      icon: const Icon(Icons.add_photo_alternate_rounded),
                      label: Text(
                        _backgroundImageBytes == null
                            ? 'Choose Background Image'
                            : 'Change Image',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ),
                  if (_backgroundImageBytes != null) ...[
                    const SizedBox(width: 8.0),
                    OutlinedButton.icon(
                      onPressed: () {
                        setState(() {
                          _imageTransformController.value = Matrix4.identity();
                        });
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF2563EB),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12.0,
                          vertical: 12.0,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12.0),
                        ),
                      ),
                      icon: const Icon(Icons.zoom_out_map_rounded, size: 18),
                      label: const Text('Reset'),
                    ),
                  ],
                ],
              ),
              if (_backgroundImageBytes != null)
                const Padding(
                  padding: EdgeInsets.only(top: 6.0),
                  child: Text(
                    'Pinch to zoom in/out and drag image to adjust.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              const SizedBox(height: 12.0),
            ],

            // 2. Write Anything Inputs
            Container(
              padding: const EdgeInsets.all(14.0),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14.0),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Write Anything (Tap text to move & pinch to zoom)',
                          style: TextStyle(
                            fontSize: 13.0,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ),
                      if (_headlineOffset != Offset.zero ||
                          _bodyOffset != Offset.zero ||
                          _headlineScale != 1.0 ||
                          _bodyScale != 1.0)
                        TextButton(
                          key: const ValueKey('plain_center_text_btn'),
                          onPressed: () {
                            setState(() {
                              _headlineOffset = Offset.zero;
                              _bodyOffset = Offset.zero;
                              _headlineScale = 1.0;
                              _bodyScale = 1.0;
                            });
                          },
                          child: const Text(
                            'Reset Text',
                            style: TextStyle(
                              fontSize: 12.0,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10.0),
                  TextField(
                    controller: _headlineController,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Title / Headline',
                      hintText: 'e.g. સુપ્રભાત / અગત્યની સૂચના',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10.0),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10.0),
                  TextField(
                    controller: _bodyController,
                    maxLines: 3,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Message / Details',
                      hintText: 'Write your message here...',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10.0),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10.0),
                  Row(
                    children: [
                      const Text(
                        'Text Size',
                        style: TextStyle(
                          fontSize: 12.0,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569),
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          value: _fontSize,
                          min: 14.0,
                          max: 34.0,
                          activeColor: const Color(0xFF6D28D9),
                          onChanged: (v) => setState(() => _fontSize = v),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        icon: Icon(
                          Icons.format_align_left_rounded,
                          size: 20,
                          color: _textAlign == TextAlign.left
                              ? const Color(0xFF6D28D9)
                              : const Color(0xFF94A3B8),
                        ),
                        onPressed: () =>
                            setState(() => _textAlign = TextAlign.left),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        icon: Icon(
                          Icons.format_align_center_rounded,
                          size: 20,
                          color: _textAlign == TextAlign.center
                              ? const Color(0xFF6D28D9)
                              : const Color(0xFF94A3B8),
                        ),
                        onPressed: () =>
                            setState(() => _textAlign = TextAlign.center),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        icon: Icon(
                          Icons.format_align_right_rounded,
                          size: 20,
                          color: _textAlign == TextAlign.right
                              ? const Color(0xFF6D28D9)
                              : const Color(0xFF94A3B8),
                        ),
                        onPressed: () =>
                            setState(() => _textAlign = TextAlign.right),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12.0),

            // 3. Page Background Color Picker
            Container(
              padding: const EdgeInsets.all(14.0),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14.0),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Page Color',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 10.0),
                  SizedBox(
                    height: 38.0,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _pageColors.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8.0),
                      itemBuilder: (context, index) {
                        final color = _pageColors[index];
                        final selected = _pageColor == color;
                        final isDarkBg = color.computeLuminance() < 0.35;
                        return GestureDetector(
                          onTap: () {
                            setState(() {
                              _pageColor = color;
                              _textColor = isDarkBg
                                  ? Colors.white
                                  : const Color(0xFF0F172A);
                            });
                          },
                          child: Container(
                            width: 36.0,
                            height: 36.0,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected
                                    ? const Color(0xFF6D28D9)
                                    : const Color(0xFFCBD5E1),
                                width: selected ? 3.0 : 1.2,
                              ),
                            ),
                            child: selected
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 18.0,
                                    color: isDarkBg
                                        ? Colors.white
                                        : const Color(0xFF6D28D9),
                                  )
                                : null,
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12.0),
                  const Text(
                    'Text Color',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 8.0),
                  SizedBox(
                    height: 32.0,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _textColors.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8.0),
                      itemBuilder: (context, index) {
                        final color = _textColors[index];
                        final selected = _textColor == color;
                        return GestureDetector(
                          onTap: () => setState(() => _textColor = color),
                          child: Container(
                            width: 30.0,
                            height: 30.0,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected
                                    ? const Color(0xFF6D28D9)
                                    : const Color(0xFFCBD5E1),
                                width: selected ? 2.5 : 1.0,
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
            const SizedBox(height: 12.0),

            // 4. Frame & Photo Selector
            Container(
              padding: const EdgeInsets.all(14.0),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14.0),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Select Frame',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8.0),
                  if (isDesktop)
                    Wrap(
                      spacing: 8.0,
                      runSpacing: 8.0,
                      children: frames.map((frame) {
                        final selected = _selectedFrameId == frame.id;
                        return MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _selectedFrameId = frame.id;
                              _adjustFramePhotoOnCanvas = false;
                              _photoTransform = const PosterPhotoTransform();
                              _photoTransformNotifier.value = _photoTransform;
                            }),
                            child: Container(
                              width: 82.0,
                              height: 112.0,
                              padding: const EdgeInsets.all(5.0),
                              decoration: BoxDecoration(
                                color: selected
                                    ? const Color(0xFFF3E8FF)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(12.0),
                                border: Border.all(
                                  color: selected
                                      ? const Color(0xFF6D28D9)
                                      : const Color(0xFFE2E8F0),
                                  width: selected ? 2.0 : 1.0,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Container(
                                        width: 46.0,
                                        height: 60.0,
                                        decoration: BoxDecoration(
                                          color: frame.previewColor.withValues(
                                            alpha: 0.14,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            8.0,
                                          ),
                                          border: Border.all(
                                            color: frame.previewColor
                                                .withValues(alpha: 0.6),
                                            width: 1.2,
                                          ),
                                        ),
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            7.0,
                                          ),
                                          child: FrameThumbnailPreview(
                                            frame: frame,
                                            user: _currentUser,
                                          ),
                                        ),
                                      ),
                                      if (frame.isPersonalFrame)
                                        Positioned(
                                          top: -4.0,
                                          left: -4.0,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4.0,
                                              vertical: 1.0,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF2563EB),
                                              borderRadius:
                                                  BorderRadius.circular(6.0),
                                            ),
                                            child: const Text(
                                              'Personal',
                                              style: TextStyle(
                                                fontSize: 7.5,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 4.0),
                                  Flexible(
                                    child: Text(
                                      frame.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 10.0,
                                        height: 1.15,
                                        fontWeight: FontWeight.w700,
                                        color: selected
                                            ? const Color(0xFF6D28D9)
                                            : const Color(0xFF334155),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    )
                  else
                    SizedBox(
                      height: 124.0,
                      child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: frames.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8.0),
                      itemBuilder: (context, index) {
                        final frame = frames[index];
                        final selected = _selectedFrameId == frame.id;
                        return GestureDetector(
                          onTap: () => setState(() {
                            _selectedFrameId = frame.id;
                            _adjustFramePhotoOnCanvas = false;
                            _photoTransform = const PosterPhotoTransform();
                            _photoTransformNotifier.value = _photoTransform;
                          }),
                          child: Container(
                            width: 86.0,
                            padding: const EdgeInsets.all(5.0),
                            decoration: BoxDecoration(
                              color: selected
                                  ? const Color(0xFFF3E8FF)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(12.0),
                              border: Border.all(
                                color: selected
                                    ? const Color(0xFF6D28D9)
                                    : const Color(0xFFE2E8F0),
                                width: selected ? 2.0 : 1.0,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Container(
                                      width: 48.0,
                                      height: 64.0,
                                      decoration: BoxDecoration(
                                        color: frame.previewColor.withValues(
                                          alpha: 0.14,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          8.0,
                                        ),
                                        border: Border.all(
                                          color: frame.previewColor.withValues(
                                            alpha: 0.6,
                                          ),
                                          width: 1.2,
                                        ),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(
                                          7.0,
                                        ),
                                        child: FrameThumbnailPreview(
                                          frame: frame,
                                          user: _currentUser,
                                        ),
                                      ),
                                    ),
                                    if (frame.isPersonalFrame)
                                      Positioned(
                                        top: -4.0,
                                        left: -4.0,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4.0,
                                            vertical: 1.0,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF2563EB),
                                            borderRadius: BorderRadius.circular(
                                              6.0,
                                            ),
                                          ),
                                          child: const Text(
                                            'Personal',
                                            style: TextStyle(
                                              fontSize: 7.5,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 4.0),
                                Flexible(
                                  child: Text(
                                    frame.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 10.0,
                                      height: 1.15,
                                      fontWeight: FontWeight.w700,
                                      color: selected
                                          ? const Color(0xFF6D28D9)
                                          : const Color(0xFF334155),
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
                ],
              ),
            ),
            const SizedBox(height: 20.0),
          ];

          if (isDesktop) {
            final pageTitle =
                widget.imageMode ? 'Image with Frame' : 'Text with Frame';
            final pageSubtitle = widget.imageMode
                ? 'Add your image with beautiful frame'
                : 'Add your text with beautiful frame';

            return DesktopNavigationShell(
              selectedIndex: -1,
              activeRouteName: AppRoutes.plainPoster,
              uniqueId: _currentUser?.uniqueId,
              topBar: DesktopTopHeaderBar(
                title: pageTitle,
                subtitle: pageSubtitle,
                uniqueId: _currentUser?.uniqueId,
              ),
              body: DesktopStudioWorkspace(
                controlsFirst: true,
                useFloatingCards: true,
                sidebarWidth: 460.0,
                controlsPane: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildStudioTopHeader(context),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16.0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: AccountPlanChip(),
                      ),
                    ),
                    const SizedBox(height: 6.0),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(
                          16.0,
                          8.0,
                          16.0,
                          16.0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: controlsWidgets,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 14.0),
                      child: SizedBox(
                        height: 46.0,
                        child: FilledButton.icon(
                          onPressed: _isSaving ? null : _downloadPoster,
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
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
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
                          onPressed: _resetDesktopStudio,
                          icon: const Icon(Icons.refresh_rounded, size: 16.0),
                          label: const Text(
                            'Reset',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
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
                      ],
                    ),
                    const SizedBox(height: 12.0),
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420.0),
                            child: canvasWidget,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          return ValueListenableBuilder<int>(
            valueListenable: _canvasPointerCountNotifier,
            builder: (context, pointerCount, scrollChild) =>
                SingleChildScrollView(
                  physics: pointerCount > 0
                      ? const NeverScrollableScrollPhysics()
                      : const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16.0),
                  child: scrollChild,
                ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 10.0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: AccountPlanChip(),
                  ),
                ),
                canvasWidget,
                const SizedBox(height: 12.0),
                ...controlsWidgets,
              ],
            ),
          );
        },
      ),
    );
  }
}
