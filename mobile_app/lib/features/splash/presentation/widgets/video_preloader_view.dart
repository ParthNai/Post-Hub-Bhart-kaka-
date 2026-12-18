import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'video_preloader_stub.dart'
    if (dart.library.html) 'video_preloader_web.dart' as impl;

typedef VideoPreloaderControllerFactory =
    VideoPlayerController Function(Uri uri, VideoPlayerOptions options);

class VideoPreloaderView extends StatefulWidget {
  const VideoPreloaderView({
    super.key,
    required this.videoUrl,
    this.muted = true,
    this.loop = false,
    this.fit = 'cover',
    this.onStarted,
    this.onFirstPassCompleted,
    this.onEnded,
    this.onError,
    this.controllerFactory,
  });

  final String videoUrl;
  final bool muted;
  final bool loop;
  final String fit;
  final void Function(Duration? videoDuration)? onStarted;
  final VoidCallback? onFirstPassCompleted;
  final VoidCallback? onEnded;
  final VoidCallback? onError;
  final VideoPreloaderControllerFactory? controllerFactory;

  @override
  State<VideoPreloaderView> createState() => _VideoPreloaderViewState();
}

class _VideoPreloaderViewState extends State<VideoPreloaderView>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  Timer? _stallWatchdog;
  bool _hasEndedCalled = false;
  bool _hasFirstPassReported = false;
  bool _isDisposed = false;
  Duration _lastPosition = Duration.zero;
  Duration _maxObservedPosition = Duration.zero;
  DateTime _lastProgressAt = DateTime.now();
  int _initGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!kIsWeb) {
      _initMobileVideo();
    }
  }

  @override
  void didUpdateWidget(covariant VideoPreloaderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!kIsWeb && oldWidget.videoUrl != widget.videoUrl) {
      _disposeController();
      _hasEndedCalled = false;
      _hasFirstPassReported = false;
      _lastPosition = Duration.zero;
      _maxObservedPosition = Duration.zero;
      _initMobileVideo();
    } else if (!kIsWeb && _controller != null && _controller!.value.isInitialized) {
      if (oldWidget.muted != widget.muted) {
        _controller!.setVolume(widget.muted ? 0.0 : 1.0);
      }
      if (oldWidget.loop != widget.loop) {
        _controller!.setLooping(widget.loop);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (state == AppLifecycleState.resumed &&
        c != null &&
        c.value.isInitialized &&
        !c.value.isPlaying &&
        !_hasEndedCalled) {
      c.play();
    }
  }

  Future<File?> _getCachedVideoFile(String encodedUrl) async {
    try {
      final tempDir = await getTemporaryDirectory();
      return File(
        '${tempDir.path}/preloader_vid_${encodedUrl.hashCode.abs()}.mp4',
      );
    } catch (_) {
      return null;
    }
  }

  Future<File> _downloadVideoToFile(Uri uri, File targetFile) async {
    final resp = await http.get(uri).timeout(const Duration(seconds: 25));
    final contentType = (resp.headers['content-type'] ?? '').toLowerCase();
    if (resp.statusCode != 200 ||
        resp.bodyBytes.isEmpty ||
        contentType.contains('text/html')) {
      throw StateError(
        'HTTP ${resp.statusCode} (${contentType.isEmpty ? 'unknown' : contentType})',
      );
    }
    final tmpFile = File('${targetFile.path}.tmp');
    await tmpFile.writeAsBytes(resp.bodyBytes, flush: true);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    return tmpFile.rename(targetFile.path);
  }

  Future<void> _initMobileVideo() async {
    final generation = ++_initGeneration;
    try {
      final rawUrl = widget.videoUrl.trim();
      final encodedUrl = Uri.encodeFull(rawUrl);
      final uri = Uri.tryParse(encodedUrl);
      if (uri == null || rawUrl.isEmpty) {
        throw StateError('Invalid preloader video URL');
      }

      // mixWithOthers: true prevents the preloader from stealing Android/iOS
      // AudioFocus (so background music keeps working and other device sounds
      // do not pause or stop the preloader video).
      final options = VideoPlayerOptions(mixWithOthers: true);
      VideoPlayerController controller;

      if (widget.controllerFactory != null) {
        controller = widget.controllerFactory!(uri, options);
        await controller.initialize();
      } else {
        final cachedFile = await _getCachedVideoFile(encodedUrl);
        if (cachedFile != null &&
            await cachedFile.exists() &&
            await cachedFile.length() > 0) {
          controller = VideoPlayerController.file(
            cachedFile,
            videoPlayerOptions: options,
          );
          try {
            await controller.initialize().timeout(const Duration(seconds: 5));
          } catch (_) {
            await controller.dispose();
            try {
              await cachedFile.delete();
            } catch (_) {}
            controller = VideoPlayerController.networkUrl(
              uri,
              videoPlayerOptions: options,
            );
            await controller.initialize().timeout(const Duration(seconds: 7));
          }
        } else {
          controller = VideoPlayerController.networkUrl(
            uri,
            videoPlayerOptions: options,
          );
          try {
            await controller.initialize().timeout(const Duration(seconds: 7));
            if (cachedFile != null) {
              unawaited(
                _downloadVideoToFile(uri, cachedFile).catchError((_) => cachedFile),
              );
            }
          } catch (networkErr) {
            await controller.dispose();
            if (cachedFile == null) rethrow;
            debugPrint(
              '[VideoPreloaderView] Streaming init failed ($networkErr), downloading local fallback...',
            );
            final downloaded = await _downloadVideoToFile(uri, cachedFile);
            controller = VideoPlayerController.file(
              downloaded,
              videoPlayerOptions: options,
            );
            await controller.initialize().timeout(const Duration(seconds: 6));
          }
        }
      }

      if (_isDisposed || !mounted || generation != _initGeneration) {
        await controller.dispose();
        return;
      }

      _controller = controller;
      await controller.setVolume(widget.muted ? 0.0 : 1.0);
      await controller.setLooping(widget.loop);
      _lastProgressAt = DateTime.now();
      controller.addListener(_onVideoTick);
      await controller.play();
      _startStallWatchdog();
      widget.onStarted?.call(controller.value.duration);
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('[VideoPreloaderView] Mobile video init failed: $e');
      if (!_isDisposed && mounted && generation == _initGeneration) {
        widget.onError?.call();
      }
    }
  }

  void _startStallWatchdog() {
    _stallWatchdog?.cancel();
    _stallWatchdog = Timer.periodic(const Duration(seconds: 1), (_) {
      final c = _controller;
      if (_isDisposed || !mounted || c == null || _hasEndedCalled) {
        _stallWatchdog?.cancel();
        return;
      }
      if (c.value.hasError) {
        _hasEndedCalled = true;
        _stallWatchdog?.cancel();
        widget.onError?.call();
        return;
      }
      final dur = c.value.duration;
      final pos = c.value.position;
      // If playback stalled near the end without firing isCompleted, treat as ended.
      if (!widget.loop &&
          dur > Duration.zero &&
          _maxObservedPosition > Duration.zero &&
          pos >= dur - const Duration(milliseconds: 500) &&
          !c.value.isPlaying &&
          !c.value.isBuffering) {
        _hasEndedCalled = true;
        _stallWatchdog?.cancel();
        widget.onEnded?.call();
        return;
      }
      // If playback made zero progress for over 6 seconds, abort cleanly rather than hanging.
      if (DateTime.now().difference(_lastProgressAt) >
              const Duration(seconds: 6) &&
          !c.value.isCompleted) {
        _hasEndedCalled = true;
        _stallWatchdog?.cancel();
        widget.onError?.call();
      }
    });
  }

  void _onVideoTick() {
    final c = _controller;
    if (c == null || !c.value.isInitialized || _hasEndedCalled) {
      return;
    }
    if (c.value.hasError) {
      _hasEndedCalled = true;
      _stallWatchdog?.cancel();
      widget.onError?.call();
      return;
    }

    final dur = c.value.duration;
    final pos = c.value.position;

    if (pos != _lastPosition) {
      // Detect loop wrap-around when looping is enabled
      if (widget.loop &&
          !_hasFirstPassReported &&
          dur > Duration.zero &&
          _maxObservedPosition > dur * 0.7 &&
          pos < dur * 0.25) {
        _hasFirstPassReported = true;
        widget.onFirstPassCompleted?.call();
      }
      _lastPosition = pos;
      _lastProgressAt = DateTime.now();
      if (pos > _maxObservedPosition) {
        _maxObservedPosition = pos;
      }
    }

    if (dur <= Duration.zero) return;

    if (widget.loop) {
      if (!_hasFirstPassReported &&
          (c.value.isCompleted ||
              pos >= dur - const Duration(milliseconds: 150))) {
        _hasFirstPassReported = true;
        widget.onFirstPassCompleted?.call();
      }
      return;
    }

    final reachedEnd =
        c.value.isCompleted ||
        pos >= dur - const Duration(milliseconds: 150) ||
        (_maxObservedPosition > Duration.zero &&
            pos >= dur - const Duration(milliseconds: 450) &&
            !c.value.isPlaying &&
            !c.value.isBuffering);
    if (reachedEnd) {
      _hasEndedCalled = true;
      _stallWatchdog?.cancel();
      widget.onEnded?.call();
    }
  }

  void _disposeController() {
    _stallWatchdog?.cancel();
    _stallWatchdog = null;
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    _controller = null;
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _disposeController();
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
        onStarted: widget.onStarted,
        onEnded: widget.onEnded,
        onError: widget.onError,
      );
    }

    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      return const SizedBox.shrink();
    }

    final rawW = c.value.size.width;
    final rawH = c.value.size.height;
    final w = rawW > 0
        ? rawW
        : (c.value.aspectRatio > 0 ? c.value.aspectRatio * 1000 : 1080.0);
    final h = rawH > 0 ? rawH : 1000.0;
    final boxFit = widget.fit == 'contain' ? BoxFit.contain : BoxFit.cover;
    return ColoredBox(
      color: Colors.black,
      child: SizedBox.expand(
        child: FittedBox(
          fit: boxFit,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: w,
            height: h,
            child: VideoPlayer(c),
          ),
        ),
      ),
    );
  }
}
