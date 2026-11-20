import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../quick_tools/quick_tool_screen.dart';
import 'package:flutter/material.dart';

class QuickToolsRail extends StatelessWidget {
  const QuickToolsRail({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final tools = [
      (
        QuickToolMode.photo,
        Icons.photo_size_select_large,
        c.tint(TintKey.blue)
      ),
      (QuickToolMode.pdf, Icons.picture_as_pdf_outlined, c.tint(TintKey.rose)),
      (QuickToolMode.signature, Icons.draw_outlined, c.tint(TintKey.teal)),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final (mode, icon, tint) in tools)
            Padding(
              padding: const EdgeInsets.only(right: Space.sm),
              child: Material(
                color: tint.wash,
                borderRadius: Radii.pillAll,
                child: InkWell(
                  borderRadius: Radii.pillAll,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => QuickToolScreen(mode: mode),
                  )),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: Space.lg, vertical: Space.sm),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 18, color: tint.ink),
                          const SizedBox(width: Space.sm),
                          Text(
                            mode.label,
                            style: AppText.bodyStrong.copyWith(color: tint.ink),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
