import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'background_remover_stub.dart'
    if (dart.library.io) 'background_remover_mobile.dart'
    as implementation;

class BackgroundRemoverService {
  BackgroundRemoverService._();

  static final BackgroundRemoverService instance = BackgroundRemoverService._();

  bool get isSupported => implementation.isSupported;

  Future<Uint8List> removeBackground(String filePath) =>
      implementation.removeBackground(filePath);

  Future<Uint8List> removeBackgroundFromBytes(Uint8List bytes) =>
      implementation.removeBackgroundFromBytes(bytes);

  /// Removes the background of [originalBytes] (preferring [filePath] when
  /// provided) and returns transparent PNG bytes.
  ///
  /// Returns `(bytes: originalBytes, removedBackground: false)` if the platform
  /// is unsupported, segmentation fails, or no foreground subject is detected.
  /// If the input image already carries meaningful PNG transparency, returns
  /// it untouched with `removedBackground: true`.
  Future<({Uint8List bytes, bool removedBackground})>
  removeBackgroundOrFallback({
    required Uint8List originalBytes,
    String? filePath,
    bool? forceSupported,
    Future<Uint8List> Function(String path)? pathRemover,
    Future<Uint8List> Function(Uint8List bytes)? bytesRemover,
  }) async {
    if (_hasMeaningfulTransparency(originalBytes)) {
      return (bytes: originalBytes, removedBackground: true);
    }

    final supported =
        forceSupported ??
        (pathRemover != null || bytesRemover != null || isSupported);
    if (!supported) {
      return (bytes: originalBytes, removedBackground: false);
    }

    try {
      final Uint8List cutoutBytes;
      if (filePath != null && filePath.trim().isNotEmpty) {
        cutoutBytes = await (pathRemover ?? removeBackground)(filePath);
      } else {
        cutoutBytes = await (bytesRemover ?? removeBackgroundFromBytes)(
          originalBytes,
        );
      }
      if (cutoutBytes.isNotEmpty && _hasMeaningfulForeground(cutoutBytes)) {
        return (bytes: cutoutBytes, removedBackground: true);
      }
    } catch (_) {
      // Fall back cleanly to original bytes when ML segmentation cannot run.
    }
    return (bytes: originalBytes, removedBackground: false);
  }

  /// Replaces [fileName]'s extension with `.png` when storing a cutout image.
  static String ensurePngFileName(String fileName) {
    final trimmed = fileName.trim();
    if (trimmed.isEmpty) return 'photo_cutout.png';
    final dotIndex = trimmed.lastIndexOf('.');
    if (dotIndex <= 0) return '$trimmed.png';
    return '${trimmed.substring(0, dotIndex)}.png';
  }

  static bool _hasMeaningfulTransparency(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null || decoded.numChannels < 4) return false;
    final total = decoded.width * decoded.height;
    if (total == 0) return false;
    var transparentCount = 0;
    final step = total > 4000 ? (total ~/ 2000).clamp(1, 16) : 1;
    var sampled = 0;
    for (var i = 0; i < total; i += step) {
      final x = i % decoded.width;
      final y = i ~/ decoded.width;
      sampled++;
      if (decoded.getPixel(x, y).a < 25) {
        transparentCount++;
      }
    }
    return sampled > 0 && (transparentCount / sampled) >= 0.05;
  }

  static bool _hasMeaningfulForeground(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return false;
    final total = decoded.width * decoded.height;
    if (total == 0) return false;
    var opaqueCount = 0;
    final step = total > 4000 ? (total ~/ 2000).clamp(1, 16) : 1;
    var sampled = 0;
    for (var i = 0; i < total; i += step) {
      final x = i % decoded.width;
      final y = i ~/ decoded.width;
      sampled++;
      if (decoded.getPixel(x, y).a >= 40) {
        opaqueCount++;
      }
    }
    return sampled > 0 && (opaqueCount / sampled) >= 0.01;
  }
}
