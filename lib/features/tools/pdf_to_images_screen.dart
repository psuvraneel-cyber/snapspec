import 'package:flutter/material.dart';

import '../../core/pdf/page_ranges.dart';
import '../../core/pdf/pdf_tools.dart';
import '../../core/theme/tokens.dart';
import 'tool_output_screen.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/job_gate.dart';
import 'widgets/tool_common.dart';

/// Turns PDF pages into JPG images.
class PdfToImagesScreen extends StatefulWidget {
  /// Starts with this PDF loaded (share intake and tests).
  final PickedFile? initialFile;
  const PdfToImagesScreen({super.key, this.initialFile});

  @override
  State<PdfToImagesScreen> createState() => _PdfToImagesScreenState();
}

class _PdfToImagesScreenState extends State<PdfToImagesScreen> {
  PickedFile? _file;
  int _pages = 0;
  int _dpi = 150;
  final _ranges = TextEditingController();
  String? _error;
  bool _busy = false;
  String _stage = '';

  /// Converting more pages than this at once would use too much memory.
  static const maxPagesAtOnce = 50;

  @override
  void dispose() {
    _ranges.dispose();
    super.dispose();
  }

  void _err(String m) => showToolSnack(context, m, error: true);

  @override
  void initState() {
    super.initState();
    final f = widget.initialFile;
    if (f != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load([f]));
    }
  }

  Future<void> _pick() async {
    final picked = await ToolPickers.pdfs(context, onError: _err);
    await _load(picked);
  }

  Future<void> _load(List<PickedFile> picked) async {
    if (!mounted || picked.isEmpty) return;
    try {
      final n =
          await PdfTools.pageCount(picked.first.bytes, name: picked.first.name);
      if (!mounted) return;
      setState(() {
        _file = picked.first;
        _pages = n;
        _ranges.text =
            n == 1 ? '1' : '1-${n > maxPagesAtOnce ? maxPagesAtOnce : n}';
        _error = null;
      });
    } on PdfToolException catch (e) {
      _err(e.message);
    }
  }

  Future<void> _run() async {
    final f = _file;
    if (f == null || _busy) return;
    List<int> pages;
    try {
      pages = PageRanges.parse(_ranges.text, _pages);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    if (pages.length > maxPagesAtOnce) {
      setState(() => _error = 'Convert up to $maxPagesAtOnce pages at a time.');
      return;
    }
    setState(() {
      _busy = true;
      _stage =
          'Converting ${pages.length} page${pages.length == 1 ? '' : 's'}…';
    });
    final pass = await JobGate.start(
      context,
      tool: ToolId.pdfToImages,
      inputKey: JobKey.of([f.bytes]),
      title: 'Turning pages into images',
      firstStage: _stage,
      fileLabel: f.name,
      previewImage: null,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      final jpgs = await PdfTools.renderPages(f.bytes, dpi: _dpi, pages: pages);
      final base = (f.name.toLowerCase().endsWith('.pdf')
              ? f.name.substring(0, f.name.length - 4)
              : f.name)
          .replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');
      if (!mounted) return;
      await pass.deliver(
        context,
        (_) => ToolOutputScreen(
          title: 'Images',
          summary:
              '${jpgs.length} page${jpgs.length == 1 ? '' : 's'} as JPG ($_dpi DPI)',
          outputs: [
            for (var i = 0; i < jpgs.length; i++)
              ToolOutput(
                  '${base}_page_${pages[i] + 1}.jpg', jpgs[i], 'image/jpeg'),
          ],
        ),
      );
    } on PdfToolException catch (e) {
      _err(e.message);
    } catch (e) {
      _err('Could not convert: $e');
    } finally {
      pass.end();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _file;
    return ToolScaffold(
      title: 'PDF to images',
      primaryLabel: 'Convert to JPG',
      onPrimary: f == null ? null : _run,
      busy: _busy,
      busyLabel: _stage,
      hint: f == null ? 'Pick a PDF' : null,
      children: [
        if (f == null)
          AddFilesButton(
            icon: Icons.image_outlined,
            label: 'Pick a PDF',
            caption: 'Each page becomes a JPG image.',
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
              subtitle: Text(
                  '$_pages page${_pages == 1 ? '' : 's'} · ${f.sizeLabel}'),
              trailing:
                  TextButton(onPressed: _pick, child: const Text('Change')),
            ),
          ]),
          ToolCard(
            title: 'Pages',
            children: [
              TextField(
                controller: _ranges,
                decoration: InputDecoration(
                  labelText: 'Pages',
                  helperText:
                      'For example 1-3, 5 (up to $maxPagesAtOnce at a time)',
                  errorText: _error,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
            ],
          ),
          ToolCard(
            title: 'Quality',
            children: [
              Wrap(
                spacing: Space.sm,
                children: [
                  for (final (dpi, label) in const [
                    (100, 'Small (100 DPI)'),
                    (150, 'Standard (150 DPI)'),
                    (300, 'Print (300 DPI)'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _dpi == dpi,
                      onSelected: (_) => setState(() => _dpi = dpi),
                    ),
                ],
              ),
            ],
          ),
        ],
      ],
    );
  }
}
