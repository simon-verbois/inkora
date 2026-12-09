import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/domain/reader_device_preferences.dart';
import 'package:inkora/reader/presentation/reader_device_display.dart';

void main() {
  late List<MethodCall> window;
  late List<List<String>> orientations;

  void mockChannels(WidgetTester tester) {
    window = [];
    orientations = [];
    ReaderDisplay.debugReset();
    tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(ReaderDisplay.channel, (call) async {
        window.add(call);
        return true;
      })
      ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          orientations.add((call.arguments as List).cast<String>());
        }
        return null;
      });
    addTearDown(() {
      ReaderDisplay.debugReset();
      tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(ReaderDisplay.channel, null)
        ..setMockMethodCallHandler(SystemChannels.platform, null);
    });
  }

  testWidgets('defaults only hold the wake lock and restore it on exit', (
    tester,
  ) async {
    mockChannels(tester);
    final owner = ReaderDisplay.acquire(const ReaderDevicePreferences());
    await tester.pump();
    expect(
      [for (final c in window) (c.method, c.arguments)],
      [('setKeepScreenOn', true)],
    );
    expect(orientations, isEmpty, reason: 'automatic rotation is untouched');
    await ReaderDisplay.release(owner);
    expect(
      [for (final c in window) (c.method, c.arguments)],
      [('setKeepScreenOn', true), ('setKeepScreenOn', false)],
    );
    expect(orientations, isEmpty);
  }, variant: TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('orientation and brightness apply on entry and are restored', (
    tester,
  ) async {
    mockChannels(tester);
    final owner = ReaderDisplay.acquire(
      const ReaderDevicePreferences(
        orientation: ReaderOrientation.landscape,
        brightness: .4,
      ),
    );
    await tester.pump();
    expect(orientations.single, [
      'DeviceOrientation.landscapeLeft',
      'DeviceOrientation.landscapeRight',
    ]);
    expect(
      window.map((c) => (c.method, c.arguments)),
      contains(('setBrightness', .4)),
    );
    await ReaderDisplay.update(
      owner,
      const ReaderDevicePreferences(orientation: ReaderOrientation.portrait),
    );
    expect(orientations.last, [
      'DeviceOrientation.portraitUp',
      'DeviceOrientation.portraitDown',
    ]);
    expect(window.last.method, 'setBrightness');
    expect(window.last.arguments, isNull, reason: 'back to the system value');
    await ReaderDisplay.release(owner);
    expect(orientations.last, isEmpty, reason: 'free rotation again');
    expect(window.last.method, 'setKeepScreenOn');
    expect(window.last.arguments, false);
  }, variant: TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('unchanged preferences cost no platform call', (tester) async {
    mockChannels(tester);
    const prefs = ReaderDevicePreferences(brightness: .5);
    final owner = ReaderDisplay.acquire(prefs);
    await tester.pump();
    final calls = window.length;
    await ReaderDisplay.update(owner, prefs);
    ReaderDisplay.reacquire(owner, prefs);
    await tester.pump();
    expect(window, hasLength(calls));
    expect(orientations, isEmpty);
  }, variant: TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('only the current owner changes or restores the window', (
    tester,
  ) async {
    mockChannels(tester);
    final replaced = ReaderDisplay.acquire(const ReaderDevicePreferences());
    final successor = ReaderDisplay.acquire(
      const ReaderDevicePreferences(orientation: ReaderOrientation.portrait),
    );
    await tester.pump();
    final calls = window.length;
    // The replaced reader is disposed after its successor took ownership.
    await ReaderDisplay.update(
      replaced,
      const ReaderDevicePreferences(brightness: .9),
    );
    await ReaderDisplay.release(replaced);
    expect(window, hasLength(calls));
    expect(orientations, hasLength(1));
    await ReaderDisplay.release(successor);
    expect(orientations.last, isEmpty);
  }, variant: TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('a missing native adapter or refusal never throws', (
    tester,
  ) async {
    ReaderDisplay.debugReset();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      ReaderDisplay.channel,
      (_) async => throw PlatformException(code: 'refused'),
    );
    addTearDown(() {
      ReaderDisplay.debugReset();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        ReaderDisplay.channel,
        null,
      );
    });
    final owner = ReaderDisplay.acquire(const ReaderDevicePreferences());
    await tester.pump();
    await ReaderDisplay.release(owner);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('desktop hosts keep their window untouched', (tester) async {
    mockChannels(tester);
    final owner = ReaderDisplay.acquire(
      const ReaderDevicePreferences(orientation: ReaderOrientation.portrait),
    );
    await ReaderDisplay.release(owner);
    expect(window, isEmpty);
    expect(orientations, isEmpty);
  }, variant: TargetPlatformVariant({TargetPlatform.linux}));
}
