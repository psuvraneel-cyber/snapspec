import 'package:flutter/material.dart';

import '../../core/pdf/pdf_tools.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import 'tool_output_screen.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/job_gate.dart';
import 'widgets/tool_common.dart';

/// Remove a PDF's password (you need to know it).
class UnlockPdfScreen extends StatefulWidget {
  final PickedFile? initialFile;
  const UnlockPdfScreen({super.key, this.initialFile});

  @override
  State<UnlockPdfScreen> createState() => _UnlockPdfScreenState();
}

class _UnlockPdfScreenState extends State<UnlockPdfScreen> {
  PickedFile? _file;
  bool? _locked;
  bool _ownerRestricted = false;
  final _password = TextEditingController();
  bool _show = false;
  String? _error;
  bool _busy = false;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    final f = widget.initialFile;
    if (f != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load([f]));
    }
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _err(String m) => showToolSnack(context, m, error: true);

  Future<void> _pick() async {
    if (_picking || _busy) return;
    _picking = true;
    try {
      await _load(await ToolPickers.pdfs(context, onError: _err));
    } finally {
      _picking = false;
    }
  }

  Future<void> _load(List<PickedFile> picked) async {
    if (!mounted || picked.isEmpty) return;
    try {
      final bytes = picked.first.bytes;
      final locked = await PdfTools.needsPassword(bytes);
      final ownerOnly = !locked && PdfTools.hasEncryption(bytes);
      if (!mounted) return;
      setState(() {
        _file = picked.first;
        _locked = locked;
        _ownerRestricted = ownerOnly;
        _error = null;
        _password.clear();
      });
    } on PdfToolException catch (e) {
      _err(e.message);
    }
  }

  Future<void> _unlock() async {
    final f = _file;
    if (f == null || _busy || (!_ownerRestricted && _password.text.isEmpty)) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final pass = await JobGate.start(
      context,
      tool: ToolId.unlock,
      inputKey: JobKey.of([f.bytes]),
      title: 'Unlocking your PDF',
      firstStage: 'Unlocking…',
      fileLabel: f.name,
      previewImage: null,
    );
    if (pass == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      final out = await PdfTools.unlock(f.bytes, _password.text);
      final base = f.name.toLowerCase().endsWith('.pdf')
          ? f.name.substring(0, f.name.length - 4)
          : f.name;
      _password.clear();
      if (!mounted) return;
      await pass.deliver(
        context,
        (_) => ToolOutputScreen(
          title: 'Unlocked PDF',
          summary: 'Password removed',
          outputs: [
            ToolOutput(
                '${base.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_')}_unlocked.pdf',
                out,
                'application/pdf'),
          ],
        ),
      );
    } on PdfToolException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      _err('Could not unlock: $e');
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
      title: 'Unlock PDF',
      primaryLabel:
          _ownerRestricted ? 'Remove restrictions' : 'Remove password',
      onPrimary:
          f != null && (_locked == true || _ownerRestricted) ? _unlock : null,
      busy: _busy,
      busyLabel: 'Unlocking…',
      hint: f == null
          ? 'Pick a protected PDF'
          : (_locked == false && !_ownerRestricted
              ? 'This PDF has no password'
              : null),
      children: [
        if (f == null)
          AddFilesButton(
            icon: Icons.lock_open_outlined,
            label: 'Pick a protected PDF',
            caption:
                'You need to know the password. It never leaves your phone.',
            onTap: _pick,
          )
        else
          ToolCard(children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                  (_locked == true || _ownerRestricted)
                      ? Icons.lock_outline
                      : Icons.lock_open,
                  color: (_locked == true || _ownerRestricted)
                      ? c.warning
                      : c.verified),
              title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(_locked == true
                  ? 'Password-protected · ${f.sizeLabel}'
                  : (_ownerRestricted
                      ? 'Restricted permissions (no open password needed) · ${f.sizeLabel}'
                      : 'Not protected · ${f.sizeLabel}')),
              trailing:
                  TextButton(onPressed: _pick, child: const Text('Change')),
            ),
            if (_locked == true) ...[
              const SizedBox(height: Space.sm),
              TextField(
                controller: _password,
                obscureText: !_show,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'PDF password',
                  errorText: _error,
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: _show ? 'Hide password' : 'Show password',
                    icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _show = !_show),
                  ),
                ),
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _unlock(),
              ),
              const SizedBox(height: Space.xs),
              Text('Only unlock PDFs you own or have permission to change.',
                  style: AppText.caption.copyWith(color: c.mutedInk)),
            ] else if (_error != null) ...[
              const SizedBox(height: Space.sm),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(Space.sm),
                decoration: BoxDecoration(
                  color: c.tint(TintKey.rose).wash,
                  borderRadius: Radii.smAll,
                  border: c.highContrast ? c.cardBorder(c.danger) : null,
                ),
                child: Text(
                  _error!,
                  style: AppText.caption.copyWith(color: c.danger),
                ),
              ),
            ],
          ]),
      ],
    );
  }
}
