import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_settings_editor.dart';

void main() {
  test('a value queued during a failed write is still persisted', () async {
    final saved = <(SettingsScope, String, ReadingOverrides)>[];
    final firstWrite = Completer<void>();
    var calls = 0, failures = 0, successes = 0;
    final writer = ReaderSettingsWriter(
      (scope, id, overrides) async {
        if (calls++ == 0) {
          await firstWrite.future;
          throw StateError('database locked');
        }
        saved.add((scope, id, overrides));
      },
      onFailure: () => failures++,
      onSaved: () => successes++,
    );
    const target = (SettingsScope.book, 'book');
    writer.apply(target, const ReadingOverrides(spacing: 8));
    await pumpEventQueue();
    expect(calls, 1);
    // The user keeps editing while the first write is in flight.
    writer.apply(target, const ReadingOverrides(spacing: 16));
    firstWrite.complete();
    await writer.flush();
    expect(failures, 1);
    expect(successes, 1);
    expect(writer.failed, isFalse);
    expect(saved.single.$3.spacing, 16);
  });

  test(
    'a failed final write is reported and retried on the next change',
    () async {
      var fail = true;
      final saved = <ReadingOverrides>[];
      final writer = ReaderSettingsWriter((scope, id, overrides) async {
        if (fail) throw StateError('read-only');
        saved.add(overrides);
      });
      const target = (SettingsScope.global, '');
      writer.apply(target, const ReadingOverrides(spacing: 4));
      await writer.flush();
      expect(writer.failed, isTrue);
      fail = false;
      writer.apply(target, const ReadingOverrides(spacing: 4));
      await writer.flush();
      expect(writer.failed, isFalse);
      expect(saved.single.spacing, 4);
    },
  );

  test('unchanged values and remembered rows are not written', () async {
    final saved = <ReadingOverrides>[];
    final writer = ReaderSettingsWriter(
      (scope, id, overrides) async => saved.add(overrides),
    );
    const target = (SettingsScope.series, 'series');
    writer.remember(target, const ReadingOverrides(spacing: 12));
    writer.apply(target, const ReadingOverrides(spacing: 12));
    await writer.flush();
    expect(saved, isEmpty);
    writer.apply(target, const ReadingOverrides(spacing: 24));
    await writer.flush();
    writer.apply(target, const ReadingOverrides(spacing: 24));
    await writer.flush();
    expect(saved.map((value) => value.spacing), [24]);
  });

  test('effective settings resolve once per input change', () {
    final resolver = ReaderSettingsResolver();
    final layers = {
      SettingsScope.global: const ReadingOverrides(mode: ReadingMode.manga),
    };
    const overrides = ReadingOverrides(spacing: 20);
    ReadingSettings resolve({
      SettingsScope scope = SettingsScope.book,
      ReadingOverrides value = overrides,
      bool document = false,
    }) => resolver.resolve(
      scope: scope,
      layers: layers,
      overrides: value,
      document: document,
    );
    final first = resolve();
    for (var i = 0; i < 34; i++) {
      expect(resolve(), same(first));
    }
    expect(resolver.resolutions, 1);
    expect(first.mode, ReadingMode.manga);
    expect(first.spacing, 20);
    expect(resolve(document: true).mode, ReadingMode.ebook);
    expect(resolve(value: const ReadingOverrides(spacing: 30)).spacing, 30);
    expect(
      resolve(
        scope: SettingsScope.global,
        value: const ReadingOverrides(),
      ).mode,
      isNot(ReadingMode.manga),
    );
    expect(resolver.resolutions, 4);
  });

  test('changing the mode clears raster geometry and pairing', () {
    const before = ReadingOverrides(
      mode: ReadingMode.manga,
      layout: ReadingLayout.doublePage,
      spacing: 12,
      spreadOffset: true,
      deepenBlacks: true,
    );
    final ebook = changeReaderOverride(before, 'mode', 'ebook');
    expect(ebook.mode, ReadingMode.ebook);
    expect(ebook.background, ReadingBackground.sepia);
    expect(ebook.layout, isNull);
    expect(ebook.spacing, isNull);
    expect(ebook.spreadOffset, isNull);
    expect(ebook.deepenBlacks, isTrue);
    expect(
      changeReaderOverride(before, 'mode', 'manga').layout,
      ReadingLayout.doublePage,
    );
    expect(
      changeReaderOverride(before, 'spreadPairing', 'shifted').spreadOffset,
      isNull,
    );
  });
}
