import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ads/ad_service.dart';
import '../../core/billing/pro_controller.dart';
import '../../core/monetization/allowance.dart';
import '../../core/monetization/entitlement.dart';
import '../../core/providers.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/motion.dart';

/// True once the saved settings (theme, free-use count, Pro status) have
/// been loaded at launch. Ads never start before this, so a Pro user never
/// sees Google's consent form or an ad.
final settingsRestoredProvider = StateProvider<bool>((ref) => false);

/// Launch screen and background connectivity checks.
///
/// * Launch: a branded boot screen that continues the system splash, then a
///   cross-fade into the app. The app opens offline too: SnapSpec Pro, and
///   free users with free uses left, work without the internet.
/// * Ads start in the background for non-Pro users once the phone is online
///   (checked at launch, when the app returns to the foreground, and every
///   30 s). They never block the first screen.
class InternetGate extends ConsumerStatefulWidget {
  final Widget child;
  final Duration recheckEvery;

  /// Shortest time the boot screen stays up, so it never just flickers.
  final Duration minBootTime;

  const InternetGate({
    super.key,
    required this.child,
    this.recheckEvery = const Duration(seconds: 30),
    this.minBootTime = const Duration(milliseconds: 900),
  });

  @override
  ConsumerState<InternetGate> createState() => _InternetGateState();
}

class _InternetGateState extends ConsumerState<InternetGate>
    with WidgetsBindingObserver {
  bool _booting = true;
  bool _online = false;
  bool _resumed = true;
  DateTime? _backgroundedAt;
  Timer? _timer;
  Timer? _bootTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bootTimer = Timer(widget.minBootTime, () {
      if (mounted) setState(() => _booting = false);
    });
    _check();
    _timer = Timer.periodic(widget.recheckEvery, (_) {
      if (!_resumed || ref.read(isProProvider)) return;
      _newDay();
      _check();
    });
  }

  @override
  void dispose() {
    _bootTimer?.cancel();
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final bgAt = _backgroundedAt;
      _backgroundedAt = null;
      _resumed = true;
      _newDay();
      _check(refreshPro: true);
      if (bgAt != null) {
        if (ref.read(settingsRestoredProvider) &&
            !ref.read(isProProvider) &&
            _online) {
          final firstLaunch = !ref.read(onboardingDoneProvider);
          unawaited(
            ref
                .read(adServiceProvider)
                .showAppOpenIfAllowed(
                  backgroundedAt: bgAt,
                  firstLaunch: firstLaunch,
                )
                .catchError((_) => false),
          );
        } else {
          // Returning offline (or as Pro) must not leave a stale suppression
          // flag hanging around for a later unrelated online resume.
          ref.read(adServiceProvider).clearAppOpenSuppression();
        }
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _backgroundedAt ??= DateTime.now();
      _resumed = false;
    }
  }

  /// The free-use count and 14-day Pro offline window may expire across midnight.
  /// (Never called while widgets are building.)
  void _newDay() {
    ref.invalidate(freeUsesLeftProvider);
    ref.invalidate(isProProvider);
  }

  Future<void> _check({bool refreshPro = false}) async {
    if (refreshPro && ref.read(settingsRestoredProvider)) {
      // Google Play answers from its own cache, so this works offline too.
      unawaited(ref.read(proControllerProvider).refresh());
    }
    final online = await ref.read(connectivityCheckProvider)();
    if (!mounted) return;
    _online = online;
    _maybeStartAds();
  }

  /// Starts ads for non-Pro users once online (repeat calls are cheap: the
  /// ad service starts only once).
  void _maybeStartAds() {
    if (!_online) return;
    if (!ref.read(settingsRestoredProvider) || ref.read(isProProvider)) return;
    // Consent form + SDK start in the background; banners appear when ready.
    unawaited(ref.read(adServiceProvider).initialize().catchError((_) {}));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(settingsRestoredProvider, (_, restored) {
      if (restored) _maybeStartAds();
    });
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !_booting,
            child: AnimatedSwitcher(
              duration: reduceMotion ? AppMotion.fast : AppMotion.ui,
              switchInCurve: AppMotion.easeOut,
              switchOutCurve: AppMotion.easeOut,
              child: _booting
                  ? const BootScreen(key: ValueKey('boot'))
                  : const SizedBox.shrink(key: ValueKey('none')),
            ),
          ),
        ),
      ],
    );
  }
}

/// Continues the Android splash: same navy, same icon position and size,
/// then the wordmark and a thin progress bar fade in.
class BootScreen extends StatelessWidget {
  const BootScreen({super.key});

  static const navy = splashNavy;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: navy,
      ),
      child: Material(
        color: navy,
        child: Center(
          child: Builder(builder: (context) {
            final reduceMotion = MediaQuery.disableAnimationsOf(context);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: reduceMotion ? 1 : 0.88, end: 1),
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 420),
                  curve: Curves.easeOutBack,
                  builder: (_, s, child) =>
                      Transform.scale(scale: s, child: child),
                  child: ViewfinderScanFrame(
                    size: 148,
                    accent: const Color(0xFF9DB8FF),
                    duration: const Duration(milliseconds: 850),
                    repeat: false,
                    child: ClipRRect(
                      borderRadius: const BorderRadius.all(Radius.circular(32)),
                      child: Image.asset(
                        'assets/icon/splash_art.png',
                        width: 144,
                        height: 144,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                ),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 380),
                  curve: AppMotion.easeOut,
                  builder: (context, t, child) => Opacity(
                    opacity: t,
                    child: reduceMotion
                        ? child
                        : Transform.translate(
                            offset: Offset(0, 10 * (1 - t)),
                            child: child,
                          ),
                  ),
                  child: Column(
                    children: [
                      const SizedBox(height: Space.xl),
                      Text(
                        'SnapSpec',
                        style: AppText.display.copyWith(color: Colors.white),
                      ),
                      const SizedBox(height: Space.xs),
                      Text(
                        'Private PDF & photo tools',
                        style: AppText.body.copyWith(color: splashSubtitle),
                      ),
                      const SizedBox(height: Space.xxl),
                      const SizedBox(
                        width: 132,
                        child: ClipRRect(
                          borderRadius: BorderRadius.all(Radius.circular(4)),
                          child: LinearProgressIndicator(
                            minHeight: 3,
                            color: Colors.white,
                            backgroundColor: splashTrack,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }
}
