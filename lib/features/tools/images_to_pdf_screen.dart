import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' show PdfPageFormat;

import '../../core/monetization/entitlement.dart';
import '../../core/pdf/pdf_tools.dart';
import '../../core/photo/image_converter.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/pdf_shrinker.dart';
import '../../core/utils/binary_kb_compressor.dart';
import 'tool_output_screen.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/job_gate.dart';
import 'widgets/tool_common.dart';

/// Letter in the US, Canada, Mexico and the Philippines; A4 elsewhere.
PdfPageSize defaultPageSize([ui.Locale? locale]) {
  final cc = (locale ?? ui.PlatformDispatcher.instance.locale).countryCode;
  return const {'US', 'CA', 'MX', 'PH'}.contains(cc)
      ? PdfPageSize.letter
      : PdfPageSize.a4;
}

/// Photos or scanned pages → one PDF.
class ImagesToPdfScreen extends ConsumerStatefulWidget {
  final List<PickedFile> initialImages;
  final bool fromScanner;

  const ImagesToPdfScreen({
    super.key,
    this.initialImages = const [],
    this.fromScanner = false,
  });

  @override
  ConsumerState<ImagesToPdfScreen> createState() => _ImagesToPdfScreenState();
}

class _ImagesToPdfScreenState extends ConsumerState<ImagesToPdfScreen> {
  late final List<PickedFile> _images = [...widget.initialImages];
  late PdfPageSize _size = defaultPageSize();
  int? _limitKb;
  bool _includeShareNote = true;
  bool _busy = false;
  bool _picking = false;
  String _stage = '';

  static const _limits = [500, 1024, 2048, 5120];

  void _err(String m) => showToolSnack(context, m, error: true);

  Future<void> _add() async {
    if (_picking || _busy) return;
    _picking = true;
    try {
      final List<PickedFile> picked;
      if (widget.fromScanner) {
        picked = await ToolPickers.scan(context: context, onError: _err);
      } else {
        picked = await ToolPickers.images(context, onError: _err);
      }
      if (!mounted || picked.isEmpty) return;
      setState(() {
        final room = ToolLimits.maxFiles - _images.length;
        _images.addAll(picked.take(room));
        if (picked.length > room) {
          _err('A PDF can have up to ${ToolLimits.maxFiles} pages here.');
        }
      });
    } finally {
      _picking = false;
    }
  }

  Future<void> _rotateImageAt(int index) async {
    if (_busy) return;
    final src = _images[index];
    final rotBytes = await Isolate.run(() {
      final decoded = img.decodeImage(src.bytes);
      if (decoded == null) return null;
      final rotated = img.copyRotate(decoded, angle: 90);
      return Uint8List.fromList(img.encodeJpg(rotated, quality: 92));
    });
    if (rotBytes == null || !mounted) return;
    setState(() {
      _images[index] = PickedFile(rotBytes, src.name);
    });
  }

  Future<void> _pickCustomLimit() async {
    final kb = await showDialog<int>(
      context: context,
      builder: (_) => _CustomKbDialog(
        initial:
            _limitKb != null && !_limits.contains(_limitKb) ? '$_limitKb' : '',
      ),
    );
    if (kb != null && mounted) setState(() => _limitKb = kb);
  }

  Future<void> _build() async {
    if (_images.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _stage =
          'Building ${_images.length} page${_images.length == 1 ? '' : 's'}…';
    });
    final pass = await JobGate.start(
      context,
      tool: widget.fromScanner ? ToolId.scan : ToolId.imagesToPdf,
      inputKey: JobKey.of([for (final i in _images) i.bytes]),
      title: 'Making your PDF',
      firstStage: _stage,
      fileLabel: '${_images.length} page${_images.length == 1 ? '' : 's'}',
      previewImage: _images.first.bytes,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      final warnings = <String>[];
      var pdf = await PdfTools.imagesToPdf([for (final i in _images) i.bytes],
          size: _size);
      final limit = _limitKb;
      if (limit != null && pdf.length > limit * 1024) {
        if (mounted) setState(() => _stage = 'Fitting under ${_label(limit)}…');
        pass.stage(_stage);
        final r = await PdfShrinker.shrinkPagesToPdf(PdfShrinkRequest(
          pageImagesBytes: [for (final i in _images) i.bytes],
          minKb: 1,
          maxKb: limit,
          targetDpi: 150,
          pageFormat: _size == PdfPageSize.letter
              ? PdfPageFormat.letter
              : PdfPageFormat.a4,
          fitImageToPage: _size == PdfPageSize.fitImage,
        ));
        pdf = r.pdfBytes;
        warnings.addAll(r.qualityWarnings);
        if (pdf.length > limit * 1024) {
          warnings.add(
              'This PDF is still over ${_label(limit)}. Remove some pages or choose a bigger limit.');
        }
      }
      if (!mounted) return;
      final name =
          widget.fromScanner ? 'scan_snapspec.pdf' : 'images_snapspec.pdf';
      final isPro = ref.read(isProProvider);
      await pass.deliver(
        context,
        (_) => ToolOutputScreen(
          title: widget.fromScanner ? 'Scanned PDF' : 'Your PDF',
          summary:
              'PDF ready · ${_images.length} page${_images.length == 1 ? '' : 's'}',
          outputs: [ToolOutput(name, pdf, 'application/pdf')],
          warnings: warnings,
          shareNote: (!isPro && _includeShareNote)
              ? 'Made offline with SnapSpec: https://play.google.com/store/apps/details?id=com.suvraneel.snapspec'
              : null,
        ),
      );
    } on PdfToolException catch (e) {
      _err(e.message);
    } on ShrinkException catch (e) {
      _err(e.message);
    } catch (e) {
      _err('Could not make the PDF: $e');
    } finally {
      pass.end();
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _label(int kb) => SizeLimit.presets
      .firstWhere((p) => p.kb == kb, orElse: () => SizeLimit('$kb KB', kb))
      .label;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ToolScaffold(
      title: widget.fromScanner ? 'Scan document' : 'Images to PDF',
      primaryLabel: 'Make PDF',
      onPrimary: _images.isEmpty ? null : _build,
      busy: _busy,
      busyLabel: _stage,
      hint: _images.isEmpty
          ? (widget.fromScanner
              ? 'Scan at least one page'
              : 'Add at least one image')
          : null,
      children: [
        if (_images.isEmpty)
          AddFilesButton(
            icon: widget.fromScanner
                ? Icons.document_scanner_outlined
                : Icons.add_photo_alternate_outlined,
            label: widget.fromScanner ? 'Scan pages' : 'Add images',
            caption: widget.fromScanner
                ? 'Edges are found and straightened automatically.'
                : 'JPG, PNG, WebP or HEIC. Up to ${ToolLimits.maxFiles} pages.',
            onTap: _add,
          )
        else
          ToolCard(
            title: 'Pages (${_images.length})',
            children: [
              Text('Drag to reorder.',
                  style: AppText.caption.copyWith(color: c.mutedInk)),
              const SizedBox(height: Space.sm),
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: _images.length,
                onReorder: (from, to) => setState(() {
                  if (to > from) to--;
                  _images.insert(to, _images.removeAt(from));
                }),
                itemBuilder: (context, i) => ListTile(
                  key: ObjectKey(_images[i]),
                  contentPadding: EdgeInsets.zero,
                  leading: ClipRRect(
                    borderRadius: Radii.smAll,
                    child: Image.memory(_images[i].bytes,
                        width: 44,
                        height: 56,
                        fit: BoxFit.cover,
                        cacheWidth: 132),
                  ),
                  title: Text('Page ${i + 1}'),
                  subtitle: Text(_images[i].sizeLabel),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Rotate page ${i + 1}',
                        icon: Icon(Icons.rotate_right, color: c.primary),
                        onPressed: () => _rotateImageAt(i),
                      ),
                      IconButton(
                        tooltip: 'Remove page ${i + 1}',
                        icon: Icon(Icons.close, color: c.mutedInk),
                        onPressed: () => setState(() => _images.removeAt(i)),
                      ),
                      ReorderableDragStartListener(
                        index: i,
                        child: Padding(
                          padding: const EdgeInsets.all(Space.sm),
                          child: Icon(Icons.drag_handle,
                              color: c.mutedInk,
                              semanticLabel: 'Drag to reorder'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_images.length < ToolLimits.maxFiles)
                OutlinedButton.icon(
                  onPressed: _add,
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48)),
                  icon: const Icon(Icons.add),
                  label:
                      Text(widget.fromScanner ? 'Scan more pages' : 'Add more'),
                ),
            ],
          ),
        ToolCard(
          title: 'Page size',
          children: [
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final s in PdfPageSize.values)
                  ChoiceChip(
                    label: Text(s.label),
                    selected: _size == s,
                    onSelected: (_) => setState(() => _size = s),
                  ),
              ],
            ),
          ],
        ),
        ToolCard(
          title: 'File size limit',
          children: [
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                ChoiceChip(
                  label: const Text('No limit'),
                  selected: _limitKb == null,
                  onSelected: (_) => setState(() => _limitKb = null),
                ),
                for (final kb in _limits)
                  ChoiceChip(
                    label: Text('Under ${_label(kb)}'),
                    selected: _limitKb == kb,
                    onSelected: (_) => setState(() => _limitKb = kb),
                  ),
                ChoiceChip(
                  label: Text(_limitKb != null && !_limits.contains(_limitKb)
                      ? 'Under $_limitKb KB'
                      : 'Custom KB…'),
                  selected: _limitKb != null && !_limits.contains(_limitKb),
                  onSelected: (_) => _pickCustomLimit(),
                ),
              ],
            ),
            if (!ref.watch(isProProvider)) ...[
              const SizedBox(height: Space.sm),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Add SnapSpec share note'),
                subtitle: const Text(
                    'Includes a Play Store link when sharing (your PDF file stays untouched)'),
                value: _includeShareNote,
                onChanged: (v) => setState(() => _includeShareNote = v),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _CustomKbDialog extends StatefulWidget {
  final String initial;
  const _CustomKbDialog({required this.initial});

  @override
  State<_CustomKbDialog> createState() => _CustomKbDialogState();
}

class _CustomKbDialogState extends State<_CustomKbDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Custom size limit (KB)'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        textInputAction: TextInputAction.done,
        onSubmitted: (raw) {
          final v = int.tryParse(raw.trim());
          if (v != null && v > 0 && v <= 51200) Navigator.pop(context, v);
        },
        decoration: const InputDecoration(
          labelText: 'Max size',
          suffixText: 'KB',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () {
              final v = int.tryParse(_ctrl.text.trim());
              if (v != null && v > 0 && v <= 51200) Navigator.pop(context, v);
            },
            child: const Text('Set')),
      ],
    );
  }
}
