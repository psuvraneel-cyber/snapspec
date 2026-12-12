@Tags(['benchmark'])
@Timeout(Duration(minutes: 40))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/core/photo/cutout.dart';
import 'package:document_shrinking/core/photo/id_photo.dart';
import 'package:document_shrinking/core/photo/image_converter.dart';
import 'package:document_shrinking/core/photo/perspective.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/core/utils/compliance_checker.dart';
import 'package:document_shrinking/core/utils/image_quality.dart';
import 'package:document_shrinking/core/utils/pdf_shrinker.dart';
import 'package:document_shrinking/models/portal_preset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

import 'bench_util.dart';

Map<String, dynamic> manifest() =>
    (readJson('manifest.json') as Map).cast<String, dynamic>();

void main() {
  if (skipUnlessEnabled()) return;
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  test('11 convert & resize images (ImageConverter)', () async {
    final csv = Csv('convert', 'convert', [
      'input',
      'format',
      'max_side',
      'max_kb',
      'out_bytes',
      'out_w',
      'out_h',
      'median_ms',
      'warnings',
      'result',
      'file'
    ]);
    final inputs = [
      'photo_12mp_exif6_gps.jpg',
      'photo_12mp_plain.jpg',
      'png16.png',
      'transparent.png',
      'chart_cmyk.jpg',
      'chart_srgb.png',
      'progressive.jpg',
      'photo.webp',
      'photo.gif'
    ];
    final cases = <(OutputFormat, int?, int?)>[
      (OutputFormat.jpg, null, null),
      (OutputFormat.jpg, null, 100),
      (OutputFormat.jpg, null, 1024),
      (OutputFormat.jpg, 1600, null),
      (OutputFormat.png, null, null),
    ];
    for (final f in inputs) {
      final bytes = corpus('image/$f');
      for (final (fmt, side, kb) in cases) {
        final tag =
            '${f.replaceAll('.', '_')}__${fmt.extension}_s${side ?? 0}_kb${kb ?? 0}';
        try {
          final big = f.startsWith('photo_12mp');
          final (r, ms) = await timed(
              () => ImageConverter.convert(
                  bytes: bytes, name: f, format: fmt, maxSide: side, maxKb: kb),
              runs: big && fmt == OutputFormat.jpg && kb == null && side == null
                  ? 3
                  : 1);
          final name = '$tag.${fmt.extension}';
          writeOut('convert', name, r.bytes);
          csv.add({
            'input': f,
            'format': fmt.extension,
            'max_side': side,
            'max_kb': kb,
            'out_bytes': r.bytes.length,
            'out_w': r.width,
            'out_h': r.height,
            'median_ms': ms,
            'warnings': r.warnings.join(' | '),
            'result': 'ok',
            'file': name
          });
        } catch (e) {
          csv.add({
            'input': f,
            'format': fmt.extension,
            'max_side': side,
            'max_kb': kb,
            'result': 'ERROR $e'
          });
        }
      }
    }
    // HEIC: not decodable by package:image off-device (the app falls back to
    // the phone decoder). Feed a HEIC-branded header to show the message.
    final fakeHeic = Uint8List.fromList(
        [0, 0, 0, 24, ...'ftypheic'.codeUnits, ...List.filled(64, 0)]);
    try {
      await ImageConverter.convert(bytes: fakeHeic, name: 'x.heic');
      csv.add({'input': 'heic-header', 'result': 'ok?'});
    } catch (e) {
      csv.add({'input': 'heic-header', 'result': 'ERROR $e'});
    }
    csv.save();
  });

  test('11b resize photo to KB (ShrinkEngine keepShape, QuickTool photo)',
      () async {
    final csv = Csv('resize_kb', 'resize_kb', [
      'input',
      'min_kb',
      'max_kb',
      'out_bytes',
      'in_window',
      'out_w',
      'out_h',
      'src_w',
      'src_h',
      'aspect_err',
      'quality',
      'warnings',
      'median_ms',
      'file'
    ]);
    for (final f in [
      'photo_12mp_plain.jpg',
      'photo_12mp_exif6_gps.jpg',
      'progressive.jpg'
    ]) {
      final bytes = corpus('image/$f');
      final src = img.decodeImage(bytes)!;
      for (final (minKb, maxKb) in [
        (10, 50),
        (20, 100),
        (50, 200),
        (100, 500)
      ]) {
        final (r, ms) = await timed(
            () => ShrinkEngine.shrinkImage(ShrinkRequest(
                sourceBytes: bytes,
                targetWidth: 3000,
                targetHeight: 3000,
                minKb: minKb,
                maxKb: maxKb,
                targetDpi: 200,
                fitMode: FitMode.keepShape)),
            runs: f == 'photo_12mp_plain.jpg' && maxKb == 100 ? 3 : 1);
        final name = '${f.split('.').first}_$minKb-${maxKb}kb.jpg';
        writeOut('resize_kb', name, r.outputBytes);
        final kb = r.outputBytes.length / 1024;
        csv.add({
          'input': f,
          'min_kb': minKb,
          'max_kb': maxKb,
          'out_bytes': r.outputBytes.length,
          'in_window': kb >= minKb && kb <= maxKb,
          'out_w': r.width,
          'out_h': r.height,
          'src_w': src.width,
          'src_h': src.height,
          'aspect_err': ((r.width / r.height) / (src.width / src.height) - 1)
              .abs()
              .toStringAsFixed(4),
          'quality': r.appliedQuality,
          'warnings': r.qualityWarnings.join(' | '),
          'median_ms': ms,
          'file': name
        });
      }
    }
    csv.save();
  });

  test('10 passport & visa photo (IdPhotoMaker)', () async {
    final m = manifest();
    final csv = Csv('id_photo', 'id_photo', [
      'portrait',
      'spec',
      'ok',
      'problems',
      'warnings',
      'crop_left',
      'crop_top',
      'crop_w',
      'crop_h',
      'digital_w',
      'digital_h',
      'digital_bytes',
      'sheet_photos',
      'head_ratio_expected',
      'head_min',
      'head_max',
      'make_ms',
      'digital_file',
      'sheet_file'
    ]);
    for (final e in m.entries.where((e) => e.key.startsWith('portrait/'))) {
      final info = (e.value as Map).cast<String, dynamic>();
      final bytes = corpus(e.key);
      final size = (info['size'] as List).cast<int>();
      final head = HeadPosition(
          topY: (info['head_top'] as num).toDouble(),
          chinY: (info['chin'] as num).toDouble(),
          centerX: (info['center_x'] as num).toDouble());
      final stem = e.key.split('/').last.split('.').first;
      for (final spec in IdPhotoSpecs.all) {
        final c = IdPhotoMaker.computeCrop(
            imageWidth: size[0], imageHeight: size[1], head: head, spec: spec);
        final row = <String, Object?>{
          'portrait': stem,
          'spec': spec.id,
          'ok': c.ok,
          'problems': c.problems.join(' | '),
          'warnings': c.warnings.join(' | '),
          'crop_left': c.crop.left.toStringAsFixed(2),
          'crop_top': c.crop.top.toStringAsFixed(2),
          'crop_w': c.crop.width.toStringAsFixed(2),
          'crop_h': c.crop.height.toStringAsFixed(2),
          'head_ratio_expected':
              (head.height / c.crop.height).toStringAsFixed(4),
          'head_min': spec.headMinFraction.toStringAsFixed(4),
          'head_max': spec.headMaxFraction.toStringAsFixed(4),
        };
        if (c.ok) {
          final (o, ms) = await timed(
              () => IdPhotoMaker.make(
                  sourceBytes: bytes, crop: c.crop, spec: spec),
              runs:
                  stem == 'p_medium_light' && spec.id == 'us_passport' ? 3 : 1);
          final dn = '${stem}_${spec.id}_digital.jpg',
              sn = '${stem}_${spec.id}_sheet.jpg';
          writeOut('id_photo', dn, o.digitalJpeg);
          writeOut('id_photo', sn, o.printSheetJpeg);
          row.addAll({
            'digital_w': o.digitalWidth,
            'digital_h': o.digitalHeight,
            'digital_bytes': o.digitalJpeg.length,
            'sheet_photos': o.photosOnSheet,
            'make_ms': ms,
            'digital_file': dn,
            'sheet_file': sn,
            'warnings': [...c.warnings, ...o.warnings].join(' | ')
          });
        }
        csv.add(row);
      }
    }
    csv.save();
  });

  test('13 straighten (Perspective)', () async {
    final csv = Csv('perspective', 'perspective',
        ['input', 'out_w', 'out_h', 'median_ms', 'result', 'file']);
    for (var i = 1; i <= 3; i++) {
      final t = (readJson('photo_doc/docphoto_$i.truth.json') as Map)['corners']
          as List;
      final corners = [
        for (final p in t)
          Pt((p[0] as num).toDouble(), (p[1] as num).toDouble())
      ];
      final bytes = corpus('photo_doc/docphoto_$i.jpg');
      final (out, ms) = await timed(() => Perspective.warp(bytes, corners));
      final d = img.decodeJpg(out)!;
      writeOut('perspective', 'docphoto_$i.jpg', out);
      csv.add({
        'input': 'docphoto_$i',
        'out_w': d.width,
        'out_h': d.height,
        'median_ms': ms,
        'result': 'ok',
        'file': 'docphoto_$i.jpg'
      });
    }
    final bytes = corpus('photo_doc/docphoto_1.jpg');
    final invalid = {
      'crossed': [
        const Pt(900, 520),
        const Pt(3250, 2750),
        const Pt(3050, 700),
        const Pt(700, 2600)
      ],
      'tiny': [
        const Pt(100, 100),
        const Pt(150, 100),
        const Pt(150, 150),
        const Pt(100, 150)
      ],
      'outside': [
        const Pt(-500, 520),
        const Pt(3050, 700),
        const Pt(3250, 2750),
        const Pt(700, 2600)
      ],
      'collinear': [
        const Pt(100, 100),
        const Pt(2000, 100),
        const Pt(3900, 100),
        const Pt(100, 2900)
      ],
    };
    for (final e in invalid.entries) {
      final r = await robust(
          'perspective', e.key, () => Perspective.warp(bytes, e.value));
      csv.add({
        'input': 'invalid_${e.key}',
        'result': '${r['outcome']}: ${r['detail']}',
        'median_ms': r['ms']
      });
    }
    csv.save();
  });

  test('12 remove background (Cutout with GT / rembg masks)', () async {
    final m = manifest();
    final csv = Csv('cutout', 'cutout', [
      'input',
      'mask_source',
      'background',
      'out_bytes',
      'subject_share',
      'ms',
      'file'
    ]);
    for (final e in m.entries.where((e) => e.key.startsWith('cutout/'))) {
      final stem = e.key.split('/').last.split('.').first;
      final bytes = corpus(e.key);
      final sources = <String, String>{
        'gt': corpusPath('cutout/${stem}_mask.png'),
        'rembg':
            '$repoRoot/build/benchmark/cutout/rembg_masks/${stem}_rembg.png',
      };
      for (final s in sources.entries) {
        if (!File(s.value).existsSync()) continue;
        final mk = img.decodePng(File(s.value).readAsBytesSync())!;
        final g = mk.convert(numChannels: 1);
        final mask = <double>[for (final p in g) p.r / 255.0];
        for (final bg in [
          CutoutBackground.transparent,
          CutoutBackground.white
        ]) {
          final sw = Stopwatch()..start();
          final r = await Cutout.apply(
              imageBytes: bytes,
              mask: mask,
              maskWidth: g.width,
              maskHeight: g.height,
              background: bg);
          final name =
              '${stem}_${s.key}_${bg.name}.${r.mime == 'image/png' ? 'png' : 'jpg'}';
          writeOut('cutout', name, r.bytes);
          csv.add({
            'input': stem,
            'mask_source': s.key,
            'background': bg.name,
            'out_bytes': r.bytes.length,
            'subject_share': r.subjectShare.toStringAsFixed(4),
            'ms': sw.elapsedMilliseconds,
            'file': name
          });
        }
      }
    }
    csv.save();
  });

  test('14 signature cleaner + studio presets', () async {
    final csv = Csv('signature', 'signature', [
      'input',
      'ink_x',
      'ink_y',
      'ink_w',
      'ink_h',
      'clean_ms',
      'out_bytes',
      'out_w',
      'out_h',
      'quality',
      'compliance_all_passed',
      'compliance',
      'clean_file',
      'out_file'
    ]);
    const sigPreset = PortalPreset(
        presetId: 'custom_signature',
        category: 'Custom',
        portalName: 'Custom size',
        slotName: 'Signature cleaner',
        docFormat: 'JPG',
        targetWidthPx: 140,
        targetHeightPx: 60,
        targetDpi: 200,
        minSizeKb: 10,
        maxSizeKb: 20,
        requiresWhiteBgClean: true);
    for (var i = 1; i <= 3; i++) {
      final bytes = corpus('signature/signature_$i.jpg');
      final src = img.decodeJpg(bytes)!;
      final sw = Stopwatch()..start();
      final cleaned = ImageQuality.cleanDocument(src);
      final ms = sw.elapsedMilliseconds;
      final b = ImageQuality.inkBounds(cleaned);
      writeOut(
          'signature', 'signature_${i}_cleaned.png', img.encodePng(cleaned));
      final r = await ShrinkEngine.shrinkImage(ShrinkRequest(
          sourceBytes: bytes,
          targetWidth: 140,
          targetHeight: 60,
          minKb: 10,
          maxKb: 20,
          targetDpi: 200,
          cleanWhitePaper: true,
          fitMode: FitMode.contain));
      writeOut('signature', 'signature_${i}_out.jpg', r.outputBytes);
      final rep = ComplianceChecker.check(sigPreset, r.outputBytes);
      csv.add({
        'input': 'signature_$i',
        'ink_x': b?.x,
        'ink_y': b?.y,
        'ink_w': b?.w,
        'ink_h': b?.h,
        'clean_ms': ms,
        'out_bytes': r.outputBytes.length,
        'out_w': r.width,
        'out_h': r.height,
        'quality': r.appliedQuality,
        'compliance_all_passed': rep.allPassed,
        'compliance': rep.checks
            .map((c) => '${c.label}=${c.value}[${c.passed}]')
            .join('; '),
        'clean_file': 'signature_${i}_cleaned.png',
        'out_file': 'signature_${i}_out.jpg'
      });
    }
    csv.save();

    // Every shipped preset, run like the Studio editor does.
    final presets = [
      for (final j in jsonDecode(
          File('$repoRoot/assets/presets/portal_specs_v1.json')
              .readAsStringSync()) as List)
        PortalPreset.fromJson((j as Map).cast<String, dynamic>())
    ];
    final photo = corpus('portrait/p_medium_light.jpg');
    final sig = corpus('signature/signature_1.jpg');
    final scanPages = [
      for (var i = 1; i <= 2; i++) corpus('scan/scan_5/page_0$i.jpg')
    ];
    final pcsv = Csv('presets', 'presets', [
      'preset_id',
      'format',
      'w',
      'h',
      'dpi',
      'min_kb',
      'max_kb',
      'input',
      'out_bytes',
      'out_w',
      'out_h',
      'all_passed',
      'failed_checks',
      'ms'
    ]);
    for (final p in presets) {
      final sw = Stopwatch()..start();
      Uint8List out;
      int? w, h;
      String input;
      try {
        if (p.docFormat.toUpperCase() == 'PDF') {
          input = 'scan_5 p1-2';
          final r = await PdfShrinker.shrinkPagesToPdf(PdfShrinkRequest(
              pageImagesBytes: scanPages,
              minKb: p.minSizeKb,
              maxKb: p.maxSizeKb,
              targetDpi: p.targetDpi));
          out = r.pdfBytes;
        } else {
          final isSig = p.requiresWhiteBgClean;
          input = isSig ? 'signature_1' : 'p_medium_light';
          final r = await ShrinkEngine.shrinkImage(ShrinkRequest(
              sourceBytes: isSig ? sig : photo,
              targetWidth: p.targetWidthPx,
              targetHeight: p.targetHeightPx,
              minKb: p.minSizeKb,
              maxKb: p.maxSizeKb,
              targetDpi: p.targetDpi,
              cleanWhitePaper: isSig,
              slateName: p.requiresNameDopSlate ? 'BENCH USER' : null,
              slateDate: p.requiresNameDopSlate ? '21/11/2026' : null,
              fitMode: p.flexibleSize
                  ? FitMode.keepShape
                  : (isSig ? FitMode.contain : FitMode.cover)));
          out = r.outputBytes;
          w = r.width;
          h = r.height;
        }
        final rep = ComplianceChecker.check(p, out);
        pcsv.add({
          'preset_id': p.presetId,
          'format': p.docFormat,
          'w': p.targetWidthPx,
          'h': p.targetHeightPx,
          'dpi': p.targetDpi,
          'min_kb': p.minSizeKb,
          'max_kb': p.maxSizeKb,
          'input': input,
          'out_bytes': out.length,
          'out_w': w,
          'out_h': h,
          'all_passed': rep.allPassed,
          'failed_checks': rep.checks
              .where((c) => c.passed == false)
              .map((c) => '${c.label}=${c.value}')
              .join('; '),
          'ms': sw.elapsedMilliseconds
        });
      } catch (e) {
        pcsv.add({
          'preset_id': p.presetId,
          'format': p.docFormat,
          'all_passed': false,
          'failed_checks': 'ERROR $e'
        });
      }
    }
    pcsv.save();
  });

  test('15 robustness: photo tools on bad files', () async {
    final csv = Csv('robustness', 'robustness_photo',
        ['tool', 'input', 'outcome', 'type', 'detail', 'ms']);
    final jpg = corpus('image/progressive.jpg');
    final bad = {
      'truncated_jpeg': Uint8List.fromList(jpg.sublist(0, jpg.length ~/ 3)),
      'pdf_as_image': corpus('pdf/vec_1_a4.pdf'),
      'random_bytes':
          Uint8List.fromList(List.generate(5000, (i) => (i * 7919) % 256)),
      'empty': Uint8List(0),
    };
    for (final e in bad.entries) {
      final b = e.value, n = e.key;
      csv.add(await robust('ImageConverter.convert', n,
          () => ImageConverter.convert(bytes: b, name: 'x.jpg')));
      csv.add(await robust(
          'ShrinkEngine(keepShape)',
          n,
          () => ShrinkEngine.shrinkImage(ShrinkRequest(
              sourceBytes: b,
              targetWidth: 3000,
              targetHeight: 3000,
              minKb: 10,
              maxKb: 50,
              fitMode: FitMode.keepShape))));
      csv.add(await robust(
          'IdPhotoMaker.make',
          n,
          () => IdPhotoMaker.make(
              sourceBytes: b,
              crop: const IdCrop(0, 0, 100, 100),
              spec: IdPhotoSpecs.all.first)));
      csv.add(await robust('Perspective.warp', n,
          () => Perspective.warp(b, Perspective.defaultCorners(1000, 1000))));
      csv.add(await robust(
          'Cutout.apply',
          n,
          () => Cutout.apply(
              imageBytes: b, mask: [1.0], maskWidth: 1, maskHeight: 1)));
      csv.add(await robust('imagesToPdf', n, () => PdfTools.imagesToPdf([b])));
    }
    csv.save();
  });
}
