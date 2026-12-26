import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import '../../core/pdf/pdf_tools.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/image_quality.dart';
import 'stamp_renderer.dart';
import 'tool_output_screen.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/job_gate.dart';
import 'widgets/tool_common.dart';

/// A stamp placed on a page. Position and width are fractions of the page;
/// the height follows from the stamp's own shape.
class PlacedStamp {
  final int page;
  final StampImage image;
  double left, top, width;
  PlacedStamp(this.page, this.image,
      {this.left = 0.3, this.top = 0.4, this.width = 0.35});

  double heightFor(double pageAspect) => width * pageAspect / image.aspect;

  PageStamp toPageStamp(double pageAspect) => PageStamp(
        pageIndex: page,
        png: image.png,
        left: left,
        top: top,
        width: width,
        height: heightFor(pageAspect),
      );
}

/// Add a signature, text, date or tick to any PDF page.
class FillSignScreen extends StatefulWidget {
  /// Starts with this PDF loaded (share intake and tests).
  final PickedFile? initialFile;
  const FillSignScreen({super.key, this.initialFile});

  @override
  State<FillSignScreen> createState() => _FillSignScreenState();
}

class _FillSignScreenState extends State<FillSignScreen> {
  static List<List<Offset>>? _lastSavedStrokes;

  PickedFile? _file;
  List<({double width, double height})> _sizes = [];
  int _page = 0;
  final Map<int, Uint8List> _renders = {};
  final List<PlacedStamp> _stamps = [];
  final List<PlacedStamp> _redoStamps = [];
  PlacedStamp? _selected;
  Color _ink = StampRenderer.ink;
  bool _zoomMode = false;
  bool _drawMode = false;
  bool _highlighter = false;
  final List<List<Offset>> _drawStrokes = [];
  bool _busy = false;
  bool _picking = false;

  void _err(String m) => showToolSnack(context, m, error: true);

  @override
  void initState() {
    super.initState();
    _loadSavedSignature();
    final f = widget.initialFile;
    if (f != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load([f]));
    }
  }

  Future<File> _signatureFile() async => File(
      '${(await getApplicationDocumentsDirectory()).path}${Platform.pathSeparator}saved_signature.json');

  Future<void> _loadSavedSignature() async {
    if (_lastSavedStrokes != null) return;
    try {
      final f = await _signatureFile();
      if (!await f.exists()) return;
      final raw = jsonDecode(await f.readAsString());
      if (raw is! Map) return;
      final strokesRaw = raw['strokes'];
      if (strokesRaw is! List) return;
      final loaded = <List<Offset>>[
        for (final s in strokesRaw)
          if (s is List)
            [
              for (final p in s)
                if (p is List && p.length >= 2)
                  Offset((p[0] as num).toDouble(), (p[1] as num).toDouble()),
            ],
      ];
      if (loaded.any((s) => s.length >= 2)) {
        _lastSavedStrokes = loaded;
        final inkVal = raw['ink'];
        if (inkVal is int) _ink = Color(inkVal);
        if (mounted) setState(() {});
      }
    } catch (_) {}
  }

  Future<void> _persistSignature(List<List<Offset>> strokes, Color ink) async {
    try {
      final f = await _signatureFile();
      await f.writeAsString(jsonEncode({
        'ink': ink.toARGB32(),
        'strokes': [
          for (final s in strokes)
            [
              for (final p in s) [p.dx, p.dy],
            ],
        ],
      }));
    } catch (_) {}
  }

  Future<void> _pick() async {
    if (_picking || _busy) return;
    _picking = true;
    try {
      final picked = await ToolPickers.pdfs(context, onError: _err);
      await _load(picked);
    } finally {
      _picking = false;
    }
  }

  @visibleForTesting
  Future<void> loadForTest(List<PickedFile> picked) => _load(picked);

  Future<void> _load(List<PickedFile> picked) async {
    if (!mounted || picked.isEmpty) return;
    try {
      final sizes = await PdfTools.pageSizes(picked.first.bytes);
      if (!mounted) return;
      setState(() {
        _file = picked.first;
        _sizes = sizes;
        _page = 0;
        _renders.clear();
        _stamps.clear();
        _redoStamps.clear();
        _drawStrokes.clear();
        _drawMode = false;
        _zoomMode = false;
        _selected = null;
      });
      await _render(0);
    } on PdfToolException catch (e) {
      _err(e.message);
    }
  }

  Future<void> _render(int page) async {
    final f = _file;
    if (f == null || _renders.containsKey(page)) return;
    try {
      final png = await PdfTools.thumbnail(f.bytes, page, maxSide: 1400);
      if (mounted) setState(() => _renders[page] = png);
    } on PdfToolException catch (e) {
      _err(e.message);
    }
  }

  double get _pageAspect =>
      _sizes.isEmpty ? 1 : _sizes[_page].width / _sizes[_page].height;

  void _place(StampImage image, {double width = 0.35}) {
    final s = PlacedStamp(_page, image, width: width);
    // Keep it on the page.
    s.top = (0.45 - s.heightFor(_pageAspect) / 2).clamp(0.0, 1.0);
    setState(() {
      _redoStamps.clear();
      _stamps.add(s);
      _selected = s;
    });
  }

  Future<void> _addSignature() async {
    final res = await showDialog<({List<List<Offset>> strokes, Color ink})>(
        context: context, builder: (_) => _SignaturePad(initialInk: _ink));
    if (res == null) return;
    final sigImg = await StampRenderer.signature(res.strokes, color: res.ink);
    if (sigImg == null) {
      _err('Draw your signature first.');
      return;
    }
    _ink = res.ink;
    _lastSavedStrokes = [
      for (final s in res.strokes) [...s]
    ];
    _persistSignature(_lastSavedStrokes!, _ink);
    _place(sigImg, width: 0.32);
  }

  Future<void> _reuseLastSignature() async {
    final saved = _lastSavedStrokes;
    if (saved == null) return;
    final sigImg = await StampRenderer.signature(saved, color: _ink);
    if (sigImg != null) _place(sigImg, width: 0.32);
  }

  Future<void> _addImageSignature() async {
    if (_picking || _busy) return;
    _picking = true;
    try {
      final picked =
          await ToolPickers.images(context, multiple: false, onError: _err);
      if (picked.isEmpty || !mounted) return;
      final srcBytes = picked.first.bytes;
      final res = await Isolate.run(() {
        final decoded = img.decodeImage(srcBytes);
        if (decoded == null) return null;
        final cleaned = ImageQuality.cleanDocument(decoded);
        final rgba = img.Image(
            width: cleaned.width, height: cleaned.height, numChannels: 4);
        for (var y = 0; y < cleaned.height; y++) {
          for (var x = 0; x < cleaned.width; x++) {
            final p = cleaned.getPixel(x, y);
            final lum = (p.r * 299 + p.g * 587 + p.b * 114) ~/ 1000;
            if (lum > 225) {
              rgba.setPixelRgba(x, y, 0, 0, 0, 0);
            } else {
              rgba.setPixelRgba(
                  x, y, p.r.round(), p.g.round(), p.b.round(), 255);
            }
          }
        }
        return (
          Uint8List.fromList(img.encodePng(rgba)),
          rgba.width,
          rgba.height,
        );
      });
      if (!mounted) return;
      if (res == null) {
        _err('This image could not be read.');
        return;
      }
      _place(StampImage(res.$1, res.$2, res.$3), width: 0.32);
    } finally {
      _picking = false;
    }
  }

  Future<void> _addText() async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add text'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
              hintText: 'Name, initials, address…',
              border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Add')),
        ],
      ),
    );
    ctrl.dispose();
    if (text == null || text.isEmpty) return;
    _place(await StampRenderer.text(text, color: _ink), width: 0.3);
  }

  Future<void> _addDate() async {
    final locale = ui.PlatformDispatcher.instance.locale;
    _place(await StampRenderer.text(StampRenderer.today(locale), color: _ink),
        width: 0.22);
  }

  Future<void> _addCheck() async =>
      _place(await StampRenderer.check(color: _ink), width: 0.05);

  void _undo() {
    if (_stamps.isEmpty) return;
    setState(() {
      final last = _stamps.removeLast();
      _redoStamps.add(last);
      if (identical(_selected, last)) _selected = null;
    });
  }

  void _redo() {
    if (_redoStamps.isEmpty) return;
    setState(() {
      final item = _redoStamps.removeLast();
      _stamps.add(item);
      _selected = item;
      if (item.page != _page) {
        _page = item.page;
        _render(_page);
      }
    });
  }

  Future<void> _commitDrawing() async {
    if (_drawStrokes.isEmpty) {
      setState(() => _drawMode = false);
      return;
    }
    final pts = [for (final s in _drawStrokes) ...s];
    if (pts.length < 2) {
      setState(() {
        _drawStrokes.clear();
        _drawMode = false;
      });
      return;
    }
    var minX = pts.first.dx, maxX = minX, minY = pts.first.dy, maxY = minY;
    for (final p in pts) {
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    const padSpace = 500.0;
    final scaled = [
      for (final s in _drawStrokes)
        [
          for (final p in s)
            Offset(p.dx * padSpace, p.dy * padSpace / _pageAspect),
        ],
    ];
    final color = _highlighter ? const Color(0x88FACC15) : _ink;
    final strokeW = _highlighter ? 18.0 : 4.0;
    final imgStamp = await StampRenderer.signature(scaled,
        color: color, strokeWidth: strokeW);
    if (!mounted) return;
    if (imgStamp != null) {
      final widthFrac = (maxX - minX).clamp(0.05, 0.98);
      final s = PlacedStamp(
        _page,
        imgStamp,
        left: minX.clamp(0.0, 1.0 - widthFrac),
        top: minY.clamp(0.0, 1.0),
        width: widthFrac,
      );
      setState(() {
        _redoStamps.clear();
        _stamps.add(s);
        _selected = s;
        _drawStrokes.clear();
        _drawMode = false;
      });
    } else {
      setState(() {
        _drawStrokes.clear();
        _drawMode = false;
      });
    }
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null || _stamps.isEmpty || _busy) return;
    setState(() => _busy = true);
    final pass = await JobGate.start(
      context,
      tool: ToolId.fillSign,
      inputKey: JobKey.of([f.bytes]),
      title: 'Saving your PDF',
      firstStage: 'Saving…',
      fileLabel: f.name,
      previewImage: null,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      final stamps = [
        for (final s in _stamps)
          s.toPageStamp(_sizes[s.page].width / _sizes[s.page].height)
      ];
      final signed = await PdfTools.overlayStamps(f.bytes, stamps);
      final out = signed.bytes;
      final pages = {for (final s in _stamps) s.page}.length;
      final base = f.name.toLowerCase().endsWith('.pdf')
          ? f.name.substring(0, f.name.length - 4)
          : f.name;
      if (!mounted) return;
      await pass.deliver(
        context,
        (_) => ToolOutputScreen(
          title: 'Signed PDF',
          summary:
              '${_stamps.length} item${_stamps.length == 1 ? '' : 's'} added on $pages page${pages == 1 ? '' : 's'}',
          outputs: [
            ToolOutput(
                '${base.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_')}_signed.pdf',
                out,
                'application/pdf'),
          ],
          warnings: [
            if (signed.flattened)
              'Pages you signed are saved as images, so their text can no longer be selected. Other pages are unchanged.',
          ],
        ),
      );
    } on PdfToolException catch (e) {
      _err(e.message);
    } catch (e) {
      _err('Could not save: $e');
    } finally {
      pass.end();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final f = _file;
    final render = _renders[_page];
    final hasUnsaved = _stamps.isNotEmpty || _drawStrokes.isNotEmpty;
    return PopScope(
      canPop: !hasUnsaved && !_busy,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _busy) return;
        final discard = await confirmDiscardChanges(
          context,
          message: 'Your placed signature and stamps will be lost.',
        );
        if (discard && context.mounted) Navigator.of(context).pop();
      },
      child: ToolScaffold(
        title: 'Fill & sign',
        primaryLabel: 'Save signed PDF',
        onPrimary: f != null && _stamps.isNotEmpty ? _save : null,
        busy: _busy,
        busyLabel: 'Saving…',
        hint: f == null
            ? 'Pick a PDF'
            : (_stamps.isEmpty ? 'Add a signature, text, date or tick' : null),
        children: [
          if (f == null)
            AddFilesButton(
              icon: Icons.draw_outlined,
              label: 'Pick a PDF to sign',
              caption: 'Add your signature, name, date or ticks.',
              onTap: _pick,
            )
          else ...[
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                ActionChip(
                    avatar: const Icon(Icons.gesture, size: 18),
                    label: const Text('Signature'),
                    onPressed: _addSignature),
                if (_lastSavedStrokes != null)
                  ActionChip(
                      avatar: const Icon(Icons.replay, size: 18),
                      label: const Text('Reuse last'),
                      onPressed: _reuseLastSignature),
                ActionChip(
                    avatar: const Icon(Icons.image_outlined, size: 18),
                    label: const Text('Sign photo'),
                    onPressed: _addImageSignature),
                ActionChip(
                    avatar: const Icon(Icons.text_fields, size: 18),
                    label: const Text('Text'),
                    onPressed: _addText),
                ActionChip(
                    avatar: const Icon(Icons.today_outlined, size: 18),
                    label: const Text('Date'),
                    onPressed: _addDate),
                ActionChip(
                    avatar: const Icon(Icons.check, size: 18),
                    label: const Text('Tick'),
                    onPressed: _addCheck),
                FilterChip(
                  avatar: Icon(
                    _drawMode
                        ? Icons.check_circle_outline
                        : Icons.edit_outlined,
                    size: 18,
                  ),
                  label: Text(_drawMode ? 'Done ink' : 'Draw ink'),
                  selected: _drawMode,
                  onSelected: (v) async {
                    if (v) {
                      setState(() {
                        _drawMode = true;
                        _zoomMode = false;
                        _selected = null;
                      });
                    } else {
                      await _commitDrawing();
                    }
                  },
                ),
                if (_drawMode) ...[
                  ChoiceChip(
                    label: const Text('Pen'),
                    selected: !_highlighter,
                    onSelected: (_) => setState(() => _highlighter = false),
                  ),
                  ChoiceChip(
                    label: const Text('Highlight'),
                    selected: _highlighter,
                    onSelected: (_) => setState(() => _highlighter = true),
                  ),
                  if (_drawStrokes.isNotEmpty)
                    ActionChip(
                      avatar: const Icon(Icons.backspace_outlined, size: 18),
                      label: const Text('Undo stroke'),
                      onPressed: () =>
                          setState(() => _drawStrokes.removeLast()),
                    ),
                ],
                FilterChip(
                  avatar: const Icon(Icons.zoom_in, size: 18),
                  label: Text(_zoomMode ? 'Done zoom' : 'Zoom'),
                  selected: _zoomMode,
                  onSelected: (v) async {
                    if (v && _drawMode) await _commitDrawing();
                    if (mounted) setState(() => _zoomMode = v);
                  },
                ),
              ],
            ),
            if (_stamps.isNotEmpty || _redoStamps.isNotEmpty) ...[
              const SizedBox(height: Space.xs),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Undo stamp',
                    onPressed: _stamps.isNotEmpty ? _undo : null,
                    icon: const Icon(Icons.undo),
                  ),
                  IconButton(
                    tooltip: 'Redo stamp',
                    onPressed: _redoStamps.isNotEmpty ? _redo : null,
                    icon: const Icon(Icons.redo),
                  ),
                  const SizedBox(width: Space.xs),
                  Expanded(
                    child: Text(
                      _drawMode
                          ? 'Draw ${_highlighter ? 'highlight' : 'pen ink'} on page, then tap Done ink'
                          : _zoomMode
                              ? 'Pinch to zoom, drag to pan page'
                              : '${_stamps.length} item${_stamps.length == 1 ? '' : 's'} placed',
                      style: AppText.caption.copyWith(color: c.mutedInk),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: Space.sm),
            if (render == null)
              const Padding(
                padding: EdgeInsets.all(Space.xxl),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_zoomMode)
              InteractiveViewer(
                minScale: 1.0,
                maxScale: 4.0,
                child: _PageCanvas(
                  render: render,
                  pageAspect: _pageAspect,
                  stamps: [
                    for (final s in _stamps)
                      if (s.page == _page) s
                  ],
                  selected: _selected,
                  onSelect: (s) => setState(() => _selected = s),
                  onChanged: () => setState(() {}),
                  interactive: false,
                ),
              )
            else
              _PageCanvas(
                render: render,
                pageAspect: _pageAspect,
                stamps: [
                  for (final s in _stamps)
                    if (s.page == _page) s
                ],
                selected: _selected,
                onSelect: (s) => setState(() => _selected = s),
                onChanged: () => setState(() {}),
                interactive: !_drawMode,
                drawMode: _drawMode,
                drawColor: _highlighter ? const Color(0x88FACC15) : _ink,
                drawStrokeWidth: _highlighter ? 12.0 : 3.0,
                drawStrokes: _drawStrokes,
                onDrawStart: (p) => setState(() => _drawStrokes.add([p])),
                onDrawUpdate: (p) => setState(() {
                  if (_drawStrokes.isNotEmpty) _drawStrokes.last.add(p);
                }),
              ),
            if (_selected != null && _selected!.page == _page) ...[
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  Text('Size',
                      style: AppText.caption.copyWith(color: c.mutedInk)),
                  Expanded(
                    child: Slider(
                      value: _selected!.width.clamp(0.03, 0.9),
                      min: 0.03,
                      max: 0.9,
                      label: 'Size',
                      onChanged: (v) => setState(() => _selected!.width = v),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Delete selected item',
                    icon: Icon(Icons.delete_outline, color: c.danger),
                    onPressed: () => setState(() {
                      final removed = _selected;
                      if (removed != null && _stamps.remove(removed)) {
                        _redoStamps.add(removed);
                      }
                      _selected = null;
                    }),
                  ),
                ],
              ),
            ],
            const SizedBox(height: Space.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  tooltip: 'Previous page',
                  onPressed: _page > 0
                      ? () {
                          setState(() {
                            _page--;
                            _selected = null;
                          });
                          _render(_page);
                        }
                      : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Builder(builder: (context) {
                    final onThisPage =
                        _stamps.where((s) => s.page == _page).length;
                    return Text(
                      onThisPage > 0
                          ? 'Page ${_page + 1} of ${_sizes.length} · $onThisPage item${onThisPage == 1 ? '' : 's'}'
                          : 'Page ${_page + 1} of ${_sizes.length}',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong.copyWith(color: c.ink),
                    );
                  }),
                ),
                IconButton(
                  tooltip: 'Next page',
                  onPressed: _page < _sizes.length - 1
                      ? () {
                          setState(() {
                            _page++;
                            _selected = null;
                          });
                          _render(_page);
                        }
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            TextButton.icon(
                onPressed: _pick,
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Use a different PDF')),
          ],
        ],
      ),
    );
  }
}

/// The page with draggable stamps on top.
class _PageCanvas extends StatelessWidget {
  final Uint8List render;
  final double pageAspect;
  final List<PlacedStamp> stamps;
  final PlacedStamp? selected;
  final ValueChanged<PlacedStamp?> onSelect;
  final VoidCallback onChanged;
  final bool interactive;
  final bool drawMode;
  final Color drawColor;
  final double drawStrokeWidth;
  final List<List<Offset>> drawStrokes;
  final ValueChanged<Offset>? onDrawStart;
  final ValueChanged<Offset>? onDrawUpdate;

  const _PageCanvas({
    required this.render,
    required this.pageAspect,
    required this.stamps,
    required this.selected,
    required this.onSelect,
    required this.onChanged,
    this.interactive = true,
    this.drawMode = false,
    this.drawColor = StampRenderer.ink,
    this.drawStrokeWidth = 3.0,
    this.drawStrokes = const [],
    this.onDrawStart,
    this.onDrawUpdate,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      final h = w / pageAspect;
      Offset norm(Offset local) => Offset(
          (local.dx / w).clamp(0.0, 1.0), (local.dy / h).clamp(0.0, 1.0));
      return Container(
        decoration: BoxDecoration(border: c.cardBorder()),
        child: SizedBox(
          width: w,
          height: h,
          child: GestureDetector(
            onPanStart: drawMode && onDrawStart != null
                ? (d) => onDrawStart!(norm(d.localPosition))
                : null,
            onPanUpdate: drawMode && onDrawUpdate != null
                ? (d) => onDrawUpdate!(norm(d.localPosition))
                : null,
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    excludeFromSemantics: true,
                    onTap: drawMode || selected == null
                        ? null
                        : () => onSelect(null),
                    child: RepaintBoundary(
                      child: Image.memory(render,
                          fit: BoxFit.fill, gaplessPlayback: true),
                    ),
                  ),
                ),
                for (final s in stamps)
                  Positioned(
                    left: s.left * w,
                    top: s.top * h,
                    width: math.max(48.0, s.width * w),
                    height: math.max(48.0, s.heightFor(pageAspect) * h),
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: interactive ? () => onSelect(s) : null,
                      onPanStart: interactive ? (_) => onSelect(s) : null,
                      onPanUpdate: interactive
                          ? (d) {
                              s.left = (s.left + d.delta.dx / w)
                                  .clamp(0.0, 1 - s.width);
                              s.top = (s.top + d.delta.dy / h).clamp(
                                  0.0,
                                  (1 - s.heightFor(pageAspect))
                                      .clamp(0.0, 1.0));
                              onChanged();
                            }
                          : null,
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: SizedBox(
                          width: s.width * w,
                          height: s.heightFor(pageAspect) * h,
                          child: Container(
                            decoration: BoxDecoration(
                              border: identical(s, selected)
                                  ? Border.all(color: c.primary, width: 2)
                                  : null,
                            ),
                            child: Image.memory(s.image.png,
                                fit: BoxFit.fill, gaplessPlayback: true),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (interactive && selected != null)
                  () {
                    final sel = selected!;
                    final selH = sel.heightFor(pageAspect);
                    return Positioned(
                      left: ((sel.left + sel.width) * w - 24)
                          .clamp(0.0, math.max(0.0, w - 48)),
                      top: ((sel.top + selH) * h - 24)
                          .clamp(0.0, math.max(0.0, h - 48)),
                      width: 48,
                      height: 48,
                      child: Semantics(
                        label: 'Resize selected item',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanUpdate: (d) {
                            sel.width = (sel.width + d.delta.dx / w)
                                .clamp(0.03, (0.9 - sel.left).clamp(0.03, 0.9));
                            onChanged();
                          },
                          child: Center(
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                color: c.primary,
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: c.onPrimary, width: 2),
                              ),
                              child: Icon(Icons.open_in_full,
                                  size: 12, color: c.onPrimary),
                            ),
                          ),
                        ),
                      ),
                    );
                  }(),
                if (drawStrokes.isNotEmpty)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _NormalizedInkPainter(
                          strokes: drawStrokes,
                          color: drawColor,
                          strokeWidth: drawStrokeWidth,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

class _NormalizedInkPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final Color color;
  final double strokeWidth;
  const _NormalizedInkPainter({
    required this.strokes,
    required this.color,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final s in strokes) {
      if (s.length < 2) continue;
      final path = Path()
        ..moveTo(s.first.dx * size.width, s.first.dy * size.height);
      for (final q in s.skip(1)) {
        path.lineTo(q.dx * size.width, q.dy * size.height);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_NormalizedInkPainter old) => true;
}

/// Draw-with-your-finger signature pad.
class _SignaturePad extends StatefulWidget {
  final Color initialInk;
  const _SignaturePad({this.initialInk = StampRenderer.ink});

  @override
  State<_SignaturePad> createState() => _SignaturePadState();
}

class _SignaturePadState extends State<_SignaturePad> {
  final List<List<Offset>> _strokes = [];
  late Color _ink = widget.initialInk;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return AlertDialog(
      title: const Text('Draw your signature'),
      contentPadding:
          const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, 0),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: SizedBox(
              width: double.maxFinite,
              height: 180,
              child: ClipRRect(
                borderRadius: Radii.mdAll,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: c.border),
                    borderRadius: Radii.mdAll,
                  ),
                  child: ClipRect(
                    child: GestureDetector(
                      onPanStart: (d) =>
                          setState(() => _strokes.add([d.localPosition])),
                      onPanUpdate: (d) =>
                          setState(() => _strokes.last.add(d.localPosition)),
                      child: CustomPaint(
                        painter: _PadPainter(_strokes, _ink),
                        size: Size.infinite,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            children: [
              ChoiceChip(
                label: const Text('Blue ink'),
                selected: _ink == StampRenderer.ink,
                onSelected: (_) => setState(() => _ink = StampRenderer.ink),
              ),
              ChoiceChip(
                label: const Text('Black ink'),
                selected: _ink == Colors.black,
                onSelected: (_) => setState(() => _ink = Colors.black),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: _strokes.isEmpty ? null : () => setState(_strokes.clear),
            child: const Text('Clear')),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: _strokes.isEmpty
                ? null
                : () => Navigator.pop(context, (strokes: _strokes, ink: _ink)),
            child: const Text('Use')),
      ],
    );
  }
}

class _PadPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final Color ink;
  _PadPainter(this.strokes, this.ink);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = ink
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final s in strokes) {
      if (s.isEmpty) continue;
      if (s.length == 1) {
        canvas.drawCircle(s.first, 1.5, p..style = PaintingStyle.fill);
        p.style = PaintingStyle.stroke;
        continue;
      }
      final path = Path()..moveTo(s.first.dx, s.first.dy);
      for (final q in s.skip(1)) {
        path.lineTo(q.dx, q.dy);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_PadPainter old) => true;
}
