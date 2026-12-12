import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/photo/cutout.dart';
import '../../core/photo/prepare.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import 'ml_services.dart';
import 'tool_output_screen.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/job_gate.dart';
import 'widgets/tool_common.dart';

/// Cut out the person or object; transparent, white or light grey behind.
class RemoveBackgroundScreen extends StatefulWidget {
  final PickedFile? initialPhoto;
  final SegmentFn segmenter;
  const RemoveBackgroundScreen(
      {super.key, this.initialPhoto, this.segmenter = mlKitSegment});

  @override
  State<RemoveBackgroundScreen> createState() => _RemoveBackgroundScreenState();
}

class _RemoveBackgroundScreenState extends State<RemoveBackgroundScreen> {
  Uint8List? _photo;
  String _name = 'photo';
  int _w = 0, _h = 0;
  CutoutBackground _bg = CutoutBackground.transparent;
  bool _skyBlue = false;
  bool _busy = false;
  bool _picking = false;
  String _stage = '';

  @override
  void initState() {
    super.initState();
    final p = widget.initialPhoto;
    if (p != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load([p]));
    }
  }

  void _err(String m) => showToolSnack(context, m, error: true);

  Future<void> _pick() async {
    if (_picking || _busy) return;
    _picking = true;
    try {
      await _load(
          await ToolPickers.images(context, multiple: false, onError: _err));
    } finally {
      _picking = false;
    }
  }

  Future<void> _load(List<PickedFile> picked) async {
    if (!mounted || picked.isEmpty) return;
    final prepared = await prepareJpeg(picked.first.bytes, maxSide: 2400);
    if (!mounted) return;
    if (prepared == null) {
      _err('This photo could not be read.');
      return;
    }
    setState(() {
      _photo = prepared.$1;
      _w = prepared.$2;
      _h = prepared.$3;
      _name = picked.first.name;
    });
  }

  Future<void> _run() async {
    final p = _photo;
    if (p == null || _busy) return;
    setState(() {
      _busy = true;
      _stage = 'Finding the subject…';
    });
    final pass = await JobGate.start(
      context,
      tool: ToolId.removeBackground,
      inputKey: JobKey.of([p]),
      title: 'Removing the background',
      firstStage: _stage,
      fileLabel: _name,
      previewImage: p,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      List<double>? mask;
      try {
        mask = await widget.segmenter(p, _w, _h);
      } catch (e) {
        _err('Background removal isn\'t available on this phone right now. '
            'Make sure Google Play services is up to date. ($e)');
        return;
      }
      if (mask == null) {
        _err('No clear subject was found.');
        return;
      }
      if (mounted) setState(() => _stage = 'Removing the background…');
      pass.stage(_stage);
      final r = await Cutout.apply(
          imageBytes: p,
          mask: mask,
          maskWidth: _w,
          maskHeight: _h,
          background: _skyBlue ? CutoutBackground.white : _bg,
          customBgColor: _skyBlue ? (r: 173, g: 216, b: 245) : null);
      final base = _name.contains('.')
          ? _name.substring(0, _name.lastIndexOf('.'))
          : _name;
      final ext = r.mime == 'image/png' ? 'png' : 'jpg';
      if (!mounted) return;
      await pass.deliver(
        context,
        (_) => ToolOutputScreen(
          title: 'Background removed',
          summary: _skyBlue
              ? 'New light blue background'
              : (_bg == CutoutBackground.transparent
                  ? 'Transparent background (PNG)'
                  : 'New ${_bg == CutoutBackground.white ? 'white' : 'light grey'} background'),
          outputs: [
            ToolOutput(
                '${base.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_')}_cutout.$ext',
                r.bytes,
                r.mime)
          ],
          warnings: const [
            'Don\'t use edited photos for passports or visas: offices reject altered photos.',
          ],
        ),
      );
    } on CutoutException catch (e) {
      _err(e.message);
    } catch (e) {
      _err('Could not remove the background: $e');
    } finally {
      pass.end();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ToolScaffold(
      title: 'Remove background',
      primaryLabel: 'Remove background',
      onPrimary: _photo == null ? null : _run,
      busy: _busy,
      busyLabel: _stage,
      hint: _photo == null ? 'Add a photo' : null,
      children: [
        if (_photo == null)
          AddFilesButton(
            icon: Icons.auto_fix_high_outlined,
            label: 'Add a photo',
            caption: 'People, products or objects. Done on your phone.',
            onTap: _pick,
          )
        else ...[
          ToolCard(children: [
            ClipRRect(
              borderRadius: Radii.mdAll,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: Image.memory(
                  _photo!,
                  fit: BoxFit.contain,
                  cacheHeight: 960,
                  gaplessPlayback: true,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: _pick,
              icon: const Icon(Icons.swap_horiz),
              label: const Text('Use a different photo'),
            ),
          ]),
          ToolCard(
            title: 'New background',
            children: [
              Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
                for (final (bg, label) in const [
                  (CutoutBackground.transparent, 'Transparent'),
                  (CutoutBackground.white, 'White'),
                  (CutoutBackground.lightGrey, 'Light grey'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: !_skyBlue && _bg == bg,
                    onSelected: (_) => setState(() {
                      _skyBlue = false;
                      _bg = bg;
                    }),
                  ),
                ChoiceChip(
                  label: const Text('Sky blue'),
                  selected: _skyBlue,
                  onSelected: (_) => setState(() => _skyBlue = true),
                ),
              ]),
            ],
          ),
          Text('Not for passport photos: offices reject edited photos.',
              style: AppText.caption.copyWith(color: c.mutedInk)),
        ],
      ],
    );
  }
}
