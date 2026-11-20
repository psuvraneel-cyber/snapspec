import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import 'package:flutter/material.dart';

class OptionCard extends StatelessWidget {
  final List<Widget> children;

  const OptionCard({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.lgAll,
        border: c.cardBorder(),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class StudioNote extends StatelessWidget {
  final IconData icon;
  final String text;

  const StudioNote({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: c.mutedInk),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Text(text, style: AppText.caption.copyWith(color: c.mutedInk)),
        ),
      ],
    );
  }
}
