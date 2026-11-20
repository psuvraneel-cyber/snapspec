import 'package:flutter_test/flutter_test.dart';

/// Pumps frames until [finder] matches or [timeout] of real time passes.
///
/// Real time is unavoidable here: Studio processing runs in a real
/// `Isolate.run`, which the test's fake clock cannot advance. Each round
/// waits briefly outside fake async, then pumps a frame so step labels and
/// navigation can paint.
Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 6),
}) async {
  const step = Duration(milliseconds: 100);
  final rounds = timeout.inMilliseconds ~/ step.inMilliseconds;
  for (var i = 0; i < rounds && finder.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(step));
    await tester.pump(const Duration(milliseconds: 16));
  }
}
