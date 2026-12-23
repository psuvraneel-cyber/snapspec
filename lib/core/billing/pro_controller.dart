import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../monetization/entitlement.dart';
import 'billing_service.dart';

/// Keeps [entitlementProvider] in step with Google Play and runs purchases.
class ProController {
  final Ref _ref;
  StreamSubscription<PurchaseUpdate>? _sub;
  String? _buying;

  /// The latest purchase event, for the Pro screen ("Waiting for payment…").
  final ValueNotifier<PurchaseUpdate?> lastUpdate = ValueNotifier(null);

  ProController(this._ref);

  BillingService get _billing => _ref.read(billingServiceProvider);

  /// Call once at launch: listens for purchases (including ones finished
  /// while the app was closed) and asks Google Play for the current status.
  void start() {
    listen();
    unawaited(refresh());
  }

  /// Starts listening for purchase updates (once).
  void listen() => _sub ??= _billing.updates.listen(_onUpdate);

  /// Asks Google Play whether Pro is active. Without an answer (offline) the
  /// cached status stays as it is.
  Future<void> refresh() async {
    final active = await _billing.hasActivePro();
    if (active == null) return;
    final current = _ref.read(entitlementProvider);
    _ref.read(entitlementProvider.notifier).confirmed(
          active: active,
          plan: active ? (current.plan ?? _buying) : null,
        );
  }

  /// "Restore purchases": asks the store to look again for this
  /// account's purchases.
  Future<void> restore() async {
    final active = await _billing.restore();
    if (active == null) return;
    final current = _ref.read(entitlementProvider);
    _ref.read(entitlementProvider.notifier).confirmed(
          active: active,
          plan: active ? (current.plan ?? _buying) : null,
        );
  }

  Future<List<ProPlan>> plans() => _billing.plans();

  /// Opens Google Play's purchase sheet. False if it could not open.
  Future<bool> buy(ProPlan plan) async {
    _buying = plan.basePlanId;
    final ok = await _billing.buy(plan);
    if (!ok) _buying = null;
    return ok;
  }

  void _onUpdate(PurchaseUpdate u) {
    // Reset to null first so repeated identical outcomes (for example cancelling
    // two attempts in a row) always notify listeners.
    if (lastUpdate.value == u) lastUpdate.value = null;
    lastUpdate.value = u;
    if (u.state == PurchaseState.active) {
      final current = _ref.read(entitlementProvider);
      _ref
          .read(entitlementProvider.notifier)
          .confirmed(active: true, plan: _buying ?? current.plan);
      _buying = null;
    } else if (u.state == PurchaseState.cancelled ||
        u.state == PurchaseState.failed) {
      _buying = null;
    }
  }

  void dispose() {
    _sub?.cancel();
    lastUpdate.dispose();
  }
}

final proControllerProvider = Provider<ProController>((ref) {
  final c = ProController(ref);
  ref.onDispose(c.dispose);
  return c;
});
