import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../features/tools/widgets/tool_common.dart' show PdfPageThumb;
import '../theme/app_palette.dart';
import '../theme/tokens.dart';

/// Shared fullscreen viewer for images (with optional Before/After compare),
/// multi-page PDFs (with page navigation), and plain text outputs.
class FullscreenPreviewDialog extends StatefulWidget {
  final String title;
  final Uint8List bytes;
  final bool isPdf;
  final bool isText;
  final Uint8List? beforeBytes;
  final int initialPage;
  final int totalPdfPages;
  final int quarterTurns;

  const FullscreenPreviewDialog({
    super.key,
    required this.title,
    required this.bytes,
    this.isPdf = false,
    this.isText = false,
    this.beforeBytes,
    this.initialPage = 0,
    this.totalPdfPages = 1,
    this.quarterTurns = 0,
  });

  static Future<void> show(
    BuildContext context, {
    required String title,
    required Uint8List bytes,
    bool isPdf = false,
    bool isText = false,
    Uint8List? beforeBytes,
    int initialPage = 0,
    int totalPdfPages = 1,
    int quarterTurns = 0,
  }) =>
      showDialog<void>(
        context: context,
        builder: (_) => FullscreenPreviewDialog(
          title: title,
          bytes: bytes,
          isPdf: isPdf,
          isText: isText,
          beforeBytes: beforeBytes,
          initialPage: initialPage,
          totalPdfPages: totalPdfPages,
          quarterTurns: quarterTurns,
        ),
      );

  @override
  State<FullscreenPreviewDialog> createState() =>
      _FullscreenPreviewDialogState();
}

enum _CompareMode { before, split, after }

class _FullscreenPreviewDialogState extends State<FullscreenPreviewDialog> {
  late int _page = widget.initialPage.clamp(0, _safeTotalPages - 1);
  _CompareMode _mode = _CompareMode.after;
  double _split = 0.5;

  int get _safeTotalPages => widget.totalPdfPages.clamp(1, 9999);

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final hasCompare =
        !widget.isPdf && !widget.isText && widget.beforeBytes != null;
    final displayBytes = (hasCompare && _mode == _CompareMode.before)
        ? widget.beforeBytes!
        : widget.bytes;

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
                      widget.isPdf && _safeTotalPages > 1
                          ? 'Page ${_page + 1} of $_safeTotalPages'
                          : widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.section.copyWith(color: c.ink),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close preview',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close, color: c.ink),
                  ),
                ],
              ),
            ),
            if (hasCompare)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: SegmentedButton<_CompareMode>(
                  segments: const [
                    ButtonSegment(
                        value: _CompareMode.before, label: Text('Before')),
                    ButtonSegment(
                        value: _CompareMode.split, label: Text('Split')),
                    ButtonSegment(
                        value: _CompareMode.after, label: Text('After')),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (s) => setState(() => _mode = s.first),
                ),
              ),
            Expanded(
              child: widget.isText
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.all(Space.lg),
                      child: SelectableText(
                        utf8.decode(widget.bytes, allowMalformed: true),
                        style: AppText.body.copyWith(color: c.ink),
                      ),
                    )
                  : (hasCompare && _mode == _CompareMode.split)
                      ? _SplitCompareView(
                          beforeBytes: widget.beforeBytes!,
                          afterBytes: widget.bytes,
                          split: _split,
                          onChanged: (v) => setState(() => _split = v),
                        )
                      : InteractiveViewer(
                          minScale: 1.0,
                          maxScale: widget.isPdf ? 5.0 : 6.0,
                          child: Center(
                            child: widget.isPdf
                                ? PdfPageThumb(
                                    key: ValueKey('fs_pdf_$_page'),
                                    pdf: widget.bytes,
                                    page: _page,
                                    quarterTurns: widget.quarterTurns,
                                    maxSide: 900,
                                  )
                                : Image.memory(
                                    displayBytes,
                                    fit: BoxFit.contain,
                                    gaplessPlayback: true,
                                    errorBuilder: (_, __, ___) => Icon(
                                      Icons.broken_image_outlined,
                                      size: 48,
                                      color: c.mutedInk,
                                    ),
                                  ),
                          ),
                        ),
            ),
            if (widget.isPdf && _safeTotalPages > 1)
              Padding(
                padding: const EdgeInsets.all(Space.md),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Previous page',
                      onPressed:
                          _page > 0 ? () => setState(() => _page--) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Space.md),
                      child: Text(
                        '${_page + 1} / $_safeTotalPages',
                        style: AppText.numbers.copyWith(color: c.ink),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next page',
                      onPressed: _page + 1 < _safeTotalPages
                          ? () => setState(() => _page++)
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              )
            else if (!widget.isText)
              Padding(
                padding: const EdgeInsets.all(Space.md),
                child: Text(
                  (hasCompare && _mode == _CompareMode.split)
                      ? 'Drag slider left or right to compare Before & After'
                      : 'Pinch or drag to inspect details',
                  style: AppText.caption.copyWith(color: c.mutedInk),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SplitCompareView extends StatelessWidget {
  final Uint8List beforeBytes;
  final Uint8List afterBytes;
  final double split;
  final ValueChanged<double> onChanged;

  const _SplitCompareView({
    required this.beforeBytes,
    required this.afterBytes,
    required this.split,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final x = (split * w).clamp(24.0, (w - 24.0).clamp(24.0, w));
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) {
            if (w <= 0) return;
            onChanged((d.localPosition.dx / w).clamp(0.05, 0.95));
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.memory(afterBytes,
                  fit: BoxFit.contain, gaplessPlayback: true),
              ClipRect(
                clipper: _LeftFractionClipper(split),
                child: Image.memory(beforeBytes,
                    fit: BoxFit.contain, gaplessPlayback: true),
              ),
              Positioned(
                left: x - 1,
                top: 0,
                bottom: 0,
                width: 2,
                child: ColoredBox(color: c.primary),
              ),
              Positioned(
                left: x - 24,
                top: (box.maxHeight / 2) - 24,
                width: 48,
                height: 48,
                child: Center(
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: c.primary,
                      shape: BoxShape.circle,
                      border: Border.all(color: c.onPrimary, width: 2),
                    ),
                    child: Icon(Icons.compare_arrows,
                        size: 18, color: c.onPrimary),
                  ),
                ),
              ),
              Positioned(
                left: Space.md,
                top: Space.md,
                child: _SplitBadge(label: 'Before', c: c),
              ),
              Positioned(
                right: Space.md,
                top: Space.md,
                child: _SplitBadge(label: 'After', c: c),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LeftFractionClipper extends CustomClipper<Rect> {
  final double fraction;
  const _LeftFractionClipper(this.fraction);

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * fraction.clamp(0.0, 1.0), size.height);

  @override
  bool shouldReclip(_LeftFractionClipper old) => old.fraction != fraction;
}

class _SplitBadge extends StatelessWidget {
  final String label;
  final AppColors c;
  const _SplitBadge({required this.label, required this.c});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding:
          const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.xs),
      decoration: BoxDecoration(
        color: c.surface.withValues(alpha: 0.9),
        borderRadius: Radii.smAll,
        border: c.cardBorder(),
      ),
      child: Text(label, style: AppText.caption.copyWith(color: c.ink)),
    );
  }
}
