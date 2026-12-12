import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../utils/dpi_header_patcher.dart';
import '../utils/image_quality.dart';

/// Official passport / visa photo rules. Every value is taken from the
/// official page in [sourceUrl] (checked 21 Nov 2026); see
/// `docs/id_photo_sources.md`.
class IdPhotoSpec {
  final String id;
  final String country;
  final String document;

  /// Printed photo size in millimetres.
  final double widthMm, heightMm;

  /// Head height (top of head to chin) allowed in the printed photo, mm.
  final double headMinMm, headMaxMm;

  /// Digital file the app produces (pixels), for online forms.
  final int digitalWidth, digitalHeight;

  /// Digital file size window in KB (null = no official limit stated).
  final int? digitalMinKb, digitalMaxKb;

  /// Background the office asks for (shown to the user; never painted in).
  final String background;
  final String sourceUrl;

  /// Extra advice from the official page worth repeating.
  final String? note;

  const IdPhotoSpec({
    required this.id,
    required this.country,
    required this.document,
    required this.widthMm,
    required this.heightMm,
    required this.headMinMm,
    required this.headMaxMm,
    required this.digitalWidth,
    required this.digitalHeight,
    this.digitalMinKb,
    this.digitalMaxKb,
    required this.background,
    required this.sourceUrl,
    this.note,
  });

  double get headMinFraction => headMinMm / heightMm;
  double get headMaxFraction => headMaxMm / heightMm;
  double get headTargetFraction => (headMinFraction + headMaxFraction) / 2;
  String get label => '$country – $document';
  String get sizeLabel => widthMm == heightMm && widthMm == 50.8
      ? (digitalMaxKb == null ? '2 × 2 in (51 × 51 mm)' : 'Square')
      : '${_mm(widthMm)} × ${_mm(heightMm)} mm';
  static String _mm(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}

class IdPhotoSpecs {
  IdPhotoSpecs._();

  static const all = <IdPhotoSpec>[
    IdPhotoSpec(
      id: 'us_passport',
      country: 'United States',
      document: 'Passport',
      widthMm: 50.8,
      heightMm: 50.8,
      headMinMm: 25.4, // 1 in
      headMaxMm: 34.925, // 1 3/8 in
      digitalWidth: 600,
      digitalHeight: 600,
      background: 'Plain white or off-white',
      sourceUrl: 'https://fam.state.gov/fam/08fam/08fam040201.html',
    ),
    IdPhotoSpec(
      id: 'uk_passport',
      country: 'United Kingdom',
      document: 'Passport',
      widthMm: 35,
      heightMm: 45,
      headMinMm: 29,
      headMaxMm: 34,
      digitalWidth: 700,
      digitalHeight: 900, // official minimum 600 x 750
      digitalMinKb: 50,
      digitalMaxKb: 10240,
      background:
          'Plain cream or light grey (printed); plain light colour (digital)',
      sourceUrl: 'https://www.gov.uk/photos-for-passports/photo-requirements',
    ),
    IdPhotoSpec(
      id: 'ca_passport',
      country: 'Canada',
      document: 'Passport (printed)',
      widthMm: 50,
      heightMm: 70,
      headMinMm: 31,
      headMaxMm: 36,
      digitalWidth: 1200,
      digitalHeight: 1680,
      background: 'Plain white or light colour',
      sourceUrl:
          'https://www.canada.ca/en/immigration-refugees-citizenship/services/canadian-passports/photos.html',
      note:
          'Canada only accepts digital photos for online renewal when taken by a commercial photographer. Use this for printed photos.',
    ),
    IdPhotoSpec(
      id: 'au_passport',
      country: 'Australia',
      document: 'Passport',
      widthMm: 35,
      heightMm: 45,
      headMinMm: 32,
      headMaxMm: 36,
      digitalWidth: 700,
      digitalHeight: 900,
      background: 'Plain white or light grey',
      sourceUrl: 'https://www.passports.gov.au/help/passport-photos',
      note:
          'Australia asks for prints made by a photo lab (dye sublimation, not inkjet) on glossy paper of at least 200 gsm.',
    ),
    IdPhotoSpec(
      id: 'in_evisa',
      country: 'India',
      document: 'e-Visa',
      widthMm: 50.8,
      heightMm: 50.8,
      // The page asks for the full head "from top of hair to bottom of chin",
      // centred, without a size; a medium head size is used.
      headMinMm: 28,
      headMaxMm: 36,
      digitalWidth: 600,
      digitalHeight: 600,
      digitalMinKb: 10,
      digitalMaxKb: 1024,
      background: 'Plain light colour or white',
      sourceUrl: 'https://indianvisaonline.gov.in/evisa/',
    ),
  ];

  static IdPhotoSpec byId(String id) => all.firstWhere((s) => s.id == id);
}

/// Where the head is in the source photo, in source pixels.
class HeadPosition {
  final double topY; // top of the head
  final double chinY;
  final double centerX;
  const HeadPosition(
      {required this.topY, required this.chinY, required this.centerX});

  double get height => chinY - topY;
}

/// The crop to take from the source photo.
class IdCrop {
  final double left, top, width, height;
  const IdCrop(this.left, this.top, this.width, this.height);
}

class IdCropResult {
  final IdCrop crop;

  /// Problems the user must fix (empty when the photo can be made).
  final List<String> problems;

  /// Non-blocking advice.
  final List<String> warnings;
  const IdCropResult(this.crop, this.problems, this.warnings);
  bool get ok => problems.isEmpty;
}

class IdPhotoOutput {
  final Uint8List digitalJpeg;
  final int digitalWidth, digitalHeight;
  final Uint8List printSheetJpeg;
  final int photosOnSheet;
  final List<String> warnings;
  const IdPhotoOutput({
    required this.digitalJpeg,
    required this.digitalWidth,
    required this.digitalHeight,
    required this.printSheetJpeg,
    required this.photosOnSheet,
    required this.warnings,
  });
}

class IdPhotoMaker {
  IdPhotoMaker._();

  /// Fraction of the photo height above the head (the rest is below the
  /// chin for neck and shoulders).
  static const double topSpaceShare = 0.42;

  /// Works out the crop that puts the head at the official size, centred
  /// left-right. Never pads or enlarges past the photo edges: if the head is
  /// too close to an edge the user is told to retake.
  static IdCropResult computeCrop({
    required int imageWidth,
    required int imageHeight,
    required HeadPosition head,
    required IdPhotoSpec spec,
  }) {
    final problems = <String>[];
    final warnings = <String>[];
    if (head.height <= 0) {
      return const IdCropResult(
          IdCrop(0, 0, 1, 1), ['Mark the top of the head above the chin.'], []);
    }
    final aspect = spec.widthMm / spec.heightMm;
    final cropH = head.height / spec.headTargetFraction;
    final cropW = cropH * aspect;
    final spare = cropH - head.height;
    var top = head.topY - spare * topSpaceShare;
    var left = head.centerX - cropW / 2;

    if (cropW > imageWidth || cropH > imageHeight) {
      problems.add(
          'Your head is too big in this photo. Step back from the camera and retake it.');
    } else {
      // Slide the crop inside the photo if possible (keeps the head size).
      final fixedLeft = left.clamp(0.0, imageWidth - cropW);
      final fixedTop = top.clamp(0.0, imageHeight - cropH);
      final shiftX = (fixedLeft - left).abs() / cropW;
      final shiftY = (fixedTop - top).abs() / cropH;
      if (shiftX > 0.08) {
        problems.add(
            'Your head is too close to the side of the photo. Centre yourself and retake it.');
      }
      if (shiftY > 0.08) {
        problems.add(
            'There isn\'t enough space above your head or below your chin. Retake with more space around you.');
      }
      left = fixedLeft;
      top = fixedTop;
    }
    if (cropH < spec.digitalHeight * 0.75) {
      warnings.add(
          'This photo is low resolution for this size. Use the main camera in good light.');
    }
    return IdCropResult(IdCrop(left, top, cropW, cropH), problems, warnings);
  }

  /// Checks the photo border looks like a plain, light background. Returns
  /// advice (empty when it looks fine). The background is never edited:
  /// passport offices reject altered photos.
  static List<String> checkBackground(img.Image photo) {
    final p = ImageQuality.rgb8(photo);
    final px = p.toUint8List();
    final stride = p.rowStride;
    final band = math.max(2, (math.min(p.width, p.height) * 0.06).round());
    final lums = <int>[];
    void sample(int x, int y) {
      final i = y * stride + x * 3;
      lums.add((px[i] * 299 + px[i + 1] * 587 + px[i + 2] * 114) ~/ 1000);
    }

    final step = math.max(1, p.width ~/ 60);
    for (var x = 0; x < p.width; x += step) {
      for (var y = 0; y < band; y += 2) {
        sample(x, y); // top band
      }
    }
    for (var y = 0; y < (p.height * 0.6).round(); y += step) {
      for (var x = 0; x < band; x += 2) {
        sample(x, y); // left band (upper part, above the shoulders)
        sample(p.width - 1 - x, y); // right band
      }
    }
    if (lums.isEmpty) return const [];
    final mean = lums.reduce((a, b) => a + b) / lums.length;
    final varSum = lums.fold<double>(0, (s, v) => s + (v - mean) * (v - mean));
    final sd = math.sqrt(varSum / lums.length);
    final out = <String>[];
    if (mean < 170) {
      out.add(
          'The background looks dark. Retake in front of a plain white or light wall.');
    }
    if (sd > 28) {
      out.add(
          'The background doesn\'t look plain. Retake in front of a plain wall with nothing behind you.');
    }
    return out;
  }

  /// Crops, scales and encodes the digital photo and a 4 × 6 in print sheet
  /// at 300 DPI with cut lines.
  static Future<IdPhotoOutput> make({
    required Uint8List sourceBytes,
    required IdCrop crop,
    required IdPhotoSpec spec,
  }) =>
      Isolate.run(() {
        img.Image? decoded;
        try {
          decoded = img.decodeImage(sourceBytes);
        } catch (_) {
          decoded = null; // corrupt or truncated file
        }
        if (decoded == null) {
          throw const FormatException('This photo could not be read.');
        }
        final src = ImageQuality.rgb8(decoded);
        final x = crop.left.round().clamp(0, src.width - 1);
        final y = crop.top.round().clamp(0, src.height - 1);
        final w = crop.width.round().clamp(1, src.width - x);
        final h = crop.height.round().clamp(1, src.height - y);
        final cropped = img.copyCrop(src, x: x, y: y, width: w, height: h);
        final warnings = checkBackground(cropped);

        // Digital file.
        final digital =
            ImageQuality.resize(cropped, spec.digitalWidth, spec.digitalHeight);
        Uint8List jpg = _encodeWithin(digital, spec.digitalMaxKb);
        jpg = DpiAndPaddingPatcher.patchJfifDpiHeader(jpg, 300);
        final minKb = spec.digitalMinKb;
        if (minKb != null && jpg.length < minKb * 1024) {
          final desired = minKb * 1024 - jpg.length + 512;
          final headroom = spec.digitalMaxKb == null
              ? desired
              : spec.digitalMaxKb! * 1024 - jpg.length;
          final padBytes = math.min(desired, headroom);
          if (padBytes >= 4) {
            jpg = DpiAndPaddingPatcher.injectJpegCommentPadding(jpg, padBytes);
          }
        }

        // Print sheet: 6 x 4 in landscape at 300 DPI. Photos sit edge to
        // edge with thin grey cut lines, so six 2 x 2 in photos fit.
        const sheetW = 1800, sheetH = 1200, gap = 0;
        final pw = (spec.widthMm / 25.4 * 300).round();
        final ph = (spec.heightMm / 25.4 * 300).round();
        final printPhoto = ImageQuality.resize(cropped, pw, ph);
        final cols = math.max(1, (sheetW + gap) ~/ (pw + gap));
        final rows = math.max(1, (sheetH + gap) ~/ (ph + gap));
        final sheet = img.Image(width: sheetW, height: sheetH, numChannels: 3);
        img.fill(sheet, color: img.ColorRgb8(255, 255, 255));
        final usedW = cols * pw + (cols - 1) * gap;
        final usedH = rows * ph + (rows - 1) * gap;
        final x0 = (sheetW - usedW) ~/ 2, y0 = (sheetH - usedH) ~/ 2;
        final grey = img.ColorRgb8(170, 170, 170);
        for (var r = 0; r < rows; r++) {
          for (var c = 0; c < cols; c++) {
            final px = x0 + c * (pw + gap), py = y0 + r * (ph + gap);
            img.compositeImage(sheet, printPhoto, dstX: px, dstY: py);
            img.drawRect(sheet,
                x1: px, y1: py, x2: px + pw - 1, y2: py + ph - 1, color: grey);
          }
        }
        var sheetJpg = Uint8List.fromList(img.encodeJpg(sheet, quality: 95));
        sheetJpg = DpiAndPaddingPatcher.patchJfifDpiHeader(sheetJpg, 300);

        return IdPhotoOutput(
          digitalJpeg: jpg,
          digitalWidth: digital.width,
          digitalHeight: digital.height,
          printSheetJpeg: sheetJpg,
          photosOnSheet: rows * cols,
          warnings: warnings,
        );
      });

  /// Best JPEG quality that stays under [maxKb] (or 92 when no limit).
  static Uint8List _encodeWithin(img.Image im, int? maxKb) {
    if (maxKb == null) {
      return Uint8List.fromList(
          img.encodeJpg(im, quality: 92, chroma: img.JpegChroma.yuv420));
    }
    final limit = maxKb * 1024 - 64;
    Uint8List? searchRange(int loInit, int hiInit) {
      var lo = loInit, hi = hiInit;
      Uint8List? best;
      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        final b = Uint8List.fromList(
            img.encodeJpg(im, quality: mid, chroma: img.JpegChroma.yuv420));
        if (b.length <= limit) {
          best = b;
          lo = mid + 1;
        } else {
          hi = mid - 1;
        }
      }
      return best;
    }

    return searchRange(40, 95) ??
        searchRange(10, 39) ??
        Uint8List.fromList(
            img.encodeJpg(im, quality: 10, chroma: img.JpegChroma.yuv420));
  }
}
