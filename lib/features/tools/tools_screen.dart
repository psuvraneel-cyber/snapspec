import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/ads/ad_banner.dart';
import '../../core/ads/rewarded_interstitial_prompt.dart';
import '../../core/monetization/tool_tier.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/page_header.dart';
import '../../core/widgets/pressable.dart';
import '../pro/pro_widgets.dart';
import '../quick_tools/quick_tool_screen.dart';
import 'convert_image_screen.dart';
import 'fill_sign_screen.dart';
import 'id_photo_screen.dart';
import 'images_to_pdf_screen.dart';
import 'merge_pdf_screen.dart';
import 'ocr_screen.dart';
import 'organize_pdf_screen.dart';
import 'pdf_to_images_screen.dart';
import 'redact_pdf_screen.dart';
import 'remove_bg_screen.dart';
import 'split_pdf_screen.dart';
import 'straighten_screen.dart';
import 'unlock_pdf_screen.dart';
import 'watermark_pdf_screen.dart';
import 'widgets/tool_common.dart';

class ToolEntry {
  final String title;
  final String subtitle;
  final IconData icon;
  final void Function(BuildContext) open;

  /// Semantic accent tint matching SnapSpec's palette.
  final TintKey tint;

  /// Extra search aliases so typos & real-world phrases match immediately.
  final List<String> keywords;

  /// Which tool this is, for the free/premium split.
  final ToolId? tool;

  const ToolEntry(
    this.title,
    this.subtitle,
    this.icon,
    this.open, {
    this.tint = TintKey.blue,
    this.keywords = const [],
    this.tool,
  });

  bool get isPremium => tool?.isPremium ?? false;

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return title.toLowerCase().contains(q) ||
        subtitle.toLowerCase().contains(q) ||
        keywords.any((k) => k.contains(q));
  }
}

void _push(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

Future<void> _scan(BuildContext context) async {
  final pages = await ToolPickers.scan(
      context: context, onError: (m) => showToolSnack(context, m, error: true));
  if (!context.mounted || pages.isEmpty) return;
  _push(context, ImagesToPdfScreen(initialImages: pages, fromScanner: true));
}

final pdfTools = <ToolEntry>[
  const ToolEntry(
    'Scan document',
    'Camera → clean PDF, edges straightened',
    Icons.document_scanner_outlined,
    _scan,
    tint: TintKey.blue,
    keywords: ['camera', 'scanner', 'page', 'cam', 'receipt', 'notes'],
  ),
  ToolEntry(
    'Images to PDF',
    'Photos or pictures into one PDF',
    Icons.picture_as_pdf_outlined,
    (c) => _push(c, const ImagesToPdfScreen()),
    tint: TintKey.blue,
    keywords: ['jpg', 'png', 'heic', 'convert', 'combine', 'photos'],
  ),
  ToolEntry(
    'Merge PDFs',
    'Join PDFs, text stays selectable',
    Icons.merge_type,
    (c) => _push(c, const MergePdfScreen()),
    tint: TintKey.indigo,
    keywords: ['combine', 'join', 'append', 'add'],
  ),
  ToolEntry(
    'Split & extract pages',
    'Take out pages or cut a PDF up',
    Icons.call_split,
    (c) => _push(c, const SplitPdfScreen()),
    tint: TintKey.indigo,
    keywords: ['cut', 'separate', 'extract', 'remove'],
  ),
  ToolEntry(
    'Organise pages',
    'Reorder, rotate or remove pages',
    Icons.view_agenda_outlined,
    (c) => _push(c, const OrganizePdfScreen()),
    tint: TintKey.indigo,
    keywords: ['sort', 'delete', 'rotate', 'arrange', 'organize'],
    tool: ToolId.organise,
  ),
  ToolEntry(
    'PDF to images',
    'Each page as a JPG',
    Icons.image_outlined,
    (c) => _push(c, const PdfToImagesScreen()),
    tint: TintKey.blue,
    keywords: ['jpg', 'jpeg', 'png', 'export', 'convert'],
  ),
  ToolEntry(
    'Fill & sign',
    'Signature, text, date or ticks on a PDF',
    Icons.draw_outlined,
    (c) => _push(c, const FillSignScreen()),
    tint: TintKey.emerald,
    keywords: ['sign', 'signature', 'form', 'tick', 'date', 'autograph'],
    tool: ToolId.fillSign,
  ),
  ToolEntry(
    'Extract text (OCR)',
    'Copy text from scans, photos or PDFs',
    Icons.text_snippet_outlined,
    (c) => _push(c, const OcrScreen()),
    tint: TintKey.emerald,
    keywords: ['ocr', 'read', 'copy', 'searchable', 'scan', 'text'],
    tool: ToolId.ocr,
  ),
  ToolEntry(
    'Redact PDF',
    'Black out private details for good',
    Icons.format_strikethrough,
    (c) => _push(c, const RedactPdfScreen()),
    tint: TintKey.rose,
    keywords: ['hide', 'censor', 'black', 'aadhaar', 'pan', 'privacy', 'mask'],
    tool: ToolId.redact,
  ),
  ToolEntry(
    'Watermark & page numbers',
    'Mark copies, number pages',
    Icons.branding_watermark_outlined,
    (c) => _push(c, const WatermarkPdfScreen()),
    tint: TintKey.amber,
    keywords: ['stamp', 'number', 'draft', 'confidential', 'copy'],
    tool: ToolId.watermark,
  ),
  ToolEntry(
    'Unlock PDF',
    'Remove a password you know',
    Icons.lock_open_outlined,
    (c) => _push(c, const UnlockPdfScreen()),
    tint: TintKey.rose,
    keywords: ['password', 'decrypt', 'open', 'aadhaar', 'bank', 'statement'],
    tool: ToolId.unlock,
  ),
  ToolEntry(
    'Compress PDF',
    'Fit a PDF under a size limit',
    Icons.compress,
    (c) => _push(c, const QuickToolScreen(mode: QuickToolMode.pdf)),
    tint: TintKey.amber,
    keywords: [
      'shrink',
      'reduce',
      'kb',
      'mb',
      'size',
      'small',
      '100kb',
      '200kb'
    ],
  ),
];

final photoTools = <ToolEntry>[
  ToolEntry(
    'Passport & visa photo',
    'US, UK, Canada, Australia, India e-Visa',
    Icons.face_retouching_natural_outlined,
    (c) => _push(c, const IdPhotoScreen()),
    tint: TintKey.teal,
    keywords: ['id', 'visa', 'passport', 'headshot', 'print', 'sheet'],
    tool: ToolId.passportPhoto,
  ),
  ToolEntry(
    'Convert & resize images',
    'HEIC to JPG, under 1 MB, 2 MB…',
    Icons.transform,
    (c) => _push(c, const ConvertImageScreen()),
    tint: TintKey.teal,
    keywords: ['heic', 'jpg', 'png', 'webp', 'iphone', 'shrink', 'mb'],
  ),
  ToolEntry(
    'Remove background',
    'Cut out people or products',
    Icons.auto_fix_high_outlined,
    (c) => _push(c, const RemoveBackgroundScreen()),
    tint: TintKey.teal,
    keywords: ['cutout', 'transparent', 'bg', 'eraser', 'ai', 'white'],
    tool: ToolId.removeBackground,
  ),
  ToolEntry(
    'Straighten a photo',
    'Fix tilted photos of pages',
    Icons.crop_rotate,
    (c) => _push(c, const StraightenScreen()),
    tint: TintKey.indigo,
    keywords: ['deskew', 'rotate', 'crop', 'perspective', 'tilt'],
  ),
  ToolEntry(
    'Resize photo to KB',
    'Keep the whole photo, hit a KB limit',
    Icons.photo_size_select_large,
    (c) => _push(c, const QuickToolScreen(mode: QuickToolMode.photo)),
    tint: TintKey.amber,
    keywords: [
      '20kb',
      '50kb',
      '100kb',
      'ssc',
      'upsc',
      'exam',
      'kb',
      'compress'
    ],
  ),
  ToolEntry(
    'Signature cleaner',
    'White paper, crisp ink, cropped',
    Icons.gesture,
    (c) => _push(c, const QuickToolScreen(mode: QuickToolMode.signature)),
    tint: TintKey.emerald,
    keywords: ['sign', 'ink', 'white', 'exam', '10kb', '20kb', 'crop'],
  ),
];

enum _ToolFilter { all, pdf, photos, premium }

/// All tools in one place (bottom navigation tab).
class ToolsScreen extends StatefulWidget {
  final bool isActive;
  const ToolsScreen({super.key, this.isActive = true});

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  _ToolFilter _filter = _ToolFilter.all;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<ToolEntry> _filterList(List<ToolEntry> items) => [
        for (final t in items)
          if (t.matches(_query) &&
              (_filter != _ToolFilter.premium || t.isPremium))
            t
      ];

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final showPdf = _filter == _ToolFilter.all ||
        _filter == _ToolFilter.pdf ||
        _filter == _ToolFilter.premium;
    final showPhotos = _filter == _ToolFilter.all ||
        _filter == _ToolFilter.photos ||
        _filter == _ToolFilter.premium;
    final filteredPdf = showPdf ? _filterList(pdfTools) : const <ToolEntry>[];
    final filteredPhoto =
        showPhotos ? _filterList(photoTools) : const <ToolEntry>[];

    Widget section(String title, List<ToolEntry> tools) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.xs, Space.lg, Space.xs, Space.sm),
              child: Row(
                children: [
                  Text(title, style: AppText.section.copyWith(color: c.ink)),
                  const SizedBox(width: Space.sm),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: c.primaryWash,
                      borderRadius: Radii.pillAll,
                    ),
                    child: Text(
                      '${tools.length}',
                      style: AppText.caption.copyWith(
                        color: c.primary,
                        fontWeight: FontWeight.w700,
                        fontFeatures: AppType.numbers.fontFeatures,
                      ),
                    ),
                  ),
                ],
              ),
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
                    if (i > 0) Divider(height: 1, indent: 68, color: c.border),
                    _ToolRowTile(entry: tools[i]),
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
      bottomNavigationBar: widget.isActive
          ? const AdBannerSlot(
              collapsible: true,
              placementKey: 'tools_bottom',
            )
          : null,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 760;
          final maxW = wide
              ? AppBreakpoints.maxWideLayoutWidth
              : AppBreakpoints.maxContentWidth;
          final sidePad = math.max(Space.lg, (constraints.maxWidth - maxW) / 2);
          return ListView(
            padding: EdgeInsets.fromLTRB(sidePad, 0, sidePad, Space.xxl),
            children: [
              const Padding(
                padding: EdgeInsets.only(top: Space.xs),
                child: FreeUsesNote(),
              ),
              const BonusUseCard(),
              const SizedBox(height: Space.md),
              TextField(
                controller: _searchCtrl,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search tools (merge, sign, OCR…)',
                  prefixIcon: Icon(Icons.search_rounded, color: c.primary),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear search',
                          icon: Icon(Icons.clear_rounded, color: c.mutedInk),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: c.surface,
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: Space.lg, vertical: Space.md),
                  border: OutlineInputBorder(
                    borderRadius: Radii.pillAll,
                    borderSide:
                        BorderSide(color: c.border, width: c.borderWidth),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: Radii.pillAll,
                    borderSide:
                        BorderSide(color: c.border, width: c.borderWidth),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: Radii.pillAll,
                    borderSide: BorderSide(color: c.primary, width: 2),
                  ),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
              const SizedBox(height: Space.sm),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (f, label) in const [
                      (_ToolFilter.all, 'All'),
                      (_ToolFilter.pdf, 'PDF'),
                      (_ToolFilter.photos, 'Photos'),
                      (_ToolFilter.premium, 'Premium'),
                    ]) ...[
                      ChoiceChip(
                        label: Text(label),
                        selected: _filter == f,
                        onSelected: (_) {
                          HapticFeedback.selectionClick();
                          setState(() => _filter = f);
                        },
                      ),
                      const SizedBox(width: Space.sm),
                    ],
                  ],
                ),
              ),
              if (filteredPdf.isEmpty && filteredPhoto.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.xxl),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(Icons.search_off_rounded,
                            size: 40, color: c.mutedInk),
                        const SizedBox(height: Space.sm),
                        Text(
                          _query.trim().isEmpty
                              ? 'No tools in this filter.'
                              : 'No tools match "${_query.trim()}".',
                          style: AppText.body.copyWith(color: c.mutedInk),
                        ),
                        const SizedBox(height: Space.sm),
                        TextButton(
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() {
                              _query = '';
                              _filter = _ToolFilter.all;
                            });
                          },
                          child: const Text('Clear filters'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (wide &&
                  filteredPdf.isNotEmpty &&
                  filteredPhoto.isNotEmpty)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: section('PDF', filteredPdf)),
                    const SizedBox(width: Space.xl),
                    Expanded(child: section('Photos', filteredPhoto)),
                  ],
                )
              else ...[
                if (filteredPdf.isNotEmpty) section('PDF', filteredPdf),
                if (filteredPhoto.isNotEmpty) section('Photos', filteredPhoto),
              ],
              const SizedBox(height: Space.lg),
              Row(
                children: [
                  Icon(Icons.lock_outline, size: 16, color: c.verified),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      'Every tool works on your phone. Files are never uploaded.',
                      style: AppText.caption.copyWith(color: c.mutedInk),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ToolRowTile extends StatelessWidget {
  final ToolEntry entry;
  const _ToolRowTile({required this.entry});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = c.tint(entry.tint);
    return Pressable(
      pressedScale: 0.99,
      child: ListTile(
        leading: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: t.wash,
            borderRadius: Radii.smAll,
            border: c.highContrast
                ? c.cardBorder(t.ink)
                : Border.all(color: t.ink.withValues(alpha: 0.14)),
          ),
          child: Icon(entry.icon, color: t.ink, size: 22),
        ),
        title: Wrap(
          spacing: Space.sm,
          runSpacing: Space.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(entry.title, style: AppText.bodyStrong.copyWith(color: c.ink)),
            if (entry.isPremium) const PremiumTag(),
          ],
        ),
        subtitle: Text(entry.subtitle,
            style: AppText.caption.copyWith(color: c.mutedInk)),
        trailing: Icon(Icons.chevron_right_rounded, color: c.mutedInk),
        onTap: () {
          HapticFeedback.selectionClick();
          entry.open(context);
        },
      ),
    );
  }
}
