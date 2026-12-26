import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../monetization/entitlement.dart';
import '../theme/app_palette.dart';
import '../theme/tokens.dart';
import 'ad_banner.dart';
import 'ad_service.dart';

enum NativeCardSize {
  /// Compact single-row native card (great for Output, Vault, lower Home).
  small,

  /// Rich card with media preview (great between major sections on Home).
  medium,
}

/// Theme-matched Google AdMob Native Advanced card using Google's official
/// Native Templates styled with [AppColors].
///
/// * Clearly badged **"Ad"** with distinct card border to prevent accidental
///   taps and keep AdMob compliance strict.
/// * Automatically falls back to an inline [AdBannerSlot] if Native is
///   unconfigured in `ENV=prod` (`nativeUnitId == ''`) or fails to load.
/// * Hidden completely for SnapSpec Pro users.
class NativeAdCard extends ConsumerStatefulWidget {
  final NativeCardSize size;
  final EdgeInsetsGeometry margin;

  const NativeAdCard({
    super.key,
    this.size = NativeCardSize.small,
    this.margin = const EdgeInsets.symmetric(vertical: Space.lg),
  });

  @override
  ConsumerState<NativeAdCard> createState() => _NativeAdCardState();
}

class _NativeAdCardState extends ConsumerState<NativeAdCard> {
  NativeAd? _ad;
  bool _loaded = false;
  bool _loading = false;
  bool _fallbackToBanner = false;
  bool? _loadedIsDark;
  bool? _loadedHighContrast;
  int _loadGen = 0;
  Timer? _retryTimer;

  void _disposeAd() {
    _loadGen++;
    _retryTimer?.cancel();
    _ad?.dispose();
    _ad = null;
    _loaded = false;
    _loading = false;
  }

  void _load(AppColors c) {
    final ads = ref.read(adServiceProvider);
    if (!mounted || !ads.canShowAds) return;
    final unitId = ads.nativeUnitId;
    if (unitId.isEmpty) {
      if (!_fallbackToBanner) {
        setState(() => _fallbackToBanner = true);
      }
      return;
    }
    final themeMatches =
        _loadedIsDark == c.isDark && _loadedHighContrast == c.highContrast;
    if ((_ad != null || _loading) && themeMatches) {
      return;
    }
    _retryTimer?.cancel();
    final gen = ++_loadGen;
    final oldAd = _ad;
    if (oldAd != null || _loaded) {
      setState(() {
        _ad = null;
        _loaded = false;
      });
      if (oldAd != null) {
        // Dispose after the next frame so AdWidget unmounts before the
        // native platform view is destroyed.
        WidgetsBinding.instance.addPostFrameCallback((_) => oldAd.dispose());
      }
    }
    _loading = true;
    _loadedIsDark = c.isDark;
    _loadedHighContrast = c.highContrast;

    final style = NativeTemplateStyle(
      templateType: widget.size == NativeCardSize.medium
          ? TemplateType.medium
          : TemplateType.small,
      mainBackgroundColor: c.surface,
      cornerRadius: Radii.md,
      callToActionTextStyle: NativeTemplateTextStyle(
        textColor: c.onPrimary,
        backgroundColor: c.primary,
        style: NativeTemplateFontStyle.bold,
        size: 14,
      ),
      primaryTextStyle: NativeTemplateTextStyle(
        textColor: c.ink,
        backgroundColor: c.surface,
        style: NativeTemplateFontStyle.bold,
        size: 15,
      ),
      secondaryTextStyle: NativeTemplateTextStyle(
        textColor: c.mutedInk,
        backgroundColor: c.surface,
        style: NativeTemplateFontStyle.normal,
        size: 13,
      ),
      tertiaryTextStyle: NativeTemplateTextStyle(
        textColor: c.mutedInk,
        backgroundColor: c.surface,
        style: NativeTemplateFontStyle.normal,
        size: 12,
      ),
    );

    final ad = NativeAd(
      adUnitId: unitId,
      request: const AdRequest(),
      nativeTemplateStyle: style,
      listener: NativeAdListener(
        onAdLoaded: (_) {
          if (!mounted || gen != _loadGen) return;
          setState(() {
            _loading = false;
            _loaded = true;
            _fallbackToBanner = false;
          });
        },
        onAdFailedToLoad: (failed, _) {
          if (gen != _loadGen) return;
          failed.dispose();
          if (!mounted) return;
          setState(() {
            _ad = null;
            _loaded = false;
            _loading = false;
            _fallbackToBanner = true;
          });
        },
      ),
    );
    _ad = ad;
    ad.load();
  }

  @override
  void dispose() {
    _disposeAd();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(isProProvider)) return const SizedBox.shrink();
    final ads = ref.watch(adServiceProvider);
    final c = AppColors.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: ads.ready,
      builder: (context, ready, _) {
        if (!ready) return const SizedBox.shrink();
        if (ads.nativeUnitId.isEmpty || _fallbackToBanner) {
          return const AdBannerSlot(placement: BannerPlacement.inline);
        }
        final themeMatches =
            _loadedIsDark == c.isDark && _loadedHighContrast == c.highContrast;
        if (!((_ad != null || _loading) && themeMatches)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _load(c);
          });
        }
        final ad = _ad;
        if (ad == null || !_loaded) return const SizedBox.shrink();
        final isMedium = widget.size == NativeCardSize.medium;
        return Padding(
          padding: widget.margin,
          child: Container(
            padding: const EdgeInsets.all(Space.sm),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: Radii.lgAll,
              border: c.cardBorder(),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding:
                      const EdgeInsets.only(left: Space.xs, bottom: Space.xs),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: c.warningWash,
                          borderRadius: Radii.smAll,
                          border:
                              c.highContrast ? c.cardBorder(c.warning) : null,
                        ),
                        child: Text(
                          'Ad',
                          style: AppText.caption.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: c.warning,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      const SizedBox(width: Space.xs),
                      Text(
                        'Sponsored',
                        style: AppText.caption
                            .copyWith(fontSize: 11, color: c.mutedInk),
                      ),
                    ],
                  ),
                ),
                ClipRRect(
                  borderRadius: Radii.mdAll,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: 280,
                      minHeight: isMedium ? 320 : 96,
                      maxHeight: isMedium ? 380 : 120,
                    ),
                    child: AdWidget(ad: ad),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
