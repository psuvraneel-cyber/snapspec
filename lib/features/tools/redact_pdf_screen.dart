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
  final TextEditingController _searchCtrl = TextEditingController();
  Offset? _dragStart, _dragNow;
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
      setState(() {
        for (final h in hits) {
          _boxes.add(RedactBox(
            h.page,
            h.left.clamp(0.0, 1.0),
            h.top.clamp(0.0, 1.0),
            (h.right - h.left).clamp(0.01, 1.0),
            (h.bottom - h.top).clamp(0.005, 1.0),
          ));
        }
        _page = hits.first.page;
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

  /// Adds a box from two points given as page fractions (for tests too).
  void addBox(Offset a, Offset b) {
    final l = a.dx < b.dx ? a.dx : b.dx, t = a.dy < b.dy ? a.dy : b.dy;
    final w = (a.dx - b.dx).abs(), h = (a.dy - b.dy).abs();
    if (w < 0.01 || h < 0.005) return; // a tap, not a box
    setState(() => _boxes.add(RedactBox(_page, l.clamp(0.0, 1.0),
        t.clamp(0.0, 1.0), w.clamp(0.0, 1.0 - l), h.clamp(0.0, 1.0 - t))));
  }

  void _go(int page) {
    setState(() => _page = page);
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
    return ToolScaffold(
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
                  decoration: const InputDecoration(
                    labelText: 'Search & black out text',
                    hintText: 'Account no., email, phone…',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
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
                  'Drag across anything to hide · ${_boxes.length} mark${_boxes.length == 1 ? '' : 's'} total',
                  style: AppText.caption.copyWith(color: c.mutedInk),
                ),
              ),
              TextButton(onPressed: _pick, child: const Text('Change PDF')),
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
              return Container(
                decoration: BoxDecoration(border: c.cardBorder()),
                child: SizedBox(
                  width: w,
                  height: h,
                  child: GestureDetector(
                    onPanStart: (d) => setState(() {
                      _dragStart = frac(d.localPosition);
                      _dragNow = _dragStart;
                    }),
                    onPanUpdate: (d) =>
                        setState(() => _dragNow = frac(d.localPosition)),
                    onPanEnd: (_) {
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
                      for (final b in onPage)
                        Positioned(
                          left: b.left * w,
                          top: b.top * h,
                          width: b.width * w,
                          height: b.height * h,
                          child: const ColoredBox(color: Colors.black),
                        ),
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
              Text('Page ${_page + 1} of ${_sizes.length}',
                  style: AppText.bodyStrong.copyWith(color: c.ink)),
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
                if (onPage.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => setState(() => _boxes.remove(onPage.last)),
                    icon: const Icon(Icons.undo),
                    label: const Text('Undo last box on this page'),
                  ),
                if (_boxes.length > 1)
                  TextButton.icon(
                    onPressed: () => setState(_boxes.clear),
                    icon: Icon(Icons.delete_sweep_outlined, color: c.danger),
                    label: Text('Clear all (${_boxes.length})',
                        style: TextStyle(color: c.danger)),
                  ),
              ],
            ),
        ],
      ],
    );
  }
}
