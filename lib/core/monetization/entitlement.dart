import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'allowance.dart' show clockProvider;

/// Whether this phone has SnapSpec Pro.
///
/// Google Play is the source of truth; the last answer is cached in the
/// settings file so Pro keeps working offline. A cached "Pro" is trusted for
/// [offlineTrust] after the last successful check with Google Play.
class ProStatus {
  final bool active;

  /// Base plan id of the active purchase (`monthly`, `yearly`, `week-pass`).
  final String? plan;

  /// When Google Play last confirmed [active].
  final DateTime? verifiedAt;

  const ProStatus({this.active = false, this.plan, this.verifiedAt});

  static const none = ProStatus();
}

class EntitlementNotifier extends Notifier<ProStatus> {
  static const offlineTrust = Duration(days: 14);

  static const _kActive = 'pro_active';
  static const _kPlan = 'pro_plan';
  static const _kVerified = 'pro_verified_at';

  @override
  ProStatus build() => ProStatus.none;

  /// Pro right now: active and confirmed recently enough.
  bool get isPro => isProAt(state, ref.read(clockProvider)());

  static bool isProAt(ProStatus s, DateTime now) {
    if (!s.active) return false;
    final v = s.verifiedAt;
    if (v == null) return false;
    // A clock set far back must not extend Pro either.
    if (now.isBefore(v.subtract(const Duration(days: 1)))) return false;
    return now.difference(v) <= offlineTrust;
  }

  /// Called with Google Play's answer.
  void confirmed({required bool active, String? plan}) {
    state = ProStatus(
      active: active,
      plan: active ? plan : null,
      verifiedAt: ref.read(clockProvider)(),
    );
  }

  void restore(Map<String, dynamic> saved) {
    final active = saved[_kActive];
    final verified = DateTime.tryParse('${saved[_kVerified]}');
    if (active is! bool || verified == null) return;
    state = ProStatus(
      active: active,
      plan: saved[_kPlan] is String ? saved[_kPlan] : null,
      verifiedAt: verified,
    );
  }

  static Map<String, dynamic> toJson(ProStatus s) => {
        _kActive: s.active,
        _kPlan: s.plan,
        _kVerified: s.verifiedAt?.toIso8601String(),
      };
}

final entitlementProvider =
    NotifierProvider<EntitlementNotifier, ProStatus>(EntitlementNotifier.new);

/// True while the user has SnapSpec Pro (no ads, all premium tools).
final isProProvider = Provider<bool>((ref) {
  final s = ref.watch(entitlementProvider);
  return EntitlementNotifier.isProAt(s, ref.watch(clockProvider)());
});
