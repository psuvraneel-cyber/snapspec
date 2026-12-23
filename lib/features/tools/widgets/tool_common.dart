import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/ads/ad_service.dart';
import '../../../core/pdf/pdf_tools.dart';
import '../../../core/photo/platform_decode.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/page_header.dart';
import '../../../core/widgets/responsive_layout.dart';

/// A file chosen by the user.
class PickedFile {
  final Uint8List bytes;
  final String name;
  const PickedFile(this.bytes, this.name);
  String get sizeLabel => formatBytes(bytes.length);
}

/// A file a tool produced.
class ToolOutput {
  final String name;
  final Uint8List bytes;
  final String mime;
  const ToolOutput(this.name, this.bytes, this.mime);
  bool get isPdf => mime == 'application/pdf';
  bool get isImage => mime.startsWith('image/');
}

String formatBytes(int bytes) => bytes >= 1024 * 1024
    ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
    : bytes >= 1024
        ? '${(bytes / 1024).toStringAsFixed(1)} KB'
        : '$bytes bytes';

/// Limits that keep big jobs from exhausting phone memory.
class ToolLimits {
  static const int maxPdfBytes = 100 * 1024 * 1024;
  static const int maxImageBytes = 25 * 1024 * 1024;
  static const int maxFiles = 30;
}

/// File pickers shared by the tools. Each returns an empty list when the
/// user cancels, and reports problems through [onError].
class ToolPickers {
  ToolPickers._();

  static void _suppressAppOpen(BuildContext? context) {
    if (context == null) return;
    try {
      ProviderScope.containerOf(context, listen: false)
          .read(adServiceProvider)
          .suppressNextAppOpen();
    } catch (_) {
      // Bare widget tests may omit ProviderScope.
    }
  }

  static Future<List<PickedFile>> pdfs(BuildContext context,
      {bool multiple = false, required void Function(String) onError}) async {
    _suppressAppOpen(context);
    try {
      final r = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
        allowMultiple: multiple,
        withData: true,
      );
      if (r == null) return const [];
      final out = <PickedFile>[];
      for (final f in r.files.take(ToolLimits.maxFiles)) {
        if (f.size > ToolLimits.maxPdfBytes) {
          onError('${f.name} is over 100 MB. Pick a smaller PDF.');
          continue;
        }
        var bytes = f.bytes;
        if (bytes == null && f.path != null) {
          bytes = await File(f.path!).readAsBytes();
        }
        if (bytes == null) continue;
        if (bytes.length > ToolLimits.maxPdfBytes) {
          onError('${f.name} is over 100 MB. Pick a smaller PDF.');
          continue;
        }
        out.add(PickedFile(bytes, f.name));
      }
      if (r.files.length > ToolLimits.maxFiles) {
        onError('Only the first ${ToolLimits.maxFiles} files were added.');
      }
      return out;
    } catch (e) {
      onError('Could not open the file: $e');
      return const [];
    }
  }

  /// Camera, gallery or files. HEIC photos are converted so every tool can
  /// read them.
  static Future<List<PickedFile>> images(BuildContext context,
      {bool multiple = true,
      bool allowCamera = true,
      required void Function(String) onError}) async {
    final c = AppColors.of(context);
    final source = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: c.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (allowCamera)
              ListTile(
                leading: Icon(Icons.photo_camera_outlined, color: c.primary),
                title: const Text('Camera'),
                onTap: () => Navigator.pop(ctx, 'camera'),
              ),
            ListTile(
              leading: Icon(Icons.photo_library_outlined, color: c.primary),
              title: const Text('Gallery'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            ListTile(
              leading: Icon(Icons.folder_open_outlined, color: c.primary),
              title: const Text('Files'),
              onTap: () => Navigator.pop(ctx, 'files'),
            ),
          ],
        ),
      ),
    );
    if (source == null || !context.mounted) return const [];
    _suppressAppOpen(context);
    final raw = <PickedFile>[];
    try {
      final picker = ImagePicker();
      if (source == 'camera') {
        final f = await picker.pickImage(source: ImageSource.camera);
        if (f != null) raw.add(PickedFile(await f.readAsBytes(), f.name));
      } else if (source == 'gallery') {
        final files = multiple
            ? await picker.pickMultiImage(limit: ToolLimits.maxFiles)
            : [
                if (await picker.pickImage(source: ImageSource.gallery)
                    case final f?)
                  f
              ];
        for (final f in files) {
          raw.add(PickedFile(await f.readAsBytes(), f.name));
        }
      } else {
        final r = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: const [
            'jpg',
            'jpeg',
            'png',
            'webp',
            'heic',
            'heif',
            'gif',
            'bmp'
          ],
          allowMultiple: multiple,
          withData: true,
        );
        for (final f
            in r?.files.take(ToolLimits.maxFiles) ?? <PlatformFile>[]) {
          if (f.size > ToolLimits.maxImageBytes) {
            onError('${f.name} is over 25 MB. Pick a smaller image.');
            continue;
          }
          var bytes = f.bytes;
          if (bytes == null && f.path != null) {
            bytes = await File(f.path!).readAsBytes();
          }
          if (bytes != null) raw.add(PickedFile(bytes, f.name));
        }
      }
    } catch (e) {
      onError('Could not open the photo: $e');
      return const [];
    }
    final out = <PickedFile>[];
    for (final f in raw) {
      if (f.bytes.length > ToolLimits.maxImageBytes) {
        onError('${f.name} is over 25 MB. Pick a smaller image.');
        continue;
      }
      final readable = await PlatformDecode.toReadable(f.bytes);
      if (readable == null) {
        onError('${f.name} isn\'t an image SnapSpec can open.');
        continue;
      }
      out.add(PickedFile(readable, f.name));
    }
    return out;
  }

  /// Google's on-device document scanner (edge detection, perspective fix,
  /// clean-up). Returns the page images in order.
  static Future<List<PickedFile>> scan(
      {BuildContext? context,
      required void Function(String) onError,
      int pageLimit = 20}) async {
    _suppressAppOpen(context);
    final scanner = DocumentScanner(
      options: DocumentScannerOptions(
        documentFormats: const {DocumentFormat.jpeg},
        mode: ScannerMode.full,
        pageLimit: pageLimit,
        isGalleryImport: true,
      ),
    );
    try {
      final result = await scanner.scanDocument();
      final out = <PickedFile>[];
      var i = 1;
      for (final path in result.images ?? const <String>[]) {
        final p =
            path.startsWith('file://') ? Uri.parse(path).toFilePath() : path;
        out.add(
            PickedFile(await File(p).readAsBytes(), 'scan_page_${i++}.jpg'));
      }
      return out;
    } catch (e) {
      final msg = '$e';
      // Closing the scanner without scanning is not an error.
      if (!msg.toLowerCase().contains('cancel')) {
        onError('The scanner could not start: $msg');
      }
      return const [];
    } finally {
      await scanner.close();
    }
  }
}

/// Screen layout shared by the tools: content on top, one primary button
/// pinned at the bottom (no ads here).
/// Prompts before discarding unsaved edits on predictive back / back button.
Future<bool> confirmDiscardChanges(
  BuildContext context, {
  String title = 'Discard changes?',
  String message = 'Your unsaved edits will be lost if you go back.',
}) async {
  final c = AppColors.of(context);
  final discard = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.surface,
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Keep editing'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: c.danger,
            foregroundColor: c.onPrimary,
            minimumSize: const Size(48, 48),
          ),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Discard'),
        ),
      ],
    ),
  );
  return discard == true;
}

class ToolScaffold extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final bool busy;
  final String? busyLabel;
  final String? hint;

  const ToolScaffold({
    super.key,
    required this.title,
    this.subtitle,
    required this.children,
    required this.primaryLabel,
    required this.onPrimary,
    this.busy = false,
    this.busyLabel,
    this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: SnapAppBar(title: title, subtitle: subtitle),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final sidePad = math.max(
            Space.xl,
            (constraints.maxWidth - AppBreakpoints.maxContentWidth) / 2,
          );
          return ListView(
            padding: EdgeInsets.fromLTRB(sidePad, Space.md, sidePad, Space.xxl),
            children: children,
          );
        },
      ),
      bottomNavigationBar: AdaptiveBottomBar(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hint != null && !busy)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: Text(hint!,
                    textAlign: TextAlign.center,
                    style: AppText.caption.copyWith(
                        fontWeight: FontWeight.w600, color: c.warning)),
              ),
            FilledButton(
              onPressed: busy ? null : onPrimary,
              style: FilledButton.styleFrom(
                animationDuration: Duration.zero,
                backgroundColor: c.primary,
                foregroundColor: c.onPrimary,
                disabledBackgroundColor: busy ? c.primary : c.primaryWash,
                disabledForegroundColor: busy ? c.onPrimary : c.mutedInk,
                minimumSize: const Size.fromHeight(54),
                shape: const RoundedRectangleBorder(borderRadius: Radii.mdAll),
              ),
              child: busy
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
                            child: Text(busyLabel ?? 'Working…',
                                overflow: TextOverflow.ellipsis)),
                      ],
                    )
                  : Text(primaryLabel,
                      style: AppText.bodyStrong
                          .copyWith(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}

/// White card with a title, used for tool sections.
class ToolCard extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  const ToolCard({super.key, this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: Space.lg),
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.xlAll,
        border: c.cardBorder(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(title!, style: AppText.section.copyWith(color: c.ink)),
            const SizedBox(height: Space.md),
          ],
          ...children,
        ],
      ),
    );
  }
}

/// Big "add files" button shown while a tool has no input yet.
class AddFilesButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String caption;
  final VoidCallback onTap;
  const AddFilesButton({
    super.key,
    required this.icon,
    required this.label,
    required this.caption,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Material(
      color: c.primaryWash,
      borderRadius: Radii.xlAll,
      child: InkWell(
        borderRadius: Radii.xlAll,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
              vertical: Space.xxl, horizontal: Space.lg),
          child: Column(
            children: [
              Icon(icon, size: 40, color: c.primary),
              const SizedBox(height: Space.sm),
              Text(label,
                  style: AppText.bodyStrong
                      .copyWith(color: c.primary, fontWeight: FontWeight.w700)),
              const SizedBox(height: Space.xs),
              Text(caption,
                  textAlign: TextAlign.center,
                  style: AppText.caption.copyWith(color: c.mutedInk)),
            ],
          ),
        ),
      ),
    );
  }
}

void showToolSnack(BuildContext context, String text, {bool error = false}) {
  if (!context.mounted) return;
  final c = AppColors.of(context);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(text, style: error ? TextStyle(color: c.onPrimary) : null),
    backgroundColor: error ? c.danger : null,
    behavior: SnackBarBehavior.floating,
  ));
}

/// Bounded in-memory thumbnail cache shared across PDF screens.
class PdfThumbCache {
  PdfThumbCache._();
  static const int _maxEntries = 48;
  static final Map<String, Uint8List> _entries = <String, Uint8List>{};

  static String _fingerprint(Uint8List b) {
    var h = b.length;
    if (b.isNotEmpty) {
      final step = (b.length / 16).ceil();
      for (var i = 0; i < b.length; i += step) {
        h = (h * 31 + b[i]) & 0x7fffffff;
      }
      h = (h * 31 + b.last) & 0x7fffffff;
    }
    return '${b.length}_$h';
  }

  static String keyFor(Uint8List pdf, int page, int maxSide) =>
      '${_fingerprint(pdf)}:$page:$maxSide';

  static Uint8List? get(String key) {
    final val = _entries.remove(key);
    if (val != null) _entries[key] = val;
    return val;
  }

  static void put(String key, Uint8List bytes) {
    _entries.remove(key);
    _entries[key] = bytes;
    while (_entries.length > _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }
}

/// Rendered preview of one PDF page (rendered once, then cached).
class PdfPageThumb extends StatefulWidget {
  final Uint8List pdf;
  final int page;
  final int quarterTurns;
  final int maxSide;
  const PdfPageThumb({
    super.key,
    required this.pdf,
    required this.page,
    this.quarterTurns = 0,
    this.maxSide = 240,
  });

  @override
  State<PdfPageThumb> createState() => _PdfPageThumbState();
}

class _PdfPageThumbState extends State<PdfPageThumb> {
  late String _cacheKey =
      PdfThumbCache.keyFor(widget.pdf, widget.page, widget.maxSide);
  late Future<Uint8List?> _future = _load();

  Future<Uint8List?> _load() async {
    final hit = PdfThumbCache.get(_cacheKey);
    if (hit != null) return hit;
    try {
      final png = await PdfTools.thumbnail(widget.pdf, widget.page,
          maxSide: widget.maxSide);
      PdfThumbCache.put(_cacheKey, png);
      return png;
    } catch (_) {
      return null;
    }
  }

  @override
  void didUpdateWidget(PdfPageThumb old) {
    super.didUpdateWidget(old);
    final nextKey =
        PdfThumbCache.keyFor(widget.pdf, widget.page, widget.maxSide);
    if (nextKey != _cacheKey) {
      _cacheKey = nextKey;
      _future = _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snap) {
        final data = snap.data;
        final Widget child = data == null
            ? Container(
                color: c.primaryWash,
                alignment: Alignment.center,
                child: snap.connectionState == ConnectionState.done
                    ? Icon(Icons.picture_as_pdf_outlined, color: c.danger)
                    : null,
              )
            : Image.memory(
                data,
                fit: BoxFit.contain,
                cacheWidth: widget.maxSide,
                gaplessPlayback: true,
              );
        return RotatedBox(quarterTurns: widget.quarterTurns, child: child);
      },
    );
  }
}
