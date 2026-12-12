import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_palette.dart';
import '../theme/tokens.dart';

/// Shared page header used across Search, Portal, Vault, Settings, Studio,
/// Result, and Quick tools so every screen shares one calm visual rhythm.
class SnapAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final bool darkHeader;
  final bool automaticallyImplyLeading;

  const SnapAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    this.darkHeader = false,
    this.automaticallyImplyLeading = true,
  });

  double get _height => subtitle == null ? kToolbarHeight : kToolbarHeight + 8;

  @override
  Size get preferredSize => Size.fromHeight(_height);

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final isDarkTheme = Theme.of(context).brightness == Brightness.dark;
    final useLightIcons = isDarkTheme || (darkHeader && !c.highContrast);

    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness:
          useLightIcons ? Brightness.light : Brightness.dark,
      statusBarBrightness: useLightIcons ? Brightness.dark : Brightness.light,
    );

    final canPop =
        automaticallyImplyLeading && ModalRoute.of(context)?.canPop == true;

    return AppBar(
      toolbarHeight: _height,
      backgroundColor: c.canvas,
      foregroundColor: c.ink,
      elevation: Elevations.none,
      scrolledUnderElevation: Elevations.none,
      systemOverlayStyle: overlayStyle,
      automaticallyImplyLeading: false,
      leading: canPop
          ? SizedBox(
              width: 48,
              height: 48,
              child: IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            )
          : null,
      title: subtitle == null
          ? Text(
              title,
              style: AppText.title.copyWith(color: c.ink),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            )
          : MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.35,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: AppText.title.copyWith(color: c.ink),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    subtitle!,
                    style: AppText.caption.copyWith(color: c.mutedInk),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
      actions: actions,
    );
  }
}
