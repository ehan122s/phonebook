import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/services/image_compression_service.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'compresses large photos into smaller, correctly sized JPEG output',
    () async {
      final source = img.Image(width: 1600, height: 1200);
      var seed = 17;
      for (var y = 0; y < source.height; y++) {
        for (var x = 0; x < source.width; x++) {
          seed = (seed * 1664525 + 1013904223) & 0x7fffffff;
          source.setPixelRgb(
            x,
            y,
            (seed >> 16) & 0xFF,
            (seed >> 8) & 0xFF,
            seed & 0xFF,
          );
        }
      }
      final input = Uint8List.fromList(img.encodePng(source));

      final result = await ImageCompressionService.compressReportPhoto(
        input,
        maxDimension: 640,
        targetMaxBytes: 150 * 1024,
      );

      final decoded = img.decodeImage(result.bytes);
      expect(result.wasCompressed, isTrue);
      expect(result.bytes.length, lessThanOrEqualTo(input.length));
      expect(result.isJpeg, isTrue);
      expect(decoded, isNotNull);
      expect(decoded!.width, lessThanOrEqualTo(640));
      expect(decoded.height, lessThanOrEqualTo(640));
      expect(result.compressedSizeBytes, result.bytes.length);
    },
  );

  test('falls back to original bytes when image decoding fails', () async {
    final input = Uint8List.fromList([1, 2, 3, 4, 5]);

    final result = await ImageCompressionService.compressReportPhoto(input);

    expect(result.bytes, orderedEquals(input));
    expect(result.wasCompressed, isFalse);
    expect(result.originalSizeBytes, input.length);
    expect(result.compressedSizeBytes, input.length);
  });
}
