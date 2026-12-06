import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_progress_writer.dart';
import 'package:inkora/reader/presentation/reader_viewport.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/reader_fakes.dart';
import '../../support/reader_widget_support.dart';

void main() {
  testWidgets('debounces, keeps the latest value and writes in order', (
    tester,
  ) async {
    final written = <int>[];
    final gate = Completer<void>();
    final writer = ReaderProgressWriter<int>(
      save: (value) async {
        if (value == 1) await gate.future;
        written.add(value);
      },
      delay: const Duration(milliseconds: 100),
    );
    addTearDown(writer.dispose);
    writer.schedule(1, immediate: true);
    writer
      ..schedule(2)
      ..schedule(3);
    expect(writer.pending, 3);
    await tester.pump(const Duration(milliseconds: 99));
    expect(writer.pending, 3);
    await tester.pump(const Duration(milliseconds: 1));
    expect(writer.pending, isNull);
    // The debounced value waits for the slow earlier write.
    expect(written, isEmpty);
    gate.complete();
    await writer.idle;
    expect(written, [1, 3]);
  });

  testWidgets('failure flag clears after the next successful write', (
    tester,
  ) async {
    var fail = true;
    var errors = 0;
    final writer = ReaderProgressWriter<int>(
      save: (value) async {
        if (fail) throw StateError('locked');
      },
      delay: Duration.zero,
      onError: () => errors++,
    );
    addTearDown(writer.dispose);
    writer.schedule(1);
    await writer.idle;
    expect(writer.failed.value, isTrue);
    expect(errors, 1);
    fail = false;
    writer.schedule(2);
    await writer.idle;
    expect(writer.failed.value, isFalse);
    expect(errors, 1);
  });

  testWidgets('seal runs once per committed write; discard drops pending', (
    tester,
  ) async {
    final written = <(int, bool)>[];
    var marked = true;
    final writer = ReaderProgressWriter<(int, bool)>(
      save: (value) async => written.add(value),
      delay: const Duration(milliseconds: 50),
      seal: (value) {
        final mark = marked;
        marked = false;
        return (value.$1, mark);
      },
    );
    addTearDown(writer.dispose);
    writer.discard();
    writer.flush();
    expect(marked, isTrue, reason: 'nothing pending, nothing sealed');
    writer.schedule((1, false));
    writer.discard();
    await tester.pump(const Duration(milliseconds: 60));
    writer
      ..schedule((2, false))
      ..flush()
      ..schedule((3, false))
      ..flush();
    await writer.idle;
    expect(written, [(2, true), (3, false)]);
  });

  testWidgets('leaving the foreground flushes a pending position', (
    tester,
  ) async {
    final written = <int>[];
    final writer = ReaderProgressWriter<int>(
      save: (value) async => written.add(value),
      delay: const Duration(seconds: 5),
    );
    writer.schedule(7);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await writer.idle;
    expect(written, [7]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    writer
      ..schedule(8)
      ..dispose();
    expect(writer.pending, isNull);
    await writer.idle;
    expect(written, [7, 8]);
  });

  testWidgets('webtoon reader saves a debounced position on background', (
    tester,
  ) async {
    final saved = <ReaderLocator>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReaderViewport(
            reader: OpenReader(
              readerManifest(count: 12),
              FixturePageSource(),
              ReaderLocator(2),
            ),
            settings: const ReadingSettings(mode: ReadingMode.webtoon),
            controlsVisible: false,
            saveLocator: (locator) async => saved.add(locator),
          ),
        ),
      ),
    );
    await settleReaderImages(tester);
    final writes = saved.length;
    final list = tester.widget<ListView>(
      find.byKey(const Key('webtoon-reader')),
    );
    list.controller!.jumpTo(list.controller!.offset + 90);
    await tester.pump();
    expect(saved.length, writes);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(saved.length, writes + 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
