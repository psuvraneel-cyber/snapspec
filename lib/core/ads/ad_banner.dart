import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../monetization/entitlement.dart';
import '../theme/app_palette.dart';
import '../theme/tokens.dart';
import 'ad_service.dart';

enum BannerPlacement {
  /// Pinned to the bottom of a screen that has no buttons down there.
  anchored,

  /// Inside scrolling content, labelled and spaced away from controls.
  inline,
}

/// An adaptive AdMob banner. Collapses to nothing if ads are unavailable or
/// the ad fails to load, so layouts never show an empty grey box.
class AdBannerSlot extends ConsumerStatefulWidget {
  final BannerPlacement placement;

  /// Called once when an ad has loaded and is on screen.
  final VoidCallback? onShown;

  const AdBannerSlot({
    super.key,
    this.placement = BannerPlacement.anchored,
    this.onShown,
  });

  @override
  ConsumerState<AdBannerSlot> createState() => _AdBannerSlotState();
}

class _AdBannerSlotState extends ConsumerState<AdBannerSlot> {
  BannerAd? _ad;
  bool _loaded = false;
  AdSize? _shownSize;
  int? _requestedWidth;

  Future<void> _load(int width) async {
    final ads = ref.read(adServiceProvider);
    if (!ads.canShowAds || _requestedWidth == width) return;
    _requestedWidth = width;
    _ad?.dispose();
    _loaded = false;

    final AdSize size;
    if (widget.placement == BannerPlacement.inline) {
      size = AdSize.getInlineAdaptiveBannerAdSize(width, 250);
    } else {
      size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width) ??
          AdSize.banner;
    }
    if (!mounted) return;

    final ad = BannerAd(
      adUnitId: ads.bannerUnitId,
      size: size,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (loaded) async {
          final platform = await (loaded as BannerAd).getPlatformAdSize();
          if (mounted) {
            setState(() {
              _shownSize = platform ?? loaded.size;
              _loaded = true;
            });
            widget.onShown?.call();
          }
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          if (mounted) setState(() => _ad = null);
        },
      ),
    );
    setState(() => _ad = ad);
    await ad.load();
  }

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // SnapSpec Pro: no ads anywhere.
    if (ref.watch(isProProvider)) return const SizedBox.shrink();
    final ads = ref.watch(adServiceProvider);
    return ValueListenableBuilder<bool>(
      valueListenable: ads.ready,
      builder: (context, ready, _) =>
          ready ? _buildBanner(context) : const SizedBox.shrink(),
    );
  }

  Widget _buildBanner(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth.isFinite
          ? constraints.maxWidth.truncate()
          : MediaQuery.sizeOf(context).width.truncate();
      WidgetsBinding.instance.addPostFrameCallback((_) => _load(width));

      final ad = _ad;
      final shown = _shownSize;
      if (ad == null || !_loaded || shown == null || shown.height <= 0) {
        return const SizedBox.shrink();
      }
      final c = AppColors.of(context);
      final view = SizedBox(
        width: shown.width.toDouble(),
        height: shown.height.toDouble(),
        child: AdWidget(ad: ad),
      );

      if (widget.placement == BannerPlacement.anchored) {
        return SafeArea(
          top: false,
          // No `alignment` here: in a bottom bar the container would grow to
          // the full screen height. Center(heightFactor: 1) hugs the ad.
          child: Container(
            color: c.surface,
            padding: const EdgeInsets.only(top: Space.xs),
            child: Center(heightFactor: 1, child: view),
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.lg),
        child: Column(
          children: [
            Text(
              'Advertisement',
              style: AppText.caption.copyWith(color: c.mutedInk),
            ),
            const SizedBox(height: Space.xs),
            Center(child: view),
          ],
        ),
      );
    });
  }
}
