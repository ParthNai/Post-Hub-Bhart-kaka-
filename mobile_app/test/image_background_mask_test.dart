import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:panchayat_post/core/services/background_remover_service.dart';
import 'package:panchayat_post/core/services/image_background_mask.dart';

void main() {
  test('applies the person mask as a transparent PNG alpha channel', () {
    final source = img.Image(width: 3, height: 1, numChannels: 4)
      ..setPixelRgba(0, 0, 220, 40, 30, 255)
      ..setPixelRgba(1, 0, 40, 220, 30, 255)
      ..setPixelRgba(2, 0, 30, 40, 220, 255);

    final result = applySegmentationMask(
      Uint8List.fromList(img.encodePng(source)),
      maskWidth: 3,
      maskHeight: 1,
      confidences: const [1.0, 0.5, 0.0],
    );
    final output = img.decodePng(result)!;

    expect(output.getPixel(0, 0).a, 255);
    expect(output.getPixel(1, 0).a, greaterThan(0));
    expect(output.getPixel(1, 0).a, lessThan(255));
    expect(output.getPixel(2, 0).a, 0);
  });

  test(
    'rejects a mask whose confidence data does not match its dimensions',
    () {
      final source = img.Image(width: 1, height: 1, numChannels: 4);

      expect(
        () => applySegmentationMask(
          Uint8List.fromList(img.encodePng(source)),
          maskWidth: 2,
          maskHeight: 1,
          confidences: const [1.0],
        ),
        throwsArgumentError,
      );
    },
  );

  test(
    'removeBackgroundOrFallback removes opaque background cleanly and preserves already-transparent PNGs',
    () async {
      final opaque = img.Image(width: 4, height: 4, numChannels: 4);
      for (var y = 0; y < 4; y++) {
        for (var x = 0; x < 4; x++) {
          opaque.setPixelRgba(x, y, 200, 120, 60, 255);
        }
      }
      final opaqueBytes = Uint8List.fromList(img.encodePng(opaque));

      final cutout = img.Image(width: 4, height: 4, numChannels: 4);
      for (var y = 0; y < 4; y++) {
        for (var x = 0; x < 4; x++) {
          final isFg = x >= 1 && x <= 2 && y >= 1 && y <= 2;
          cutout.setPixelRgba(x, y, 200, 120, 60, isFg ? 255 : 0);
        }
      }
      final cutoutBytes = Uint8List.fromList(img.encodePng(cutout));

      // Uses remover for opaque photos
      final removed = await BackgroundRemoverService.instance
          .removeBackgroundOrFallback(
            originalBytes: opaqueBytes,
            filePath: '/tmp/user_photo.jpg',
            forceSupported: true,
            pathRemover: (_) async => cutoutBytes,
          );
      expect(removed.removedBackground, isTrue);
      expect(removed.bytes, cutoutBytes);

      // Skips re-running remover when photo already has transparent background
      var calledOnCutout = false;
      final preserved = await BackgroundRemoverService.instance
          .removeBackgroundOrFallback(
            originalBytes: cutoutBytes,
            filePath: '/tmp/cutout.png',
            forceSupported: true,
            pathRemover: (_) async {
              calledOnCutout = true;
              return opaqueBytes;
            },
          );
      expect(preserved.removedBackground, isTrue);
      expect(calledOnCutout, isFalse);
      expect(preserved.bytes, cutoutBytes);

      // Falls back cleanly to originalBytes if remover throws or yields blank image
      final blank = img.Image(width: 4, height: 4, numChannels: 4);
      final blankBytes = Uint8List.fromList(img.encodePng(blank));
      final blankFallback = await BackgroundRemoverService.instance
          .removeBackgroundOrFallback(
            originalBytes: opaqueBytes,
            filePath: '/tmp/user_photo.jpg',
            forceSupported: true,
            pathRemover: (_) async => blankBytes,
          );
      expect(blankFallback.removedBackground, isFalse);
      expect(blankFallback.bytes, opaqueBytes);
    },
  );
}
