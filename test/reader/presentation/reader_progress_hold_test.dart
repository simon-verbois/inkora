import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/presentation/reader_progress_hold.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/reader_fakes.dart';

OpenReader _reader() =>
    OpenReader(readerManifest(), FixturePageSource(), ReaderLocator(0));

Future<BuildContext> _mount(WidgetTester tester) async {
  late BuildContext context;
  await tester.pumpWidget(
    Builder(
      builder: (value) {
        context = value;
        return const SizedBox.shrink();
      },
    ),
  );
  return context;
}

/// A sheet stand-in: optionally starts the change, then closes with [result].
Future<bool?> Function(VoidCallback) _sheet(
  bool? result, {
  bool changing = true,
  VoidCallback? opened,
}) => (onChanging) async {
  opened?.call();
  if (changing) onChanging();
  return result;
};

void main() {
  group('raster recovery (reopen)', () {
    late OpenReader reader;
    late ReaderProgressHold hold;
    var holds = 0;
    var reopens = 0;
    setUp(() {
      reader = _reader();
      holds = 0;
      reopens = 0;
      hold = ReaderProgressHold(
        recovery: ReaderProgressRecovery.reopen,
        onHold: () => holds++,
      );
    });

    testWidgets('opens synchronously and reopens after a change', (
      tester,
    ) async {
      final context = await _mount(tester);
      var opened = false;
      final flow = hold.run(
        context,
        reader: reader,
        reopen: () => reopens++,
        present: _sheet(true, opened: () => opened = true),
      );
      // No settle step: the sheet opens in the same frame as the tap.
      expect(opened, isTrue);
      await flow;
      expect(hold.holds(reader), isTrue);
      expect(holds, 1);
      expect(reopens, 1);
    });

    testWidgets('a failed change keeps the hold and reopens the book', (
      tester,
    ) async {
      final context = await _mount(tester);
      await hold.run(
        context,
        reader: reader,
        reopen: () => reopens++,
        present: _sheet(null),
      );
      expect(hold.holds(reader), isTrue);
      expect(reopens, 1);
    });

    testWidgets('dismissal without a change neither holds nor reopens', (
      tester,
    ) async {
      final context = await _mount(tester);
      await hold.run(
        context,
        reader: reader,
        reopen: () => reopens++,
        present: _sheet(null, changing: false),
      );
      expect(hold.active, isFalse);
      expect(holds, 0);
      expect(reopens, 0);
    });

    testWidgets('only a hold started by this sheet reopens after a failure', (
      tester,
    ) async {
      final context = await _mount(tester);
      // Volume completion already holds this reader.
      hold.held = reader;
      await hold.run(
        context,
        reader: reader,
        reopen: () => reopens++,
        present: _sheet(false),
      );
      expect(hold.holds(reader), isTrue);
      expect(reopens, 0);
      // A hold on a previous reader is replaced, which reopens.
      final next = _reader();
      await hold.run(
        context,
        reader: next,
        reopen: () => reopens++,
        present: _sheet(false),
      );
      expect(hold.holds(next), isTrue);
      expect(hold.holds(reader), isFalse);
      expect(reopens, 1);
    });
  });

  group('ebook recovery (resume)', () {
    late OpenReader reader;
    late ReaderProgressHold hold;
    // Created inside each test: a future from setUp's zone never completes
    // under the widget tester's fake async.
    Completer<void>? settled;
    var discarded = 0;
    var reopens = 0;
    setUp(() {
      reader = _reader();
      settled = null;
      discarded = 0;
      reopens = 0;
      hold = ReaderProgressHold(
        recovery: ReaderProgressRecovery.resume,
        settle: () => settled?.future ?? Future.value(),
        onHold: () => discarded++,
      );
    });

    testWidgets('queued saves settle before the sheet opens', (tester) async {
      final context = await _mount(tester);
      settled = Completer<void>();
      var opened = false;
      final flow = hold.run(
        context,
        reader: reader,
        reopen: () => reopens++,
        present: _sheet(null, changing: false, opened: () => opened = true),
      );
      await tester.pump();
      expect(opened, isFalse);
      settled!.complete();
      await flow;
      expect(opened, isTrue);
      expect(hold.active, isFalse);
      expect(reopens, 0);
    });

    testWidgets('an applied change keeps the hold and reopens the book', (
      tester,
    ) async {
      final context = await _mount(tester);
      await hold.run(
        context,
        reader: reader,
        reopen: () => reopens++,
        present: _sheet(true),
      );
      expect(hold.active, isTrue);
      expect(discarded, 1);
      expect(reopens, 1);
    });

    testWidgets('a failed change resumes saving without reopening', (
      tester,
    ) async {
      final context = await _mount(tester);
      var heldWhileOpen = false;
      await hold.run(
        context,
        reader: reader,
        reopen: () => reopens++,
        present: (onChanging) async {
          onChanging();
          heldWhileOpen = hold.holds(reader);
          return null;
        },
      );
      expect(heldWhileOpen, isTrue);
      expect(discarded, 1);
      expect(hold.active, isFalse);
      expect(reopens, 0);
    });

    testWidgets('closing the reader while settling never opens the sheet', (
      tester,
    ) async {
      final context = await _mount(tester);
      settled = Completer<void>();
      var opened = false;
      final flow = hold.run(
        context,
        reader: reader,
        reopen: () => reopens++,
        present: _sheet(true, opened: () => opened = true),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      settled!.complete();
      await flow;
      expect(opened, isFalse);
      expect(hold.active, isFalse);
      expect(reopens, 0);
    });

    testWidgets('closing the reader with the sheet open leaves the hold', (
      tester,
    ) async {
      final context = await _mount(tester);
      await hold.run(
        context,
        reader: reader,
        reopen: () => reopens++,
        present: (onChanging) async {
          onChanging();
          await tester.pumpWidget(const SizedBox.shrink());
          return null;
        },
      );
      expect(hold.active, isTrue);
      expect(reopens, 0);
    });
  });
}
