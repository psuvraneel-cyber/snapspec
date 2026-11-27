import 'package:flutter/material.dart';

import '../../core/pdf/pdf_tools.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import 'tool_output_screen.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/job_gate.dart';
import 'widgets/tool_common.dart';

/// Reorder, rotate and delete pages. Pages are copied as they are.
class OrganizePdfScreen extends StatefulWidget {
  /// Starts with this PDF loaded (share intake and tests).
  final PickedFile? initialFile;
  const OrganizePdfScreen({super.key, this.initialFile});

  @override
  State<OrganizePdfScreen> createState() => _OrganizePdfScreenState();
}

class _OrganizePdfScreenState extends State<OrganizePdfScreen> {
  PickedFile? _file;
  int _original = 0;
  List<PageEdit> _pages = [];
  bool _busy = false;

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
        _original = n;
        _pages = [for (var i = 0; i < n; i++) PageEdit(i)];
      });
    } on PdfToolException catch (e) {
      _err(e.message);
    }
  }

  bool get _changed {
    if (_pages.length != _original) return true;
    for (var i = 0; i < _pages.length; i++) {
      if (_pages[i].sourceIndex != i || _pages[i].quarterTurns != 0) {
        return true;
      }
    }
    return false;
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null || _busy || _pages.isEmpty) return;
    setState(() => _busy = true);
    final pass = await JobGate.start(
      context,
      tool: ToolId.organise,
      inputKey: JobKey.of([f.bytes]),
      title: 'Saving your PDF',
      firstStage: 'Saving…',
      fileLabel: f.name,
      previewImage: null,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      final out = await PdfTools.organize(f.bytes, _pages);
      final base = f.name.toLowerCase().endsWith('.pdf')
          ? f.name.substring(0, f.name.length - 4)
          : f.name;
      if (!mounted) return;
      await pass.deliver(
        context,
        (_) => ToolOutputScreen(
          title: 'Organised PDF',
          summary: '${_pages.length} page${_pages.length == 1 ? '' : 's'}'
              '${_original != _pages.length ? ' (${_original - _pages.length} removed)' : ''}',
          outputs: [
            ToolOutput(
                '${base.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_')}_organised.pdf',
                out,
                'application/pdf')
          ],
        ),
      );
    } on PdfToolException catch (e) {
      _err(e.message);
    } catch (e) {
      _err('Could not save the pages: $e');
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
      title: 'Organise pages',
      primaryLabel: 'Save PDF',
      onPrimary: f != null && _pages.isNotEmpty && _changed ? _save : null,
      busy: _busy,
      busyLabel: 'Saving…',
      hint: f == null
          ? 'Pick a PDF'
          : _pages.isEmpty
              ? 'Keep at least one page'
              : (!_changed ? 'Reorder, rotate or remove a page first' : null),
      children: [
        if (f == null)
          AddFilesButton(
            icon: Icons.view_agenda_outlined,
            label: 'Pick a PDF',
            caption: 'Reorder, rotate or remove pages.',
            onTap: _pick,
          )
        else ...[
          ToolCard(children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${_pages.length} of $_original pages kept'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: _changed
                        ? () => setState(() => _pages = [
                              for (var i = 0; i < _original; i++) PageEdit(i)
                            ])
                        : null,
                    child: const Text('Reset'),
                  ),
                  TextButton(onPressed: _pick, child: const Text('Change')),
                ],
              ),
            ),
          ]),
          Text('Drag to reorder. Rotate or remove pages with the buttons.',
              style: AppText.caption.copyWith(color: c.mutedInk)),
          const SizedBox(height: Space.sm),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: _pages.length,
            onReorder: (from, to) => setState(() {
              if (to > from) to--;
              _pages.insert(to, _pages.removeAt(from));
            }),
            itemBuilder: (context, i) {
              final p = _pages[i];
              return Container(
                key: ValueKey(p.sourceIndex),
                margin: const EdgeInsets.only(bottom: Space.sm),
                padding: const EdgeInsets.all(Space.sm),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: Radii.lgAll,
                  border: c.cardBorder(),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 64,
                      height: 80,
                      child: PdfPageThumb(
                          pdf: f.bytes,
                          page: p.sourceIndex,
                          quarterTurns: p.quarterTurns,
                          maxSide: 200),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Page ${i + 1}',
                              style: AppText.bodyStrong.copyWith(color: c.ink)),
                          Text(
                              'Original page ${p.sourceIndex + 1}'
                              '${p.quarterTurns == 0 ? '' : ' · turned ${p.quarterTurns * 90}°'}',
                              style:
                                  AppText.caption.copyWith(color: c.mutedInk)),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Rotate page ${i + 1}',
                      icon: Icon(Icons.rotate_right, color: c.primary),
                      onPressed: () => setState(() => _pages[i] = p.rotated()),
                    ),
                    IconButton(
                      tooltip: 'Remove page ${i + 1}',
                      icon: Icon(Icons.delete_outline, color: c.danger),
                      onPressed: () => setState(() => _pages.removeAt(i)),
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
        ],
      ],
    );
  }
}
