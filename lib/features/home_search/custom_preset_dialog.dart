import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/tokens.dart';
import '../../models/portal_preset.dart';

/// Modal dialog for creating a reusable custom portal specification stored on
/// this device.
class CustomPresetDialog extends StatefulWidget {
  const CustomPresetDialog({super.key});

  static Future<PortalPreset?> show(BuildContext context) =>
      showDialog<PortalPreset>(
        context: context,
        builder: (_) => const CustomPresetDialog(),
      );

  @override
  State<CustomPresetDialog> createState() => _CustomPresetDialogState();
}

class _CustomPresetDialogState extends State<CustomPresetDialog> {
  final _formKey = GlobalKey<FormState>();
  final _portalCtrl = TextEditingController();
  final _slotCtrl = TextEditingController();
  final _minKbCtrl = TextEditingController(text: '20');
  final _maxKbCtrl = TextEditingController(text: '50');
  final _widthCtrl = TextEditingController(text: '413');
  final _heightCtrl = TextEditingController(text: '531');
  final _dpiCtrl = TextEditingController(text: '200');
  String _category = 'Exams';
  String _format = 'JPG';
  bool _cleanWhite = false;
  bool _slate = false;

  @override
  void dispose() {
    _portalCtrl.dispose();
    _slotCtrl.dispose();
    _minKbCtrl.dispose();
    _maxKbCtrl.dispose();
    _widthCtrl.dispose();
    _heightCtrl.dispose();
    _dpiCtrl.dispose();
    super.dispose();
  }

  String? _posInt(String? raw, {int min = 1, int max = 50000}) {
    final v = int.tryParse((raw ?? '').trim());
    if (v == null || v < min || v > max) return 'Enter $min–$max';
    return null;
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final minKb = int.parse(_minKbCtrl.text.trim());
    final maxKb = int.parse(_maxKbCtrl.text.trim());
    final w = int.parse(_widthCtrl.text.trim());
    final h = int.parse(_heightCtrl.text.trim());
    final dpi = int.parse(_dpiCtrl.text.trim());
    final id = 'custom_${DateTime.now().microsecondsSinceEpoch}';
    Navigator.pop(
      context,
      PortalPreset(
        presetId: id,
        category: _category,
        portalName: _portalCtrl.text.trim(),
        slotName: _slotCtrl.text.trim(),
        docFormat: _format,
        targetWidthPx: w,
        targetHeightPx: h,
        targetDpi: dpi,
        minSizeKb: minKb,
        maxSizeKb: maxKb,
        requiresWhiteBgClean: _format != 'PDF' && _cleanWhite,
        requiresNameDopSlate: _format != 'PDF' && _slate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create custom spec'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _portalCtrl,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Form / Portal name',
                    hintText: 'e.g. State Scholarship 2026',
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
                ),
                const SizedBox(height: Space.md),
                TextFormField(
                  controller: _slotCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Document name',
                    hintText: 'e.g. Passport Photo or Income PDF',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Enter a document name'
                      : null,
                ),
                const SizedBox(height: Space.md),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _category,
                        decoration: const InputDecoration(labelText: 'Group'),
                        items: const [
                          DropdownMenuItem(
                              value: 'Exams', child: Text('Exams')),
                          DropdownMenuItem(
                              value: 'Banking', child: Text('Banking')),
                          DropdownMenuItem(
                              value: 'University', child: Text('University')),
                          DropdownMenuItem(
                              value: 'Govt_ID', child: Text('Govt ID')),
                        ],
                        onChanged: (v) =>
                            setState(() => _category = v ?? _category),
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _format,
                        decoration: const InputDecoration(labelText: 'Format'),
                        items: const [
                          DropdownMenuItem(value: 'JPG', child: Text('JPG')),
                          DropdownMenuItem(value: 'PDF', child: Text('PDF')),
                        ],
                        onChanged: (v) {
                          final next = v ?? _format;
                          setState(() {
                            _format = next;
                            if (next == 'PDF') {
                              _widthCtrl.text = '1240';
                              _heightCtrl.text = '1754';
                              _dpiCtrl.text = '150';
                              _minKbCtrl.text = '50';
                              _maxKbCtrl.text = '300';
                            } else {
                              _widthCtrl.text = '413';
                              _heightCtrl.text = '531';
                              _dpiCtrl.text = '200';
                              _minKbCtrl.text = '20';
                              _maxKbCtrl.text = '50';
                            }
                          });
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.md),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _minKbCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly
                        ],
                        decoration: const InputDecoration(
                            labelText: 'Min KB', suffixText: 'KB'),
                        validator: (v) => _posInt(v, min: 1, max: 20000),
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: TextFormField(
                        controller: _maxKbCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly
                        ],
                        decoration: const InputDecoration(
                            labelText: 'Max KB', suffixText: 'KB'),
                        validator: (v) {
                          final err = _posInt(v, min: 1, max: 20000);
                          if (err != null) return err;
                          final minKb = int.tryParse(_minKbCtrl.text.trim());
                          final maxKb = int.tryParse((v ?? '').trim());
                          if (minKb != null && maxKb != null && maxKb < minKb) {
                            return '≥ Min KB';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                if (_format != 'PDF') ...[
                  const SizedBox(height: Space.md),
                  Builder(
                    builder: (context) {
                      final compact =
                          MediaQuery.textScalerOf(context).scale(1) >= 1.6 ||
                              MediaQuery.sizeOf(context).width < 360;
                      final widthField = TextFormField(
                        controller: _widthCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly
                        ],
                        decoration: const InputDecoration(
                            labelText: 'Width', suffixText: 'px'),
                        validator: (v) => _posInt(v, min: 32, max: 8000),
                      );
                      final heightField = TextFormField(
                        controller: _heightCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly
                        ],
                        decoration: const InputDecoration(
                            labelText: 'Height', suffixText: 'px'),
                        validator: (v) => _posInt(v, min: 32, max: 8000),
                      );
                      final dpiField = TextFormField(
                        controller: _dpiCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly
                        ],
                        decoration: const InputDecoration(labelText: 'DPI'),
                        validator: (v) => _posInt(v, min: 72, max: 600),
                      );
                      if (compact) {
                        return Column(
                          children: [
                            Row(
                              children: [
                                Expanded(child: widthField),
                                const SizedBox(width: Space.sm),
                                Expanded(child: heightField),
                              ],
                            ),
                            const SizedBox(height: Space.sm),
                            dpiField,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: widthField),
                          const SizedBox(width: Space.sm),
                          Expanded(child: heightField),
                          const SizedBox(width: Space.sm),
                          Expanded(child: dpiField),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: Space.sm),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Clean white background'),
                    value: _cleanWhite,
                    onChanged: (v) => setState(() => _cleanWhite = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Name & date slate'),
                    value: _slate,
                    onChanged: (v) => setState(() => _slate = v),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Save spec'),
        ),
      ],
    );
  }
}
