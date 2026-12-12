import 'package:flutter/material.dart';

import '../../core/pdf/pdf_tools.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import 'tool_output_screen.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/job_gate.dart';
import 'widgets/tool_common.dart';

/// Joins several PDFs into one. Pages are copied as they are, so text stays
/// selectable and nothing is re-compressed.
class MergePdfScreen extends StatefulWidget {
  /// Starts with these PDFs loaded (share intake and tests).
  final List<PickedFile> initialFiles;
  const MergePdfScreen({super.key, this.initialFiles = const []});

  @override
  State<MergePdfScreen> createState() => _MergePdfScreenState();
}

class _MergePdfScreenState extends State<MergePdfScreen> {
  final List<PickedFile> _files = [];
  final Map<PickedFile, int> _pages = {};
  bool _busy = false;
  bool _picking = false;

  void _err(String m) => showToolSnack(context, m, error: true);

  @override
  void initState() {
    super.initState();
    if (widget.initialFiles.isNotEmpty) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _load(widget.initialFiles));
    }
  }

  Future<void> _add() async {
    if (_picking || _busy) return;
    _picking = true;
    try {
      final picked =
          await ToolPickers.pdfs(context, multiple: true, onError: _err);
      await _load(picked);
    } finally {
      _picking = false;
    }
  }

  Future<void> _load(List<PickedFile> picked) async {
    if (!mounted || picked.isEmpty) return;
    for (final f in picked) {
      try {
        final n = await PdfTools.pageCount(f.bytes, name: f.name);
        if (!mounted) return;
        setState(() {
          _files.add(f);
          _pages[f] = n;
        });
      } on PdfToolException catch (e) {
        _err(e.message);
      }
    }
  }

  Future<void> _merge() async {
    if (_files.length < 2 || _busy) return;
    setState(() => _busy = true);
    final pass = await JobGate.start(
      context,
      tool: ToolId.merge,
      inputKey: JobKey.of([for (final f in _files) f.bytes]),
      title: 'Merging your PDFs',
      firstStage: 'Merging…',
      fileLabel: '${_files.length} PDFs',
      previewImage: null,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      final out = await PdfTools.merge([for (final f in _files) f.bytes],
          names: [for (final f in _files) f.name]);
      final total = _pages.values.fold<int>(0, (a, b) => a + b);
      if (!mounted) return;
      await pass.deliver(
        context,
        (_) => ToolOutputScreen(
          title: 'Merged PDF',
          summary: '${_files.length} PDFs merged · $total pages',
          outputs: [ToolOutput('merged_snapspec.pdf', out, 'application/pdf')],
        ),
      );
    } on PdfToolException catch (e) {
      _err(e.message);
    } catch (e) {
      _err('Could not merge: $e');
    } finally {
      pass.end();
      if (mounted) setState(() => _busy = false);
    }
  }

  void _moveFile(int from, int to) {
    if (from < 0 || to < 0 || from >= _files.length || to >= _files.length) {
      return;
    }
    setState(() {
      final f = _files.removeAt(from);
      _files.insert(to, f);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final totalBytes = _files.fold<int>(0, (s, f) => s + f.bytes.length);
    return ToolScaffold(
      title: 'Merge PDFs',
      primaryLabel: 'Merge ${_files.length} PDFs',
      onPrimary: _files.length >= 2 ? _merge : null,
      busy: _busy,
      busyLabel: 'Merging…',
      hint: _files.length < 2 ? 'Add at least two PDFs' : null,
      children: [
        if (_files.isEmpty)
          AddFilesButton(
            icon: Icons.picture_as_pdf_outlined,
            label: 'Add PDFs',
            caption: 'Pick two or more. Text stays selectable.',
            onTap: _add,
          )
        else
          ToolCard(
            title: 'Order (${_files.length})',
            children: [
              Text(
                'Drag or use arrows to reorder · Total ${formatBytes(totalBytes)}',
                style: AppText.caption.copyWith(color: c.mutedInk),
              ),
              if (totalBytes > 50 * 1024 * 1024) ...[
                const SizedBox(height: Space.xs),
                Text(
                  'Combined PDFs exceed 50 MB and may take a moment to merge.',
                  style: AppText.caption.copyWith(color: c.warning),
                ),
              ],
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: _files.length,
                onReorder: (from, to) => setState(() {
                  if (to > from) to--;
                  _files.insert(to, _files.removeAt(from));
                }),
                itemBuilder: (context, i) {
                  final f = _files[i];
                  final n = _pages[f] ?? 0;
                  return ListTile(
                    key: ObjectKey(f),
                    contentPadding: EdgeInsets.zero,
                    leading: SizedBox(
                        width: 44,
                        height: 56,
                        child:
                            PdfPageThumb(pdf: f.bytes, page: 0, maxSide: 120)),
                    title: Text(f.name,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle:
                        Text('$n page${n == 1 ? '' : 's'} · ${f.sizeLabel}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (i > 0)
                          IconButton(
                            tooltip: 'Move ${f.name} up',
                            icon: Icon(Icons.arrow_upward, color: c.mutedInk),
                            onPressed: () => _moveFile(i, i - 1),
                          ),
                        if (i + 1 < _files.length)
                          IconButton(
                            tooltip: 'Move ${f.name} down',
                            icon: Icon(Icons.arrow_downward, color: c.mutedInk),
                            onPressed: () => _moveFile(i, i + 1),
                          ),
                        IconButton(
                          tooltip: 'Remove ${f.name}',
                          icon: Icon(Icons.close, color: c.mutedInk),
                          onPressed: () => setState(() {
                            _files.removeAt(i);
                            _pages.remove(f);
                          }),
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
                  );
                },
              ),
              OutlinedButton.icon(
                onPressed: _files.length < ToolLimits.maxFiles ? _add : null,
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.add),
                label: const Text('Add more PDFs'),
              ),
            ],
          ),
      ],
    );
  }
}
