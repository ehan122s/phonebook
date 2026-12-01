import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

const _qualityStep = 8;

class CompressedPhotoResult {
  final Uint8List bytes;
  final int originalSizeBytes;
  final int compressedSizeBytes;
  final bool wasCompressed;

  const CompressedPhotoResult({
    required this.bytes,
    required this.originalSizeBytes,
    required this.compressedSizeBytes,
    required this.wasCompressed,
  });

  bool get isJpeg =>
      bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF;

  String get formattedSize =>
      ImageCompressionService.formatSize(compressedSizeBytes);
}

Uint8List? _compressReportPhotoInBackground(Map<String, Object> parameters) {
  final inputBytes = parameters['bytes'] as Uint8List;
  final maxDimension = (parameters['maxDimension'] as int)
      .clamp(1, 20000)
      .toInt();
  final targetMaxBytes = (parameters['targetMaxBytes'] as int)
      .clamp(1, 1 << 30)
      .toInt();
  final minQuality = (parameters['minQuality'] as int).clamp(1, 100).toInt();
  var quality = (parameters['initialQuality'] as int)
      .clamp(minQuality, 100)
      .toInt();

  final decoded = img.decodeImage(inputBytes);
  if (decoded == null) return null;

  var photo = img.bakeOrientation(decoded);
  final longestSide = photo.width > photo.height ? photo.width : photo.height;
  if (longestSide > maxDimension) {
    final scale = maxDimension / longestSide;
    photo = img.copyResize(
      photo,
      width: (photo.width * scale).round().clamp(1, maxDimension).toInt(),
      height: (photo.height * scale).round().clamp(1, maxDimension).toInt(),
      interpolation: img.Interpolation.average,
    );
  }

  while (true) {
    final encoded = Uint8List.fromList(img.encodeJpg(photo, quality: quality));
    if (encoded.length <= targetMaxBytes || quality == minQuality) {
      return encoded;
    }
    quality = (quality - _qualityStep).clamp(minQuality, 100).toInt();
  }
}

class ImageCompressionService {
  const ImageCompressionService._();

  static Future<CompressedPhotoResult> compressReportPhoto(
    Uint8List inputBytes, {
    int maxDimension = 1280,
    int targetMaxBytes = 400 * 1024,
    int initialQuality = 78,
    int minQuality = 55,
  }) async {
    try {
      final encoded = await compute(
        _compressReportPhotoInBackground,
        <String, Object>{
          'bytes': inputBytes,
          'maxDimension': maxDimension,
          'targetMaxBytes': targetMaxBytes,
          'initialQuality': initialQuality,
          'minQuality': minQuality,
        },
      );
      if (encoded != null && encoded.length < inputBytes.length) {
        return CompressedPhotoResult(
          bytes: encoded,
          originalSizeBytes: inputBytes.length,
          compressedSizeBytes: encoded.length,
          wasCompressed: true,
        );
      }
      if (encoded == null) {
        debugPrint(
          'ImageCompressionService.compressReportPhoto: unsupported image bytes; using original.',
        );
      }
    } catch (error) {
      debugPrint('ImageCompressionService.compressReportPhoto: $error');
    }

    return CompressedPhotoResult(
      bytes: inputBytes,
      originalSizeBytes: inputBytes.length,
      compressedSizeBytes: inputBytes.length,
      wasCompressed: false,
    );
  }

  static String formatSize(int bytes) {
    if (bytes < 1024 * 1024) {
      final precision = bytes < 10 * 1024 ? 1 : 0;
      return '${(bytes / 1024).toStringAsFixed(precision)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  static String filenameForResult(String filename, {required bool isJpeg}) {
    final safeName = filename.trim().isEmpty ? 'photo' : filename.trim();
    if (!isJpeg) return safeName;

    final lastSeparator = safeName.lastIndexOf(RegExp(r'[/\\]'));
    final extension = safeName.lastIndexOf('.');
    final baseName = extension > lastSeparator + 1
        ? safeName.substring(0, extension)
        : safeName;
    return '$baseName.jpg';
  }
}
