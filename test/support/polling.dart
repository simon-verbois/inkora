import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Shared waits for widget tests whose state arrives through real
/// asynchronous work (Drift queries, isolates, file I/O) that fake widget
/// time cannot advance.

/// Gives real asynchronous work [delay] of wall time, then settles frames.
/// Repeat [turns] times when one emission triggers the next query.
Future<void> settleAsync(
  WidgetTester tester, {
  int turns = 1,
  Duration delay = const Duration(milliseconds: 20),
}) async {
  for (var turn = 0; turn < turns; turn++) {
    await tester.runAsync(() => Future<void>.delayed(delay));
    await tester.pumpAndSettle();
  }
}

/// Runs [turns] rounds of [step] real wall time followed by a frame, for
/// screens that keep animating (progress indicators) while real work runs.
///
/// Each frame advances fake time by [frame], which defaults to [step]. When
/// [settle] is true, frames are settled once after the last turn, for screens
/// whose animations stop when the real work has finished.
Future<void> pumpAsync(
  WidgetTester tester, {
  int turns = 1,
  Duration step = const Duration(milliseconds: 20),
  Duration? frame,
  bool settle = false,
}) async {
  for (var turn = 0; turn < turns; turn++) {
    await tester.runAsync(() => Future<void>.delayed(step));
    await tester.pump(frame ?? step);
  }
  if (settle) await tester.pumpAndSettle();
}

/// Pumps until [condition] holds, giving real asynchronous work [step] of
/// wall time and advancing fake time by [frame] (default [step]) between
/// frames. Fails after roughly [timeout] of wall time.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
  Duration step = const Duration(milliseconds: 20),
  Duration? frame,
  String? reason,
}) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > timeout) {
      fail(reason ?? 'Condition not met within $timeout');
    }
    await tester.runAsync(() => Future<void>.delayed(step));
    await tester.pump(frame ?? step);
  }
}

/// The first [stream] value matching [test], for example the Drift emission
/// that reflects a write. Prefer it to fixed delays.
///
/// Inside `testWidgets`, call it within `tester.runAsync`, because fake
/// widget time does not run the timeout timer or real I/O.
Future<T> nextWhere<T>(
  Stream<T> stream,
  bool Function(T value) test, {
  Duration timeout = const Duration(seconds: 5),
}) => stream.firstWhere(test).timeout(timeout);
