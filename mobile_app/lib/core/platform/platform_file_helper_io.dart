import 'dart:io';

import 'package:flutter/widgets.dart';

bool localFileExists(String path) {
  if (path.isEmpty) return false;
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}

void deleteLocalFileIfExists(String path) {
  if (path.isEmpty) return;
  try {
    final file = File(path);
    if (file.existsSync()) {
      file.deleteSync();
    }
  } catch (_) {}
}

Widget buildLocalFileImage(
  String path, {
  BoxFit fit = BoxFit.cover,
  Widget Function()? fallbackBuilder,
}) {
  return Image.file(
    File(path),
    fit: fit,
    errorBuilder: (_, _, _) =>
        fallbackBuilder?.call() ?? const SizedBox.shrink(),
  );
}

String extractFilenameFromPath(String path) {
  final parts = path.split(RegExp(r'[/\\]'));
  return parts.isEmpty ? path : parts.last;
}
