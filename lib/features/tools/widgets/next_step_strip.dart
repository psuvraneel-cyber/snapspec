import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/monetization/entitlement.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/pressable.dart';
import '../../../models/input_file.dart';
import '../../quick_tools/quick_tool_screen.dart';
import '../convert_image_screen.dart';
import '../fill_sign_screen.dart';
import '../id_photo_screen.dart';
import '../images_to_pdf_screen.dart';
import '../ocr_screen.dart';
import '../organize_pdf_screen.dart';
import '../pdf_to_images_screen.dart';
import '../redact_pdf_screen.dart';
import '../remove_bg_screen.dart';
import '../split_pdf_screen.dart';
import '../watermark_pdf_screen.dart';
import 'tool_common.dart';

class _NextAction {
  final String label;
  final IconData icon;
  final TintKey tint;
  final bool isPremium;
  final Widget Function() buildScreen;

  const _NextAction({
    required this.label,
    required this.icon,
    required this.tint,
    this.isPremium = false,
    required this.buildScreen,
  });
}

/// Zero-re-pick tool chaining: hands the current output file(s) straight into
/// the next logical SnapSpec tool (e.g. Scan → Compress / Fill & sign / OCR).
class NextStepStrip extends ConsumerWidget {
  final String currentTitle;
  final List<ToolOutput> outputs;

  const NextStepStrip({
    super.key,
    required this.currentTitle,
    required this.outputs,
  });

  List<_NextAction> _buildActions() {
    if (outputs.isEmpty) return const [];
    final titleLower = currentTitle.toLowerCase();
    final pdfs = outputs.where((o) => o.isPdf).toList();
    final imgs = outputs.where((o) => o.isImage).toList();
    final raw = <_NextAction>[];

    if (pdfs.isNotEmpty) {
      final first = PickedFile(pdfs.first.bytes, pdfs.first.name);
      final firstInput = InputFile(pdfs.first.bytes, pdfs.first.name);
      if (!titleLower.contains('compress')) {
        raw.add(_NextAction(
          label: 'Compress PDF',
          icon: Icons.compress_rounded,
          tint: TintKey.amber,
          buildScreen: () => QuickToolScreen(
            mode: QuickToolMode.pdf,
            initialFiles: [firstInput],
          ),
        ));
      }
      if (!titleLower.contains('fill') && !titleLower.contains('sign')) {
        raw.add(_NextAction(
          label: 'Fill & sign',
          icon: Icons.draw_outlined,
          tint: TintKey.emerald,
          isPremium: true,
          buildScreen: () => FillSignScreen(initialFile: first),
        ));
      }
      if (!titleLower.contains('ocr') &&
          !titleLower.contains('text') &&
          !titleLower.contains('searchable')) {
        raw.add(_NextAction(
          label: 'Extract text',
          icon: Icons.text_snippet_outlined,
          tint: TintKey.emerald,
          isPremium: true,
          buildScreen: () => OcrScreen(initialPdf: first),
        ));
      }
      if (!titleLower.contains('watermark')) {
        raw.add(_NextAction(
          label: 'Watermark',
          icon: Icons.branding_watermark_outlined,
          tint: TintKey.amber,
          isPremium: true,
          buildScreen: () => WatermarkPdfScreen(initialFile: first),
        ));
      }
      if (!titleLower.contains('redact')) {
        raw.add(_NextAction(
          label: 'Redact',
          icon: Icons.format_strikethrough_rounded,
          tint: TintKey.rose,
          isPremium: true,
          buildScreen: () => RedactPdfScreen(initialFile: first),
        ));
      }
      if (!titleLower.contains('organis') && !titleLower.contains('organiz')) {
        raw.add(_NextAction(
          label: 'Organise pages',
          icon: Icons.view_agenda_outlined,
          tint: TintKey.indigo,
          isPremium: true,
          buildScreen: () => OrganizePdfScreen(initialFile: first),
        ));
      }
      if (!titleLower.contains('split')) {
        raw.add(_NextAction(
          label: 'Split pages',
          icon: Icons.call_split_rounded,
          tint: TintKey.indigo,
          buildScreen: () => SplitPdfScreen(initialFile: first),
        ));
      }
      if (!titleLower.contains('pdf to images')) {
        raw.add(_NextAction(
          label: 'PDF to JPG',
          icon: Icons.image_outlined,
          tint: TintKey.blue,
          buildScreen: () => PdfToImagesScreen(initialFile: first),
        ));
      }
    } else if (imgs.isNotEmpty) {
      final pickedImgs = [for (final o in imgs) PickedFile(o.bytes, o.name)];
      final first = pickedImgs.first;
      final firstInput = InputFile(first.bytes, first.name);
      if (!titleLower.contains('pdf')) {
        raw.add(_NextAction(
          label: 'Make PDF',
          icon: Icons.picture_as_pdf_outlined,
          tint: TintKey.blue,
          buildScreen: () => ImagesToPdfScreen(initialImages: pickedImgs),
        ));
      }
      if (!titleLower.contains('resize')) {
        raw.add(_NextAction(
          label: 'Resize to KB',
          icon: Icons.photo_size_select_large,
          tint: TintKey.amber,
          buildScreen: () => QuickToolScreen(
            mode: QuickToolMode.photo,
            initialFiles: [firstInput],
          ),
        ));
      }
      if (!titleLower.contains('passport') && !titleLower.contains('visa')) {
        raw.add(_NextAction(
          label: 'Passport photo',
          icon: Icons.face_retouching_natural_outlined,
          tint: TintKey.teal,
          isPremium: true,
          buildScreen: () => IdPhotoScreen(initialPhoto: first),
        ));
      }
      if (!titleLower.contains('background') && !titleLower.contains('bg')) {
        raw.add(_NextAction(
          label: 'Remove bg',
          icon: Icons.auto_fix_high_outlined,
          tint: TintKey.teal,
          isPremium: true,
          buildScreen: () => RemoveBackgroundScreen(initialPhoto: first),
        ));
      }
      if (!titleLower.contains('convert')) {
        raw.add(_NextAction(
          label: 'Convert / shrink',
          icon: Icons.transform_rounded,
          tint: TintKey.teal,
          buildScreen: () => ConvertImageScreen(initialFiles: pickedImgs),
        ));
      }
      if (!titleLower.contains('ocr') && !titleLower.contains('text')) {
        raw.add(_NextAction(
          label: 'Extract text',
          icon: Icons.text_snippet_outlined,
          tint: TintKey.emerald,
          isPremium: true,
          buildScreen: () => OcrScreen(initialImages: pickedImgs),
        ));
      }
    }
    return raw.take(5).toList();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = _buildActions();
    if (actions.isEmpty) return const SizedBox.shrink();
    final c = AppColors.of(context);
    final isPro = ref.watch(isProProvider);

    return Padding(
      padding: const EdgeInsets.only(top: Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 16, color: c.primary),
              const SizedBox(width: Space.xs),
              Expanded(
                child: Text(
                  'Continue with this file',
                  style: AppText.bodyStrong.copyWith(
                    color: c.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < actions.length; i++) ...[
                  if (i > 0) const SizedBox(width: Space.sm),
                  _NextStepChip(
                    action: actions[i],
                    showPro: actions[i].isPremium && !isPro,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NextStepChip extends StatelessWidget {
  final _NextAction action;
  final bool showPro;

  const _NextStepChip({required this.action, required this.showPro});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = c.tint(action.tint);
    return Pressable(
      pressedScale: 0.96,
      child: Material(
        color: c.surface,
        borderRadius: Radii.lgAll,
        child: InkWell(
          borderRadius: Radii.lgAll,
          onTap: () {
            HapticFeedback.selectionClick();
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => action.buildScreen()),
            );
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(
                horizontal: Space.md, vertical: Space.sm),
            decoration: BoxDecoration(
              borderRadius: Radii.lgAll,
              border: c.highContrast
                  ? c.cardBorder(t.ink)
                  : Border.all(
                      color: t.ink.withValues(alpha: 0.22),
                      width: c.borderWidth,
                    ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: t.wash,
                    borderRadius: Radii.smAll,
                  ),
                  child: Icon(action.icon, color: t.ink, size: 18),
                ),
                const SizedBox(width: Space.sm),
                Text(
                  action.label,
                  style: AppText.bodyStrong.copyWith(
                    color: c.ink,
                    fontSize: 14,
                  ),
                ),
                if (showPro) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: c.warningWash,
                      borderRadius: Radii.pillAll,
                    ),
                    child: Text(
                      'PRO',
                      style: AppText.caption.copyWith(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: c.warning,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                Icon(Icons.arrow_forward_rounded, size: 16, color: c.mutedInk),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
