import 'package:flutter/material.dart';

import '../../core/ads/ad_banner.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/page_header.dart';
import '../quick_tools/quick_tool_screen.dart';
import 'convert_image_screen.dart';
import 'ocr_screen.dart';
import 'redact_pdf_screen.dart';
import 'remove_bg_screen.dart';
import 'straighten_screen.dart';
import 'unlock_pdf_screen.dart';
import 'watermark_pdf_screen.dart';
import 'fill_sign_screen.dart';
import 'id_photo_screen.dart';
import 'images_to_pdf_screen.dart';
import 'merge_pdf_screen.dart';
import 'organize_pdf_screen.dart';
import 'pdf_to_images_screen.dart';
import 'split_pdf_screen.dart';
import 'widgets/tool_common.dart';
import '../../core/monetization/tool_tier.dart';
import '../pro/pro_widgets.dart';

class ToolEntry {
  final String title;
  final String subtitle;
  final IconData icon;
  final void Function(BuildContext) open;

  /// Which tool this is, for the free/premium split.
  final ToolId? tool;
  const ToolEntry(this.title, this.subtitle, this.icon, this.open, {this.tool});

  bool get isPremium => tool?.isPremium ?? false;
}

void _push(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

Future<void> _scan(BuildContext context) async {
  final pages = await ToolPickers.scan(
      onError: (m) => showToolSnack(context, m, error: true));
  if (!context.mounted || pages.isEmpty) return;
  _push(context, ImagesToPdfScreen(initialImages: pages, fromScanner: true));
}

final pdfTools = <ToolEntry>[
  const ToolEntry('Scan document', 'Camera → clean PDF, edges straightened',
      Icons.document_scanner_outlined, _scan),
  ToolEntry(
      'Images to PDF',
      'Photos or pictures into one PDF',
      Icons.picture_as_pdf_outlined,
      (c) => _push(c, const ImagesToPdfScreen())),
  ToolEntry('Merge PDFs', 'Join PDFs, text stays selectable', Icons.merge_type,
      (c) => _push(c, const MergePdfScreen())),
  ToolEntry('Split & extract pages', 'Take out pages or cut a PDF up',
      Icons.call_split, (c) => _push(c, const SplitPdfScreen())),
  ToolEntry('Organise pages', 'Reorder, rotate or remove pages',
      Icons.view_agenda_outlined, (c) => _push(c, const OrganizePdfScreen()),
      tool: ToolId.organise),
  ToolEntry('PDF to images', 'Each page as a JPG', Icons.image_outlined,
      (c) => _push(c, const PdfToImagesScreen())),
  ToolEntry('Fill & sign', 'Signature, text, date or ticks on a PDF',
      Icons.draw_outlined, (c) => _push(c, const FillSignScreen()),
      tool: ToolId.fillSign),
  ToolEntry('Extract text (OCR)', 'Copy text from scans, photos or PDFs',
      Icons.text_snippet_outlined, (c) => _push(c, const OcrScreen()),
      tool: ToolId.ocr),
  ToolEntry('Redact PDF', 'Black out private details for good',
      Icons.format_strikethrough, (c) => _push(c, const RedactPdfScreen()),
      tool: ToolId.redact),
  ToolEntry(
      'Watermark & page numbers',
      'Mark copies, number pages',
      Icons.branding_watermark_outlined,
      (c) => _push(c, const WatermarkPdfScreen()),
      tool: ToolId.watermark),
  ToolEntry('Unlock PDF', 'Remove a password you know',
      Icons.lock_open_outlined, (c) => _push(c, const UnlockPdfScreen()),
      tool: ToolId.unlock),
  ToolEntry('Compress PDF', 'Fit a PDF under a size limit', Icons.compress,
      (c) => _push(c, const QuickToolScreen(mode: QuickToolMode.pdf))),
];

final photoTools = <ToolEntry>[
  ToolEntry(
      'Passport & visa photo',
      'US, UK, Canada, Australia, India e-Visa',
      Icons.face_retouching_natural_outlined,
      (c) => _push(c, const IdPhotoScreen()),
      tool: ToolId.passportPhoto),
  ToolEntry('Convert & resize images', 'HEIC to JPG, under 1 MB, 2 MB…',
      Icons.transform, (c) => _push(c, const ConvertImageScreen())),
  ToolEntry(
      'Remove background',
      'Cut out people or products',
      Icons.auto_fix_high_outlined,
      (c) => _push(c, const RemoveBackgroundScreen()),
      tool: ToolId.removeBackground),
  ToolEntry('Straighten a photo', 'Fix tilted photos of pages',
      Icons.crop_rotate, (c) => _push(c, const StraightenScreen())),
  ToolEntry(
      'Resize photo to KB',
      'Keep the whole photo, hit a KB limit',
      Icons.photo_size_select_large,
      (c) => _push(c, const QuickToolScreen(mode: QuickToolMode.photo))),
  ToolEntry(
      'Signature cleaner',
      'White paper, crisp ink, cropped',
      Icons.gesture,
      (c) => _push(c, const QuickToolScreen(mode: QuickToolMode.signature))),
];

/// All tools in one place (bottom navigation tab).
class ToolsScreen extends StatelessWidget {
  const ToolsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    Widget section(String title, List<ToolEntry> tools) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.xs, Space.lg, Space.xs, Space.sm),
              child: Text(title, style: AppText.section.copyWith(color: c.ink)),
            ),
            Container(
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: Radii.lgAll,
                border: c.cardBorder(),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < tools.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: c.border),
                    ListTile(
                      leading: Container(
                        padding: const EdgeInsets.all(Space.sm),
                        decoration: BoxDecoration(
                            color: c.primaryWash, borderRadius: Radii.smAll),
                        child: Icon(tools[i].icon, color: c.primary),
                      ),
                      title: Wrap(
                        spacing: Space.sm,
                        runSpacing: Space.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(tools[i].title,
                              style: AppText.bodyStrong.copyWith(color: c.ink)),
                          if (tools[i].isPremium) const PremiumTag(),
                        ],
                      ),
                      subtitle: Text(tools[i].subtitle,
                          style: AppText.caption.copyWith(color: c.mutedInk)),
                      trailing: Icon(Icons.chevron_right, color: c.mutedInk),
                      onTap: () => tools[i].open(context),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );

    return Scaffold(
      backgroundColor: c.canvas,
      appBar:
          const SnapAppBar(title: 'Tools', automaticallyImplyLeading: false),
      bottomNavigationBar: const AdBannerSlot(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.xxl),
        children: [
          const Padding(
            padding: EdgeInsets.only(top: Space.sm),
            child: FreeUsesNote(),
          ),
          section('PDF', pdfTools),
          section('Photos', photoTools),
          const SizedBox(height: Space.lg),
          Row(
            children: [
              Icon(Icons.lock_outline, size: 16, color: c.verified),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                    'Every tool works on your phone. Files are never uploaded.',
                    style: AppText.caption.copyWith(color: c.mutedInk)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
