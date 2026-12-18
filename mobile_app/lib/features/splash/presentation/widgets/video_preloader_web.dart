// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';

Widget createWebVideoPreloader({
  required String videoUrl,
  required bool muted,
  required bool loop,
  required String fit,
  void Function(Duration? videoDuration)? onStarted,
  VoidCallback? onEnded,
  VoidCallback? onError,
}) {
  final cleanFit = (fit == 'contain' || fit == 'fill') ? fit : 'cover';
  final viewId =
      'preloader-video-${videoUrl.hashCode.abs()}-${muted ? 1 : 0}-${loop ? 1 : 0}-$cleanFit';

  // ignore: undefined_prefixed_name
  ui_web.platformViewRegistry.registerViewFactory(viewId, (int id) {
    var startedSent = false;
    var endedSent = false;

    final video = html.VideoElement()
      ..src = videoUrl
      ..autoplay = true
      ..muted = muted
      ..loop = loop
      ..preload = 'auto'
      ..setAttribute('playsinline', 'true')
      ..setAttribute('webkit-playsinline', 'true')
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.objectFit = cleanFit
      ..style.border = 'none'
      ..style.display = 'block';

    void notifyStarted() {
      if (startedSent) return;
      startedSent = true;
      final rawDur = video.duration;
      final duration = (rawDur.isFinite && rawDur > 0)
          ? Duration(milliseconds: (rawDur * 1000).round())
          : null;
      onStarted?.call(duration);
    }

    video.onLoadedMetadata.listen((_) => notifyStarted());
    video.onPlaying.listen((_) => notifyStarted());

    video.onEnded.listen((_) {
      if (endedSent) return;
      endedSent = true;
      onEnded?.call();
    });

    video.onError.listen((_) {
      if (endedSent) return;
      endedSent = true;
      onError?.call();
    });

    // Attempt autoplay immediately; if unmuted autoplay is blocked by browser, retry muted
    video.play().catchError((_) {
      video.muted = true;
      video.play().catchError((_) {
        if (!endedSent) {
          endedSent = true;
          onError?.call();
        }
      });
    });

    return video;
  });

  return HtmlElementView(viewType: viewId);
}
