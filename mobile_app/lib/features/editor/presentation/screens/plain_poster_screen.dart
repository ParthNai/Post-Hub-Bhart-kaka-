import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/data/services/poster_export_service.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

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

class _PlainPosterScreenState extends State<PlainPosterScreen> {
  final GlobalKey _canvasKey = GlobalKey();
  final AuthService _authService = AuthService();
  final PosterExportService _exportService = PosterExportService();

  late final TextEditingController _headlineController;
  late final TextEditingController _bodyController;

  UserProfile? _currentUser;
  String? _customPhotoUrl;
  Uint8List? _backgroundImageBytes;
  final TransformationController _imageTransformController =
      TransformationController();
  double _textOffsetX = 0.0;
  double _textOffsetY = 0.0;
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
    ]);
    final user = results[0] as UserProfile?;
    if (mounted) {
      setState(() {
        _currentUser = user;
        final currentSelected = PosterFrames.list.firstWhere(
          (f) => f.id == _selectedFrameId,
          orElse: () => PosterFrames.list.first,
        );
        if (_selectedFrameId != 'none' &&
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not pick image: $e')),
      );
    }
  }

  Future<void> _pickPhoto() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final ext = picked.name.toLowerCase();
      final mime = ext.endsWith('.png') ? 'image/png' : 'image/jpeg';
      final dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';
      if (mounted) {
        setState(() => _customPhotoUrl = dataUrl);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not pick photo: $e')),
      );
    }
  }

  Future<Uint8List?> _capturePoster() async {
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await WidgetsBinding.instance.endOfFrame;
    return _exportService.captureBoundaryToBytes(_canvasKey, pixelRatio: 3.0);
  }

  Future<void> _downloadPoster() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final bytes = await _capturePoster();
      if (bytes == null || bytes.isEmpty) {
        throw StateError('Failed to render poster');
      }
      final filename = 'plain_poster_${DateTime.now().microsecondsSinceEpoch}';
      await _exportService.savePosterToGallery(bytes: bytes, filename: filename);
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
    setState(() => _isSharing = true);
    try {
      final bytes = await _capturePoster();
      if (bytes == null || bytes.isEmpty) {
        throw StateError('Failed to render poster');
      }
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/poster_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(bytes);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)]),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share poster: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final frames = PosterFrames.list;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        foregroundColor: const Color(0xFF0F172A),
        title: Text(
          widget.imageMode ? 'Image with Frame' : 'Text with Frame',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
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
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Live Square Poster Canvas with Page Color + Text + Frame
            LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.maxWidth;
                return RepaintBoundary(
                  key: _canvasKey,
                  child: Container(
                    width: size,
                    height: size,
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
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // 1. Zoomable & Pannable Background Image
                        if (_backgroundImageBytes != null)
                          InteractiveViewer(
                            transformationController: _imageTransformController,
                            minScale: 0.5,
                            maxScale: 4.0,
                            boundaryMargin: EdgeInsets.all(size),
                            panEnabled: true,
                            scaleEnabled: true,
                            child: Image.memory(
                              _backgroundImageBytes!,
                              fit: BoxFit.contain,
                              width: size,
                              height: size,
                            ),
                          ),

                        // 2. Frame Overlay (IgnorePointer so image zoom/pan & text drag work anywhere)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: PosterFrameOverlay(
                              frameId: _selectedFrameId,
                              user: _currentUser,
                              w: size,
                              h: size,
                              customPhotoUrl: (_customPhotoUrl != null &&
                                      _customPhotoUrl!.isNotEmpty)
                                  ? _customPhotoUrl
                                  : null,
                            ),
                          ),
                        ),

                        // 3. Draggable Text Layer (drag anywhere to position)
                        if (!widget.imageMode ||
                            _headlineController.text.trim().isNotEmpty ||
                            _bodyController.text.trim().isNotEmpty)
                          Positioned.fill(
                            child: Transform.translate(
                              offset: Offset(_textOffsetX, _textOffsetY),
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onPanUpdate: (details) {
                                  setState(() {
                                    _textOffsetX = (_textOffsetX + details.delta.dx)
                                        .clamp(-size * 0.45, size * 0.45);
                                    _textOffsetY = (_textOffsetY + details.delta.dy)
                                        .clamp(-size * 0.45, size * 0.45);
                                  });
                                },
                                child: Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    22.0,
                                    24.0,
                                    22.0,
                                    size * 0.22,
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        _textAlign == TextAlign.left
                                            ? CrossAxisAlignment.start
                                            : _textAlign == TextAlign.right
                                                ? CrossAxisAlignment.end
                                                : CrossAxisAlignment.center,
                                    children: [
                                      if (_headlineController.text
                                          .trim()
                                          .isNotEmpty)
                                        Text(
                                          _headlineController.text.trim(),
                                          textAlign: _textAlign,
                                          style: TextStyle(
                                            fontSize: _fontSize,
                                            fontWeight: FontWeight.w900,
                                            color: _textColor,
                                            height: 1.25,
                                            shadows: _backgroundImageBytes != null
                                                ? [
                                                    Shadow(
                                                      color: Colors.black
                                                          .withValues(alpha: 0.45),
                                                      blurRadius: 6,
                                                    ),
                                                  ]
                                                : null,
                                          ),
                                        ),
                                      if (_headlineController.text
                                              .trim()
                                              .isNotEmpty &&
                                          _bodyController.text.trim().isNotEmpty)
                                        const SizedBox(height: 10.0),
                                      if (_bodyController.text.trim().isNotEmpty)
                                        Text(
                                          _bodyController.text.trim(),
                                          textAlign: _textAlign,
                                          style: TextStyle(
                                            fontSize: (_fontSize * 0.68)
                                                .clamp(13.0, 22.0),
                                            fontWeight: FontWeight.w600,
                                            color: _textColor.withValues(alpha: 0.92),
                                            height: 1.4,
                                            shadows: _backgroundImageBytes != null
                                                ? [
                                                    Shadow(
                                                      color: Colors.black
                                                          .withValues(alpha: 0.45),
                                                      blurRadius: 6,
                                                    ),
                                                  ]
                                                : null,
                                          ),
                                        ),
                                      if (_headlineController.text
                                              .trim()
                                              .isEmpty &&
                                          _bodyController.text.trim().isEmpty &&
                                          _backgroundImageBytes == null)
                                        Text(
                                          widget.imageMode
                                              ? 'Tap "Choose Background Image" below'
                                              : 'Write your message below...',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 16.0,
                                            fontWeight: FontWeight.w600,
                                            color: _textColor.withValues(alpha: 0.35),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 16.0),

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
                      const Text(
                        'Write Anything (Drag text on poster)',
                        style: TextStyle(
                          fontSize: 13.0,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      if (_textOffsetX != 0.0 || _textOffsetY != 0.0)
                        TextButton(
                          onPressed: () {
                            setState(() {
                              _textOffsetX = 0.0;
                              _textOffsetY = 0.0;
                            });
                          },
                          child: const Text(
                            'Center Text',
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
                        icon: Icon(
                          Icons.format_align_left_rounded,
                          size: 20,
                          color: _textAlign == TextAlign.left
                              ? const Color(0xFF6D28D9)
                              : const Color(0xFF94A3B8),
                        ),
                        onPressed: () => setState(() => _textAlign = TextAlign.left),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.format_align_center_rounded,
                          size: 20,
                          color: _textAlign == TextAlign.center
                              ? const Color(0xFF6D28D9)
                              : const Color(0xFF94A3B8),
                        ),
                        onPressed: () => setState(() => _textAlign = TextAlign.center),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.format_align_right_rounded,
                          size: 20,
                          color: _textAlign == TextAlign.right
                              ? const Color(0xFF6D28D9)
                              : const Color(0xFF94A3B8),
                        ),
                        onPressed: () => setState(() => _textAlign = TextAlign.right),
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
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Select Frame & Photo',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _pickPhoto,
                        icon: const Icon(Icons.add_a_photo_rounded, size: 16),
                        label: const Text(
                          'Add Photo',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8.0),
                  SizedBox(
                    height: 40.0,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: frames.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8.0),
                      itemBuilder: (context, index) {
                        final frame = frames[index];
                        final selected = _selectedFrameId == frame.id;
                        return GestureDetector(
                          onTap: () => setState(() => _selectedFrameId = frame.id),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12.0,
                              vertical: 8.0,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? const Color(0xFF6D28D9)
                                  : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(10.0),
                            ),
                            child: Text(
                              frame.name,
                              style: TextStyle(
                                fontSize: 12.0,
                                fontWeight: FontWeight.w700,
                                color: selected
                                    ? Colors.white
                                    : const Color(0xFF334155),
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
            const SizedBox(height: 20.0),
          ],
        ),
      ),
    );
  }
}
