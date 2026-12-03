import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ads/ad_service.dart';
import '../../core/ads/reward_gate.dart';
import '../../core/monetization/allowance.dart';
import '../../core/monetization/entitlement.dart';
import '../../core/monetization/job_decision.dart';
import '../../core/monetization/tool_tier.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import 'processing_screen.dart';
import 'pro_screen.dart';

/// Files already paid for in this session (by a free use, an ad or a
/// rewarded ad), keyed by tool and input. Re-running one is free.
final paidJobsProvider = Provider<Set<String>>((ref) => <String>{});

/// A short fingerprint of a job's input files.
class JobKey {
  static const _edge = 256 * 1024;

  static String of(Iterable<Uint8List> inputs, {String extra = ''}) {
    final sink = _Collect();
    final hash = md5.startChunkedConversion(sink);
    hash.add(extra.codeUnits);
    for (final b in inputs) {
      hash.add(_u32(b.length));
      if (b.length <= 2 * _edge) {
        hash.add(b);
      } else {
        hash.add(Uint8List.sublistView(b, 0, _edge));
        hash.add(Uint8List.sublistView(b, b.length - _edge));
      }
    }
    hash.close();
    return sink.value.toString();
  }

  static List<int> _u32(int v) =>
      [v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff];
}

class _Collect implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// Decides, before a tool makes a file, whether an ad is needed, and runs
/// the processing screen when it is.
///
/// Use it like this in a tool's run method:
/// ```dart
/// final pass = await JobGate.start(context, tool: ToolId.merge, ...);
/// if (pass == null) return;            // declined, offline or no ad
/// try {
///   ... work, calling pass.stage('…') ...
///   await pass.deliver(context, (_) => ToolOutputScreen(...));
/// } finally {
///   pass.end();
/// }
/// ```
class JobGate {
  static Future<JobPass?> start(
    BuildContext context, {
    required ToolId tool,
    required String inputKey,
    required String title,
    required String firstStage,
    String? fileLabel,
    Uint8List? previewImage,
  }) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final isPro = container.read(isProProvider);
    final paidKey = '${tool.name}|$inputKey';
    final alreadyPaid = container.read(paidJobsProvider).contains(paidKey);
    final allowance = container.read(allowanceProvider.notifier);
    final freeLeft = allowance.left;

    var mode = decideJob(
      isPro: isPro,
      tier: tool.tier,
      alreadyPaid: alreadyPaid,
      freeUsesLeft: freeLeft,
      online: true,
    );
    if (mode != JobMode.plain) {
      final online = await container.read(connectivityCheckProvider)();
      if (!online) mode = JobMode.blockedOffline;
    }
    if (!context.mounted) return null;

    final charge = !isPro && !alreadyPaid && tool.tier == ToolTier.free;
    switch (mode) {
      case JobMode.plain:
        return JobPass._(container, paidKey,
            chargeAllowance: charge && freeLeft > 0, processing: null);

      case JobMode.rewardedFirst:
        final ok = await RewardGate.run(context,
            action: _actionFor(tool),
            onGetPro: (ctx) async => switch (
                    await ProScreen.open(ctx, reason: ProReason.premiumTool)) {
                  ProOutcome.becamePro => true,
                  ProOutcome.continueWithAd => false,
                  null => null,
                });
        if (!ok) return null;
        if (!container.read(isProProvider)) {
          container.read(paidJobsProvider).add(paidKey);
        }
        return JobPass._(container, paidKey,
            chargeAllowance: false, processing: null);

      case JobMode.blockedOffline:
        await _offlineSheet(context, premium: tool.isPremium);
        return null;

      case JobMode.adWhileProcessing:
        // Once a month, when the free uses have just run out, show what Pro
        // gives (never at launch). The user can buy, or carry on with an ad.
        if (allowance.takeUsedUpNotice()) {
          final outcome =
              await ProScreen.open(context, reason: ProReason.freeUsesUsed);
          if (!context.mounted) return null;
          if (outcome == ProOutcome.becamePro) {
            return JobPass._(container, paidKey,
                chargeAllowance: false, processing: null);
          }
          if (outcome != ProOutcome.continueWithAd) return null;
        }
        final controller = ProcessingController(
          ads: container.read(adServiceProvider),
          firstStage: firstStage,
          timing: container.read(processingTimingProvider),
        );
        final route = MaterialPageRoute<void>(
          builder: (_) => ProcessingScreen(
            controller: controller,
            title: title,
            fileLabel: fileLabel,
            previewImage: previewImage,
          ),
        );
        Navigator.of(context).push(route);
        return JobPass._(container, paidKey,
            chargeAllowance: false,
            processing: (controller: controller, route: route));
    }
  }

  static String _actionFor(ToolId t) => switch (t) {
        ToolId.removeBackground => 'remove the background',
        ToolId.passportPhoto => 'make your passport photos',
        ToolId.fillSign => 'save your filled PDF',
        ToolId.redact => 'redact this PDF',
        ToolId.watermark => 'add the watermark',
        ToolId.unlock => 'unlock this PDF',
        ToolId.organise => 'save the reorganised PDF',
        ToolId.ocr => 'read the text',
        _ => 'use this tool',
      };

  static Future<void> _offlineSheet(BuildContext context,
      {required bool premium}) async {
    final getPro = await _sheet(
      context,
      icon: Icons.wifi_off_rounded,
      title: 'You are offline',
      body: premium
          ? 'Premium tools are free with one short ad, and ads need the '
              'internet. Connect to the internet, or get SnapSpec Pro to use '
              'every tool offline.'
          : 'Your free uses for this month are used. Connect to the internet '
              'to continue (a short ad plays while your file is made), or get '
              'SnapSpec Pro to work offline with no ads.',
      primary: 'OK',
      secondary: 'Get SnapSpec Pro',
    );
    if (getPro == false && context.mounted) ProScreen.open(context);
  }

  /// true = primary button, false = secondary button, null = dismissed.
  static Future<bool?> _sheet(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String body,
    required String primary,
    required String secondary,
  }) {
    final c = AppColors.of(context);
    return showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: c.surface,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.xxl, 0, Space.xxl, Space.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 40, color: c.primary),
              const SizedBox(height: Space.md),
              Text(title,
                  textAlign: TextAlign.center,
                  style: AppText.section.copyWith(color: c.ink)),
              const SizedBox(height: Space.sm),
              Text(body,
                  textAlign: TextAlign.center,
                  style: AppText.body.copyWith(color: c.mutedInk)),
              const SizedBox(height: Space.xl),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: FilledButton.styleFrom(
                  backgroundColor: c.primary,
                  foregroundColor: c.onPrimary,
                  minimumSize: const Size.fromHeight(52),
                  shape:
                      const RoundedRectangleBorder(borderRadius: Radii.mdAll),
                ),
                child: Text(primary),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                child: Text(secondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Permission to run one job. See [JobGate].
class JobPass {
  final ProviderContainer _container;
  final String _paidKey;
  final bool _chargeAllowance;
  final ({ProcessingController controller, Route<void> route})? _processing;
  bool _finished = false;

  JobPass._(this._container, this._paidKey,
      {required bool chargeAllowance,
      required ({
        ProcessingController controller,
        Route<void> route
      })? processing})
      : _chargeAllowance = chargeAllowance,
        _processing = processing;

  /// True when the processing screen (with its ad) is showing.
  bool get showsProcessingScreen => _processing != null;

  /// Updates the step shown on the processing screen.
  void stage(String text) {
    final p = _processing;
    if (p != null && !_finished) p.controller.stage.value = text;
  }

  /// Shows the result. Behind the processing screen it first waits for the
  /// ad and the minimum time, then replaces that screen with the result.
  /// Returns without showing anything if the user cancelled.
  Future<T?> deliver<T>(BuildContext context, WidgetBuilder builder) async {
    if (_finished) return null;
    final p = _processing;
    if (p != null) {
      // Cancelled, or the processing screen was removed some other way.
      if (!await p.controller.ready() || !p.route.isActive) {
        end();
        return null;
      }
    }
    if (!context.mounted) {
      end();
      return null;
    }
    _finished = true;
    if (_chargeAllowance) _container.read(allowanceProvider.notifier).useOne();
    _container.read(paidJobsProvider).add(_paidKey);
    final route = MaterialPageRoute<T>(builder: builder);
    final nav = Navigator.of(context);
    if (p != null) {
      p.controller.markDelivered();
      nav.replace(oldRoute: p.route, newRoute: route);
      _dispose();
      return route.popped;
    }
    _dispose();
    return nav.push(route);
  }

  /// Call in `finally`. Closes the processing screen if the job failed or
  /// stopped early; does nothing after [deliver].
  void end() {
    final p = _processing;
    if (p != null && !_finished) {
      // An ad was already seen for this file: trying it again is free.
      if (p.controller.adShown) _container.read(paidJobsProvider).add(_paidKey);
      final route = p.route;
      final nav = route.navigator;
      if (route.isActive && nav != null) {
        if (route.isCurrent) {
          nav.pop();
        } else {
          nav.removeRoute(route);
        }
      }
    }
    _finished = true;
    _dispose();
  }

  bool _disposed = false;
  void _dispose() {
    if (_disposed) return;
    _disposed = true;
    _processing?.controller.dispose();
  }
}
