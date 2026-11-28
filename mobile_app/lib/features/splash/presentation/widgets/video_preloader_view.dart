import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'video_preloader_stub.dart'
    if (dart.library.html) 'video_preloader_web.dart' as impl;

class VideoPreloaderView extends StatefulWidget {
  const VideoPreloaderView({
    super.key,
    required this.videoUrl,
    this.muted = true,
    this.loop = false,
    this.fit = 'cover',
    this.onStarted,
    this.onEnded,
    this.onError,
  });

  final String videoUrl;
  final bool muted;
  final bool loop;
  final String fit;
  final void Function(Duration? videoDuration)? onStarted;
  final VoidCallback? onEnded;
  final VoidCallback? onError;

  @override
  State<VideoPreloaderView> createState() => _VideoPreloaderViewState();
}

class _VideoPreloaderViewState extends State<VideoPreloaderView> {
  VideoPlayerController? _controller;
  bool _hasEndedCalled = false;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      _initMobileVideo();
    }
  }

  Future<void> _initMobileVideo() async {
    try {
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(widget.videoUrl),
      );
      _controller = controller;
      await controller.initialize();
      await controller.setVolume(widget.muted ? 0.0 : 1.0);
      await controller.setLooping(widget.loop);
      controller.addListener(_onVideoTick);
      await controller.play();
      widget.onStarted?.call(controller.value.duration);
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('[VideoPreloaderView] Mobile video init failed: $e');
      widget.onError?.call();
    }
  }

  void _onVideoTick() {
    final c = _controller;
    if (c == null || !c.value.isInitialized || widget.loop || _hasEndedCalled) {
      return;
    }
    if (c.value.duration > Duration.zero &&
        (c.value.isCompleted ||
            c.value.position >=
                c.value.duration - const Duration(milliseconds: 50))) {
      _hasEndedCalled = true;
      widget.onEnded?.call();
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return impl.createWebVideoPreloader(
        videoUrl: widget.videoUrl,
        muted: widget.muted,
        loop: widget.loop,
        fit: widget.fit,
        onEnded: widget.onEnded,
      );
    }

    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      return const SizedBox.shrink();
    }

    final boxFit = widget.fit == 'contain' ? BoxFit.contain : BoxFit.cover;
    return FittedBox(
      fit: boxFit,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: c.value.size.width,
        height: c.value.size.height,
        child: VideoPlayer(c),
      ),
    );
  }
}
