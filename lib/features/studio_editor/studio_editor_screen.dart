import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart' hide PickedFile;

import '../../core/security/file_validator.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/binary_kb_compressor.dart';
import '../../core/utils/compliance_checker.dart';
import '../../core/utils/pdf_rasterizer.dart';
import '../../core/pdf/pdf_compressor.dart';
import '../../core/pdf/pdf_tools.dart' show PdfToolException;
import '../../core/utils/pdf_shrinker.dart';
import '../../core/utils/slate_renderer.dart';
import '../../core/widgets/page_header.dart';
import '../../models/input_file.dart';
import '../../models/portal_group.dart';
import '../../models/portal_preset.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/job_gate.dart';
import '../pro/pro_widgets.dart';
import '../tools/split_pdf_screen.dart';
import '../tools/unlock_pdf_screen.dart';
import '../tools/widgets/tool_common.dart' show PickedFile;
import '../verification_report/verification_report_screen.dart';
import 'widgets/spec_card.dart';
import 'widgets/upload_list.dart';
import 'widgets/source_buttons.dart';
import 'widgets/option_cards.dart';
import '../../core/utils/formatters.dart';

/// Studio: upload, set options, fit to the portal spec. No ads on this
/// screen; once the monthly free uses are used up, a short ad plays on the
/// processing screen while the file is made.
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

class _StudioEditorScreenState extends State<StudioEditorScreen> {
  late bool _addSlate;
  late bool _cleanWhiteBg;

  /// PDF slots: give phone photos of pages a clean "scanner" look.
  bool _scanLook = true;
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _dateCtrl =
      TextEditingController(text: _formatToday());
  final ImagePicker _picker = ImagePicker();

  final List<StudioUpload> _uploads = [];
  bool _processing = false;

  /// Human-readable step shown on the button while processing.
  String _stage = '';

  /// The running job (forwards each step to the processing screen).
  JobPass? _pass;

  Future<void> _step(String label) async {
    if (!mounted) return;
    setState(() => _stage = label);
    _pass?.stage(label);
    // Let the new label paint before the heavy work starts.
    await WidgetsBinding.instance.endOfFrame;
  }

  static const int _maxPages = PdfRasterizer.maxPages;

  PortalPreset get p => widget.preset;
  bool get _isPdfSlot => p.docFormat.toUpperCase() == 'PDF';

  static String _formatToday() => formatDdMmYyyy(DateTime.now());

  @override
  void initState() {
    super.initState();
    _addSlate = p.requiresNameDopSlate && !p.flexibleSize;
    _cleanWhiteBg = p.requiresWhiteBgClean;
    _nameCtrl.addListener(() => setState(() {}));
    _dateCtrl.addListener(() => setState(() {}));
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
      final upload = StudioUpload(bytes, name, mime);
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

  void _showSnack(
    String message, {
    bool error = false,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!mounted) return;
    final c = AppColors.of(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        message,
        style: error ? TextStyle(color: c.onPrimary) : null,
      ),
      backgroundColor: error ? c.danger : null,
      behavior: SnackBarBehavior.floating,
      action: actionLabel != null && onAction != null
          ? SnackBarAction(
              label: actionLabel,
              textColor: error ? c.onPrimary : c.primary,
              onPressed: onAction,
            )
          : null,
    ));
  }

  void _reorderUpload(int oldIndex, int newIndex) {
    if (oldIndex < 0 ||
        newIndex < 0 ||
        oldIndex >= _uploads.length ||
        newIndex >= _uploads.length) {
      return;
    }
    setState(() {
      final item = _uploads.removeAt(oldIndex);
      _uploads.insert(newIndex, item);
    });
  }

  Future<void> _pickSlateDate() async {
    DateTime initial = DateTime.now();
    final parts = _dateCtrl.text.trim().split('-');
    if (parts.length == 3) {
      final d = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      final y = int.tryParse(parts[2]);
      if (d != null && m != null && y != null && y >= 1950 && y <= 2100) {
        initial = DateTime(y, m, d);
      }
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1950),
      lastDate: DateTime(DateTime.now().year + 5),
    );
    if (picked != null && mounted) {
      _dateCtrl.text = formatDdMmYyyy(picked);
    }
  }

  Future<void> _editUploadImage(int index) async {
    if (index < 0 || index >= _uploads.length) return;
    final upload = _uploads[index];
    if (upload.isPdf) return;
    final edited = await showDialog<Uint8List>(
      context: context,
      builder: (_) => _StudioCropDialog(
        imageBytes: upload.bytes,
        isPng: upload.mime == SupportedDocMime.png,
        lockedAspectRatio: (!_isPdfSlot && !p.flexibleSize)
            ? p.targetWidthPx / p.targetHeightPx
            : null,
      ),
    );
    if (edited == null || !mounted) return;
    setState(() {
      _uploads[index] = StudioUpload(edited, upload.name, upload.mime);
    });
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

  /// Photos and/or PDFs rebuilt as page images and compressed into one PDF.
  /// [fellBack]: a single PDF that couldn't reach the limit with its text
  /// kept.
  Future<ShrinkResult> _rebuildAsImages({required bool fellBack}) async {
    final pages = <Uint8List>[];
    final cleanIdx = <int>{};
    for (final u in _uploads) {
      if (!u.isPdf && _scanLook) cleanIdx.add(pages.length);
      if (u.isPdf) {
        await _step('Reading PDF pages…');
        final room = _maxPages - pages.length;
        // Ask for one page more than fits, so a longer PDF is noticed
        // instead of silently losing its last pages.
        final read = await PdfRasterizer.rasterize(
          u.bytes,
          dpi: p.targetDpi.toDouble(),
          pageLimit: room + 1,
        );
        if (read.length > room) {
          throw ShrinkException(
            ShrinkErrorCode.decodeCorrupt,
            fellBack
                ? 'This PDF can only reach ${p.maxSizeKb} KB by rebuilding its pages as images, '
                    'which works for up to $_maxPages pages. Split it first with Split & extract pages.'
                : 'Pages can be rebuilt as images for up to $_maxPages pages in total. '
                    'Remove some files or split the PDF first.',
          );
        }
        pages.addAll(read);
      } else {
        if (pages.length >= _maxPages) {
          throw const ShrinkException(ShrinkErrorCode.decodeCorrupt,
              'Up to $_maxPages pages fit in one PDF. Remove some files.');
        }
        pages.add(u.bytes);
      }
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
    return ShrinkResult(
      outputBytes: pdf.pdfBytes,
      appliedQuality: pdf.appliedJpegQuality,
      paddedBytesCount: pdf.paddedBytesCount,
      width: p.targetWidthPx,
      height: p.targetHeightPx,
      dpi: p.targetDpi,
      durationMs: pdf.durationMs,
      pageCount: pdf.pageCount,
      qualityWarnings: [
        if (fellBack)
          'Shrinking the pictures alone couldn\'t reach ${p.maxSizeKb} KB, so the pages were '
              'rebuilt as images. Text in this PDF can\'t be selected or searched.',
        ...pdf.qualityWarnings,
      ],
    );
  }

  void _showProcessingError(String message) {
    final lower = message.toLowerCase();
    final firstPdf = _uploads.where((u) => u.isPdf).firstOrNull;
    if (firstPdf != null &&
        (lower.contains('password') || lower.contains('unlock'))) {
      _showSnack(
        message,
        error: true,
        actionLabel: 'Unlock PDF',
        onAction: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => UnlockPdfScreen(
              initialFile: PickedFile(firstPdf.bytes, firstPdf.name)),
        )),
      );
      return;
    }
    if (firstPdf != null &&
        lower.contains('page') &&
        (lower.contains('split') || lower.contains('20'))) {
      _showSnack(
        message,
        error: true,
        actionLabel: 'Split PDF',
        onAction: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => SplitPdfScreen(
              initialFile: PickedFile(firstPdf.bytes, firstPdf.name)),
        )),
      );
      return;
    }
    _showSnack(message, error: true);
  }

  Future<void> _run() async {
    if (_processing) return;
    for (final u in _uploads.where((u) => u.isPdf)) {
      if (PdfShrinker.isEncryptedPdf(u.bytes)) {
        _showSnack(
          '${u.name} is password-protected. Unlock it before fitting.',
          error: true,
          actionLabel: 'Unlock PDF',
          onAction: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) =>
                UnlockPdfScreen(initialFile: PickedFile(u.bytes, u.name)),
          )),
        );
        return;
      }
    }
    setState(() {
      _processing = true;
      _stage = 'Getting started…';
    });
    // A PDF that already fits is kept as it is: nothing is made, so it
    // needs no free use and no ad.
    final keepAsIs = _isPdfSlot && _keepsOriginalPdf;
    JobPass? pass;
    if (!keepAsIs) {
      final firstImage = _uploads.where((u) => !u.isPdf).firstOrNull;
      pass = await JobGate.start(
        context,
        tool: ToolId.studio,
        inputKey:
            JobKey.of([for (final u in _uploads) u.bytes], extra: p.presetId),
        title: 'Making your file',
        firstStage: 'Getting started…',
        fileLabel: _uploads.length == 1
            ? _uploads.first.name
            : '${_uploads.length} files',
        previewImage: firstImage?.bytes,
      );
      if (pass == null) {
        if (mounted) setState(() => _processing = false);
        return;
      }
    }
    _pass = pass;
    try {
      late final ShrinkResult result;
      bool keptOriginal = false;
      Uint8List? previewSource;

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
          // One PDF: shrink the pictures inside it and keep everything else
          // (text, links, bookmarks, forms, every page).
          PdfCompressResult? kept;
          final singlePdf = _uploads.length == 1 && _uploads.first.isPdf;
          if (singlePdf) {
            await _step('Shrinking the pictures in your PDF…');
            final sw = Stopwatch()..start();
            kept = await PdfCompressor.compress(_uploads.first.bytes,
                minKb: p.minSizeKb, maxKb: p.maxSizeKb, targetDpi: p.targetDpi);
            if (kept != null) {
              result = ShrinkResult(
                outputBytes: kept.bytes,
                appliedQuality: kept.jpegQuality ?? 100,
                paddedBytesCount: kept.paddedBytes,
                width: p.targetWidthPx,
                height: p.targetHeightPx,
                dpi: p.targetDpi,
                durationMs: sw.elapsedMilliseconds,
                pageCount: kept.pageCount,
                qualityWarnings: kept.warnings,
              );
            }
          }
          if (kept == null) {
            result = await _rebuildAsImages(fellBack: singlePdf);
          }
        }
      } else {
        final u = _uploads.first;
        final source = u.isPdf
            ? (await PdfRasterizer.rasterize(u.bytes,
                    dpi: p.targetDpi.toDouble(), pageLimit: 1))
                .first
            : u.bytes;
        previewSource = source;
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
        await _step(p.flexibleSize
            ? 'Compressing to ${p.minSizeKb}–${p.maxSizeKb} KB…'
            : 'Resizing to ${p.targetWidthPx}×${p.targetHeightPx} px, ${p.minSizeKb}–${p.maxSizeKb} KB…');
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
          fitMode: p.flexibleSize
              ? FitMode.keepShape
              : (p.requiresWhiteBgClean ? FitMode.contain : FitMode.cover),
        ));
      }

      await _step('Checking the result…');
      if (!mounted) return;
      HapticFeedback.lightImpact();
      final totalInput =
          _uploads.fold<int>(0, (s, u) => s + u.bytes.lengthInBytes);
      Widget report(BuildContext _) => VerificationReportScreen(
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
            sourcePreviewBytes: previewSource,
            keptOriginal: keptOriginal,
          );
      if (pass != null) {
        await pass.deliver(context, report);
      } else {
        await Navigator.of(context).push(MaterialPageRoute(builder: report));
      }
    } on ShrinkException catch (e) {
      _showProcessingError(e.message);
    } on PdfToolException catch (e) {
      _showProcessingError(e.message);
    } catch (e) {
      _showSnack('Processing failed: $e', error: true);
    } finally {
      pass?.end();
      _pass = null;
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
        title: shortSlotName(p.slotName),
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
                    // Keep active solid contrast during processing, and
                    // muted readable contrast when disabled before upload.
                    disabledBackgroundColor:
                        _processing ? c.primary : c.primaryWash,
                    disabledForegroundColor:
                        _processing ? c.onPrimary : c.mutedInk,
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
          SpecCard(preset: p),
          const SizedBox(height: Space.lg),
          _uploads.isEmpty
              ? _emptyUpload(c)
              : UploadList(
                  uploads: _uploads,
                  isPdfSlot: _isPdfSlot,
                  canAddMore: _uploads.length < _maxPages,
                  onRemove: (i) => setState(() => _uploads.removeAt(i)),
                  onAdd: _showSourceSheet,
                  onReorder: _reorderUpload,
                  onEditImage: _editUploadImage,
                ),
          if (_isPdfSlot) ...[
            const SizedBox(height: Space.md),
            StudioNote(
              icon: Icons.info_outline,
              text: _keepsOriginalPdf
                  ? 'Your PDF already fits the size limit, so it will be kept exactly as it is.'
                  : (_uploads.length == 1 && _uploads.first.isPdf)
                      ? 'The pictures inside your PDF are shrunk; its text, links and bookmarks stay as they are. If that can\'t reach the limit, pages are rebuilt as images and the text can\'t be selected.'
                      : 'Pages are rebuilt as images to reach the size limit. Text in the PDF will not be selectable afterwards.',
            ),
          ],
          if (_isPdfSlot && _uploads.any((u) => !u.isPdf)) ...[
            const SizedBox(height: Space.lg),
            OptionCard(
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
            if (!p.flexibleSize)
              OptionCard(
                children: [
                  SwitchListTile(
                    title: const Text(
                      'Add Candidate Name & Date of Photo Slate',
                      style: AppText.bodyStrong,
                    ),
                    subtitle: const Text(
                        'Adds a name and date strip below the photo'),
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
                            decoration: InputDecoration(
                              labelText: 'Date of photograph (DD-MM-YYYY)',
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                tooltip: 'Pick date',
                                icon: const Icon(Icons.calendar_today_outlined),
                                onPressed: _pickSlateDate,
                              ),
                            ),
                          ),
                          const SizedBox(height: Space.md),
                          _SlatePreview(
                            name: _nameCtrl.text,
                            date: _dateCtrl.text,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            const SizedBox(height: Space.md),
            OptionCard(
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
          const SizedBox(height: Space.lg),
          const FreeUsesNote(),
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
                ? 'Photos of each page, a scan, or a PDF. Up to $_maxPages photos; a PDF may have more pages.'
                : 'Take a new photo or pick one you already have.',
            textAlign: TextAlign.center,
            style: AppText.caption.copyWith(color: c.mutedInk),
          ),
          const SizedBox(height: Space.lg),
          Row(
            children: [
              SourceButton(
                  icon: Icons.photo_camera_outlined,
                  label: 'Camera',
                  onTap: _pickCamera),
              const SizedBox(width: Space.sm),
              SourceButton(
                  icon: Icons.photo_library_outlined,
                  label: 'Gallery',
                  onTap: _pickGallery),
              const SizedBox(width: Space.sm),
              SourceButton(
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
}

class _SlatePreview extends StatelessWidget {
  final String name;
  final String date;

  const _SlatePreview({required this.name, required this.date});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final displayName =
        name.trim().isEmpty ? 'CANDIDATE NAME' : name.trim().toUpperCase();
    final displayDate = date.trim().isEmpty ? 'DD-MM-YYYY' : date.trim();
    return Container(
      width: double.infinity,
      padding:
          const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
      decoration: BoxDecoration(
        color: c.canvas,
        borderRadius: Radii.smAll,
        border: Border.all(color: c.border, width: c.borderWidth),
      ),
      child: Column(
        children: [
          Text(
            'Slate preview',
            style: AppText.caption.copyWith(color: c.mutedInk),
          ),
          const SizedBox(height: Space.xs),
          Text(
            displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: AppText.bodyStrong.copyWith(
              color: c.ink,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          Text(
            'DOP: $displayDate',
            textAlign: TextAlign.center,
            style: AppText.caption.copyWith(
              color: c.ink,
              fontFeatures: AppType.numbers.fontFeatures,
            ),
          ),
        ],
      ),
    );
  }
}

({Uint8List bytes, int width, int height})? _bakeForEdit(Uint8List raw) {
  final decoded = img.decodeImage(raw);
  if (decoded == null) return null;
  final baked = img.bakeOrientation(decoded);
  return (
    bytes: Uint8List.fromList(img.encodeJpg(baked, quality: 92)),
    width: baked.width,
    height: baked.height,
  );
}

({Uint8List bytes, int width, int height})? _rotateForEdit(Uint8List raw) {
  final decoded = img.decodeImage(raw);
  if (decoded == null) return null;
  final rotated = img.copyRotate(decoded, angle: 90);
  return (
    bytes: Uint8List.fromList(img.encodeJpg(rotated, quality: 92)),
    width: rotated.width,
    height: rotated.height,
  );
}

Uint8List? _applyCropEdit(
  ({Uint8List bytes, Rect normRect, bool isPng}) args,
) {
  final decoded = img.decodeImage(args.bytes);
  if (decoded == null) return null;
  final x =
      (args.normRect.left * decoded.width).round().clamp(0, decoded.width - 1);
  final y =
      (args.normRect.top * decoded.height).round().clamp(0, decoded.height - 1);
  final w =
      (args.normRect.width * decoded.width).round().clamp(1, decoded.width - x);
  final h = (args.normRect.height * decoded.height)
      .round()
      .clamp(1, decoded.height - y);
  final cropped = img.copyCrop(decoded, x: x, y: y, width: w, height: h);
  return Uint8List.fromList(
    args.isPng ? img.encodePng(cropped) : img.encodeJpg(cropped, quality: 95),
  );
}

class _StudioCropDialog extends StatefulWidget {
  final Uint8List imageBytes;
  final bool isPng;
  final double? lockedAspectRatio;

  const _StudioCropDialog({
    required this.imageBytes,
    required this.isPng,
    this.lockedAspectRatio,
  });

  @override
  State<_StudioCropDialog> createState() => _StudioCropDialogState();
}

class _StudioCropDialogState extends State<_StudioCropDialog> {
  Uint8List? _working;
  int _imgW = 1;
  int _imgH = 1;
  Rect _crop = const Rect.fromLTWH(0, 0, 1, 1);
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _initImage();
  }

  Rect _defaultCropFor(int w, int h) {
    final target = widget.lockedAspectRatio;
    if (target == null || w <= 0 || h <= 0) {
      return const Rect.fromLTWH(0.05, 0.05, 0.90, 0.90);
    }
    final imgAspect = w / h;
    double rw = 1.0;
    double rh = 1.0;
    if (imgAspect > target) {
      rw = (target / imgAspect).clamp(0.15, 1.0);
    } else {
      rh = (imgAspect / target).clamp(0.15, 1.0);
    }
    return Rect.fromLTWH((1 - rw) / 2, (1 - rh) / 2, rw, rh);
  }

  Future<void> _initImage() async {
    final baked = await compute(_bakeForEdit, widget.imageBytes);
    if (!mounted) return;
    if (baked == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _working = baked.bytes;
      _imgW = baked.width;
      _imgH = baked.height;
      _crop = _defaultCropFor(baked.width, baked.height);
      _busy = false;
    });
  }

  Future<void> _rotate90() async {
    final bytes = _working;
    if (bytes == null || _busy) return;
    setState(() => _busy = true);
    final rotated = await compute(_rotateForEdit, bytes);
    if (!mounted) return;
    if (rotated != null) {
      setState(() {
        _working = rotated.bytes;
        _imgW = rotated.width;
        _imgH = rotated.height;
        _crop = _defaultCropFor(rotated.width, rotated.height);
        _busy = false;
      });
    } else {
      setState(() => _busy = false);
    }
  }

  Future<void> _apply() async {
    final bytes = _working;
    if (bytes == null || _busy) return;
    setState(() => _busy = true);
    final out = await compute(
      _applyCropEdit,
      (bytes: bytes, normRect: _crop, isPng: widget.isPng),
    );
    if (!mounted) return;
    Navigator.of(context).pop(out);
  }

  void _panCrop(Offset delta, double boxW, double boxH) {
    final dx = delta.dx / boxW;
    final dy = delta.dy / boxH;
    final nextLeft = (_crop.left + dx).clamp(0.0, 1.0 - _crop.width);
    final nextTop = (_crop.top + dy).clamp(0.0, 1.0 - _crop.height);
    setState(() {
      _crop = Rect.fromLTWH(nextLeft, nextTop, _crop.width, _crop.height);
    });
  }

  void _resizeBottomRight(Offset delta, double boxW, double boxH) {
    const minSide = 0.15;
    final target = widget.lockedAspectRatio;
    double nextW =
        (_crop.width + delta.dx / boxW).clamp(minSide, 1.0 - _crop.left);
    double nextH =
        (_crop.height + delta.dy / boxH).clamp(minSide, 1.0 - _crop.top);
    if (target != null && _imgW > 0 && _imgH > 0) {
      final normRatio = target / (_imgW / _imgH);
      nextH = (nextW / normRatio).clamp(minSide, 1.0 - _crop.top);
      nextW = (nextH * normRatio).clamp(minSide, 1.0 - _crop.left);
      nextH = nextW / normRatio;
    }
    setState(() {
      _crop = Rect.fromLTWH(_crop.left, _crop.top, nextW, nextH);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Dialog.fullscreen(
      backgroundColor: c.canvas,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: Space.md, vertical: Space.sm),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.lockedAspectRatio != null
                          ? 'Crop to portal ratio & rotate'
                          : 'Crop & rotate',
                      style: AppText.section.copyWith(color: c.ink),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Rotate 90 degrees',
                    onPressed: _busy ? null : _rotate90,
                    icon: Icon(Icons.rotate_right, color: c.ink),
                  ),
                  IconButton(
                    tooltip: 'Close cropper',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close, color: c.ink),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(Space.md),
                child: _working == null
                    ? const Center(child: CircularProgressIndicator())
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final imgRatio = _imgW / _imgH;
                          final maxW = constraints.maxWidth;
                          final maxH = constraints.maxHeight;
                          double dispW = maxW;
                          double dispH = dispW / imgRatio;
                          if (dispH > maxH) {
                            dispH = maxH;
                            dispW = dispH * imgRatio;
                          }
                          final rectPx = Rect.fromLTWH(
                            _crop.left * dispW,
                            _crop.top * dispH,
                            _crop.width * dispW,
                            _crop.height * dispH,
                          );
                          return Center(
                            child: SizedBox(
                              width: dispW,
                              height: dispH,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.memory(
                                    _working!,
                                    fit: BoxFit.fill,
                                    gaplessPlayback: true,
                                  ),
                                  Positioned.fromRect(
                                    rect: rectPx,
                                    child: GestureDetector(
                                      onPanUpdate: (d) =>
                                          _panCrop(d.delta, dispW, dispH),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          border: Border.all(
                                              color: c.primary, width: 2.5),
                                          color: c.primaryWash.withAlpha(40),
                                        ),
                                        child: Align(
                                          alignment: Alignment.bottomRight,
                                          child: GestureDetector(
                                            onPanUpdate: (d) =>
                                                _resizeBottomRight(
                                                    d.delta, dispW, dispH),
                                            child: Container(
                                              width: 32,
                                              height: 32,
                                              decoration: BoxDecoration(
                                                color: c.primary,
                                                borderRadius:
                                                    const BorderRadius.only(
                                                  topLeft:
                                                      Radius.circular(Radii.sm),
                                                ),
                                              ),
                                              child: Icon(
                                                Icons.open_in_full,
                                                size: 16,
                                                color: c.onPrimary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(Space.lg),
              child: Row(
                children: [
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => setState(
                            () => _crop = _defaultCropFor(_imgW, _imgH)),
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(96, 48)),
                    child: const Text('Reset'),
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: FilledButton(
                      onPressed: _busy ? null : _apply,
                      style: FilledButton.styleFrom(
                        backgroundColor: c.primary,
                        foregroundColor: c.onPrimary,
                        minimumSize: const Size.fromHeight(48),
                        shape: const RoundedRectangleBorder(
                            borderRadius: Radii.mdAll),
                      ),
                      child: const Text('Apply crop'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
