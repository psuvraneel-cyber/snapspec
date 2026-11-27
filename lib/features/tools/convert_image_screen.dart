import 'package:flutter/material.dart';

import '../../core/photo/image_converter.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import 'tool_output_screen.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/job_gate.dart';
import 'widgets/tool_common.dart';

/// HEIC/PNG/WebP → JPG or PNG, optional maximum size and size limit, for
/// one or many images.
class ConvertImageScreen extends StatefulWidget {
  /// Starts with these images loaded (share intake and tests).
  final List<PickedFile> initialFiles;
  const ConvertImageScreen({super.key, this.initialFiles = const []});

  @override
  State<ConvertImageScreen> createState() => _ConvertImageScreenState();
}

class _ConvertImageScreenState extends State<ConvertImageScreen> {
  late final List<PickedFile> _files = [...widget.initialFiles];
  OutputFormat _format = OutputFormat.jpg;
  int? _maxSide;
  int? _maxKb;
  bool _busy = false;
  String _stage = '';

  void _err(String m) => showToolSnack(context, m, error: true);

  Future<void> _add() async {
    final picked = await ToolPickers.images(context, onError: _err);
    if (!mounted || picked.isEmpty) return;
    setState(
        () => _files.addAll(picked.take(ToolLimits.maxFiles - _files.length)));
  }

  Future<void> _run() async {
    if (_files.isEmpty || _busy) return;
    setState(() => _busy = true);
    final pass = await JobGate.start(
      context,
      tool: ToolId.convert,
      inputKey: JobKey.of([for (final f in _files) f.bytes]),
      title: 'Converting your images',
      firstStage: 'Converting…',
      fileLabel: '${_files.length} image${_files.length == 1 ? '' : 's'}',
      previewImage: _files.first.bytes,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    final outs = <ToolOutput>[];
    final warnings = <String>[];
    try {
      for (var i = 0; i < _files.length; i++) {
        if (mounted) {
          setState(() => _stage = 'Converting ${i + 1} of ${_files.length}…');
          pass.stage(_stage);
        }
        final f = _files[i];
        try {
          final r = await ImageConverter.convert(
              bytes: f.bytes,
              name: f.name,
              format: _format,
              maxSide: _maxSide,
              maxKb: _maxKb);
          outs.add(ToolOutput(r.name, r.bytes, r.mime));
          for (final w in r.warnings) {
            warnings.add('${f.name}: $w');
          }
        } on ConvertException catch (e) {
          warnings.add(e.message);
        }
      }
      if (!mounted) return;
      if (outs.isEmpty) {
        _err(warnings.isEmpty ? 'Nothing was converted.' : warnings.first);
        return;
      }
      await pass.deliver(
        context,
        (_) => ToolOutputScreen(
          title: 'Converted images',
          summary:
              '${outs.length} image${outs.length == 1 ? '' : 's'} as ${_format.label}',
          outputs: outs,
          warnings: warnings,
        ),
      );
    } catch (e) {
      _err('Could not convert: $e');
    } finally {
      pass.end();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ToolScaffold(
      title: 'Convert & resize images',
      primaryLabel:
          'Convert ${_files.isEmpty ? '' : '${_files.length} '}to ${_format.label}',
      onPrimary: _files.isEmpty ? null : _run,
      busy: _busy,
      busyLabel: _stage,
      hint: _files.isEmpty ? 'Add at least one image' : null,
      children: [
        if (_files.isEmpty)
          AddFilesButton(
            icon: Icons.transform,
            label: 'Add images',
            caption: 'HEIC (iPhone), PNG, WebP or JPG. Several at once.',
            onTap: _add,
          )
        else
          ToolCard(
            title: 'Images (${_files.length})',
            children: [
              for (var i = 0; i < _files.length; i++)
                ListTile(
                  key: ObjectKey(_files[i]),
                  contentPadding: EdgeInsets.zero,
                  leading: ClipRRect(
                    borderRadius: Radii.smAll,
                    child: Image.memory(_files[i].bytes,
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                        cacheWidth: 132),
                  ),
                  title: Text(_files[i].name,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(_files[i].sizeLabel),
                  trailing: IconButton(
                    tooltip: 'Remove ${_files[i].name}',
                    icon: Icon(Icons.close, color: c.mutedInk),
                    onPressed: () => setState(() => _files.removeAt(i)),
                  ),
                ),
              if (_files.length < ToolLimits.maxFiles)
                OutlinedButton.icon(
                  onPressed: _add,
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48)),
                  icon: const Icon(Icons.add),
                  label: const Text('Add more'),
                ),
            ],
          ),
        ToolCard(
          title: 'Format',
          children: [
            Wrap(spacing: Space.sm, children: [
              for (final f in OutputFormat.values)
                ChoiceChip(
                  label: Text(f.label),
                  selected: _format == f,
                  onSelected: (_) => setState(() => _format = f),
                ),
            ]),
          ],
        ),
        ToolCard(
          title: 'Maximum size',
          children: [
            Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
              for (final (side, label) in const [
                (null, 'Original'),
                (2400, '2400 px'),
                (1600, '1600 px'),
                (1080, '1080 px'),
                (800, '800 px'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: _maxSide == side,
                  onSelected: (_) => setState(() => _maxSide = side),
                ),
            ]),
            const SizedBox(height: Space.xs),
            Text('Longest side. Smaller images are never enlarged.',
                style: AppText.caption.copyWith(color: c.mutedInk)),
          ],
        ),
        ToolCard(
          title: 'File size limit',
          children: [
            Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
              ChoiceChip(
                label: const Text('No limit'),
                selected: _maxKb == null,
                onSelected: (_) => setState(() => _maxKb = null),
              ),
              for (final p in SizeLimit.presets)
                ChoiceChip(
                  label: Text('Under ${p.label}'),
                  selected: _maxKb == p.kb,
                  onSelected: (_) => setState(() => _maxKb = p.kb),
                ),
            ]),
          ],
        ),
      ],
    );
  }
}
