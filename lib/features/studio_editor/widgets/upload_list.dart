import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/security/file_validator.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import 'source_buttons.dart';

/// A file the user added in the Studio.
class StudioUpload {
  final Uint8List bytes;
  final String name;
  final SupportedDocMime mime;

  const StudioUpload(this.bytes, this.name, this.mime);

  bool get isPdf => mime == SupportedDocMime.pdf;
}

/// The card listing added files, with remove buttons and Add page / Change
/// file actions.
class UploadList extends StatelessWidget {
  final List<StudioUpload> uploads;
  final bool isPdfSlot;
  final bool canAddMore;
  final ValueChanged<int> onRemove;
  final VoidCallback onAdd;
  final void Function(int oldIndex, int newIndex)? onReorder;
  final ValueChanged<int>? onEditImage;

  const UploadList({
    super.key,
    required this.uploads,
    required this.isPdfSlot,
    required this.canAddMore,
    required this.onRemove,
    required this.onAdd,
    this.onReorder,
    this.onEditImage,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.xlAll,
        border: c.cardBorder(c.primary),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (int i = 0; i < uploads.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: Row(
                children: [
                  UploadThumb(upload: uploads[i]),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isPdfSlot && uploads.length > 1
                              ? 'Page ${i + 1}'
                              : uploads[i].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.bodyStrong.copyWith(color: c.ink),
                        ),
                        Text(
                          '${(uploads[i].bytes.lengthInBytes / 1024).toStringAsFixed(1)} KB'
                          '${uploads[i].isPdf ? ' • PDF' : ''}',
                          style: AppText.caption.copyWith(
                            color: c.mutedInk,
                            fontFeatures: AppType.numbers.fontFeatures,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isPdfSlot && uploads.length > 1 && onReorder != null) ...[
                    if (i > 0)
                      IconButton(
                        tooltip: 'Move page up',
                        icon: Icon(Icons.arrow_upward, color: c.mutedInk),
                        onPressed: () => onReorder!(i, i - 1),
                      ),
                    if (i + 1 < uploads.length)
                      IconButton(
                        tooltip: 'Move page down',
                        icon: Icon(Icons.arrow_downward, color: c.mutedInk),
                        onPressed: () => onReorder!(i, i + 1),
                      ),
                  ],
                  if (!uploads[i].isPdf && onEditImage != null)
                    IconButton(
                      tooltip: 'Crop & rotate',
                      icon: Icon(Icons.crop_rotate_outlined, color: c.primary),
                      onPressed: () => onEditImage!(i),
                    ),
                  IconButton(
                    tooltip: 'Remove',
                    icon: Icon(Icons.close, color: c.mutedInk),
                    onPressed: () => onRemove(i),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              if (isPdfSlot && canAddMore)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onAdd,
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.add),
                    label: const Text('Add page'),
                  ),
                ),
              if (!isPdfSlot)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onAdd,
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Change file'),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
