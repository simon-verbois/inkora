import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/reader/data/encoded_page_cache.dart';
import 'package:inkora/reader/data/mobile_data_mode_store.dart';
import 'package:inkora/reader/data/page_network_gate.dart';
import 'package:inkora/reader/data/prefetch_session.dart';
import 'package:inkora/reader/domain/mobile_data_mode.dart';
import 'package:inkora/reader/domain/page_source.dart';
import 'package:inkora/reader/domain/prefetch_policy.dart';

import '../../support/reader_fakes.dart';

class _Source implements PrioritizedPageSource {
  final fixture = FixturePageSource()..hold = true;
  @override
  Future<EncodedPage> read(key, {required CancellationSignal cancellation}) =>
      fixture.read(key, cancellation: cancellation);
  @override
  Future<EncodedPage> readAhead(
    key, {
    required CancellationSignal cancellation,
    required PageRequest request,
  }) => read(key, cancellation: cancellation);
  @override
  Future<void> invalidate(key) async {}
}

void main() {
  Future<void> flush() => Future<void>.delayed(Duration.zero);

  PrefetchSession session({
    required bool limit,
    required void Function() onChapter,
  }) => PrefetchSession(
    readerManifest(count: 30),
    _Source(),
    PrefetchPolicy(ReaderNetworkEstimate()),
    EncodedPageCache(),
    limitOnMeteredNetwork: limit,
    prepareNext: (_) async {
      onChapter();
      return null;
    },
  );

  group('metered network policy', () {
    test(
      'Limited (default) caps lookahead to one page on a metered link',
      () async {
        var chapters = 0;
        final limited = session(limit: true, onChapter: () => chapters++)
          ..configureNetwork(constrained: true, paused: false);
        expect(limited.policy.constrained, isTrue);
        limited.update(5);
        await flush();
        expect(limited.demands.length, lessThanOrEqualTo(1));
        limited.update(28);
        await flush();
        expect(chapters, 0);
        limited.close();
      },
    );

    test('Normal prepares as on an unmetered link', () async {
      var chapters = 0;
      final normal = session(limit: false, onChapter: () => chapters++)
        ..configureNetwork(constrained: true, paused: false);
      expect(normal.policy.constrained, isFalse);
      normal.update(5);
      await flush();
      expect(normal.demands.length, greaterThan(1));
      normal.update(28);
      await flush();
      expect(chapters, 1);
      normal.close();
    });

    test('Data Saver still pauses speculation in Normal', () async {
      var chapters = 0;
      final normal = session(limit: false, onChapter: () => chapters++)
        ..configureNetwork(constrained: true, paused: true);
      expect(normal.policy.paused, isTrue);
      normal.update(28);
      await flush();
      expect(chapters, 0);
      normal.close();
    });

    test('the default session limits metered lookahead', () {
      final defaults = PrefetchSession(
        readerManifest(),
        _Source(),
        PrefetchPolicy(ReaderNetworkEstimate()),
        EncodedPageCache(),
      )..configureNetwork(constrained: true, paused: false);
      expect(defaults.limitOnMeteredNetwork, isTrue);
      expect(defaults.policy.constrained, isTrue);
      defaults.close();
    });
  });

  group('MobileDataModeStore', () {
    late AppDatabase database;
    late MobileDataModeStore store;
    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      store = MobileDataModeStore(database);
    });
    tearDown(() => database.close());

    test('defaults to Limited and persists Normal', () async {
      expect(await store.load(), MobileDataMode.limited);
      await store.save(MobileDataMode.normal);
      expect(await store.load(), MobileDataMode.normal);
      await store.save(MobileDataMode.limited);
      expect(await store.load(), MobileDataMode.limited);
    });

    test('an unknown saved value falls back to Limited', () async {
      await database.customStatement(
        "INSERT INTO app_preferences(key,payload) VALUES (?, 'unlimited')",
        [MobileDataModeStore.key],
      );
      expect(await store.load(), MobileDataMode.limited);
    });

    test('an unchanged save does not wake watchers', () async {
      final seen = <MobileDataMode>[];
      final sub = store.watch().listen(seen.add);
      addTearDown(sub.cancel);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await store.save(MobileDataMode.normal);
      await store.save(MobileDataMode.normal);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(seen, [MobileDataMode.limited, MobileDataMode.normal]);
    });
  });
}
