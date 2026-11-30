import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/data/encoded_page_cache.dart';
import 'package:inkora/reader/data/page_network_gate.dart';
import 'package:inkora/reader/data/prefetch_session.dart';
import 'package:inkora/reader/domain/content_key.dart';
import 'package:inkora/reader/domain/page_source.dart';
import 'package:inkora/reader/domain/paged_layout.dart';
import 'package:inkora/reader/domain/prefetch_policy.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_image_provider.dart';
import 'package:inkora/reader/presentation/viewport/paged_decode_warmer.dart';

import '../../support/reader_fakes.dart';

class _IdleSource implements PrioritizedPageSource {
  final fixture = FixturePageSource()..hold = true;
  @override
  Future<EncodedPage> read(
    ContentKey key, {
    required CancellationSignal cancellation,
  }) => fixture.read(key, cancellation: cancellation);
  @override
  Future<EncodedPage> readAhead(
    ContentKey key, {
    required CancellationSignal cancellation,
    required PageRequest request,
  }) => read(key, cancellation: cancellation);
  @override
  Future<void> invalidate(ContentKey key) async {}
}

void main() {
  // Stale decodes are evicted from the binding's image cache.
  TestWidgetsFlutterBinding.ensureInitialized();
  late PrefetchSession session;
  late List<(int, Completer<void>)> decodes;
  late bool active;
  late PagedDecodeWarmer warmer;
  final manifest = readerManifest(count: 10);
  final layout = PagedLayout(manifest.pages, doublePages: false);

  void put(int page) => session.memory.put(
    EncodedPage(
      key: manifest.key(page),
      bytes: fixtureRaster,
      mediaType: 'image/png',
    ),
  );

  void warm({int page = 2, double width = 400}) => warmer.warm(
    session: session,
    layout: layout,
    pageIndex: page,
    settings: const ReadingSettings(),
    width: width,
    height: 600,
    pixelRatio: 2,
  );

  setUp(() {
    session = PrefetchSession(
      manifest,
      _IdleSource(),
      PrefetchPolicy(ReaderNetworkEstimate()),
      EncodedPageCache(),
    );
    decodes = [];
    active = true;
    warmer = PagedDecodeWarmer(
      precache: (provider) {
        final done = Completer<void>();
        decodes.add((
          (provider as ReaderImageProvider).page.key.pageIndex,
          done,
        ));
        return done.future;
      },
      canContinue: () => active,
    );
  });
  tearDown(() {
    warmer.stop();
    session.close();
  });

  test(
    'decodes acquired spreads ahead, nearest first, one at a time',
    () async {
      put(4);
      put(9);
      warm();
      expect(decodes.map((d) => d.$1), [4]);
      // Bytes arriving during a decode wait for the codec to be free.
      put(3);
      await pumpEventQueue();
      expect(decodes.map((d) => d.$1), [4]);
      decodes.last.$2.complete();
      await pumpEventQueue();
      expect(decodes.map((d) => d.$1), [4, 3]);
      decodes.last.$2.complete();
      await pumpEventQueue();
      put(5);
      await pumpEventQueue();
      // Page 9 is beyond the decode-ahead window.
      expect(decodes.map((d) => d.$1), [4, 3, 5]);
      expect(pagedDecodeAhead, 3);
      decodes.last.$2.complete();
      await pumpEventQueue();
      put(6);
      await pumpEventQueue();
      expect(decodes, hasLength(3));
    },
  );

  test(
    'identical requests are free; stop and inactivity end warming',
    () async {
      put(3);
      warm();
      warm();
      expect(decodes, hasLength(1));
      warm(width: 500);
      // A changed target restarts the plan, but the codec is still busy.
      expect(decodes, hasLength(1));
      decodes.single.$2.complete();
      await pumpEventQueue();
      expect(decodes, hasLength(2));
      warmer.stop();
      decodes.last.$2.complete();
      put(4);
      await pumpEventQueue();
      expect(decodes, hasLength(2));
      active = false;
      warm(page: 5);
      put(6);
      await pumpEventQueue();
      expect(decodes, hasLength(2));
    },
  );
}
