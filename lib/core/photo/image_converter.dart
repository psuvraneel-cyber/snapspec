import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../utils/binary_kb_compressor.dart';
import '../utils/image_quality.dart';

enum OutputFormat {
  jpg('JPG', 'jpg', 'image/jpeg'),
  png('PNG', 'png', 'image/png');

  final String label, extension, mime;
  const OutputFormat(this.label, this.extension, this.mime);
}

/// Common size limits on Western and Indian forms.
class SizeLimit {
  final String label;
  final int kb;
  const SizeLimit(this.label, this.kb);

  static const presets = <SizeLimit>[
    SizeLimit('100 KB', 100),
    SizeLimit('200 KB', 200),
    SizeLimit('500 KB', 500),
    SizeLimit('1 MB', 1024),
    SizeLimit('2 MB', 2048),
    SizeLimit('5 MB', 5120),
  ];
}

class ConvertedImage {
  final String name;
  final Uint8List bytes;
  final OutputFormat format;
  final int width, height;
  final List<String> warnings;
  const ConvertedImage({
    required this.name,
    required this.bytes,
    required this.format,
    required this.width,
    required this.height,
    this.warnings = const [],
  });
  String get mime => format.mime;
}

class ConvertException implements Exception {
  final String message;
  const ConvertException(this.message);
  @override
  String toString() => message;
}

/// Converts and resizes images. Keeps the whole picture and its shape;
/// [maxSide] and [maxKb] only shrink when needed.
class ImageConverter {
  ImageConverter._();

  /// Decodes with package:image (JPG, PNG, WebP, GIF, BMP, TIFF). Returns
  /// null when the format isn't supported (e.g. HEIC – the app then uses
  /// the phone's own decoder).
  static img.Image? tryDecode(Uint8List bytes) {
    try {
      final d = img.decodeImage(bytes);
      if (d == null || d.width <= 0 || d.height <= 0) return null;
      return d;
    } catch (_) {
      return null;
    }
  }

  static String outputName(String inputName, OutputFormat f) {
    final base = inputName.contains('.')
        ? inputName.substring(0, inputName.lastIndexOf('.'))
        : inputName;
    final safe = base.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_').trim();
    return '${safe.isEmpty ? 'image' : safe}_snapspec.${f.extension}';
  }

  static Future<ConvertedImage> convert({
    required Uint8List bytes,
    required String name,
    OutputFormat format = OutputFormat.jpg,
    int? maxSide,
    int? maxKb,
  }) async {
    if (maxSide != null && maxSide < 16) {
      throw const ConvertException('Choose a size of at least 16 pixels.');
    }
    if (maxKb != null && maxKb < 5) {
      throw const ConvertException('Choose a size limit of at least 5 KB.');
    }
    final outName = outputName(name, format);
    final result = await Isolate.run(() {
      final d = tryDecode(bytes);
      if (d == null) return null;
      // Never carry EXIF (GPS, camera) into the output. Orientation is
      // already applied by the decoder.
      ImageQuality.stripMetadata(d);
      // Flatten transparency onto white for JPG; keep it for PNG.
      img.Image im = d;
      if (format == OutputFormat.jpg && d.hasAlpha) {
        im = ImageQuality.flattenOnWhite(d);
      }
      if (maxSide != null && (im.width > maxSide || im.height > maxSide)) {
        im = format == OutputFormat.jpg
            ? ImageQuality.limitLongSide(im, maxSide)
            : img.copyResize(im,
                width: im.width >= im.height ? maxSide : null,
                height: im.height > im.width ? maxSide : null,
                interpolation: img.Interpolation.average);
      }

      if (format == OutputFormat.png) {
        var png = Uint8List.fromList(img.encodePng(im));
        final warnings = <String>[];
        if (maxKb != null && png.length > maxKb * 1024) {
          // Try palette quantization first so graphics/scans often fit in PNG
          // before giving up and advising JPG.
          for (final colors in const [128, 64]) {
            final q = img.quantize(im, numberOfColors: colors);
            final candidate = Uint8List.fromList(img.encodePng(q));
            if (candidate.length < png.length) png = candidate;
            if (png.length <= maxKb * 1024) break;
          }
        }
        if (maxKb != null && png.length > maxKb * 1024) {
          warnings.add(
              'PNG can\'t be compressed to ${_kb(maxKb)} without losing detail. Choose JPG to meet the limit.');
        }
        return ConvertedImage(
            name: outName,
            bytes: png,
            format: format,
            width: im.width,
            height: im.height,
            warnings: warnings);
      }

      if (maxKb == null) {
        final jpg = Uint8List.fromList(
            img.encodeJpg(im, quality: 90, chroma: img.JpegChroma.yuv420));
        return ConvertedImage(
            name: outName,
            bytes: jpg,
            format: format,
            width: im.width,
            height: im.height);
      }

      // JPG with a size limit: keep-shape engine directly on the decoded
      // buffer in the same isolate (no intermediate PNG round-trip).
      final r = ShrinkEngine.shrinkDecodedSync(
        im,
        ShrinkRequest(
          sourceBytes: Uint8List(0),
          targetWidth: im.width,
          targetHeight: im.height,
          minKb: 1,
          maxKb: maxKb,
          targetDpi: 96,
          fitMode: FitMode.keepShape,
        ),
      );
      return ConvertedImage(
          name: outName,
          bytes: r.outputBytes,
          format: format,
          width: r.width,
          height: r.height,
          warnings: r.qualityWarnings);
    });
    if (result == null) {
      throw ConvertException(
          '"$name" isn\'t an image SnapSpec can open. Use JPG, PNG, WebP or HEIC.');
    }
    return result;
  }

  static String _kb(int kb) =>
      kb >= 1024 && kb % 1024 == 0 ? '${kb ~/ 1024} MB' : '$kb KB';
}
