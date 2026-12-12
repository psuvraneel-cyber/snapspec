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
  final OcrFn recognizer;

  const OcrScreen({
    super.key,
    this.initialImages = const [],
    this.recognizer = mlKitOcr,
  });

  @override
  State<OcrScreen> createState() => _OcrScreenState();
}

class _OcrScreenState extends State<OcrScreen> {
  final List<OcrPage> _pages = [];
  bool _busy = false;
  String _stage = '';

  /// One ad (or Pro) covers everything read and made in this visit.
  final String _visitKey = 'visit-${DateTime.now().microsecondsSinceEpoch}';

  @override
  void initState() {
    super.initState();
    if (widget.initialImages.isNotEmpty) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _read(widget.initialImages));
    }
  }

  void _err(String m) => showToolSnack(context, m, error: true);

  String get _text => SearchablePdf.plainText(_pages);

  Future<void> _read(List<PickedFile> images) async {
    if (images.isEmpty || !mounted) return;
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
      for (var i = 0; i < images.length; i++) {
        if (mounted) {
          setState(() => _stage = 'Reading page ${i + 1} of ${images.length}…');
        }
        final prepared = await prepareJpeg(images[i].bytes, maxSide: 3000);
        if (prepared == null) {
          _err('${images[i].name} could not be read.');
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

  Future<void> _addFrom(String source) async {
    List<PickedFile> images;
    if (source == 'scan') {
      images = await ToolPickers.scan(onError: _err);
    } else if (source == 'photos') {
      images = await ToolPickers.images(context, onError: _err);
    } else {
      final pdfs = await ToolPickers.pdfs(context, onError: _err);
      if (pdfs.isEmpty) return;
      try {
        final n =
            await PdfTools.pageCount(pdfs.first.bytes, name: pdfs.first.name);
        final count = n > 20 ? 20 : n;
        if (n > 20) _err('Only the first 20 pages are read.');
        final jpgs = await PdfTools.renderPages(pdfs.first.bytes,
            dpi: 200, pages: List.generate(count, (i) => i));
        images = [
          for (var i = 0; i < jpgs.length; i++)
            PickedFile(jpgs[i], 'page_${i + 1}.jpg')
        ];
      } on PdfToolException catch (e) {
        _err(e.message);
        return;
      }
    }
    await _read(images);
  }

  Future<void> _makePdf() async {
    if (_pages.isEmpty || _busy) return;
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
      final pdf = await SearchablePdf.build(_pages, size: defaultPageSize());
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
        ] else
          ToolCard(
            title:
                'Text found (${_pages.length} page${_pages.length == 1 ? '' : 's'})',
            children: [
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
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: text.trim().isEmpty
                        ? null
                        : () async {
                            await Clipboard.setData(ClipboardData(text: text));
                            if (context.mounted) {
                              showToolSnack(context, 'Text copied.');
                            }
                          },
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy text'),
                  ),
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _addFrom('scan'),
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.add),
                    label: const Text('Add pages'),
                  ),
                ),
              ]),
            ],
          ),
      ],
    );
  }
}

/// UTF-8 bytes for the .txt export (with a BOM so Windows Notepad reads it).
class Uint8ListUtf8 {
  static Uint8List encode(String s) =>
      Uint8List.fromList([0xEF, 0xBB, 0xBF, ...const Utf8Encoder().convert(s)]);
}
