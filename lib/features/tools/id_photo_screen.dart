import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/legal.dart';
import '../../core/photo/id_photo.dart';
import '../../core/photo/prepare.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import 'tool_output_screen.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/job_gate.dart';
import 'widgets/tool_common.dart';

/// Guesses the head from a face found by ML Kit: the face box runs roughly
/// from the forehead to the chin, so the top of the head sits a bit above.
HeadPosition headFromFaceBox(
    {required double left,
    required double top,
    required double width,
    required double height,
    double? contourTop}) {
  final chin = top + height;
  final forehead = contourTop ?? top;
  final headTop =
      forehead - (chin - forehead) * (contourTop == null ? 0.28 : 0.18);
  return HeadPosition(
      topY: math.max(0, headTop), chinY: chin, centerX: left + width / 2);
}

class IdPhotoScreen extends StatefulWidget {
  /// Starts with this photo loaded (tests).
  final PickedFile? initialPhoto;
  const IdPhotoScreen({super.key, this.initialPhoto});

  @override
  State<IdPhotoScreen> createState() => _IdPhotoScreenState();
}

class _IdPhotoScreenState extends State<IdPhotoScreen> {
  IdPhotoSpec _spec = IdPhotoSpecs.all.first;
  Uint8List? _photo; // EXIF-free JPEG, orientation already applied
  int _w = 0, _h = 0;
  HeadPosition? _head;
  HeadPosition? _detectedHead;
  double? _tiltDeg;
  bool _busy = false;
  bool _picking = false;
  String _stage = '';
  bool _faceFound = false;

  void _err(String m) => showToolSnack(context, m, error: true);

  @override
  void initState() {
    super.initState();
    final p = widget.initialPhoto;
    if (p != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load([p]));
    }
  }

  Future<void> _pick() async {
    if (_picking || _busy) return;
    _picking = true;
    try {
      final picked =
          await ToolPickers.images(context, multiple: false, onError: _err);
      await _load(picked);
    } finally {
      _picking = false;
    }
  }

  Future<void> _load(List<PickedFile> picked) async {
    if (!mounted || picked.isEmpty) return;
    setState(() {
      _busy = true;
      _stage = 'Finding your face…';
    });
    try {
      final prepared = await prepareJpeg(picked.first.bytes);
      if (prepared == null) {
        _err('This photo could not be read.');
        return;
      }
      final (bytes, w, h) = prepared;
      final detected = await _detect(bytes, w, h);
      if (!mounted) return;
      final fallback =
          HeadPosition(topY: h * 0.22, chinY: h * 0.6, centerX: w / 2);
      setState(() {
        _photo = bytes;
        _w = w;
        _h = h;
        _faceFound = detected != null;
        _detectedHead = detected?.head;
        _tiltDeg = detected?.tiltDeg;
        _head = detected?.head ?? fallback;
      });
      if (detected == null) {
        _err(
            'No face found. Move the lines to the top of your head and your chin.');
      }
    } catch (e) {
      _err('Could not open the photo: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<({HeadPosition head, double? tiltDeg})?> _detect(
      Uint8List jpeg, int w, int h) async {
    try {
      return await _detectUnsafe(jpeg);
    } catch (_) {
      return null; // no face detector (tests) or it failed: place by hand
    }
  }

  Future<({HeadPosition head, double? tiltDeg})?> _detectUnsafe(
      Uint8List jpeg) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/snapspec_face.jpg');
    await file.writeAsBytes(jpeg, flush: true);
    final detector = FaceDetector(
        options: FaceDetectorOptions(
            enableContours: true, performanceMode: FaceDetectorMode.accurate));
    try {
      final faces =
          await detector.processImage(InputImage.fromFilePath(file.path));
      if (faces.isEmpty) return null;
      if (faces.length > 1 && mounted) {
        _err('More than one face found. Only one person can be in the photo.');
      }
      faces.sort((a, b) => (b.boundingBox.width * b.boundingBox.height)
          .compareTo(a.boundingBox.width * a.boundingBox.height));
      final f = faces.first;
      final oval = f.contours[FaceContourType.face]?.points;
      final contourTop = oval == null || oval.isEmpty
          ? null
          : oval.map((p) => p.y).reduce(math.min).toDouble();
      final pos = headFromFaceBox(
        left: f.boundingBox.left,
        top: f.boundingBox.top,
        width: f.boundingBox.width,
        height: f.boundingBox.height,
        contourTop: contourTop,
      );
      return (head: pos, tiltDeg: f.headEulerAngleZ);
    } catch (_) {
      return null; // the user can still place the lines by hand
    } finally {
      await detector.close();
      try {
        await file.delete();
      } catch (_) {
        // Temporary file; the OS clears the cache too.
      }
    }
  }

  IdCropResult? get _crop {
    final h = _head;
    if (_photo == null || h == null) return null;
    return IdPhotoMaker.computeCrop(
        imageWidth: _w, imageHeight: _h, head: h, spec: _spec);
  }

  Future<void> _make() async {
    final crop = _crop;
    final photo = _photo;
    if (crop == null || photo == null || !crop.ok || _busy) return;
    setState(() {
      _busy = true;
      _stage = 'Making your photos…';
    });
    final pass = await JobGate.start(
      context,
      tool: ToolId.passportPhoto,
      inputKey: JobKey.of([photo]),
      title: 'Making your photos',
      firstStage: _stage,
      fileLabel: null,
      previewImage: photo,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      final out = await IdPhotoMaker.make(
          sourceBytes: photo, crop: crop.crop, spec: _spec);
      if (!mounted) return;
      final warnings = [
        ...crop.warnings,
        ...out.warnings,
        if (_spec.note != null) _spec.note!,
        'Check the photo against the official rules before you use it: ${_spec.sourceUrl}',
      ];
      await pass.deliver(
        context,
        (_) => ToolOutputScreen(
          title: '${_spec.country} photo',
          summary:
              '${_spec.document}: digital ${out.digitalWidth} × ${out.digitalHeight} px + ${out.photosOnSheet} on a 6 × 4 in print',
          outputs: [
            ToolOutput('${_spec.id}_photo.jpg', out.digitalJpeg, 'image/jpeg'),
            ToolOutput('${_spec.id}_print_6x4in.jpg', out.printSheetJpeg,
                'image/jpeg'),
          ],
          warnings: warnings,
        ),
      );
    } catch (e) {
      _err('Could not make the photo: $e');
    } finally {
      pass.end();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final crop = _crop;
    final headPct = crop == null ? null : _head!.height / crop.crop.height;
    return ToolScaffold(
      title: 'Passport & visa photo',
      primaryLabel: 'Make photos',
      onPrimary: crop != null && crop.ok ? _make : null,
      busy: _busy,
      busyLabel: _stage,
      hint: _photo == null
          ? 'Add a photo'
          : (crop != null && !crop.ok ? crop.problems.first : null),
      children: [
        ToolCard(
          title: 'Country and document',
          children: [
            DropdownButtonFormField<String>(
              initialValue: _spec.id,
              isExpanded: true,
              decoration: const InputDecoration(border: OutlineInputBorder()),
              items: [
                for (final s in IdPhotoSpecs.all)
                  DropdownMenuItem(value: s.id, child: Text(s.label)),
              ],
              onChanged: (id) =>
                  setState(() => _spec = IdPhotoSpecs.byId(id ?? _spec.id)),
            ),
            const SizedBox(height: Space.sm),
            Text(
              '${_spec.sizeLabel} · head ${_fmtMm(_spec.headMinMm)}–${_fmtMm(_spec.headMaxMm)} mm · ${_spec.background} background',
              style: AppText.caption.copyWith(color: c.mutedInk),
            ),
          ],
        ),
        if (_photo == null)
          AddFilesButton(
            icon: Icons.face_retouching_natural_outlined,
            label: 'Take or pick a photo',
            caption:
                'Face the camera, plain light wall behind you, no glasses, even light.',
            onTap: _pick,
          )
        else ...[
          ToolCard(
            title: 'Line up your head',
            children: [
              Text(
                _faceFound
                    ? 'Drag the lines to the very top of your head (not your hair) and your chin.'
                    : 'Drag the lines to the top of your head and your chin.',
                style: AppText.caption.copyWith(color: c.mutedInk),
              ),
              const SizedBox(height: Space.sm),
              _GuideEditor(
                photo: _photo!,
                imageWidth: _w,
                imageHeight: _h,
                head: _head!,
                crop: crop!.crop,
                onChanged: (h) => setState(() => _head = h),
              ),
              if (_tiltDeg != null && _tiltDeg!.abs() > 5.0) ...[
                const SizedBox(height: Space.sm),
                Row(
                  children: [
                    Icon(Icons.warning_amber_rounded,
                        color: c.warning, size: 18),
                    const SizedBox(width: Space.xs),
                    Expanded(
                      child: Text(
                        'Head appears tilted (${_tiltDeg!.abs().toStringAsFixed(0)}°). Keep face straight for passport approval.',
                        style: AppText.caption.copyWith(color: c.warning),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  Icon(crop.ok ? Icons.check_circle : Icons.error_outline,
                      color: crop.ok ? c.verified : c.warning, size: 18),
                  const SizedBox(width: Space.xs),
                  Expanded(
                    child: Text(
                      crop.ok
                          ? 'Head will be ${(headPct! * _spec.heightMm).toStringAsFixed(1)} mm – inside the official ${_fmtMm(_spec.headMinMm)}–${_fmtMm(_spec.headMaxMm)} mm.'
                          : crop.problems.first,
                      style: AppText.caption.copyWith(color: c.ink),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.xs),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.xs,
                children: [
                  TextButton.icon(
                    onPressed: _pick,
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Use a different photo'),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      final resetPos = _detectedHead ??
                          HeadPosition(
                              topY: _h * 0.22,
                              chinY: _h * 0.6,
                              centerX: _w / 2);
                      setState(() => _head = resetPos);
                    },
                    icon: const Icon(Icons.center_focus_strong_outlined),
                    label: const Text('Reset guides'),
                  ),
                ],
              ),
            ],
          ),
        ],
        Text(
          'SnapSpec only crops and resizes. It never edits your face or background, because passport offices reject altered photos. ${Legal.shortDisclaimer}',
          style: AppText.caption.copyWith(color: c.mutedInk),
        ),
      ],
    );
  }

  static String _fmtMm(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}

/// Photo with the crop frame and two draggable guide lines.
class _GuideEditor extends StatelessWidget {
  final Uint8List photo;
  final int imageWidth, imageHeight;
  final HeadPosition head;
  final IdCrop crop;
  final ValueChanged<HeadPosition> onChanged;

  const _GuideEditor({
    required this.photo,
    required this.imageWidth,
    required this.imageHeight,
    required this.head,
    required this.crop,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final maxPreviewH =
        (MediaQuery.sizeOf(context).height * 0.48).clamp(220.0, 420.0);
    return LayoutBuilder(builder: (context, box) {
      final maxW = box.maxWidth;
      final scale = math.min(maxW / imageWidth, maxPreviewH / imageHeight);
      final w = imageWidth * scale, h = imageHeight * scale;
      double toImg(double v) => v / scale;

      Widget line(double y, String label, void Function(double) move) {
        final pct = (y / imageHeight * 100).round().clamp(0, 100);
        return Positioned(
          left: 0,
          width: w,
          top: y * scale - 24,
          height: 48, // touch target
          child: Semantics(
            label: label,
            value: '$pct%',
            increasedValue: '${(pct - 1).clamp(0, 100)}%',
            decreasedValue: '${(pct + 1).clamp(0, 100)}%',
            slider: true,
            onIncrease: () => move(-6.0),
            onDecrease: () => move(6.0),
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onVerticalDragUpdate: (d) => move(d.delta.dy),
              child: Center(
                child: Row(
                  children: [
                    Expanded(child: Container(height: 2, color: c.primary)),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: Space.sm, vertical: 2),
                      decoration: BoxDecoration(
                          color: c.primary, borderRadius: Radii.smAll),
                      child: Text(label,
                          style: AppText.caption.copyWith(color: c.onPrimary)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      return Center(
        child: SizedBox(
          width: w,
          height: h,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: Image.memory(
                    photo,
                    fit: BoxFit.fill,
                    cacheHeight: 1260,
                    gaplessPlayback: true,
                  ),
                ),
              ),
              // Crop frame.
              Positioned(
                left: crop.left * scale,
                top: crop.top * scale,
                width: crop.width * scale,
                height: crop.height * scale,
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: c.verified, width: 2),
                    ),
                  ),
                ),
              ),
              // Drag sideways anywhere on the photo to centre the head.
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragUpdate: (d) {
                    final x = (head.centerX + toImg(d.delta.dx))
                        .clamp(0.0, imageWidth.toDouble())
                        .toDouble();
                    onChanged(HeadPosition(
                        topY: head.topY, chinY: head.chinY, centerX: x));
                  },
                ),
              ),
              line(head.topY, 'Top of head', (dy) {
                final t = (head.topY + toImg(dy))
                    .clamp(0.0, head.chinY - 10)
                    .toDouble();
                onChanged(HeadPosition(
                    topY: t, chinY: head.chinY, centerX: head.centerX));
              }),
              line(head.chinY, 'Chin', (dy) {
                final ch = (head.chinY + toImg(dy))
                    .clamp(head.topY + 10, imageHeight.toDouble())
                    .toDouble();
                onChanged(HeadPosition(
                    topY: head.topY, chinY: ch, centerX: head.centerX));
              }),
            ],
          ),
        ),
      );
    });
  }
}
