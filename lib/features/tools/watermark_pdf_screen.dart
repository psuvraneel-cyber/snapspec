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

/// Add a diagonal watermark and/or page numbers to every page.
class WatermarkPdfScreen extends StatefulWidget {
  final PickedFile? initialFile;
  const WatermarkPdfScreen({super.key, this.initialFile});

  @override
  State<WatermarkPdfScreen> createState() => _WatermarkPdfScreenState();
}

class _WatermarkPdfScreenState extends State<WatermarkPdfScreen> {
  PickedFile? _file;
  List<({double width, double height})> _sizes = [];
  final _text = TextEditingController(text: 'COPY');
  bool _watermark = true;
  bool _tiled = false;
  Color _wmColor = Colors.black;
  bool _numbers = false;
  bool _ofTotal = true;
  double _opacity = 0.18;
  bool _busy = false;
  bool _picking = false;
  String _stage = '';

  static const _wmColors = [
    (color: Colors.black, label: 'Grey'),
    (color: Color(0xFF0F4C81), label: 'Blue'),
    (color: Color(0xFFB3261E), label: 'Red'),
  ];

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
    _text.dispose();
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

  Future<void> _load(List<PickedFile> picked) async {
    if (!mounted || picked.isEmpty) return;
    try {
      final sizes = await PdfTools.pageSizes(picked.first.bytes);
      if (!mounted) return;
      setState(() {
        _file = picked.first;
        _sizes = sizes;
      });
    } on PdfToolException catch (e) {
      _err(e.message);
    }
  }

  bool get _ready =>
      _file != null &&
      (_numbers || (_watermark && _text.text.trim().isNotEmpty));

  /// Watermark and numbers as page images (for scripts other than Latin).
  Future<List<PageStamp>> _imageStamps(String text) async {
    final stamps = <PageStamp>[];
    final total = _sizes.length;
    for (var i = 0; i < total; i++) {
      final aspect = _sizes[i].width / _sizes[i].height;
      if (text.isNotEmpty) {
        final wm = await StampRenderer.watermark(
          text,
          pageAspect: aspect,
          opacity: _opacity,
          color: _wmColor,
          tiled: _tiled,
        );
        stamps.add(PageStamp(
            pageIndex: i, png: wm.png, left: 0, top: 0, width: 1, height: 1));
      }
      if (_numbers) {
        final n =
            await StampRenderer.pageNumber(i + 1, total, ofTotal: _ofTotal);
        final width = _ofTotal ? 0.16 : 0.04;
        final height = width * aspect / n.aspect;
        stamps.add(PageStamp(
            pageIndex: i,
            png: n.png,
            left: (1 - width) / 2,
            top: 1 - height - 0.025,
            width: width,
            height: height));
      }
    }
    return stamps;
  }

  Future<void> _run() async {
    final f = _file;
    if (f == null || !_ready || _busy) return;
    setState(() {
      _busy = true;
      _stage =
          'Adding to ${_sizes.length} page${_sizes.length == 1 ? '' : 's'}…';
    });
    final pass = await JobGate.start(
      context,
      tool: ToolId.watermark,
      inputKey: JobKey.of([f.bytes]),
      title: 'Marking your PDF',
      firstStage: _stage,
      fileLabel: f.name,
      previewImage: null,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      final text = _watermark ? _text.text.trim() : '';
      // Latin diagonal grey text stays lightweight vector text; other
      // styles/scripts render clean transparent PNG overlays without
      // flattening the original text.
      final vector = !_tiled &&
          _wmColor == Colors.black &&
          PdfTools.vectorTextSupported(text);
      var flattened = false;
      final Uint8List out;
      if (vector) {
        out = await PdfTools.watermarkPages(f.bytes,
            watermark: text,
            opacity: _opacity,
            pageNumbers: _numbers,
            ofTotal: _ofTotal);
      } else {
        final r =
            await PdfTools.overlayStamps(f.bytes, await _imageStamps(text));
        out = r.bytes;
        flattened = r.flattened;
      }
      final base = f.name.toLowerCase().endsWith('.pdf')
          ? f.name.substring(0, f.name.length - 4)
          : f.name;
      if (!mounted) return;
      await pass.deliver(
        context,
        (_) => ToolOutputScreen(
          title: 'Watermarked PDF',
          summary: _numbers && _watermark && _text.text.trim().isNotEmpty
              ? 'Watermark and page numbers added'
              : (_numbers ? 'Page numbers added' : 'Watermark added'),
          outputs: [
            ToolOutput(
                '${base.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_')}_marked.pdf',
                out,
                'application/pdf'),
          ],
          warnings: [
            if (flattened)
              'Your PDF could not keep a separate text layer for this watermark, so pages were saved as images and text can\'t be selected. Keep your original.',
          ],
        ),
      );
    } on PdfToolException catch (e) {
      _err(e.message);
    } catch (e) {
      _err('Could not add the watermark: $e');
    } finally {
      pass.end();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final f = _file;
    return ToolScaffold(
      title: 'Watermark & page numbers',
      primaryLabel:
          'Apply to ${_sizes.isEmpty ? '' : '${_sizes.length} '}pages',
      onPrimary: _ready ? _run : null,
      busy: _busy,
      busyLabel: _stage,
      hint: f == null
          ? 'Pick a PDF'
          : (!_ready ? 'Turn on a watermark or page numbers' : null),
      children: [
        if (f == null)
          AddFilesButton(
            icon: Icons.branding_watermark_outlined,
            label: 'Pick a PDF',
            caption:
                'Mark copies as "COPY", "DRAFT" or your name, and number pages.',
            onTap: _pick,
          )
        else ...[
          ToolCard(children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: SizedBox(
                  width: 44,
                  height: 56,
                  child: PdfPageThumb(pdf: f.bytes, page: 0, maxSide: 120)),
              title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${_sizes.length} pages · ${f.sizeLabel}'),
              trailing:
                  TextButton(onPressed: _pick, child: const Text('Change')),
            ),
            if (_sizes.isNotEmpty && _ready) ...[
              const SizedBox(height: Space.sm),
              Container(
                height: 156,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: c.canvas,
                  borderRadius: Radii.mdAll,
                  border: Border.all(color: c.border, width: c.borderWidth),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Center(
                      child: SizedBox(
                        width: 112,
                        height: 148,
                        child:
                            PdfPageThumb(pdf: f.bytes, page: 0, maxSide: 280),
                      ),
                    ),
                    if (_watermark && _text.text.trim().isNotEmpty)
                      if (_tiled)
                        ClipRect(
                          child: OverflowBox(
                            minWidth: 0,
                            maxWidth: 260,
                            minHeight: 0,
                            maxHeight: 260,
                            child: Transform.rotate(
                              angle: -math.pi / 5,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  for (var row = 0; row < 4; row++)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      child: Text(
                                        '${_text.text.trim()}   ${_text.text.trim()}   ${_text.text.trim()}',
                                        maxLines: 1,
                                        softWrap: false,
                                        overflow: TextOverflow.clip,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: _wmColor.withValues(
                                              alpha: _opacity),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else
                        Center(
                          child: Transform.rotate(
                            angle: -math.pi / 5,
                            child: Text(
                              _text.text.trim(),
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: _wmColor.withValues(alpha: _opacity),
                              ),
                            ),
                          ),
                        ),
                    if (_numbers)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            _ofTotal ? 'Page 1 of ${_sizes.length}' : '1',
                            style: AppText.caption.copyWith(color: c.ink),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ]),
          ToolCard(children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Watermark'),
              value: _watermark,
              onChanged: (v) => setState(() => _watermark = v),
            ),
            if (_watermark) ...[
              TextField(
                controller: _text,
                textCapitalization: TextCapitalization.characters,
                maxLength: 40,
                decoration: const InputDecoration(
                    labelText: 'Watermark text', border: OutlineInputBorder()),
                onChanged: (_) => setState(() {}),
              ),
              Row(children: [
                Text('Strength',
                    style: AppText.caption.copyWith(color: c.mutedInk)),
                Expanded(
                  child: Slider(
                    value: _opacity,
                    min: 0.08,
                    max: 0.45,
                    label: 'Strength',
                    onChanged: (v) => setState(() => _opacity = v),
                  ),
                ),
              ]),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  ChoiceChip(
                    label: const Text('Single diagonal'),
                    selected: !_tiled,
                    onSelected: (_) => setState(() => _tiled = false),
                  ),
                  ChoiceChip(
                    label: const Text('Tiled grid'),
                    selected: _tiled,
                    onSelected: (_) => setState(() => _tiled = true),
                  ),
                  for (final col in _wmColors)
                    ChoiceChip(
                      label: Text(col.label),
                      selected: _wmColor == col.color,
                      onSelected: (_) => setState(() => _wmColor = col.color),
                    ),
                ],
              ),
            ],
          ]),
          ToolCard(children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Page numbers'),
              subtitle: const Text('Bottom centre'),
              value: _numbers,
              onChanged: (v) => setState(() => _numbers = v),
            ),
            if (_numbers)
              Wrap(spacing: Space.sm, children: [
                ChoiceChip(
                  label: const Text('Page 1 of 5'),
                  selected: _ofTotal,
                  onSelected: (_) => setState(() => _ofTotal = true),
                ),
                ChoiceChip(
                  label: const Text('1'),
                  selected: !_ofTotal,
                  onSelected: (_) => setState(() => _ofTotal = false),
                ),
              ]),
          ]),
        ],
      ],
    );
  }
}
