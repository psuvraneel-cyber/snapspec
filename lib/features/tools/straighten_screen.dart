import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../../core/photo/perspective.dart';
import '../../core/photo/prepare.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/image_quality.dart';
import 'tool_output_screen.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/job_gate.dart';
import 'widgets/tool_common.dart';

/// Optional "scanner look" after straightening (top-level for the isolate).
Future<Uint8List> cleanPaperJpeg(Uint8List jpg) => Isolate.run(() {
      final d = img.decodeJpg(jpg)!;
      final clean = ImageQuality.cleanDocument(d);
      return Uint8List.fromList(img.encodeJpg(clean, quality: 90));
    });

Future<(Uint8List, int, int)?> _rotateJpeg90(Uint8List jpg) => Isolate.run(() {
      final d = img.decodeJpg(jpg);
      if (d == null) return null;
      final rot = img.copyRotate(d, angle: 90);
      return (
        Uint8List.fromList(img.encodeJpg(rot, quality: 92)),
        rot.width,
        rot.height
      );
    });

/// Mark the four corners of a photographed page; get it back flat.
class StraightenScreen extends StatefulWidget {
  final PickedFile? initialPhoto;
  const StraightenScreen({super.key, this.initialPhoto});

  @override
  State<StraightenScreen> createState() => _StraightenScreenState();
}

class _StraightenScreenState extends State<StraightenScreen> {
  Uint8List? _photo;
  String _name = 'photo';
  int _w = 0, _h = 0;
  List<Pt> _corners = [];
  bool _clean = true;
  bool _busy = false;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    final p = widget.initialPhoto;
    if (p != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load([p]));
    }
  }

  void _err(String m) => showToolSnack(context, m, error: true);

  Future<void> _pick() async {
    if (_picking || _busy) return;
    _picking = true;
    try {
      await _load(
          await ToolPickers.images(context, multiple: false, onError: _err));
    } finally {
      _picking = false;
    }
  }

  Future<void> _load(List<PickedFile> picked) async {
    if (!mounted || picked.isEmpty) return;
    final prepared = await prepareJpeg(picked.first.bytes);
    if (!mounted) return;
    if (prepared == null) {
      _err('This photo could not be read.');
      return;
    }
    final (bytes, w, h) = prepared;
    final detected = await Perspective.detectCornersFromBytes(bytes);
    if (!mounted) return;
    setState(() {
      _photo = bytes;
      _name = picked.first.name;
      _w = w;
      _h = h;
      _corners = detected ?? Perspective.defaultCorners(w, h);
    });
  }

  Future<void> _autoDetect() async {
    final p = _photo;
    if (p == null || _busy) return;
    final detected = await Perspective.detectCornersFromBytes(p);
    if (!mounted) return;
    if (detected == null) {
      showToolSnack(context, 'Could not find clearer edges; adjust by hand.');
      return;
    }
    setState(() => _corners = detected);
  }

  Future<void> _rotate90() async {
    final p = _photo;
    if (p == null || _busy) return;
    setState(() => _busy = true);
    try {
      final rot = await _rotateJpeg90(p);
      if (rot == null || !mounted) return;
      final (bytes, w, h) = rot;
      final detected = await Perspective.detectCornersFromBytes(bytes);
      if (!mounted) return;
      setState(() {
        _photo = bytes;
        _w = w;
        _h = h;
        _corners = detected ?? Perspective.defaultCorners(w, h);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? get _problem =>
      _photo == null ? null : Perspective.validate(_corners, _w, _h);

  Future<void> _run() async {
    final p = _photo;
    if (p == null || _problem != null || _busy) return;
    setState(() => _busy = true);
    final pass = await JobGate.start(
      context,
      tool: ToolId.straighten,
      inputKey: JobKey.of([p]),
      title: 'Straightening your photo',
      firstStage: 'Straightening…',
      fileLabel: _name,
      previewImage: p,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      var jpg = await Perspective.warp(p, _corners);
      if (_clean) jpg = await cleanPaperJpeg(jpg);
      final base = _name.contains('.')
          ? _name.substring(0, _name.lastIndexOf('.'))
          : _name;
      if (!mounted) return;
      await pass.deliver(
        context,
        (_) => ToolOutputScreen(
          title: 'Straightened',
          summary: 'Page straightened${_clean ? ' and cleaned' : ''}',
          outputs: [
            ToolOutput(
                '${base.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_')}_straight.jpg',
                jpg,
                'image/jpeg'),
          ],
        ),
      );
    } on PerspectiveException catch (e) {
      _err(e.message);
    } catch (e) {
      _err('Could not straighten: $e');
    } finally {
      pass.end();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ToolScaffold(
      title: 'Straighten a photo',
      primaryLabel: 'Straighten',
      onPrimary: _photo != null && _problem == null ? _run : null,
      busy: _busy,
      busyLabel: 'Straightening…',
      hint: _photo == null ? 'Add a photo of a page' : _problem,
      children: [
        if (_photo == null)
          AddFilesButton(
            icon: Icons.crop_rotate,
            label: 'Add a photo of a page',
            caption: 'Drag the four corners onto the page edges.',
            onTap: _pick,
          )
        else ...[
          ToolCard(
            title: 'Drag the corners to the page',
            children: [
              _CornerEditor(
                photo: _photo!,
                imageWidth: _w,
                imageHeight: _h,
                corners: _corners,
                onChanged: (c) => setState(() => _corners = c),
              ),
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.auto_fix_high, size: 18),
                    label: const Text('Auto-detect'),
                    onPressed: _busy ? null : _autoDetect,
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.rotate_right, size: 18),
                    label: const Text('Rotate 90°'),
                    onPressed: _busy ? null : _rotate90,
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.restart_alt, size: 18),
                    label: const Text('Reset corners'),
                    onPressed: _busy
                        ? null
                        : () => setState(() =>
                            _corners = Perspective.defaultCorners(_w, _h)),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Scanner look'),
                subtitle: const Text('White paper, no shadows'),
                value: _clean,
                onChanged: (v) => setState(() => _clean = v),
              ),
              TextButton.icon(
                onPressed: _pick,
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Use a different photo'),
              ),
            ],
          ),
          Text('Tip: the Scan document tool finds the corners for you.',
              style: AppText.caption.copyWith(color: c.mutedInk)),
        ],
      ],
    );
  }
}

class _CornerEditor extends StatefulWidget {
  final Uint8List photo;
  final int imageWidth, imageHeight;
  final List<Pt> corners;
  final ValueChanged<List<Pt>> onChanged;

  const _CornerEditor({
    required this.photo,
    required this.imageWidth,
    required this.imageHeight,
    required this.corners,
    required this.onChanged,
  });

  @override
  State<_CornerEditor> createState() => _CornerEditorState();
}

class _CornerEditorState extends State<_CornerEditor> {
  static const _labels = [
    'Top left',
    'Top right',
    'Bottom right',
    'Bottom left'
  ];

  int? _activeCorner;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final maxPreviewH =
        (MediaQuery.sizeOf(context).height * 0.48).clamp(220.0, 440.0);
    return LayoutBuilder(builder: (context, box) {
      final scale = math.min(
          box.maxWidth / widget.imageWidth, maxPreviewH / widget.imageHeight);
      final w = widget.imageWidth * scale, h = widget.imageHeight * scale;
      final activePt =
          _activeCorner == null ? null : widget.corners[_activeCorner!];
      final loupeOnRight = activePt != null && activePt.x * scale < w * 0.5;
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
                    widget.photo,
                    fit: BoxFit.fill,
                    cacheHeight: 1320,
                    gaplessPlayback: true,
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _QuadPainter([
                      for (final p in widget.corners)
                        Offset(p.x * scale, p.y * scale)
                    ], c.primary),
                  ),
                ),
              ),
              if (activePt != null)
                Positioned(
                  top: 8,
                  left: loupeOnRight ? null : 8,
                  right: loupeOnRight ? 8 : null,
                  child: IgnorePointer(
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.surface,
                        border: Border.all(color: c.primary, width: 2.5),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        children: [
                          Positioned(
                            left: 36 - activePt.x * scale * 2.0,
                            top: 36 - activePt.y * scale * 2.0,
                            width: w * 2.0,
                            height: h * 2.0,
                            child: Image.memory(
                              widget.photo,
                              fit: BoxFit.fill,
                              cacheHeight: 1600,
                              gaplessPlayback: true,
                            ),
                          ),
                          Center(
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: c.primary, width: 1.5),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              for (var i = 0; i < 4; i++)
                Positioned(
                  left: widget.corners[i].x * scale - 24,
                  top: widget.corners[i].y * scale - 24,
                  width: 48,
                  height: 48,
                  child: Semantics(
                    label: '${_labels[i]} corner',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (_) => setState(() => _activeCorner = i),
                      onPanEnd: (_) => setState(() => _activeCorner = null),
                      onPanCancel: () => setState(() => _activeCorner = null),
                      onPanUpdate: (d) {
                        final next = [...widget.corners];
                        next[i] = Pt(
                          (widget.corners[i].x + d.delta.dx / scale)
                              .clamp(0.0, widget.imageWidth.toDouble()),
                          (widget.corners[i].y + d.delta.dy / scale)
                              .clamp(0.0, widget.imageHeight.toDouble()),
                        );
                        widget.onChanged(next);
                      },
                      child: Center(
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: c.primary.withValues(alpha: 0.85),
                            shape: BoxShape.circle,
                            border: Border.all(color: c.onPrimary, width: 2),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    });
  }
}

class _QuadPainter extends CustomPainter {
  final List<Offset> pts;
  final Color color;
  _QuadPainter(this.pts, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addPolygon(pts, true);
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_QuadPainter old) => true;
}
