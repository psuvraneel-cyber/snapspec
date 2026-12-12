import 'package:flutter/material.dart';

import '../../core/pdf/page_ranges.dart';
import '../../core/pdf/pdf_tools.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import 'tool_output_screen.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/job_gate.dart';
import 'widgets/tool_common.dart';

enum SplitMode { extract, every, single }

/// Extract pages, split every N pages, or one PDF per page.
class SplitPdfScreen extends StatefulWidget {
  /// Starts with this PDF loaded (share intake and tests).
  final PickedFile? initialFile;
  const SplitPdfScreen({super.key, this.initialFile});

  @override
  State<SplitPdfScreen> createState() => _SplitPdfScreenState();
}

class _SplitPdfScreenState extends State<SplitPdfScreen> {
  PickedFile? _file;
  int _pages = 0;
  SplitMode _mode = SplitMode.extract;
  final _ranges = TextEditingController();
  final _every = TextEditingController(text: '2');
  String? _error;
  bool _busy = false;
  bool _picking = false;

  @override
  void dispose() {
    _ranges.dispose();
    _every.dispose();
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
    if (_picking || _busy) return;
    _picking = true;
    try {
      final picked = await ToolPickers.pdfs(context, onError: _err);
      await _load(picked);
    } finally {
      _picking = false;
    }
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
        _ranges.text = n > 1 ? '1-${(n / 2).ceil()}' : '1';
        _error = null;
      });
    } on PdfToolException catch (e) {
      _err(e.message);
    }
  }

  /// Groups for the current mode, or null with [_error] set.
  List<List<int>>? _groups() {
    try {
      switch (_mode) {
        case SplitMode.extract:
          return [PageRanges.parse(_ranges.text, _pages)];
        case SplitMode.every:
          final n = int.tryParse(_every.text.trim());
          if (n == null || n < 1) {
            throw const FormatException('Enter how many pages per file.');
          }
          return PageRanges.chunks(_pages, n);
        case SplitMode.single:
          return PageRanges.chunks(_pages, 1);
      }
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return null;
    }
  }

  String _base() {
    final n = _file!.name;
    final dot = n.toLowerCase().lastIndexOf('.pdf');
    return (dot > 0 ? n.substring(0, dot) : n)
        .replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');
  }

  Future<void> _run() async {
    final f = _file;
    if (f == null || _busy) return;
    final groups = _groups();
    if (groups == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final pass = await JobGate.start(
      context,
      tool: ToolId.split,
      inputKey: JobKey.of([f.bytes]),
      title: 'Splitting your PDF',
      firstStage: 'Working…',
      fileLabel: f.name,
      previewImage: null,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      final parts = await PdfTools.split(f.bytes, groups);
      final base = _base();
      final outs = [
        for (var i = 0; i < parts.length; i++)
          ToolOutput(
              parts.length == 1
                  ? '${base}_pages_${PageRanges.label(groups[i]).replaceAll(', ', '_')}.pdf'
                  : '${base}_part_${i + 1}.pdf',
              parts[i],
              'application/pdf'),
      ];
      if (!mounted) return;
      await pass.deliver(
        context,
        (_) => ToolOutputScreen(
          title: _mode == SplitMode.extract ? 'Extracted pages' : 'Split PDF',
          summary: parts.length == 1
              ? 'Pages ${PageRanges.label(groups.first)} extracted'
              : 'Split into ${parts.length} PDFs',
          outputs: outs,
        ),
      );
    } on PdfToolException catch (e) {
      _err(e.message);
    } catch (e) {
      _err('Could not split: $e');
    } finally {
      pass.end();
      if (mounted) setState(() => _busy = false);
    }
  }

  Set<int> _selectedPages() {
    if (_pages <= 0) return {};
    try {
      return PageRanges.parse(_ranges.text, _pages).toSet();
    } catch (_) {
      return {};
    }
  }

  void _togglePage(int zeroBased) {
    final selected = _selectedPages();
    if (selected.contains(zeroBased)) {
      selected.remove(zeroBased);
    } else {
      selected.add(zeroBased);
    }
    final sorted = selected.toList()..sort();
    setState(() {
      _ranges.text = PageRanges.label(sorted);
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final f = _file;
    return ToolScaffold(
      title: 'Split & extract pages',
      primaryLabel: _mode == SplitMode.extract ? 'Extract pages' : 'Split PDF',
      onPrimary: f == null ? null : _run,
      busy: _busy,
      busyLabel: 'Working…',
      hint: f == null ? 'Pick a PDF' : null,
      children: [
        if (f == null)
          AddFilesButton(
            icon: Icons.call_split,
            label: 'Pick a PDF',
            caption: 'Take out pages or cut it into smaller PDFs.',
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
            title: 'What do you want?',
            children: [
              RadioGroup<SplitMode>(
                groupValue: _mode,
                onChanged: (m) => setState(() {
                  _mode = m ?? _mode;
                  _error = null;
                }),
                child: const Column(
                  children: [
                    RadioListTile(
                      value: SplitMode.extract,
                      title: Text('Extract pages into one PDF'),
                      contentPadding: EdgeInsets.zero,
                    ),
                    RadioListTile(
                      value: SplitMode.every,
                      title: Text('Split every few pages'),
                      contentPadding: EdgeInsets.zero,
                    ),
                    RadioListTile(
                      value: SplitMode.single,
                      title: Text('One PDF per page'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.sm),
              if (_mode == SplitMode.extract) ...[
                TextField(
                  controller: _ranges,
                  decoration: InputDecoration(
                    labelText: 'Pages',
                    helperText: 'For example 1-3, 5, 8-',
                    errorText: _error,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() => _error = null),
                ),
                if (_pages > 1 && _pages <= 30) ...[
                  const SizedBox(height: Space.sm),
                  Text('Tap pages to toggle selection:',
                      style: AppText.caption.copyWith(color: c.mutedInk)),
                  const SizedBox(height: Space.xs),
                  Wrap(
                    spacing: Space.xs,
                    runSpacing: Space.xs,
                    children: [
                      for (var p = 0; p < _pages; p++)
                        FilterChip(
                          label: Text('${p + 1}'),
                          selected: _selectedPages().contains(p),
                          onSelected: (_) => _togglePage(p),
                        ),
                    ],
                  ),
                ],
              ],
              if (_mode == SplitMode.every)
                TextField(
                  controller: _every,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Pages per file',
                    errorText: _error,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() => _error = null),
                ),
              if (_mode == SplitMode.single)
                Text('You\'ll get $_pages PDFs.',
                    style: AppText.body.copyWith(color: c.mutedInk)),
            ],
          ),
        ],
      ],
    );
  }
}
