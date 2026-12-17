import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../tools/widgets/tool_common.dart' show PdfPageThumb;
import 'package:flutter/material.dart';
import 'upload_list.dart';

class SourceButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const SourceButton(
      {super.key,
      required this.icon,
      required this.label,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Expanded(
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: c.primaryWash,
          borderRadius: Radii.mdAll,
          child: InkWell(
            borderRadius: Radii.mdAll,
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 72),
              decoration: BoxDecoration(
                borderRadius: Radii.mdAll,
                border: c.highContrast ? c.cardBorder(c.primary) : null,
              ),
              padding: const EdgeInsets.symmetric(
                  vertical: Space.sm, horizontal: Space.xs),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: c.primary),
                  const SizedBox(height: Space.xs),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: AppText.bodyStrong.copyWith(color: c.primary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class UploadThumb extends StatelessWidget {
  final StudioUpload upload;

  const UploadThumb({super.key, required this.upload});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final box = BoxDecoration(
      color: c.primaryWash,
      borderRadius: Radii.smAll,
    );
    if (upload.isPdf) {
      return ClipRRect(
        borderRadius: Radii.smAll,
        child: Container(
          width: 52,
          height: 52,
          decoration: box,
          child: PdfPageThumb(pdf: upload.bytes, page: 0, maxSide: 140),
        ),
      );
    }
    return ClipRRect(
      borderRadius: Radii.smAll,
      child: Image.memory(
        upload.bytes,
        width: 52,
        height: 52,
        fit: BoxFit.cover,
        cacheWidth: 156,
        errorBuilder: (_, __, ___) => Container(
          width: 52,
          height: 52,
          decoration: box,
          child: Icon(Icons.image_outlined, color: c.primary),
        ),
      ),
    );
  }
}
