import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/security/file_validator.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/binary_kb_compressor.dart';
import '../../core/utils/compliance_checker.dart';
import '../../core/utils/pdf_rasterizer.dart';
import '../../core/utils/pdf_shrinker.dart';
import '../../core/utils/slate_renderer.dart';
import '../../core/widgets/page_header.dart';
import '../../models/input_file.dart';
import '../../models/portal_group.dart';
import '../../models/portal_preset.dart';
import '../verification_report/verification_report_screen.dart';

/// Studio: upload, set options, fit to the portal spec. Strictly no ads.
class StudioEditorScreen extends StatefulWidget {
  final PortalPreset preset;

  /// Files to pre-load (e.g. received through Android "Share to SnapSpec").
  final List<InputFile> initialFiles;

  /// Combined upload limit for one PDF job, so 20 large files can't exhaust
  /// the phone's memory while pages are decoded.
  static const int maxTotalBytes = 60 * 1024 * 1024;

  StudioEditorScreen({
    super.key,
    required this.preset,
    Uint8List? initialBytes,
    String? initialFileName,
    List<InputFile>? initialFiles,
  }) : initialFiles = [
          ...?initialFiles,
          if (initialBytes != null)
            InputFile(initialBytes, initialFileName ?? 'Shared file'),
        ];

  @override
  State<StudioEditorScreen> createState() => _StudioEditorScreenState();
}

class _Upload {
  final Uint8List bytes;
  final String name;
  final SupportedDocMime mime;

  const _Upload(this.bytes, this.name, this.mime);

  bool get isPdf => mime == SupportedDocMime.pdf;
}

class _StudioEditorScreenState extends State<StudioEditorScreen> {
  late bool _addSlate;
  late bool _cleanWhiteBg;

  /// PDF slots: give phone photos of pages a clean "scanner" look.
  bool _scanLook = true;
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _dateCtrl =
      TextEditingController(text: _formatToday());
  final ImagePicker _picker = ImagePicker();

  final List<_Upload> _uploads = [];
  bool _processing = false;

  /// Human-readable step shown on the button while processing.
  String _stage = '';

  Future<void> _step(String label) async {
    if (!mounted) return;
    setState(() => _stage = label);
    // Let the new label paint before the heavy work starts.
    await WidgetsBinding.instance.endOfFrame;
  }

  static const int _maxPages = PdfRasterizer.maxPages;

  PortalPreset get p => widget.preset;
  bool get _isPdfSlot => p.docFormat.toUpperCase() == 'PDF';

  static String _formatToday() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(now.day)}-${two(now.month)}-${now.year}';
  }

  @override
  void initState() {
    super.initState();
    _addSlate = p.requiresNameDopSlate;
    _cleanWhiteBg = p.requiresWhiteBgClean;
    _nameCtrl.addListener(() => setState(() {}));
    final rejected = widget.initialFiles
        .where((f) => !_addFile(f.bytes, f.name, silent: true))
        .length;
    if (rejected > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showSnack(
          '$rejected shared file${rejected == 1 ? ' was' : 's were'} skipped. Only JPG, PNG and PDF up to 25 MB are supported.',
          error: true));
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _dateCtrl.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- picking

  /// Adds (PDF slot) or replaces (image slot) the current file.
  bool _addFile(Uint8List bytes, String name, {bool silent = false}) {
    try {
      final mime = FileInputValidator.validateMagicBytes(bytes);
      final upload = _Upload(bytes, name, mime);
      if (_isPdfSlot) {
        final total =
            _uploads.fold<int>(0, (sum, u) => sum + u.bytes.lengthInBytes);
        if (total + bytes.lengthInBytes > StudioEditorScreen.maxTotalBytes) {
          if (!silent) {
            _showSnack(
                "That's too much for one PDF – keep it under 60 MB in total",
                error: true);
          }
          return false;
        }
      }
      void apply() {
        if (!_isPdfSlot) _uploads.clear();
        if (_uploads.length < _maxPages) _uploads.add(upload);
      }

      mounted ? setState(apply) : apply();
      return true;
    } on FileValidationException catch (e) {
      if (!silent) _showSnack(e.message, error: true);
      return false;
    }
  }

  Future<void> _pickCamera() async {
    try {
      final file = await _picker.pickImage(
          source: ImageSource.camera, maxWidth: 3000, maxHeight: 3000);
      if (file != null) _addFile(await file.readAsBytes(), file.name);
    } catch (e) {
      _showSnack('Camera error: $e', error: true);
    }
  }

  Future<void> _pickGallery() async {
    try {
      if (_isPdfSlot) {
        final files =
            await _picker.pickMultiImage(maxWidth: 3000, maxHeight: 3000);
        for (final f in files) {
          _addFile(await f.readAsBytes(), f.name);
        }
      } else {
        final file = await _picker.pickImage(
            source: ImageSource.gallery, maxWidth: 3000, maxHeight: 3000);
        if (file != null) _addFile(await file.readAsBytes(), file.name);
      }
    } catch (e) {
      _showSnack('Gallery error: $e', error: true);
    }
  }

  Future<void> _pickFiles() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
        allowMultiple: _isPdfSlot,
        withData: true,
      );
      if (result == null) return;
      for (final f in result.files) {
        var bytes = f.bytes;
        if (bytes == null && f.path != null) {
          bytes = await File(f.path!).readAsBytes();
        }
        if (bytes != null) _addFile(bytes, f.name);
      }
    } catch (e) {
      _showSnack('File picker error: $e', error: true);
    }
  }

  Future<void> _showSourceSheet() async {
    final c = AppColors.of(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: c.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.photo_camera_outlined, color: c.primary),
              title: const Text('Take a photo'),
              onTap: () {
                Navigator.pop(ctx);
                _pickCamera();
              },
            ),
            ListTile(
              leading: Icon(Icons.photo_library_outlined, color: c.primary),
              title: Text(_isPdfSlot ? 'Choose photos' : 'Choose from gallery'),
              onTap: () {
                Navigator.pop(ctx);
                _pickGallery();
              },
            ),
            ListTile(
              leading: Icon(Icons.folder_open_outlined, color: c.primary),
              title: const Text('Browse files (JPG, PNG, PDF)'),
              onTap: () {
                Navigator.pop(ctx);
                _pickFiles();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showSnack(String message, {bool error = false}) {
    if (!mounted) return;
    final c = AppColors.of(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        message,
        style: error ? TextStyle(color: c.onPrimary) : null,
      ),
      backgroundColor: error ? c.danger : null,
      behavior: SnackBarBehavior.floating,
    ));
  }

  // ------------------------------------------------------------- processing

  /// A single uploaded PDF that already fits the KB window is kept as-is, so
  /// its text stays selectable and quality is untouched.
  bool get _keepsOriginalPdf {
    if (!_isPdfSlot || _uploads.length != 1 || !_uploads.first.isPdf) {
      return false;
    }
    final kb = _uploads.first.bytes.lengthInBytes / 1024.0;
    return kb >= p.minSizeKb && kb <= p.maxSizeKb;
  }

  String? get _blockingReason {
    if (_uploads.isEmpty) {
      return _isPdfSlot
          ? 'Add your scan, photos or PDF to continue'
          : 'Upload a photo to continue';
    }
    if (!_isPdfSlot && _addSlate && _nameCtrl.text.trim().isEmpty) {
      return 'Enter the candidate name for the strip';
    }
    return null;
  }

  Future<void> _run() async {
    if (_processing) return;
    setState(() {
      _processing = true;
      _stage = 'Getting started…';
    });
    try {
      late final ShrinkResult result;
      bool keptOriginal = false;

      if (_isPdfSlot) {
        if (_keepsOriginalPdf) {
          final original = _uploads.first.bytes;
          final pages = ComplianceChecker.pdfStructure(original).pageCount ?? 0;
          result = ShrinkResult(
            outputBytes: original,
            appliedQuality: 100,
            paddedBytesCount: 0,
            width: p.targetWidthPx,
            height: p.targetHeightPx,
            dpi: p.targetDpi,
            durationMs: 0,
            pageCount: pages,
          );
          keptOriginal = true;
        } else {
          final pages = <Uint8List>[];
          final cleanIdx = <int>{};
          for (final u in _uploads) {
            if (!u.isPdf && _scanLook) cleanIdx.add(pages.length);
            if (u.isPdf) {
              await _step('Reading PDF pages…');
              pages.addAll(await PdfRasterizer.rasterize(
                u.bytes,
                dpi: p.targetDpi.toDouble(),
                pageLimit: _maxPages - pages.length,
              ));
            } else {
              pages.add(u.bytes);
            }
            if (pages.length >= _maxPages) break;
          }
          await _step(
              'Compressing ${pages.length} page${pages.length == 1 ? '' : 's'} to ${p.minSizeKb}–${p.maxSizeKb} KB…');
          final pdf = await PdfShrinker.shrinkPagesToPdf(PdfShrinkRequest(
            pageImagesBytes: pages,
            minKb: p.minSizeKb,
            maxKb: p.maxSizeKb,
            targetDpi: p.targetDpi,
            cleanPageIndexes: cleanIdx,
          ));
          result = ShrinkResult(
            outputBytes: pdf.pdfBytes,
            appliedQuality: pdf.appliedJpegQuality,
            paddedBytesCount: pdf.paddedBytesCount,
            width: p.targetWidthPx,
            height: p.targetHeightPx,
            dpi: p.targetDpi,
            durationMs: pdf.durationMs,
            pageCount: pdf.pageCount,
            qualityWarnings: pdf.qualityWarnings,
          );
        }
      } else {
        final u = _uploads.first;
        final source = u.isPdf
            ? (await PdfRasterizer.rasterize(u.bytes,
                    dpi: p.targetDpi.toDouble(), pageLimit: 1))
                .first
            : u.bytes;
        Uint8List? slatePng;
        if (_addSlate) {
          await _step('Adding name and date strip…');
          slatePng = await SlateRenderer.renderPng(
            name: _nameCtrl.text,
            date: _dateCtrl.text,
            widthPx: p.targetWidthPx,
            heightPx: ShrinkEngine.slateHeightFor(p.targetHeightPx),
          );
        }
        await _step(
            'Resizing to ${p.targetWidthPx}×${p.targetHeightPx} px, ${p.minSizeKb}–${p.maxSizeKb} KB…');
        result = await ShrinkEngine.shrinkImage(ShrinkRequest(
          sourceBytes: source,
          targetWidth: p.targetWidthPx,
          targetHeight: p.targetHeightPx,
          minKb: p.minSizeKb,
          maxKb: p.maxSizeKb,
          targetDpi: p.targetDpi,
          cleanWhitePaper: _cleanWhiteBg,
          slateName: _addSlate ? _nameCtrl.text : null,
          slateDate: _addSlate ? _dateCtrl.text : null,
          slateImageBytes: slatePng,
          fitMode: p.requiresWhiteBgClean ? FitMode.contain : FitMode.cover,
        ));
      }

      await _step('Checking the result…');
      if (!mounted) return;
      HapticFeedback.lightImpact();
      final totalInput =
          _uploads.fold<int>(0, (s, u) => s + u.bytes.lengthInBytes);
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => VerificationReportScreen(
          preset: p,
          result: result,
          sourceSizeBytes: totalInput,
          sourceFileName: _uploads.length == 1
              ? _uploads.first.name
              : '${_uploads.length} files',
          slateText: (!_isPdfSlot && _addSlate)
              ? '${_nameCtrl.text.trim()} | ${_dateCtrl.text.trim()}'
              : null,
          whiteBgFilterApplied: !_isPdfSlot && _cleanWhiteBg,
          keptOriginal: keptOriginal,
        ),
      ));
    } on ShrinkException catch (e) {
      _showSnack(e.message, error: true);
    } catch (e) {
      _showSnack('Processing failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  // --------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final blocking = _blockingReason;

    return Scaffold(
      backgroundColor: c.canvas,
      appBar: SnapAppBar(
        title: _shortSlot(p.slotName),
        subtitle: PortalNaming.shortName(p.portalName),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding:
              const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.lg),
          decoration: BoxDecoration(
            color: c.surface,
            border:
                Border(top: BorderSide(color: c.border, width: c.borderWidth)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (blocking != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.sm),
                  child: Text(
                    blocking,
                    textAlign: TextAlign.center,
                    style: AppText.caption.copyWith(
                      fontWeight: FontWeight.w600,
                      color: c.warning,
                    ),
                  ),
                ),
              Semantics(
                button: true,
                label: 'Fit to portal spec',
                child: FilledButton(
                  onPressed: (_processing || blocking != null) ? null : _run,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: c.onPrimary,
                    minimumSize: const Size.fromHeight(54),
                    shape: const RoundedRectangleBorder(
                      borderRadius: Radii.mdAll,
                    ),
                  ),
                  child: _processing
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: c.onPrimary),
                            ),
                            const SizedBox(width: Space.md),
                            Flexible(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                child: Text(
                                  _stage,
                                  key: ValueKey(_stage),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                        )
                      : Text(
                          'Fit to portal spec',
                          style: AppText.bodyStrong
                              .copyWith(fontWeight: FontWeight.w700),
                        ),
                ),
              ),
              const SizedBox(height: Space.sm),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.lock_outline, size: 14, color: c.verified),
                  const SizedBox(width: Space.sm),
                  Flexible(
                    child: Text(
                      'Your documents are processed on your phone, never uploaded.',
                      style: AppText.caption.copyWith(color: c.mutedInk),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding:
            const EdgeInsets.fromLTRB(Space.xl, Space.xs, Space.xl, Space.xxl),
        children: [
          _SpecCard(preset: p),
          const SizedBox(height: Space.lg),
          _uploads.isEmpty ? _emptyUpload(c) : _uploadedList(c),
          if (_isPdfSlot) ...[
            const SizedBox(height: Space.md),
            _Note(
              icon: Icons.info_outline,
              text: _keepsOriginalPdf
                  ? 'Your PDF already fits the size limit, so it will be kept exactly as it is.'
                  : 'Pages are rebuilt as images to reach the size limit. Text in the PDF will not be selectable afterwards.',
            ),
          ],
          if (_isPdfSlot && _uploads.any((u) => !u.isPdf)) ...[
            const SizedBox(height: Space.lg),
            _OptionCard(
              children: [
                SwitchListTile(
                  title: const Text(
                    'Scanner look for photos',
                    style: AppText.bodyStrong,
                  ),
                  subtitle: const Text(
                      'Removes shadows and makes the paper white, so text stays sharp at small sizes'),
                  value: _scanLook,
                  onChanged: (v) => setState(() => _scanLook = v),
                ),
              ],
            ),
          ],
          if (!_isPdfSlot) ...[
            const SizedBox(height: Space.lg),
            _OptionCard(
              children: [
                SwitchListTile(
                  title: const Text(
                    'Add Candidate Name & Date of Photo Slate',
                    style: AppText.bodyStrong,
                  ),
                  subtitle:
                      const Text('Adds a name and date strip below the photo'),
                  value: _addSlate,
                  onChanged: (v) => setState(() => _addSlate = v),
                ),
                if (_addSlate)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                        Space.lg, 0, Space.lg, Space.lg),
                    child: Column(
                      children: [
                        TextField(
                          controller: _nameCtrl,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Candidate name',
                            hintText: 'As printed on your application',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: Space.md),
                        TextField(
                          controller: _dateCtrl,
                          keyboardType: TextInputType.datetime,
                          decoration: const InputDecoration(
                            labelText: 'Date of photograph (DD-MM-YYYY)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: Space.md),
            _OptionCard(
              children: [
                SwitchListTile(
                  title: const Text(
                    'Clean white paper',
                    style: AppText.bodyStrong,
                  ),
                  subtitle: Text(p.requiresWhiteBgClean
                      ? 'Removes shadows, makes the paper white and crops to the ink'
                      : 'Removes shadows and makes the paper white'),
                  value: _cleanWhiteBg,
                  onChanged: (v) => setState(() => _cleanWhiteBg = v),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _emptyUpload(AppColors c) {
    return Container(
      padding: const EdgeInsets.all(Space.xl),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.xlAll,
        border: c.cardBorder(),
      ),
      child: Column(
        children: [
          Text(
            _isPdfSlot ? 'Add your document' : 'Add your photo',
            style: AppText.section.copyWith(color: c.ink),
          ),
          const SizedBox(height: Space.xs),
          Text(
            _isPdfSlot
                ? 'Photos of each page, a scan, or a PDF. Up to $_maxPages pages.'
                : 'Take a new photo or pick one you already have.',
            textAlign: TextAlign.center,
            style: AppText.caption.copyWith(color: c.mutedInk),
          ),
          const SizedBox(height: Space.lg),
          Row(
            children: [
              _SourceButton(
                  icon: Icons.photo_camera_outlined,
                  label: 'Camera',
                  onTap: _pickCamera),
              const SizedBox(width: Space.sm),
              _SourceButton(
                  icon: Icons.photo_library_outlined,
                  label: 'Gallery',
                  onTap: _pickGallery),
              const SizedBox(width: Space.sm),
              _SourceButton(
                  icon: Icons.folder_open_outlined,
                  label: 'Files',
                  onTap: _pickFiles),
            ],
          ),
          const SizedBox(height: Space.md),
          Text(
            'JPG, PNG or PDF, up to 25 MB',
            style: AppText.caption.copyWith(color: c.mutedInk),
          ),
        ],
      ),
    );
  }

  Widget _uploadedList(AppColors c) {
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.xlAll,
        border: c.cardBorder(c.primary),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (int i = 0; i < _uploads.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: Row(
                children: [
                  _Thumb(upload: _uploads[i]),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isPdfSlot && _uploads.length > 1
                              ? 'Page ${i + 1}'
                              : _uploads[i].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.bodyStrong.copyWith(color: c.ink),
                        ),
                        Text(
                          '${(_uploads[i].bytes.lengthInBytes / 1024).toStringAsFixed(1)} KB'
                          '${_uploads[i].isPdf ? ' • PDF' : ''}',
                          style: AppText.caption.copyWith(
                            color: c.mutedInk,
                            fontFeatures: AppType.numbers.fontFeatures,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove',
                    icon: Icon(Icons.close, color: c.mutedInk),
                    onPressed: () => setState(() => _uploads.removeAt(i)),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              if (_isPdfSlot && _uploads.length < _maxPages)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _showSourceSheet,
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.add),
                    label: const Text('Add page'),
                  ),
                ),
              if (!_isPdfSlot)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _showSourceSheet,
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Change file'),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

String _shortSlot(String slotName) {
  final paren = slotName.indexOf(' (');
  return paren > 0 ? slotName.substring(0, paren) : slotName;
}

class _SpecCard extends StatelessWidget {
  final PortalPreset preset;

  const _SpecCard({required this.preset});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final p = preset;
    final isPdf = p.docFormat.toUpperCase() == 'PDF';
    final chips = <String>[
      if (!isPdf) '${p.targetWidthPx}×${p.targetHeightPx} px',
      '${p.minSizeKb}–${p.maxSizeKb} KB',
      if (!isPdf) '${p.targetDpi} DPI',
      p.docFormat.toUpperCase(),
    ];
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.xlAll,
        border: c.cardBorder(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            p.portalName,
            style: AppText.caption.copyWith(color: c.mutedInk),
          ),
          const SizedBox(height: Space.xs),
          Text(
            p.slotName,
            style: AppText.section.copyWith(color: c.ink),
          ),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final chip in chips)
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: Space.md, vertical: Space.xs),
                  decoration: BoxDecoration(
                    color: c.primaryWash,
                    borderRadius: Radii.pillAll,
                    border: c.highContrast ? c.cardBorder(c.primary) : null,
                  ),
                  child: Text(
                    chip,
                    style: AppText.caption.copyWith(
                      fontWeight: FontWeight.w600,
                      color: c.primary,
                      fontFeatures: AppType.numbers.fontFeatures,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                p.isVerified ? Icons.verified_outlined : Icons.info_outline,
                size: 16,
                color: p.isVerified ? c.verified : c.warning,
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  p.isVerified
                      ? 'Checked against the official notice on ${_date(p.lastVerified!)}.'
                      : 'Sizes are from our catalogue and not yet checked against this year\'s official notice. Please confirm them there.',
                  style: AppText.caption.copyWith(color: c.mutedInk),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
}

class _SourceButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SourceButton(
      {required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Expanded(
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: c.primaryWash,
          borderRadius: Radii.mdAll,
          child: InkWell(
            borderRadius: Radii.mdAll,
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 72),
              decoration: BoxDecoration(
                borderRadius: Radii.mdAll,
                border: c.highContrast ? c.cardBorder(c.primary) : null,
              ),
              padding: const EdgeInsets.symmetric(
                  vertical: Space.sm, horizontal: Space.xs),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: c.primary),
                  const SizedBox(height: Space.xs),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: AppText.bodyStrong.copyWith(color: c.primary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  final _Upload upload;

  const _Thumb({required this.upload});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final box = BoxDecoration(
      color: c.primaryWash,
      borderRadius: Radii.smAll,
    );
    if (upload.isPdf) {
      return Container(
        width: 52,
        height: 52,
        decoration: box,
        child: Icon(Icons.picture_as_pdf_outlined, color: c.danger),
      );
    }
    return ClipRRect(
      borderRadius: Radii.smAll,
      child: Image.memory(
        upload.bytes,
        width: 52,
        height: 52,
        fit: BoxFit.cover,
        cacheWidth: 156,
        errorBuilder: (_, __, ___) => Container(
          width: 52,
          height: 52,
          decoration: box,
          child: Icon(Icons.image_outlined, color: c.primary),
        ),
      ),
    );
  }
}

class _OptionCard extends StatelessWidget {
  final List<Widget> children;

  const _OptionCard({required this.children});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.lgAll,
        border: c.cardBorder(),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _Note extends StatelessWidget {
  final IconData icon;
  final String text;

  const _Note({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: c.mutedInk),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Text(text, style: AppText.caption.copyWith(color: c.mutedInk)),
        ),
      ],
    );
  }
}
