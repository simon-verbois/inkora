import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/presentation/reader_system_ui.dart';

void main() {
  testWidgets('fallback keeps the top system bar visible during reading', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });
    await ReaderSystemUi.setImmersive(true);
    expect(calls.last.method, 'SystemChrome.setEnabledSystemUIOverlays');
    expect(calls.last.arguments, ['SystemUiOverlay.top']);
    await ReaderSystemUi.setImmersive(false);
    expect(calls.last.method, 'SystemChrome.setEnabledSystemUIMode');
    expect(calls.last.arguments, 'SystemUiMode.edgeToEdge');
  }, variant: TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('only the current owner changes or restores the system bars', (
    tester,
  ) async {
    final calls = <bool>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      ReaderSystemUi.channel,
      (call) async {
        calls.add(call.arguments as bool);
        return true;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        ReaderSystemUi.channel,
        null,
      ),
    );
    final replaced = ReaderSystemUi.acquire(true);
    final successor = ReaderSystemUi.acquire(true);
    await tester.pump();
    expect(calls, [true, true]);
    // The replaced reader is disposed after its successor took ownership.
    await ReaderSystemUi.setImmersive(false, owner: replaced);
    await ReaderSystemUi.release(replaced);
    expect(calls, [true, true]);
    await ReaderSystemUi.setImmersive(false, owner: successor);
    expect(calls.last, isFalse);
    ReaderSystemUi.reacquire(replaced, true);
    await tester.pump();
    expect(calls.last, isTrue);
    await ReaderSystemUi.release(successor);
    expect(calls.last, isTrue);
    await ReaderSystemUi.release(replaced);
    expect(calls, [true, true, false, true, false]);
  }, variant: TargetPlatformVariant({TargetPlatform.android}));
}
