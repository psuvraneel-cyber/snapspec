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

  @override
  void initState() {
    super.initState();
    final p = widget.initialPhoto;
    if (p != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load([p]));
    }
  }

  void _err(String m) => showToolSnack(context, m, error: true);

  Future<void> _pick() async =>
      _load(await ToolPickers.images(context, multiple: false, onError: _err));

  Future<void> _load(List<PickedFile> picked) async {
    if (!mounted || picked.isEmpty) return;
    final prepared = await prepareJpeg(picked.first.bytes);
    if (!mounted) return;
    if (prepared == null) {
      _err('This photo could not be read.');
      return;
    }
    final (bytes, w, h) = prepared;
    setState(() {
      _photo = bytes;
      _name = picked.first.name;
      _w = w;
      _h = h;
      _corners = Perspective.defaultCorners(w, h);
    });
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

class _CornerEditor extends StatelessWidget {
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

  static const _labels = [
    'Top left',
    'Top right',
    'Bottom right',
    'Bottom left'
  ];

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return LayoutBuilder(builder: (context, box) {
      final scale = math.min(box.maxWidth / imageWidth, 440 / imageHeight);
      final w = imageWidth * scale, h = imageHeight * scale;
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
                    cacheHeight: 1320,
                    gaplessPlayback: true,
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _QuadPainter([
                      for (final p in corners) Offset(p.x * scale, p.y * scale)
                    ], c.primary),
                  ),
                ),
              ),
              for (var i = 0; i < 4; i++)
                Positioned(
                  left: corners[i].x * scale - 24,
                  top: corners[i].y * scale - 24,
                  width: 48,
                  height: 48,
                  child: Semantics(
                    label: '${_labels[i]} corner',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) {
                        final next = [...corners];
                        next[i] = Pt(
                          (corners[i].x + d.delta.dx / scale)
                              .clamp(0.0, imageWidth.toDouble()),
                          (corners[i].y + d.delta.dy / scale)
                              .clamp(0.0, imageHeight.toDouble()),
                        );
                        onChanged(next);
                      },
                      child: Center(
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: c.primary.withValues(alpha: 0.85),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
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
