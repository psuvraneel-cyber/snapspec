import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ads/ad_banner.dart';
import '../../core/ads/ad_service.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';

/// Timing of the processing screen (shorter in tests).
class ProcessingTiming {
  /// Shortest time the screen stays up once an ad has been shown on it.
  final Duration minWithAd;

  /// Gap after the screen has slid in before the full-screen ad, so the
  /// user's file and what is happening to it are visible underneath first.
  final Duration adDelay;

  const ProcessingTiming({
    this.minWithAd = const Duration(seconds: 5),
    this.adDelay = const Duration(milliseconds: 300),
  });
}

final processingTimingProvider =
    Provider<ProcessingTiming>((ref) => const ProcessingTiming());

/// Drives one processing screen: the full-screen ad, the banner, the minimum
/// time and cancelling. The tool's work runs elsewhere; [ready] decides when
/// its result may be shown.
class ProcessingController {
  final AdService ads;
  final ProcessingTiming timing;
  final ValueNotifier<String> stage;

  /// True once the full-screen ad has been tried (shown and closed, or not
  /// available). The banner only loads after that, never hidden under it.
  final ValueNotifier<bool> interstitialDone = ValueNotifier(false);

  final Completer<void> _cancelled = Completer<void>();
  final Completer<void> _attempted = Completer<void>();
  // A timer rather than a stopwatch, so widget tests can run it in fake time.
  final Completer<void> _minOver = Completer<void>();
  late final Timer _minTimer;
  bool _attemptStarted = false;
  bool _interstitialShown = false;
  bool _bannerShown = false;
  bool _delivered = false;

  ProcessingController({
    required this.ads,
    required String firstStage,
    this.timing = const ProcessingTiming(),
  }) : stage = ValueNotifier(firstStage) {
    _minTimer = Timer(timing.minWithAd, () {
      if (!_minOver.isCompleted) _minOver.complete();
    });
  }

  bool get cancelled => _cancelled.isCompleted;
  bool get delivered => _delivered;

  /// An ad was on screen (full-screen or banner).
  bool get adShown => _interstitialShown || _bannerShown;

  void cancel() {
    if (!_delivered && !_cancelled.isCompleted) _cancelled.complete();
  }

  void markDelivered() => _delivered = true;

  void bannerShown() => _bannerShown = true;

  /// Tries the full-screen ad once. Skipped when the app is in the
  /// background, where a loaded ad would only be wasted.
  Future<void> attemptInterstitial() async {
    if (_attemptStarted) return _attempted.future;
    _attemptStarted = true;
    try {
      final resumed = WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      if (resumed && !cancelled) {
        _interstitialShown = await ads.showProcessingInterstitial();
      }
    } catch (_) {
      _interstitialShown = false;
    }
    interstitialDone.value = true;
    if (!_attempted.isCompleted) _attempted.complete();
  }

  Future<void> _orCancel(Future<void> f) => Future.any([f, _cancelled.future]);

  /// Call when the work is done. Resolves `true` when the result may be
  /// shown, `false` if the user cancelled.
  Future<bool> ready() async {
    if (cancelled) return false;
    // The full-screen ad plays before the result, even for very quick jobs.
    await _orCancel(_attempted.future);
    if (cancelled) return false;
    // The 5 s minimum applies only when an ad was actually on screen.
    if (adShown) await _orCancel(_minOver.future);
    return !cancelled;
  }

  /// Stops the timer. The notifiers are left to the garbage collector: the
  /// screen may still be animating out and listening to them.
  void dispose() => _minTimer.cancel();
}

/// Shown while a file is made once the monthly free uses are used up. It
/// shows the user's file and what is happening to it, with an ad.
class ProcessingScreen extends ConsumerStatefulWidget {
  final ProcessingController controller;
  final String title;
  final String? fileLabel;
  final Uint8List? previewImage;

  const ProcessingScreen({
    super.key,
    required this.controller,
    required this.title,
    this.fileLabel,
    this.previewImage,
  });

  @override
  ConsumerState<ProcessingScreen> createState() => _ProcessingScreenState();
}

class _ProcessingScreenState extends ConsumerState<ProcessingScreen> {
  Timer? _adTimer;
  bool _scheduled = false;
  Animation<double>? _routeAnimation;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scheduled) return;
    _scheduled = true;
    final anim = ModalRoute.of(context)?.animation;
    if (anim == null || anim.isCompleted) {
      _scheduleAd();
    } else {
      _routeAnimation = anim..addStatusListener(_onRouteAnimation);
    }
  }

  void _onRouteAnimation(AnimationStatus s) {
    if (s == AnimationStatus.completed) {
      _routeAnimation?.removeStatusListener(_onRouteAnimation);
      _routeAnimation = null;
      _scheduleAd();
    }
  }

  void _scheduleAd() {
    _adTimer = Timer(widget.controller.timing.adDelay, () {
      if (mounted) widget.controller.attemptInterstitial();
    });
  }

  @override
  void dispose() {
    _adTimer?.cancel();
    _routeAnimation?.removeStatusListener(_onRouteAnimation);
    // Removed some other way (for example a file shared into the app while
    // this was open): treat it as cancelled.
    widget.controller.cancel();
    super.dispose();
  }

  void _cancel() {
    widget.controller.cancel();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final preview = widget.previewImage;
    // Its own messenger: error messages from the tool go to the tool's
    // screen underneath, which is where the user lands after this closes.
    return ScaffoldMessenger(
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _cancel();
        },
        child: Scaffold(
          backgroundColor: c.canvas,
          appBar: AppBar(
            backgroundColor: c.canvas,
            surfaceTintColor: Colors.transparent,
            automaticallyImplyLeading: false,
            title: Text(widget.title,
                style: AppText.section.copyWith(color: c.ink)),
            actions: [
              TextButton(
                onPressed: _cancel,
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: Space.sm),
            ],
          ),
          body: SafeArea(
            top: false,
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                  Space.xl, Space.md, Space.xl, Space.xl),
              children: [
                Text(
                  'A short ad plays while your file is made. Your free uses '
                  'for this month are used; SnapSpec Pro removes all ads.',
                  style: AppText.body.copyWith(color: c.mutedInk),
                ),
                const SizedBox(height: Space.lg),
                Container(
                  padding: const EdgeInsets.all(Space.lg),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: Radii.lgAll,
                    border: Border.all(color: c.border, width: c.borderWidth),
                  ),
                  child: Row(
                    children: [
                      _Pulse(
                        child: ClipRRect(
                          borderRadius: Radii.smAll,
                          child: SizedBox(
                            width: 64,
                            height: 64,
                            child: preview != null
                                ? Image.memory(preview,
                                    fit: BoxFit.cover,
                                    cacheWidth: 192,
                                    gaplessPlayback: true,
                                    errorBuilder: (_, __, ___) =>
                                        _FileIcon(color: c.primary))
                                : ColoredBox(
                                    color: c.primaryWash,
                                    child: _FileIcon(color: c.primary)),
                          ),
                        ),
                      ),
                      const SizedBox(width: Space.lg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (widget.fileLabel != null)
                              Text(widget.fileLabel!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.bodyStrong
                                      .copyWith(color: c.ink)),
                            const SizedBox(height: Space.xs),
                            ValueListenableBuilder<String>(
                              valueListenable: widget.controller.stage,
                              builder: (_, s, __) => AnimatedSwitcher(
                                duration: const Duration(milliseconds: 250),
                                child: Text(s,
                                    key: ValueKey(s),
                                    style: AppText.body
                                        .copyWith(color: c.mutedInk)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.lg),
                ClipRRect(
                  borderRadius: const BorderRadius.all(Radius.circular(4)),
                  child: LinearProgressIndicator(
                    minHeight: 4,
                    color: c.primary,
                    backgroundColor: c.primaryWash,
                  ),
                ),
                const SizedBox(height: Space.lg),
                Text(
                  'Your file is made on your phone and never uploaded.',
                  style: AppText.caption.copyWith(color: c.mutedInk),
                ),
              ],
            ),
          ),
          // The banner loads only after the full-screen ad has been tried,
          // so it is never loading hidden underneath it.
          bottomNavigationBar: ValueListenableBuilder<bool>(
            valueListenable: widget.controller.interstitialDone,
            builder: (_, done, __) => done
                ? AdBannerSlot(onShown: widget.controller.bannerShown)
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

class _FileIcon extends StatelessWidget {
  final Color color;
  const _FileIcon({required this.color});

  @override
  Widget build(BuildContext context) =>
      Center(child: Icon(Icons.description_outlined, size: 30, color: color));
}

/// Gentle breathing animation around the file preview.
class _Pulse extends StatefulWidget {
  final Widget child;
  const _Pulse({required this.child});

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
        scale: Tween(begin: 0.94, end: 1.0)
            .animate(CurvedAnimation(parent: _a, curve: Curves.easeInOut)),
        child: widget.child,
      );
}
