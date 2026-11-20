import 'dart:math' as math;
import 'dart:typed_data';

import 'package:document_shrinking/core/photo/id_photo.dart';
import 'package:document_shrinking/core/utils/compliance_checker.dart';
import 'package:document_shrinking/core/utils/dpi_header_patcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Synthetic portrait: light wall, dark ellipse "head" whose top and chin we
/// know exactly, shoulders below.
({Uint8List bytes, HeadPosition head, int w, int h}) portrait(
    {int w = 1200,
    int h = 1600,
    double headTop = 420,
    double headH = 520,
    int wall = 235,
    bool busy = false}) {
  final im = img.Image(width: w, height: h);
  img.fill(im, color: img.ColorRgb8(wall, wall, wall));
  if (busy) {
    for (var x = 0; x < w; x += 40) {
      img.fillRect(im,
          x1: x, y1: 0, x2: x + 20, y2: h, color: img.ColorRgb8(30, 90, 30));
    }
  }
  final cx = w ~/ 2;
  img.fillCircle(im,
      x: cx,
      y: (h * 0.95).round(),
      radius: (w * 0.32).round(),
      color: img.ColorRgb8(40, 60, 120)); // shoulders
  // Head: filled ellipse, drawn row by row (exact top and chin).
  final cy = headTop + headH / 2, ry = headH / 2, rx = headH * 0.37;
  for (var y = headTop.ceil(); y < (headTop + headH).floor(); y++) {
    final t = (y + 0.5 - cy) / ry;
    if (t.abs() >= 1) continue;
    final half = (rx * math.sqrt(1 - t * t)).round();
    img.drawLine(im,
        x1: cx - half,
        y1: y,
        x2: cx + half,
        y2: y,
        color: img.ColorRgb8(170, 120, 95));
  }
  return (
    bytes: Uint8List.fromList(img.encodeJpg(im, quality: 92)),
    head: HeadPosition(
        topY: headTop, chinY: headTop + headH, centerX: cx.toDouble()),
    w: w,
    h: h,
  );
}

void main() {
  test('every spec is internally consistent', () {
    expect(IdPhotoSpecs.all, isNotEmpty);
    final ids = <String>{};
    for (final s in IdPhotoSpecs.all) {
      expect(ids.add(s.id), isTrue, reason: 'duplicate ${s.id}');
      expect(s.headMinMm, lessThan(s.headMaxMm), reason: s.id);
      expect(s.headMaxMm, lessThan(s.heightMm), reason: s.id);
      expect(s.sourceUrl, startsWith('https://'), reason: s.id);
      // Digital file has the same shape as the printed photo (±1 %).
      expect(s.digitalWidth / s.digitalHeight,
          closeTo(s.widthMm / s.heightMm, 0.01),
          reason: s.id);
      if (s.digitalMinKb != null && s.digitalMaxKb != null) {
        expect(s.digitalMinKb!, lessThan(s.digitalMaxKb!), reason: s.id);
      }
    }
    // Official values that must not drift.
    final us = IdPhotoSpecs.byId('us_passport');
    expect([us.widthMm, us.headMinMm, us.headMaxMm], [50.8, 25.4, 34.925]);
    final uk = IdPhotoSpecs.byId('uk_passport');
    expect([uk.widthMm, uk.heightMm, uk.headMinMm, uk.headMaxMm],
        [35, 45, 29, 34]);
    expect(uk.digitalWidth, greaterThanOrEqualTo(600));
    expect(uk.digitalHeight, greaterThanOrEqualTo(750));
    final ca = IdPhotoSpecs.byId('ca_passport');
    expect([ca.widthMm, ca.heightMm, ca.headMinMm, ca.headMaxMm],
        [50, 70, 31, 36]);
    final au = IdPhotoSpecs.byId('au_passport');
    expect([au.headMinMm, au.headMaxMm], [32, 36]);
    final inv = IdPhotoSpecs.byId('in_evisa');
    expect(inv.digitalWidth, inv.digitalHeight);
    expect([inv.digitalMinKb, inv.digitalMaxKb], [10, 1024]);
  });

  group('computeCrop', () {
    for (final spec in IdPhotoSpecs.all) {
      test('${spec.id}: head lands inside the official size range', () {
        final p = portrait();
        final r = IdPhotoMaker.computeCrop(
            imageWidth: p.w, imageHeight: p.h, head: p.head, spec: spec);
        expect(r.ok, isTrue, reason: r.problems.join());
        final headFrac = p.head.height / r.crop.height;
        expect(headFrac, greaterThanOrEqualTo(spec.headMinFraction - 1e-9));
        expect(headFrac, lessThanOrEqualTo(spec.headMaxFraction + 1e-9));
        expect(r.crop.width / r.crop.height,
            closeTo(spec.widthMm / spec.heightMm, 1e-6));
        // Inside the photo.
        expect(r.crop.left, greaterThanOrEqualTo(0));
        expect(r.crop.top, greaterThanOrEqualTo(0));
        expect(r.crop.left + r.crop.width, lessThanOrEqualTo(p.w + 1e-6));
        expect(r.crop.top + r.crop.height, lessThanOrEqualTo(p.h + 1e-6));
        // Head horizontally centred.
        final headCentre = (p.head.centerX - r.crop.left) / r.crop.width;
        expect(headCentre, closeTo(0.5, 0.02));
      });
    }

    test('head too big for the photo is a problem, not a stretched crop', () {
      final r = IdPhotoMaker.computeCrop(
        imageWidth: 600,
        imageHeight: 800,
        head: const HeadPosition(topY: 50, chinY: 750, centerX: 300),
        spec: IdPhotoSpecs.byId('uk_passport'),
      );
      expect(r.ok, isFalse);
      expect(r.problems.single, contains('Step back'));
    });

    test('head at the edge is a problem', () {
      final r = IdPhotoMaker.computeCrop(
        imageWidth: 1200,
        imageHeight: 1600,
        head: const HeadPosition(topY: 500, chinY: 900, centerX: 80),
        spec: IdPhotoSpecs.byId('us_passport'),
      );
      expect(r.problems.join(), contains('side'));
    });

    test('no space above the head is a problem', () {
      final r = IdPhotoMaker.computeCrop(
        imageWidth: 1200,
        imageHeight: 1600,
        head: const HeadPosition(topY: 5, chinY: 400, centerX: 600),
        spec: IdPhotoSpecs.byId('us_passport'),
      );
      expect(r.problems.join(), contains('space'));
    });

    test('top below chin is rejected', () {
      final r = IdPhotoMaker.computeCrop(
        imageWidth: 100,
        imageHeight: 100,
        head: const HeadPosition(topY: 60, chinY: 40, centerX: 50),
        spec: IdPhotoSpecs.byId('us_passport'),
      );
      expect(r.ok, isFalse);
    });

    test('low resolution gives a warning', () {
      final r = IdPhotoMaker.computeCrop(
        imageWidth: 300,
        imageHeight: 400,
        head: const HeadPosition(topY: 100, chinY: 230, centerX: 150),
        spec: IdPhotoSpecs.byId('ca_passport'),
      );
      expect(r.warnings.join(), contains('low resolution'));
    });
  });

  group('background check', () {
    test('plain light wall passes', () {
      final p = portrait();
      final crop = IdPhotoMaker.computeCrop(
          imageWidth: p.w,
          imageHeight: p.h,
          head: p.head,
          spec: IdPhotoSpecs.byId('us_passport'));
      final im = img.decodeJpg(p.bytes)!;
      final c = img.copyCrop(im,
          x: crop.crop.left.round(),
          y: crop.crop.top.round(),
          width: crop.crop.width.round(),
          height: crop.crop.height.round());
      expect(IdPhotoMaker.checkBackground(c), isEmpty);
    });

    test('dark wall and busy background are flagged', () {
      final dark = img.decodeJpg(portrait(wall: 90).bytes)!;
      expect(IdPhotoMaker.checkBackground(dark).join(), contains('dark'));
      final busy = img.decodeJpg(portrait(busy: true).bytes)!;
      expect(IdPhotoMaker.checkBackground(busy).join(), contains('plain'));
    });
  });

  group('make', () {
    test('US: 600 x 600 digital, six photos on a 6 x 4 in sheet at 300 DPI',
        () async {
      final p = portrait();
      final spec = IdPhotoSpecs.byId('us_passport');
      final crop = IdPhotoMaker.computeCrop(
          imageWidth: p.w, imageHeight: p.h, head: p.head, spec: spec);
      final out = await IdPhotoMaker.make(
          sourceBytes: p.bytes, crop: crop.crop, spec: spec);
      expect(ComplianceChecker.jpegDimensions(out.digitalJpeg), (600, 600));
      expect(DpiAndPaddingPatcher.readJfifDpi(out.digitalJpeg), 300);
      expect(
          ComplianceChecker.jpegDimensions(out.printSheetJpeg), (1800, 1200));
      expect(DpiAndPaddingPatcher.readJfifDpi(out.printSheetJpeg), 300);
      expect(out.photosOnSheet, 6);
      expect(out.warnings, isEmpty);
    });

    test('UK: digital meets the 600 x 750 minimum and 50 KB - 10 MB', () async {
      final p = portrait();
      final spec = IdPhotoSpecs.byId('uk_passport');
      final crop = IdPhotoMaker.computeCrop(
          imageWidth: p.w, imageHeight: p.h, head: p.head, spec: spec);
      final out = await IdPhotoMaker.make(
          sourceBytes: p.bytes, crop: crop.crop, spec: spec);
      final d = ComplianceChecker.jpegDimensions(out.digitalJpeg)!;
      expect(d.$1, greaterThanOrEqualTo(600));
      expect(d.$2, greaterThanOrEqualTo(750));
      final kb = out.digitalJpeg.length / 1024;
      expect(kb, inInclusiveRange(50, 10240)); // padded up to 50 KB if needed
      expect(out.photosOnSheet, 8); // 35 x 45 mm on 6 x 4 in
      // Still a valid JPEG after padding.
      expect(img.decodeJpg(out.digitalJpeg), isNotNull);
    });

    test('India e-Visa: square JPEG between 10 KB and 1 MB', () async {
      final p = portrait();
      final spec = IdPhotoSpecs.byId('in_evisa');
      final crop = IdPhotoMaker.computeCrop(
          imageWidth: p.w, imageHeight: p.h, head: p.head, spec: spec);
      final out = await IdPhotoMaker.make(
          sourceBytes: p.bytes, crop: crop.crop, spec: spec);
      final d = ComplianceChecker.jpegDimensions(out.digitalJpeg)!;
      expect(d.$1, d.$2);
      expect(out.digitalJpeg.length / 1024, inInclusiveRange(10, 1024));
    });

    test('Canada sheet fits three 50 x 70 mm photos', () async {
      final p = portrait();
      final spec = IdPhotoSpecs.byId('ca_passport');
      final crop = IdPhotoMaker.computeCrop(
          imageWidth: p.w, imageHeight: p.h, head: p.head, spec: spec);
      final out = await IdPhotoMaker.make(
          sourceBytes: p.bytes, crop: crop.crop, spec: spec);
      expect(out.photosOnSheet, 3);
    });

    test('the digital photo really shows the head at the right size', () async {
      final p = portrait();
      final spec = IdPhotoSpecs.byId('us_passport');
      final crop = IdPhotoMaker.computeCrop(
          imageWidth: p.w, imageHeight: p.h, head: p.head, spec: spec);
      final out = await IdPhotoMaker.make(
          sourceBytes: p.bytes, crop: crop.crop, spec: spec);
      final im = img.decodeJpg(out.digitalJpeg)!;
      // Find the head (skin colour) top and chin in the centre column.
      int? top, chin;
      for (var y = 0; y < im.height; y++) {
        final c = im.getPixel(im.width ~/ 2, y);
        final skin = (c.r - 170).abs() < 30 && (c.g - 120).abs() < 30;
        if (skin) {
          top ??= y;
          chin = y;
        }
      }
      final frac = (chin! - top!) / im.height;
      expect(frac, greaterThanOrEqualTo(spec.headMinFraction - 0.02));
      expect(frac, lessThanOrEqualTo(spec.headMaxFraction + 0.02));
    });

    test('unreadable photo throws', () async {
      expect(
          () => IdPhotoMaker.make(
              sourceBytes: Uint8List.fromList([1, 2, 3]),
              crop: const IdCrop(0, 0, 10, 10),
              spec: IdPhotoSpecs.all.first),
          throwsFormatException);
    });
  });
}
