import 'package:flutter/widgets.dart';

bool localFileExists(String path) => false;

void deleteLocalFileIfExists(String path) {}

Widget buildLocalFileImage(
  String path, {
  BoxFit fit = BoxFit.cover,
  Widget Function()? fallbackBuilder,
}) {
  return fallbackBuilder?.call() ?? const SizedBox.shrink();
}

String extractFilenameFromPath(String path) {
  final parts = path.split(RegExp(r'[/\\]'));
  return parts.isEmpty ? path : parts.last;
}
