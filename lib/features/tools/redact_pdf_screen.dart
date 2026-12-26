import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/pdf/pdf_tools.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import 'stamp_renderer.dart';
import 'tool_output_screen.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/job_gate.dart';
import 'widgets/tool_common.dart';

/// A black box on a page, as fractions of the page.
class RedactBox {
  final int page;
  final double left, top, width, height;
  const RedactBox(this.page, this.left, this.top, this.width, this.height);

  RedactBox copyWith({
    int? page,
    double? left,
    double? top,
    double? width,
    double? height,
  }) =>
      RedactBox(
        page ?? this.page,
        left ?? this.left,
        top ?? this.top,
        width ?? this.width,
        height ?? this.height,
      );
}

/// Black out information. Redacted pages are rebuilt as images, so the
/// hidden text is really removed, not just covered.
class RedactPdfScreen extends StatefulWidget {
  final PickedFile? initialFile;
  const RedactPdfScreen({super.key, this.initialFile});

  @override
  State<RedactPdfScreen> createState() => _RedactPdfScreenState();
}

class _RedactPdfScreenState extends State<RedactPdfScreen> {
  PickedFile? _file;
  List<({double width, double height})> _sizes = [];
  int _page = 0;
  final Map<int, Uint8List> _renders = {};
  final List<RedactBox> _boxes = [];
  final List<List<RedactBox>> _undoStack = [];
  final List<List<RedactBox>> _redoStack = [];
  final TextEditingController _searchCtrl = TextEditingController();
  Offset? _dragStart, _dragNow;
  RedactBox? _selectedBox;
  bool _boxDragUndoSaved = false;
  bool _zoomMode = false;
  bool _busy = false;
  bool _picking = false;
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    final f = widget.initialFile;
    if (f != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load([f]));
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _err(String m) => showToolSnack(context, m, error: true);

  Future<void> _pick() async {
    if (_picking || _busy) return;
    _picking = true;
    try {
      await _load(await ToolPickers.pdfs(context, onError: _err));
    } finally {
      _picking = false;
    }
  }

  Future<void> _searchAndMark() async {
    final f = _file;
    final query = _searchCtrl.text.trim();
    if (f == null || query.isEmpty || _searching || _busy) return;
    setState(() => _searching = true);
    try {
      final hits = await PdfTools.findTextRects(f.bytes, query);
      if (!mounted) return;
      if (hits.isEmpty) {
        showToolSnack(
          context,
          'No matching text found. Drag across scanned areas to black them out.',
        );
        return;
      }
      _pushUndo();
      setState(() {
        for (final h in hits) {
          final left = h.left.clamp(0.0, 1.0);
          final top = h.top.clamp(0.0, 1.0);
          final width = (h.right.clamp(0.0, 1.0) - left).clamp(0.0, 1.0);
          final height = (h.bottom.clamp(0.0, 1.0) - top).clamp(0.0, 1.0);
          if (width < 0.005 || height < 0.003) continue;
          _boxes.add(RedactBox(
            h.page,
            left,
            top,
            width,
            height,
          ));
        }
        _page = hits.first.page;
        _selectedBox = null;
      });
      await _render(hits.first.page);
      if (!mounted) return;
      final hitPages = {for (final h in hits) h.page}.length;
      showToolSnack(
        context,
        'Marked ${hits.length} match${hits.length == 1 ? '' : 'es'} across $hitPages page${hitPages == 1 ? '' : 's'}.',
      );
    } on PdfToolException catch (e) {
      _err(e.message);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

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
        _boxes.clear();
        _undoStack.clear();
        _redoStack.clear();
        _selectedBox = null;
      });
      await _render(0);
    } on PdfToolException catch (e) {
      _err(e.message);
    }
  }

  void _pushUndo() {
    _undoStack.add(List.of(_boxes));
    _redoStack.clear();
  }

  void _undoMark() {
    if (_undoStack.isEmpty) return;
    setState(() {
      _redoStack.add(List.of(_boxes));
      _boxes
        ..clear()
        ..addAll(_undoStack.removeLast());
      if (_selectedBox != null && !_boxes.contains(_selectedBox)) {
        _selectedBox = null;
      }
    });
  }

  void _redoMark() {
    if (_redoStack.isEmpty) return;
    setState(() {
      _undoStack.add(List.of(_boxes));
      _boxes
        ..clear()
        ..addAll(_redoStack.removeLast());
      if (_selectedBox != null && !_boxes.contains(_selectedBox)) {
        _selectedBox = null;
      }
    });
  }

  void _replaceBox(RedactBox oldBox, RedactBox nextBox) {
    final idx = _boxes.indexOf(oldBox);
    if (idx < 0) return;
    setState(() {
      _boxes[idx] = nextBox;
      if (identical(_selectedBox, oldBox)) _selectedBox = nextBox;
    });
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

  /// Adds a box from two points given as page fractions (for tests too).
  void addBox(Offset a, Offset b) {
    final ax = a.dx.clamp(0.0, 1.0), ay = a.dy.clamp(0.0, 1.0);
    final bx = b.dx.clamp(0.0, 1.0), by = b.dy.clamp(0.0, 1.0);
    final l = ax < bx ? ax : bx, t = ay < by ? ay : by;
    final w = (ax - bx).abs(), h = (ay - by).abs();
    if (w < 0.01 || h < 0.005) return; // a tap, not a box
    _pushUndo();
    setState(() => _boxes.add(
        RedactBox(_page, l, t, w.clamp(0.0, 1.0 - l), h.clamp(0.0, 1.0 - t))));
  }

  void _go(int page) {
    setState(() {
      _page = page;
      _selectedBox = null;
    });
    _render(page);
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null || _boxes.isEmpty || _busy) return;
    setState(() => _busy = true);
    final pass = await JobGate.start(
      context,
      tool: ToolId.redact,
      inputKey: JobKey.of([f.bytes]),
      title: 'Redacting your PDF',
      firstStage: 'Redacting…',
      fileLabel: f.name,
      previewImage: null,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      final black = await StampRenderer.blackBox();
      final out = await PdfTools.stampPages(f.bytes, [
        for (final b in _boxes)
          PageStamp(
              pageIndex: b.page,
              png: black.png,
              left: b.left,
              top: b.top,
              width: b.width,
              height: b.height),
      ]);
      final pages = {for (final b in _boxes) b.page}.length;
      final base = f.name.toLowerCase().endsWith('.pdf')
          ? f.name.substring(0, f.name.length - 4)
          : f.name;
      if (!mounted) return;
      await pass.deliver(
        context,
        (_) => ToolOutputScreen(
          title: 'Redacted PDF',
          summary:
              '${_boxes.length} area${_boxes.length == 1 ? '' : 's'} blacked out on $pages page${pages == 1 ? '' : 's'}',
          outputs: [
            ToolOutput(
                '${base.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_')}_redacted.pdf',
                out,
                'application/pdf'),
          ],
          warnings: const [
            'Redacted pages are saved as images, so the hidden text is permanently removed. Check the result before you share it.',
          ],
        ),
      );
    } on PdfToolException catch (e) {
      _err(e.message);
    } catch (e) {
      _err('Could not redact: $e');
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
    final aspect =
        _sizes.isEmpty ? 1.0 : _sizes[_page].width / _sizes[_page].height;
    final onPage = [
      for (final b in _boxes)
        if (b.page == _page) b
    ];
    final hasUnsaved = _boxes.isNotEmpty;
    return PopScope(
      canPop: !hasUnsaved && !_busy,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _busy) return;
        final discard = await confirmDiscardChanges(
          context,
          message: 'Your redaction boxes will be lost.',
        );
        if (discard && context.mounted) Navigator.of(context).pop();
      },
      child: ToolScaffold(
        title: 'Redact PDF',
        primaryLabel: 'Save redacted PDF',
        onPrimary: f != null && _boxes.isNotEmpty ? _save : null,
        busy: _busy,
        busyLabel: 'Redacting…',
        hint: f == null
            ? 'Pick a PDF'
            : (_boxes.isEmpty ? 'Drag across text to black it out' : null),
        children: [
          if (f == null)
            AddFilesButton(
              icon: Icons.format_strikethrough,
              label: 'Pick a PDF',
              caption:
                  'Black out account numbers, addresses or anything private.',
              onTap: _pick,
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _searchAndMark(),
                    decoration: InputDecoration(
                      labelText: 'Search & black out text',
                      hintText: 'Account no., email, phone…',
                      isDense: true,
                      border: const OutlineInputBorder(),
                      suffixIcon: _searchCtrl.text.isNotEmpty
                          ? IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.clear),
                              onPressed: () =>
                                  setState(() => _searchCtrl.clear()),
                            )
                          : null,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: Space.sm),
                FilledButton(
                  onPressed: _searching ? null : _searchAndMark,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: c.onPrimary,
                    minimumSize: const Size(88, 48),
                  ),
                  child: Text(_searching ? 'Finding…' : 'Mark all'),
                ),
              ],
            ),
            const SizedBox(height: Space.sm),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _zoomMode
                        ? 'Pinch to zoom, drag to pan page'
                        : 'Drag across anything to hide · ${_boxes.length} mark${_boxes.length == 1 ? '' : 's'} total',
                    style: AppText.caption.copyWith(color: c.mutedInk),
                  ),
                ),
                TextButton(onPressed: _pick, child: const Text('Change PDF')),
              ],
            ),
            Wrap(
              spacing: Space.xs,
              runSpacing: Space.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_undoStack.isNotEmpty || _redoStack.isNotEmpty) ...[
                  IconButton(
                    tooltip: 'Undo mark',
                    onPressed: _undoStack.isNotEmpty ? _undoMark : null,
                    icon: const Icon(Icons.undo),
                  ),
                  IconButton(
                    tooltip: 'Redo mark',
                    onPressed: _redoStack.isNotEmpty ? _redoMark : null,
                    icon: const Icon(Icons.redo),
                  ),
                ],
                FilterChip(
                  avatar: const Icon(Icons.zoom_in, size: 18),
                  label: Text(_zoomMode ? 'Done zoom' : 'Zoom'),
                  selected: _zoomMode,
                  onSelected: (v) => setState(() => _zoomMode = v),
                ),
              ],
            ),
            const SizedBox(height: Space.xs),
            if (render == null)
              const Padding(
                padding: EdgeInsets.all(Space.xxl),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              LayoutBuilder(builder: (context, box) {
                final w = box.maxWidth, h = w / aspect;
                Offset frac(Offset p) => Offset(p.dx / w, p.dy / h);
                final Widget canvas = Container(
                  decoration: BoxDecoration(border: c.cardBorder()),
                  child: SizedBox(
                    width: w,
                    height: h,
                    child: GestureDetector(
                      onTap: _zoomMode || _selectedBox == null
                          ? null
                          : () => setState(() => _selectedBox = null),
                      onPanStart: _zoomMode
                          ? null
                          : (d) => setState(() {
                                _selectedBox = null;
                                _dragStart = frac(d.localPosition);
                                _dragNow = _dragStart;
                              }),
                      onPanUpdate: _zoomMode
                          ? null
                          : (d) =>
                              setState(() => _dragNow = frac(d.localPosition)),
                      onPanEnd: _zoomMode
                          ? null
                          : (_) {
                              final a = _dragStart, b = _dragNow;
                              setState(() => _dragStart = _dragNow = null);
                              if (a != null && b != null) addBox(a, b);
                            },
                      child: Stack(children: [
                        Positioned.fill(
                            child: RepaintBoundary(
                          child: Image.memory(render,
                              fit: BoxFit.fill, gaplessPlayback: true),
                        )),
                        for (final (i, b) in onPage.indexed)
                          Positioned(
                            key: ValueKey('redact-mark-$i'),
                            left: b.left * w,
                            top: b.top * h,
                            width: math.max(48.0, b.width * w),
                            height: math.max(48.0, b.height * h),
                            child: Semantics(
                              label: 'Redaction mark',
                              button: true,
                              container: true,
                              selected: identical(_selectedBox, b),
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: _zoomMode
                                    ? null
                                    : () => setState(() => _selectedBox =
                                        identical(_selectedBox, b) ? null : b),
                                onPanStart:
                                    _zoomMode || !identical(_selectedBox, b)
                                        ? null
                                        : (_) {
                                            _boxDragUndoSaved = false;
                                          },
                                onPanUpdate: _zoomMode ||
                                        !identical(_selectedBox, b)
                                    ? null
                                    : (d) {
                                        if (!_boxDragUndoSaved) {
                                          _pushUndo();
                                          _boxDragUndoSaved = true;
                                        }
                                        final nextLeft =
                                            (b.left + d.delta.dx / w)
                                                .clamp(0.0, 1.0 - b.width);
                                        final nextTop = (b.top + d.delta.dy / h)
                                            .clamp(0.0, 1.0 - b.height);
                                        _replaceBox(
                                          b,
                                          b.copyWith(
                                              left: nextLeft, top: nextTop),
                                        );
                                      },
                                child: Align(
                                  alignment: Alignment.topLeft,
                                  child: SizedBox(
                                    width: b.width * w,
                                    height: b.height * h,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: Colors.black,
                                        border: identical(_selectedBox, b)
                                            ? Border.all(
                                                color: c.primary, width: 2.5)
                                            : null,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (!_zoomMode &&
                            _selectedBox != null &&
                            _selectedBox!.page == _page)
                          () {
                            final sel = _selectedBox!;
                            return Positioned(
                              left: ((sel.left + sel.width) * w - 24)
                                  .clamp(0.0, math.max(0.0, w - 48)),
                              top: ((sel.top + sel.height) * h - 24)
                                  .clamp(0.0, math.max(0.0, h - 48)),
                              width: 48,
                              height: 48,
                              child: Semantics(
                                label: 'Resize redaction mark',
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onPanStart: (_) {
                                    _boxDragUndoSaved = false;
                                  },
                                  onPanUpdate: (d) {
                                    if (!_boxDragUndoSaved) {
                                      _pushUndo();
                                      _boxDragUndoSaved = true;
                                    }
                                    final nextW = (sel.width + d.delta.dx / w)
                                        .clamp(0.02, 1.0 - sel.left);
                                    final nextH = (sel.height + d.delta.dy / h)
                                        .clamp(0.015, 1.0 - sel.top);
                                    _replaceBox(
                                      sel,
                                      sel.copyWith(width: nextW, height: nextH),
                                    );
                                  },
                                  child: Center(
                                    child: Container(
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        color: c.primary,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                            color: c.onPrimary, width: 2),
                                      ),
                                      child: Icon(Icons.open_in_full,
                                          size: 12, color: c.onPrimary),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }(),
                        if (_dragStart != null && _dragNow != null)
                          Positioned.fromRect(
                            rect: Rect.fromPoints(
                                Offset(_dragStart!.dx * w, _dragStart!.dy * h),
                                Offset(_dragNow!.dx * w, _dragNow!.dy * h)),
                            child: ColoredBox(
                                color: Colors.black.withValues(alpha: 0.5)),
                          ),
                      ]),
                    ),
                  ),
                );
                return _zoomMode
                    ? InteractiveViewer(
                        minScale: 1.0,
                        maxScale: 4.0,
                        child: canvas,
                      )
                    : canvas;
              }),
            const SizedBox(height: Space.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  tooltip: 'Previous page',
                  onPressed: _page > 0 ? () => _go(_page - 1) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    'Page ${_page + 1} of ${_sizes.length}',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyStrong.copyWith(color: c.ink),
                  ),
                ),
                IconButton(
                  tooltip: 'Next page',
                  onPressed:
                      _page < _sizes.length - 1 ? () => _go(_page + 1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            if (onPage.isNotEmpty || _boxes.isNotEmpty)
              Wrap(
                spacing: Space.sm,
                children: [
                  if (_selectedBox != null && _selectedBox!.page == _page)
                    TextButton.icon(
                      onPressed: () {
                        _pushUndo();
                        setState(() {
                          _boxes.remove(_selectedBox);
                          _selectedBox = null;
                        });
                      },
                      icon: Icon(Icons.delete_outline, color: c.danger),
                      label: Text('Remove selected mark',
                          style: TextStyle(color: c.danger)),
                    ),
                  if (onPage.isNotEmpty)
                    TextButton.icon(
                      onPressed: () {
                        _pushUndo();
                        setState(() {
                          final removed = onPage.last;
                          _boxes.remove(removed);
                          if (identical(_selectedBox, removed)) {
                            _selectedBox = null;
                          }
                        });
                      },
                      icon: const Icon(Icons.undo),
                      label: const Text('Undo last box on this page'),
                    ),
                  if (_boxes.length > 1)
                    TextButton.icon(
                      onPressed: () {
                        _pushUndo();
                        setState(() {
                          _boxes.clear();
                          _selectedBox = null;
                        });
                      },
                      icon: Icon(Icons.delete_sweep_outlined, color: c.danger),
                      label: Text('Clear all (${_boxes.length})',
                          style: TextStyle(color: c.danger)),
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}
