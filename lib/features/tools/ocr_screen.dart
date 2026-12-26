import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/pdf/pdf_tools.dart';
import '../../core/pdf/searchable_pdf.dart';
import '../../core/photo/prepare.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import 'images_to_pdf_screen.dart' show defaultPageSize;
import 'ml_services.dart';
import 'tool_output_screen.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/job_gate.dart';
import 'widgets/tool_common.dart';

/// Reads text from scans, photos or PDF pages (on the phone). Copy it, save
/// it as .txt, or make a searchable PDF.
class OcrScreen extends StatefulWidget {
  final List<PickedFile> initialImages;
  final PickedFile? initialPdf;
  final OcrFn recognizer;

  const OcrScreen({
    super.key,
    this.initialImages = const [],
    this.initialPdf,
    this.recognizer = mlKitOcr,
  });

  @override
  State<OcrScreen> createState() => _OcrScreenState();
}

class _OcrScreenState extends State<OcrScreen> {
  final List<OcrPage> _pages = [];
  final TextEditingController _editCtrl = TextEditingController();
  bool _editMode = false;
  String? _editedText;
  bool _busy = false;
  String _stage = '';

  /// One ad (or Pro) covers everything read and made in this visit.
  final String _visitKey = 'visit-${DateTime.now().microsecondsSinceEpoch}';

  @override
  void initState() {
    super.initState();
    final pdf = widget.initialPdf;
    if (pdf != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _readPdf(pdf));
    } else if (widget.initialImages.isNotEmpty) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _read(widget.initialImages));
    }
  }

  @override
  void dispose() {
    _editCtrl.dispose();
    super.dispose();
  }

  void _err(String m) => showToolSnack(context, m, error: true);

  String get _rawText => SearchablePdf.plainText(_pages);
  String get _text => _editMode ? _editCtrl.text : (_editedText ?? _rawText);

  static bool _looksLikePdf(Uint8List bytes) =>
      bytes.length >= 5 &&
      bytes[0] == 0x25 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x44 &&
      bytes[3] == 0x46 &&
      bytes[4] == 0x2D;

  /// Renders up to 20 pages of [pdf] to JPEG bytes before charging an ad.
  Future<List<PickedFile>?> _renderPdfPages(PickedFile pdf) async {
    if (!mounted) return null;
    setState(() {
      _busy = true;
      _stage = 'Reading PDF pages…';
    });
    try {
      final n = await PdfTools.pageCount(pdf.bytes, name: pdf.name);
      final count = n > 20 ? 20 : n;
      if (n > 20 && mounted) _err('Only the first 20 pages are read.');
      final jpgs = await PdfTools.renderPages(pdf.bytes,
          dpi: 200, pages: List.generate(count, (i) => i));
      return [
        for (var i = 0; i < jpgs.length; i++)
          PickedFile(jpgs[i], 'page_${i + 1}.jpg')
      ];
    } on PdfToolException catch (e) {
      if (mounted) _err(e.message);
      return null;
    } catch (e) {
      if (mounted) _err('Could not read ${pdf.name}: $e');
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _readPdf(PickedFile pdf) async {
    final images = await _renderPdfPages(pdf);
    if (!mounted || images == null || images.isEmpty) return;
    _editMode = false;
    _editedText = null;
    await _read(images);
  }

  Future<void> _read(List<PickedFile> images) async {
    if (images.isEmpty || !mounted) return;
    // Expand any PDF handed via initialImages into page JPEGs before charging
    // a rewarded ad so corrupt/protected PDFs never burn a user's watch.
    final expanded = <PickedFile>[];
    for (final item in images) {
      if (_looksLikePdf(item.bytes)) {
        final rendered = await _renderPdfPages(item);
        if (!mounted) return;
        if (rendered == null) continue;
        expanded.addAll(rendered);
      } else {
        expanded.add(item);
      }
    }
    if (expanded.isEmpty || !mounted) return;
    setState(() => _busy = true);
    final pass = await JobGate.start(
      context,
      tool: ToolId.ocr,
      inputKey: _visitKey,
      title: 'Reading the text',
      firstStage: 'Reading…',
      fileLabel: null,
      previewImage: null,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    assert(!pass.showsProcessingScreen);
    try {
      for (var i = 0; i < expanded.length; i++) {
        if (mounted) {
          setState(
              () => _stage = 'Reading page ${i + 1} of ${expanded.length}…');
        }
        final prepared = await prepareJpeg(expanded[i].bytes, maxSide: 3000);
        if (prepared == null) {
          _err('${expanded[i].name} could not be read.');
          continue;
        }
        final lines = await widget.recognizer(prepared.$1);
        _pages.add(OcrPage(prepared.$1, lines));
      }
      if (mounted && _pages.isNotEmpty && _text.trim().isEmpty) {
        _err('No text found. Try a sharper photo in good light.');
      }
    } catch (e) {
      _err('Could not read the text: $e');
    } finally {
      pass.end();
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Applies edits made in Edit mode onto the PDF text layer pages so the
  /// searchable PDF and companion .txt file always stay in sync.
  List<OcrPage> _pagesWithEdits() {
    final edited = _text;
    if (edited == _rawText) return _pages;
    final chunks = edited.split('\n\n');
    final perPage = List<String>.filled(_pages.length, '');
    if (chunks.length == _pages.length) {
      for (var i = 0; i < _pages.length; i++) {
        perPage[i] = chunks[i];
      }
    } else if (_pages.length == 1) {
      perPage[0] = edited;
    } else {
      for (var i = 0; i < _pages.length; i++) {
        if (i < chunks.length) {
          perPage[i] = (i == _pages.length - 1)
              ? chunks.sublist(i).join('\n\n')
              : chunks[i];
        }
      }
    }
    return [
      for (var i = 0; i < _pages.length; i++)
        _applyPageText(_pages[i], perPage[i])
    ];
  }

  OcrPage _applyPageText(OcrPage page, String pageText) {
    final lines = pageText
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .toList(growable: false);
    if (lines.isEmpty) return OcrPage(page.imageBytes, const []);
    if (lines.length == page.lines.length) {
      return OcrPage(page.imageBytes, [
        for (var i = 0; i < lines.length; i++)
          OcrLine(
            lines[i],
            page.lines[i].left,
            page.lines[i].top,
            page.lines[i].width,
            page.lines[i].height,
          ),
      ]);
    }
    final top = page.lines.isEmpty
        ? 40.0
        : page.lines.map((l) => l.top).reduce((a, b) => a < b ? a : b);
    final bottom = page.lines.isEmpty
        ? 760.0
        : page.lines
            .map((l) => l.top + l.height)
            .reduce((a, b) => a > b ? a : b);
    final left = page.lines.isEmpty
        ? 40.0
        : page.lines.map((l) => l.left).reduce((a, b) => a < b ? a : b);
    final right = page.lines.isEmpty
        ? 540.0
        : page.lines
            .map((l) => l.left + l.width)
            .reduce((a, b) => a > b ? a : b);
    final step = ((bottom - top) / lines.length).clamp(16.0, 60.0);
    final boxW = (right - left).clamp(120.0, 2000.0);
    return OcrPage(page.imageBytes, [
      for (var i = 0; i < lines.length; i++)
        OcrLine(lines[i], left, top + i * step, boxW, step * 0.85),
    ]);
  }

  Future<void> _addFrom(String source) async {
    if (_busy) return;
    List<PickedFile> images;
    if (source == 'scan') {
      images = await ToolPickers.scan(context: context, onError: _err);
    } else if (source == 'photos') {
      images = await ToolPickers.images(context, onError: _err);
    } else {
      final pdfs = await ToolPickers.pdfs(context, onError: _err);
      if (pdfs.isEmpty) return;
      final rendered = await _renderPdfPages(pdfs.first);
      if (rendered == null) return;
      images = rendered;
    }
    if (images.isNotEmpty) {
      _editMode = false;
      _editedText = null;
    }
    await _read(images);
  }

  Future<void> _makePdf() async {
    if (_pages.isEmpty || _busy) return;
    if (_editMode) {
      _editedText = _editCtrl.text;
    }
    setState(() {
      _busy = true;
      _stage = 'Making a searchable PDF…';
    });
    final pass = await JobGate.start(
      context,
      tool: ToolId.ocr,
      inputKey: _visitKey,
      title: 'Making a searchable PDF',
      firstStage: _stage,
      fileLabel: null,
      previewImage: null,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    assert(!pass.showsProcessingScreen);
    try {
      final pagesForPdf = _pagesWithEdits();
      final pdf =
          await SearchablePdf.build(pagesForPdf, size: defaultPageSize());
      if (!mounted) return;
      await pass.deliver(
        context,
        (_) => ToolOutputScreen(
          title: 'Searchable PDF',
          summary:
              '${_pages.length} page${_pages.length == 1 ? '' : 's'} with selectable text',
          outputs: [
            ToolOutput('searchable_snapspec.pdf', pdf, 'application/pdf'),
            ToolOutput(
                'text_snapspec.txt', Uint8ListUtf8.encode(_text), 'text/plain'),
          ],
        ),
      );
    } on PdfToolException catch (e) {
      _err(e.message);
    } catch (e) {
      _err('Could not make the PDF: $e');
    } finally {
      pass.end();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = _text;
    return ToolScaffold(
      title: 'Extract text (OCR)',
      primaryLabel: 'Make searchable PDF',
      onPrimary: _pages.isEmpty ? null : _makePdf,
      busy: _busy,
      busyLabel: _stage,
      hint: _pages.isEmpty ? 'Scan or pick something with text' : null,
      children: [
        if (_pages.isEmpty) ...[
          AddFilesButton(
            icon: Icons.document_scanner_outlined,
            label: 'Scan a document',
            caption: 'Text is read on your phone, never uploaded.',
            onTap: () => _addFrom('scan'),
          ),
          const SizedBox(height: Space.md),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _addFrom('photos'),
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Photos'),
              ),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _addFrom('pdf'),
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('PDF'),
              ),
            ),
          ]),
          const SizedBox(height: Space.md),
          Text(
              'Works best with printed text in English and other Latin-alphabet languages.',
              style: AppText.caption.copyWith(color: c.mutedInk)),
        ] else ...[
          ToolCard(
            title:
                'Text found (${_pages.length} page${_pages.length == 1 ? '' : 's'})',
            children: [
              SizedBox(
                height: 82,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _pages.length,
                  separatorBuilder: (_, __) => const SizedBox(width: Space.sm),
                  itemBuilder: (context, i) => Stack(
                    children: [
                      ClipRRect(
                        borderRadius: Radii.smAll,
                        child: Image.memory(
                          _pages[i].imageBytes,
                          width: 58,
                          height: 80,
                          fit: BoxFit.cover,
                          cacheWidth: 160,
                        ),
                      ),
                      Positioned(
                        right: 0,
                        top: 0,
                        width: 48,
                        height: 48,
                        child: Semantics(
                          button: true,
                          label: 'Remove page ${i + 1}',
                          child: InkWell(
                            borderRadius: Radii.smAll,
                            onTap: () => setState(() {
                              _pages.removeAt(i);
                              _editedText = null;
                              if (_editMode) _editCtrl.text = _rawText;
                            }),
                            child: Align(
                              alignment: Alignment.topRight,
                              child: Container(
                                margin: const EdgeInsets.all(2),
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: c.surface,
                                  borderRadius: Radii.smAll,
                                ),
                                child: Icon(Icons.close,
                                    size: 16, color: c.danger),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Space.sm),
              if (SearchablePdf.countUnsupportedRunes(_pagesWithEdits()) >
                  0) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: Space.sm),
                  padding: const EdgeInsets.all(Space.sm),
                  decoration: BoxDecoration(
                    color: c.warningWash,
                    borderRadius: Radii.smAll,
                    border: c.cardBorder(c.warning),
                  ),
                  child: Text(
                    'Some characters aren\'t Latin-1 and will become "?" in the searchable PDF text layer. Use Copy text below, or tap Make searchable PDF to save a .txt file with every character.',
                    style: AppText.caption.copyWith(color: c.ink),
                  ),
                ),
              ],
              if (_editMode)
                TextField(
                  controller: _editCtrl,
                  maxLines: 10,
                  minLines: 4,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Edit extracted text',
                    border: OutlineInputBorder(),
                  ),
                )
              else
                Container(
                  constraints: const BoxConstraints(maxHeight: 360),
                  width: double.infinity,
                  padding: const EdgeInsets.all(Space.md),
                  decoration: BoxDecoration(
                      color: c.canvas,
                      borderRadius: Radii.mdAll,
                      border: c.cardBorder()),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      text.trim().isEmpty ? 'No text found.' : text,
                      style: AppText.body.copyWith(color: c.ink),
                    ),
                  ),
                ),
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  OutlinedButton.icon(
                    onPressed: text.trim().isEmpty
                        ? null
                        : () async {
                            await Clipboard.setData(ClipboardData(text: text));
                            if (context.mounted) {
                              showToolSnack(context, 'Text copied.');
                            }
                          },
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(120, 48)),
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy text'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => setState(() {
                      if (_editMode) {
                        _editedText = _editCtrl.text;
                        _editMode = false;
                      } else {
                        _editCtrl.text = _editedText ?? _rawText;
                        _editMode = true;
                      }
                    }),
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(110, 48)),
                    icon: Icon(_editMode ? Icons.check : Icons.edit_outlined),
                    label: Text(_editMode ? 'Done edit' : 'Edit text'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _addFrom('photos'),
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(120, 48)),
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: const Text('Add photos'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _addFrom('scan'),
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(120, 48)),
                    icon: const Icon(Icons.document_scanner_outlined),
                    label: const Text('Add scan'),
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

/// UTF-8 bytes for the .txt export (with a BOM so Windows Notepad reads it).
class Uint8ListUtf8 {
  static Uint8List encode(String s) =>
      Uint8List.fromList([0xEF, 0xBB, 0xBF, ...const Utf8Encoder().convert(s)]);
}
