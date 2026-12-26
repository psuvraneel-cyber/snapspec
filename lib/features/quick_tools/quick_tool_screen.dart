import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/page_header.dart';
import '../../models/input_file.dart';
import '../../models/portal_preset.dart';
import '../studio_editor/studio_editor_screen.dart';

enum QuickToolMode {
  photo('Resize photo to KB'),
  pdf('Compress PDF'),
  signature('Signature cleaner');

  final String label;
  const QuickToolMode(this.label);
}

/// Custom size for portals that are not in the catalogue.
class QuickToolScreen extends StatefulWidget {
  final QuickToolMode mode;
  final List<InputFile> initialFiles;

  const QuickToolScreen({
    super.key,
    required this.mode,
    this.initialFiles = const [],
  });

  @override
  State<QuickToolScreen> createState() => _QuickToolScreenState();
}

class _QuickToolScreenState extends State<QuickToolScreen> {
  static const _quickKbPresets = [
    (kb: 50, label: '50 KB'),
    (kb: 100, label: '100 KB'),
    (kb: 200, label: '200 KB'),
    (kb: 500, label: '500 KB'),
    (kb: 1024, label: '1 MB'),
    (kb: 2048, label: '2 MB'),
  ];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _w;
  late final TextEditingController _h;
  late final TextEditingController _minKb;
  late final TextEditingController _maxKb;
  int _dpi = 200;

  /// "Resize photo to KB" keeps the whole photo and its shape unless the
  /// user asks for an exact pixel size.
  bool _exactPixels = false;

  /// Largest side kept in keep-shape mode (bigger photos are scaled down).
  static const int maxKeepShapeSide = 3000;

  bool get _isPdf => widget.mode == QuickToolMode.pdf;
  bool get _isPhoto => widget.mode == QuickToolMode.photo;
  bool get _showPixels => !_isPdf && (!_isPhoto || _exactPixels);

  @override
  void initState() {
    super.initState();
    final sig = widget.mode == QuickToolMode.signature;
    _w = TextEditingController(text: sig ? '140' : '200');
    _h = TextEditingController(text: sig ? '60' : '230');
    _minKb = TextEditingController(text: '1');
    _maxKb = TextEditingController(text: _isPdf ? '300' : (sig ? '20' : '50'));
    if (_isPdf) _dpi = 150;
  }

  @override
  void dispose() {
    _w.dispose();
    _h.dispose();
    _minKb.dispose();
    _maxKb.dispose();
    super.dispose();
  }

  String? _positive(String? v, {int max = 10000}) {
    final n = int.tryParse(v ?? '');
    if (n == null || n <= 0) return 'Enter a number';
    if (n > max) return 'Max $max';
    return null;
  }

  void _continue() {
    if (!_formKey.currentState!.validate()) return;
    final minKb = int.parse(_minKb.text);
    final maxKb = int.parse(_maxKb.text);
    if (minKb > maxKb) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Minimum KB cannot be larger than maximum KB'),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }
    final preset = PortalPreset(
      presetId: 'custom_${widget.mode.name}',
      category: 'Custom',
      portalName: 'Custom size',
      slotName: widget.mode.label,
      docFormat: _isPdf ? 'PDF' : 'JPG',
      targetWidthPx:
          _isPdf ? 1240 : (_showPixels ? int.parse(_w.text) : maxKeepShapeSide),
      targetHeightPx:
          _isPdf ? 1754 : (_showPixels ? int.parse(_h.text) : maxKeepShapeSide),
      flexibleSize: _isPhoto && !_exactPixels,
      targetDpi: _dpi,
      minSizeKb: minKb,
      maxSizeKb: maxKb,
      requiresWhiteBgClean: widget.mode == QuickToolMode.signature,
    );
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => StudioEditorScreen(
        preset: preset,
        initialFiles: widget.initialFiles,
      ),
    ));
  }

  Widget _numberField(TextEditingController ctrl, String label,
      {String? suffix, int max = 10000, VoidCallback? onChanged}) {
    return TextFormField(
      controller: ctrl,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      style: AppType.numbers,
      onChanged: onChanged == null ? null : (_) => onChanged(),
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        border: const OutlineInputBorder(),
      ),
      validator: (v) => _positive(v, max: max),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: SnapAppBar(title: widget.mode.label),
      body: Form(
        key: _formKey,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final sidePad = math.max(
              Space.xl,
              (constraints.maxWidth - AppBreakpoints.maxFormWidth) / 2,
            );
            final textScale = MediaQuery.textScalerOf(context).scale(1);
            final stackFields = constraints.maxWidth < 340 ||
                (textScale >= 1.8 && constraints.maxWidth < 380);
            Widget pair(Widget a, Widget b) => stackFields
                ? Column(
                    children: [
                      a,
                      const SizedBox(height: Space.md),
                      b,
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: a),
                      const SizedBox(width: Space.md),
                      Expanded(child: b),
                    ],
                  );
            return ListView(
              padding:
                  EdgeInsets.fromLTRB(sidePad, Space.xl, sidePad, Space.xxl),
              children: [
                Text(
                  _isPdf
                      ? 'Enter the file size limit from your form. A PDF keeps its text when shrinking its pictures is enough; photos and scans are rebuilt to fit.'
                      : _isPhoto
                          ? 'Enter the file size you need. Check the official notice for exact values.'
                          : 'Enter the size rules from your form. Check the official notice for exact values.',
                  style: AppText.body.copyWith(color: c.mutedInk),
                ),
                const SizedBox(height: Space.xl),
                if (_isPhoto) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Exact pixel size',
                        style: AppText.bodyStrong.copyWith(color: c.ink)),
                    subtitle: Text(_exactPixels
                        ? 'The photo is cropped to exactly these pixels.'
                        : 'Off: keeps your whole photo and its shape. The pixel size is lowered only if needed to reach the KB limit.'),
                    value: _exactPixels,
                    onChanged: (v) => setState(() => _exactPixels = v),
                  ),
                  const SizedBox(height: Space.md),
                ],
                if (_showPixels) ...[
                  pair(
                    _numberField(_w, 'Width', suffix: 'px', max: 8000),
                    _numberField(_h, 'Height', suffix: 'px', max: 8000),
                  ),
                  const SizedBox(height: Space.md),
                ],
                pair(
                  _numberField(_minKb, 'Min size', suffix: 'KB', max: 20000),
                  _numberField(
                    _maxKb,
                    'Max size',
                    suffix: 'KB',
                    max: 20000,
                    onChanged: () => setState(() {}),
                  ),
                ),
                const SizedBox(height: Space.sm),
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    for (final p in _quickKbPresets)
                      ChoiceChip(
                        label: Text(
                          p.label,
                          style: AppText.caption.copyWith(
                            fontWeight: FontWeight.w600,
                            color: int.tryParse(_maxKb.text) == p.kb
                                ? c.primary
                                : c.ink,
                          ),
                        ),
                        selected: int.tryParse(_maxKb.text) == p.kb,
                        selectedColor: c.primaryWash,
                        backgroundColor: c.surface,
                        side: BorderSide(
                          color: int.tryParse(_maxKb.text) == p.kb
                              ? c.primary
                              : c.border,
                          width: c.borderWidth,
                        ),
                        onSelected: (_) => setState(() {
                          _maxKb.text = '${p.kb}';
                          final minVal = int.tryParse(_minKb.text) ?? 0;
                          if (minVal <= 0 || minVal >= p.kb) {
                            _minKb.text = '1';
                          }
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: Space.md),
                DropdownButtonFormField<int>(
                  initialValue: _dpi,
                  decoration: InputDecoration(
                    labelText: _isPdf ? 'Image quality (DPI)' : 'DPI',
                    helperText:
                        _isPdf ? 'Lower DPI shrinks scanned PDFs faster' : null,
                    border: const OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 96, child: Text('96 DPI')),
                    DropdownMenuItem(value: 150, child: Text('150 DPI')),
                    DropdownMenuItem(value: 200, child: Text('200 DPI')),
                    DropdownMenuItem(value: 300, child: Text('300 DPI')),
                  ],
                  onChanged: (v) => setState(() => _dpi = v ?? _dpi),
                ),
                const SizedBox(height: Space.xxl),
                FilledButton(
                  onPressed: _continue,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: c.onPrimary,
                    minimumSize: const Size.fromHeight(52),
                    shape: const RoundedRectangleBorder(
                      borderRadius: Radii.mdAll,
                    ),
                  ),
                  child: Text(
                    'Continue',
                    style: AppText.bodyStrong
                        .copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
