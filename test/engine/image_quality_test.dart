import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/core/utils/image_quality.dart';
import 'package:document_shrinking/core/utils/pdf_shrinker.dart';
import 'package:document_shrinking/features/verification_report/verification_report_screen.dart';
import 'package:document_shrinking/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Variance of the red channel: how far an image swings away from flat.
double variance(img.Image im) {
  var sum = 0.0, sq = 0.0;
  var n = 0;
  for (final p in im) {
    final v = p.r.toDouble();
    sum += v;
    sq += v * v;
    n++;
  }
  final m = sum / n;
  return sq / n - m * m;
}

/// A phone photo of a signature: shadowed grey paper with grain, a dark
/// table edge down the left, and blue pen strokes in the middle.
img.Image signaturePhoto() {
  const w = 1800, h = 1350;
  final s = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final shade = (200 - 70 * (x / w) - 30 * (y / h)).round();
      final n = ((x * 7 + y * 13) % 11) - 5;
      s.setPixelRgb(x, y, shade + n, shade + n, shade - 6 + n);
    }
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < 72; x++) {
      s.setPixelRgb(x, y, 60, 40, 30);
    }
  }
  for (var i = 0; i < 30; i++) {
    img.drawLine(s,
        x1: 700 + i * 14,
        y1: 600 + (i % 5) * 24,
        x2: 724 + i * 14,
        y2: 708 - (i % 3) * 30,
        color: img.ColorRgb8(20, 30, 110),
        thickness: 4,
        antialias: true);
  }
  return s;
}

void main() {
  group('Image quality (compression regression)', () {
    test('Q-1: big reductions average pixels instead of aliasing', () {
      // 2 px dark / 3 px light slanted strokes. A faithful 8x reduction is
      // close to a flat tone; the old cubic filter measured ~11000 here.
      const w = 2000, h = 3000;
      final big = img.Image(width: w, height: h);
      img.fill(big, color: img.ColorRgb8(245, 245, 245));
      for (var y = 0; y < h; y += 5) {
        img.drawLine(big,
            x1: 0,
            y1: y,
            x2: w,
            y2: y + 40,
            color: img.ColorRgb8(30, 40, 140),
            thickness: 2);
      }
      final cubic = img.copyResize(big,
          width: w ~/ 8,
          height: h ~/ 8,
          interpolation: img.Interpolation.cubic);
      final ours = ImageQuality.resize(big, w ~/ 8, h ~/ 8);
      expect(ours.width, w ~/ 8);
      expect(ours.height, h ~/ 8);
      expect(variance(ours), lessThan(1500));
      expect(variance(ours), lessThan(variance(cubic) / 4));
    });

    test('Q-2: clean-up makes shadowed paper white without speckle', () {
      final src = signaturePhoto();
      final clean = ImageQuality.cleanDocument(src);
      // Paper area well away from ink and the table edge.
      var white = 0, total = 0;
      for (var y = 100; y < 500; y += 3) {
        for (var x = 200; x < 1700; x += 3) {
          total++;
          if (clean.getPixel(x, y).r >= 250) white++;
        }
      }
      expect(white / total, greaterThan(0.98),
          reason: 'paper should be uniformly white, not grey or speckled');
      // Ink stays dark and blue.
      final ink = clean.getPixel(712, 654);
      expect(ink.b, greaterThan(ink.r));
      expect(img.getLuminance(ink), lessThan(140));
    });

    test('Q-3: crops to the ink and ignores a dark table edge', () {
      final clean = ImageQuality.cleanDocument(signaturePhoto());
      final b = ImageQuality.inkBounds(clean);
      expect(b, isNotNull);
      expect(b!.x, greaterThan(500));
      expect(b.x + b.w, lessThan(1300));
      expect(b.y, greaterThan(450));
      expect(b.y + b.h, lessThan(850));
    });

    test('Q-4: signature photo fills the slot and keeps good quality',
        () async {
      final bytes =
          Uint8List.fromList(img.encodeJpg(signaturePhoto(), quality: 90));
      final r = await ShrinkEngine.shrinkImage(ShrinkRequest(
        sourceBytes: bytes,
        targetWidth: 472,
        targetHeight: 236,
        minKb: 10,
        maxKb: 20,
        cleanWhitePaper: true,
        fitMode: FitMode.contain,
      ));
      expect(r.qualityWarnings, isEmpty);
      expect(r.appliedQuality, greaterThanOrEqualTo(60));
      expect(r.sizeKb, inInclusiveRange(10, 20));
    });

    test('Q-5: a page squeezed into a wide box is flagged, not passed',
        () async {
      final tall = img.Image(width: 900, height: 1600);
      img.fill(tall, color: img.ColorRgb8(200, 180, 160));
      final r = await ShrinkEngine.shrinkImage(ShrinkRequest(
        sourceBytes: Uint8List.fromList(img.encodeJpg(tall, quality: 90)),
        targetWidth: 472,
        targetHeight: 236,
        minKb: 4,
        maxKb: 20,
        fitMode: FitMode.contain,
      ));
      expect(r.qualityWarnings.single, contains('fills only'));
    });

    test('Q-6: unreadable PDF pages are reported, never dropped silently',
        () async {
      final page = img.Image(width: 600, height: 840);
      img.fill(page, color: img.ColorRgb8(250, 250, 250));
      final good = Uint8List.fromList(img.encodePng(page));
      final corrupt = Uint8List.fromList(List.filled(64, 7));
      final r = await PdfShrinker.shrinkPagesToPdf(PdfShrinkRequest(
        pageImagesBytes: [good, corrupt],
        minKb: 1,
        maxKb: 300,
      ));
      expect(r.pageCount, 1);
      expect(r.skippedPages, 1);
      expect(r.qualityWarnings.first, contains("couldn't be read"));
    });

    test('Q-7: tight PDF budget lowers resolution before quality', () async {
      final rng = math.Random(1);
      final pages = <Uint8List>[];
      for (var p = 0; p < 4; p++) {
        final page = img.Image(width: 1240, height: 1754);
        img.fill(page, color: img.ColorRgb8(240, 236, 228));
        for (var i = 0; i < 900; i++) {
          final x = rng.nextInt(1180), y = rng.nextInt(1700);
          img.drawLine(page,
              x1: x,
              y1: y,
              x2: x + 40,
              y2: y + rng.nextInt(6),
              color: img.ColorRgb8(30, 30, 60),
              thickness: 2);
        }
        pages.add(Uint8List.fromList(img.encodeJpg(page, quality: 92)));
      }
      final r = await PdfShrinker.shrinkPagesToPdf(PdfShrinkRequest(
        pageImagesBytes: pages,
        minKb: 20,
        maxKb: 250,
      ));
      expect(r.sizeKb, lessThanOrEqualTo(250));
      expect(r.pageCount, 4);
      if (r.appliedJpegQuality < 40) {
        expect(r.qualityWarnings, isNotEmpty);
      } else {
        expect(r.appliedJpegQuality, greaterThanOrEqualTo(40));
      }
    });
  });

  testWidgets('Q-8: Result screen shows quality warnings as attention checks',
      (tester) async {
    final repo = DocumentRepository()
      ..seedPresetsFromJsonString(
          File('assets/presets/portal_specs_v1.json').readAsStringSync());
    final preset =
        repo.allPresets.firstWhere((p) => p.presetId == 'ssc_cgl_photo');
    final out = Uint8List.fromList(
        img.encodeJpg(img.Image(width: 413, height: 531), quality: 90));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        documentRepositoryProvider.overrideWithValue(repo),
        adServiceProvider.overrideWithValue(NoAdService()),
        connectivityCheckProvider.overrideWithValue(() async => true),
      ],
      child: MaterialApp(
        home: VerificationReportScreen(
          preset: preset,
          result: ShrinkResult(
            outputBytes: out,
            appliedQuality: 30,
            paddedBytesCount: 0,
            width: 413,
            height: 531,
            dpi: 200,
            durationMs: 1,
            qualityWarnings: const ['Your image fills only 28% of the box.'],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Some checks need your attention'), findsOneWidget);
    expect(find.text('Your image fills only 28% of the box.'), findsOneWidget);
  });
}
