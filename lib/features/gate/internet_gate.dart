import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ads/ad_service.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';

/// SnapSpec only works online. This gate checks connectivity at launch,
/// whenever the app returns to the foreground, and every 30 s.
///
/// * Launch: a branded boot screen that continues the system splash, then a
///   cross-fade into the app. Ads start in the background (they never block
///   the first screen).
/// * Offline: covers the app (keeping the user's place underneath) with a
///   "connect to the internet" screen.
class InternetGate extends ConsumerStatefulWidget {
  final Widget child;
  final Duration recheckEvery;

  /// Shortest time the boot screen stays up, so it never just flickers.
  final Duration minBootTime;

  const InternetGate({
    super.key,
    required this.child,
    this.recheckEvery = const Duration(seconds: 30),
    this.minBootTime = const Duration(milliseconds: 700),
  });

  @override
  ConsumerState<InternetGate> createState() => _InternetGateState();
}

enum _GateState { booting, online, offline }

class _InternetGateState extends ConsumerState<InternetGate>
    with WidgetsBindingObserver {
  _GateState _state = _GateState.booting;
  bool _started = false; // child built at least once
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
    _timer = Timer.periodic(widget.recheckEvery, (_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _boot() async {
    final results = await Future.wait([
      ref.read(connectivityCheckProvider)(),
      Future<void>.delayed(widget.minBootTime).then((_) => true),
    ]);
    if (!mounted) return;
    _apply(results.first);
  }

  Future<void> _check() async {
    final online = await ref.read(connectivityCheckProvider)();
    if (!mounted) return;
    _apply(online);
  }

  void _apply(bool online) {
    if (online && !_started) {
      _started = true;
      // Consent form + SDK start in the background; banners appear when ready.
      unawaited(ref.read(adServiceProvider).initialize().catchError((_) {}));
    }
    setState(() => _state = online ? _GateState.online : _GateState.offline);
  }

  Future<void> _retry() async {
    setState(() => _state = _GateState.booting);
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    final Widget? cover = switch (_state) {
      _GateState.online => null,
      _GateState.offline => _OfflineScreen(onRetry: _retry),
      _GateState.booting => const BootScreen(key: ValueKey('boot')),
    };
    return Stack(
      children: [
        if (_started) widget.child,
        Positioned.fill(
          child: IgnorePointer(
            ignoring: cover == null,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 420),
              switchInCurve: Curves.easeOut,
              switchOutCurve: Curves.easeIn,
              child: cover ?? const SizedBox.shrink(key: ValueKey('none')),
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

  static const navy = Color(0xFF001559);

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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/icon/splash_art.png',
                width: 150,
                height: 150,
                filterQuality: FilterQuality.medium,
              ),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeOut,
                builder: (context, t, child) => Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, 8 * (1 - t)),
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
                      'Fit any document to any portal',
                      style:
                          AppText.body.copyWith(color: const Color(0xFFB9C6F2)),
                    ),
                    const SizedBox(height: Space.xxl),
                    const SizedBox(
                      width: 120,
                      child: ClipRRect(
                        borderRadius: BorderRadius.all(Radius.circular(4)),
                        child: LinearProgressIndicator(
                          minHeight: 3,
                          color: Colors.white,
                          backgroundColor: Color(0x33FFFFFF),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OfflineScreen extends StatelessWidget {
  final VoidCallback onRetry;

  const _OfflineScreen({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Material(
      color: c.canvas,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Space.xxl),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(Space.xl),
                decoration: BoxDecoration(
                  color: c.primaryWash,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.wifi_off_rounded, size: 44, color: c.primary),
              ),
              const SizedBox(height: Space.xl),
              Text(
                'Connect to the internet',
                textAlign: TextAlign.center,
                style: AppText.title.copyWith(
                  fontWeight: FontWeight.w800,
                  color: c.ink,
                ),
              ),
              const SizedBox(height: Space.sm),
              Text(
                'SnapSpec is free because it shows ads, so it needs an internet connection. '
                'Turn on mobile data or Wi-Fi, then tap Try again.',
                textAlign: TextAlign.center,
                style: AppText.body.copyWith(color: c.mutedInk),
              ),
              const SizedBox(height: Space.xxl),
              FilledButton.icon(
                onPressed: onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: c.primary,
                  foregroundColor: c.onPrimary,
                  minimumSize: const Size(200, 52),
                  shape: const RoundedRectangleBorder(
                    borderRadius: Radii.mdAll,
                  ),
                ),
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
              const SizedBox(height: Space.lg),
              Text(
                'Your documents are still processed on your phone and never uploaded.',
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(color: c.mutedInk),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
