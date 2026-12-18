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
  return const SizedBox.shrink();
}
