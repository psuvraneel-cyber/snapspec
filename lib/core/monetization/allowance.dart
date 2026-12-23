import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The clock used for the monthly allowance (overridden in tests).
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Ad-free uses of the free tools, shared by all of them, per calendar month.
class AllowanceState {
  /// Month the count belongs to, as `yyyy-MM` (local time).
  final String month;
  final int used;

  /// Extra ad-free uses earned by watching opt-in rewarded videos this month.
  final int bonus;

  /// Latest time the app has seen. Setting the phone's clock back does not
  /// bring back a month that has already been used.
  final DateTime lastSeen;

  /// Month in which the "free uses are used up" note was last shown.
  final String? noticeShownFor;

  const AllowanceState({
    required this.month,
    required this.used,
    this.bonus = 0,
    required this.lastSeen,
    this.noticeShownFor,
  });

  int left(int limit) => math.max(0, limit + bonus - used);

  AllowanceState copyWith({
    String? month,
    int? used,
    int? bonus,
    DateTime? lastSeen,
    String? noticeShownFor,
  }) =>
      AllowanceState(
        month: month ?? this.month,
        used: used ?? this.used,
        bonus: bonus ?? this.bonus,
        lastSeen: lastSeen ?? this.lastSeen,
        noticeShownFor: noticeShownFor ?? this.noticeShownFor,
      );
}

String monthKey(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}';

/// Keeps the monthly count in memory. The app widget restores it from, and
/// saves it to, the settings file (same pattern as the theme settings).
class AllowanceNotifier extends Notifier<AllowanceState> {
  /// Ad-free uses per month. Lower it for emulator checks with
  /// `--dart-define=SNAPSPEC_FREE_USES=1`.
  static const int monthlyFreeUses =
      int.fromEnvironment('SNAPSPEC_FREE_USES', defaultValue: 3);

  static const _kMonth = 'free_uses_month';
  static const _kUsed = 'free_uses_used';
  static const _kBonus = 'free_uses_bonus';
  static const _kLastSeen = 'free_uses_last_seen';
  static const _kNotice = 'free_uses_notice_month';

  DateTime _now() => ref.read(clockProvider)();

  @override
  AllowanceState build() {
    final now = _now();
    return AllowanceState(month: monthKey(now), used: 0, lastSeen: now);
  }

  /// The state for "now", starting a new month when the calendar moved on.
  /// Pure: reading never changes [state].
  static AllowanceState currentAt(AllowanceState s, DateTime now) {
    final effective = now.isBefore(s.lastSeen) ? s.lastSeen : now;
    final m = monthKey(effective);
    if (m != s.month) {
      return AllowanceState(
          month: m,
          used: 0,
          bonus: 0,
          lastSeen: effective,
          noticeShownFor: s.noticeShownFor);
    }
    return s;
  }

  AllowanceState _current() => currentAt(state, _now());

  int get limit => monthlyFreeUses;

  /// Ad-free uses left this month (does not change [state]).
  int get left => _current().left(limit);

  /// Counts one finished use.
  void useOne() {
    final now = _now();
    final c = currentAt(state, now);
    state = c.copyWith(
        used: c.used + 1, lastSeen: now.isAfter(c.lastSeen) ? now : null);
  }

  /// Grants [count] extra ad-free uses (earned via opt-in rewarded video).
  void grantBonus([int count = 1]) {
    if (count <= 0) return;
    final now = _now();
    final c = currentAt(state, now);
    state = c.copyWith(
      bonus: c.bonus + count,
      lastSeen: now.isAfter(c.lastSeen) ? now : null,
    );
  }

  /// True once per month, the first time the free uses are found used up.
  bool takeUsedUpNotice() {
    final c = _current();
    if (c.left(limit) > 0 || c.noticeShownFor == c.month) return false;
    state = c.copyWith(noticeShownFor: c.month);
    return true;
  }

  void restore(Map<String, dynamic> saved) {
    final month = saved[_kMonth];
    final used = saved[_kUsed];
    final bonusRaw = saved[_kBonus];
    final bonus = bonusRaw is int ? math.max(0, bonusRaw) : 0;
    final seen = DateTime.tryParse('${saved[_kLastSeen]}');
    if (month is! String || used is! int || seen == null) return;
    final mem = state;
    final sameMonth = mem.month == month;
    state = AllowanceState(
      month: month,
      used: math.max(0, sameMonth ? math.max(used, mem.used) : used),
      bonus: sameMonth ? math.max(bonus, mem.bonus) : bonus,
      lastSeen: seen.isAfter(mem.lastSeen) ? seen : mem.lastSeen,
      noticeShownFor: saved[_kNotice] is String ? saved[_kNotice] : null,
    );
  }

  static Map<String, dynamic> toJson(AllowanceState s) => {
        _kMonth: s.month,
        _kUsed: s.used,
        if (s.bonus > 0) _kBonus: s.bonus,
        _kLastSeen: s.lastSeen.toIso8601String(),
        if (s.noticeShownFor != null) _kNotice: s.noticeShownFor,
      };
}

final allowanceProvider =
    NotifierProvider<AllowanceNotifier, AllowanceState>(AllowanceNotifier.new);

/// Ad-free uses left this month, for the UI.
final freeUsesLeftProvider = Provider<int>((ref) {
  final s = ref.watch(allowanceProvider);
  final now = ref.watch(clockProvider)();
  return AllowanceNotifier.currentAt(s, now)
      .left(AllowanceNotifier.monthlyFreeUses);
});
