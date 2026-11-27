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
  bool _numbers = false;
  bool _ofTotal = true;
  double _opacity = 0.18;
  bool _busy = false;
  String _stage = '';

  /// Non-Latin watermarks redraw every page, so keep jobs a sensible size.
  static const maxPages = 60;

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

  Future<void> _pick() async =>
      _load(await ToolPickers.pdfs(context, onError: _err));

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
        final wm = await StampRenderer.watermark(text,
            pageAspect: aspect, opacity: _opacity);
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
    // Checked before any ad, so no one watches an ad for a file that
    // can't be made.
    if (!PdfTools.vectorTextSupported(_watermark ? _text.text.trim() : '') &&
        _sizes.length > maxPages) {
      _err('This watermark redraws every page as an image, so it works on '
          'PDFs of up to $maxPages pages. Use Latin letters to mark longer PDFs.');
      return;
    }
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
      // Latin text is added as real text on top of each page (text stays
      // selectable, file stays small). Other scripts need the phone's fonts,
      // so those pages are redrawn as images instead.
      final vector = PdfTools.vectorTextSupported(text);
      final out = vector
          ? await PdfTools.watermarkPages(f.bytes,
              watermark: text,
              opacity: _opacity,
              pageNumbers: _numbers,
              ofTotal: _ofTotal)
          : await PdfTools.stampPages(f.bytes, await _imageStamps(text));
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
            if (!vector)
              'This watermark uses letters the PDF\'s built-in fonts can\'t show, so every page is saved as an image and its text can\'t be selected. Keep your original.',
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
