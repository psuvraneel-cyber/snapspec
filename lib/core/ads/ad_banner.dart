import 'dart:async';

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

/// An adaptive AdMob banner (supports capped collapsible bottom expansion).
/// Collapses to nothing if ads are unavailable or fail to load.
class AdBannerSlot extends ConsumerStatefulWidget {
  final BannerPlacement placement;

  /// When true on an [BannerPlacement.anchored] banner, requests Google's
  /// collapsible bottom overlay (capped to once per 5 min per [placementKey]).
  final bool collapsible;

  /// Unique key for collapsible expansion pacing.
  final String placementKey;

  /// Called once when an ad has loaded and is on screen.
  final VoidCallback? onShown;

  const AdBannerSlot({
    super.key,
    this.placement = BannerPlacement.anchored,
    this.collapsible = false,
    this.placementKey = 'default',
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
  int? _loadingWidth;
  int _failures = 0;
  Timer? _retryTimer;

  Future<void> _load(int width) async {
    final ads = ref.read(adServiceProvider);
    if (width <= 0 ||
        !ads.canShowAds ||
        _requestedWidth == width ||
        _loadingWidth == width) {
      return;
    }
    _retryTimer?.cancel();
    _loadingWidth = width;
    _ad?.dispose();
    _loaded = false;

    final AdSize size;
    final bool requestCollapsible =
        widget.placement == BannerPlacement.anchored &&
            widget.collapsible &&
            ads.shouldRequestCollapsible(widget.placementKey);
    if (widget.placement == BannerPlacement.inline) {
      size = AdSize.getInlineAdaptiveBannerAdSize(width, 250);
    } else {
      size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width) ??
          AdSize.banner;
    }
    if (!mounted) return;
    _requestedWidth = width;
    _loadingWidth = null;

    final request = requestCollapsible
        ? const AdRequest(extras: {'collapsible': 'bottom'})
        : const AdRequest();

    final ad = BannerAd(
      adUnitId: ads.bannerUnitId,
      size: size,
      request: request,
      listener: BannerAdListener(
        onAdLoaded: (loaded) async {
          _failures = 0;
          if (requestCollapsible) {
            ads.markCollapsibleExpanded(widget.placementKey);
          }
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
          if (!mounted) return;
          setState(() {
            _ad = null;
            _requestedWidth = null;
            _loadingWidth = null;
          });
          if (_failures < 3) {
            final delay = Duration(seconds: 10 * (_failures + 1));
            _failures++;
            _retryTimer?.cancel();
            _retryTimer = Timer(delay, () {
              if (mounted) _load(width);
            });
          }
        },
      ),
    );
    setState(() => _ad = ad);
    await ad.load();
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
          child: Container(
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(
                top: BorderSide(color: c.border, width: c.borderWidth),
              ),
            ),
            padding: const EdgeInsets.only(top: Space.xs, bottom: Space.xs),
            child: Center(heightFactor: 1, child: view),
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.lg),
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
                child: _AdLabelBadge(colors: c),
              ),
              Center(child: view),
            ],
          ),
        ),
      );
    });
  }
}

class _AdLabelBadge extends StatelessWidget {
  final AppColors colors;
  const _AdLabelBadge({required this.colors});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colors.warningWash,
        borderRadius: Radii.smAll,
        border: colors.highContrast ? colors.cardBorder(colors.warning) : null,
      ),
      child: Text(
        'Ad',
        style: AppText.caption.copyWith(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: colors.warning,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}
