import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/library/data/cover_repository.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/reader/data/page_network_gate.dart';

import '../support/catalogue_artwork.dart';
import '../support/connection_fakes.dart';
import '../support/reader_widget_support.dart';
import '../support/ui_harness.dart';

/// Host-rendered captures of the bottom bar in both styles (fictional
/// fixture), the fallback when no Android emulator can start:
///
///   INKORA_CAPTURE_DIR=artifacts/bottom-bar flutter test --no-pub \
///     test/screenshots/bottom_bar_capture_test.dart
///
/// Skipped unless INKORA_CAPTURE_DIR is set.
void main() {
  final directory = Platform.environment['INKORA_CAPTURE_DIR'];
  for (final floating in [true, false]) {
    final style = floating ? 'one-ui' : 'material';
    testWidgets('capture the $style bottom bar', skip: directory == null, (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late Directory temporary;
      late Uint8List cover;
      await tester.runAsync(() async {
        for (final (family, asset) in [
          ('LibreBaskerville', 'assets/fonts/LibreBaskerville.ttf'),
          ('PhosphorRegular', 'assets/icons/Phosphor-Regular.ttf'),
          ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
        ]) {
          await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
        }
        final sdk = Platform.environment['FLUTTER_ROOT'];
        if (sdk != null) {
          final roboto =
              '$sdk/bin/cache/dart-sdk/bin/resources/devtools/assets/'
              'packages/devtools_app_shared/fonts/Roboto';
          final loader = FontLoader('Roboto');
          for (final weight in ['Regular', 'Medium', 'Bold']) {
            loader.addFont(
              File('$roboto/Roboto-$weight.ttf')
                  .readAsBytes()
                  .then((bytes) => ByteData.sublistView(bytes)),
            );
          }
          await loader.load();
        }
        temporary = await Directory.systemTemp.createTemp('inkora-bar-');
        cover = await demonstrationCover(0);
      });
      final client = fixtureClient(
        savedSession.endpoint,
        savedSession.credentials,
        FixtureAdapter(
          (_) => ResponseBody.fromBytes(
            cover,
            200,
            headers: {
              'content-type': ['image/png'],
            },
          ),
        ),
      );
      final covers = CoverRepository(
        client,
        PageNetworkGate(),
        temporary,
        savedSession.accountId,
      );
      final harness = await UiHarness.create(
        tester,
        covers: covers,
        resumeEntries: const [],
        preferences: UiPreferences(locale: 'fr', floatingNavigation: floating),
        catalogue: [
          const CatalogueItem(
            kind: CatalogueKind.library,
            id: 'library-a',
            title: 'Manga',
          ),
          const CatalogueItem(
            kind: CatalogueKind.library,
            id: 'library-b',
            title: 'Romans graphiques',
          ),
          for (var i = 0; i < demonstrationTitles.length; i++)
            CatalogueItem(
              kind: CatalogueKind.series,
              id: i == 0 ? 'series-a' : 'demo-series-$i',
              libraryId: 'library-a',
              title: demonstrationTitles[i],
              itemCount: 3 + i % 9,
            ),
        ],
      );
      const key = Key('bottom-bar-capture');
      await harness.mount(tester, captureKey: key);
      Future<void> capture(String name) async {
        await settleReaderImages(tester);
        expect(tester.takeException(), isNull);
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(key),
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final output = File('$directory/$style-$name.png');
          await output.parent.create(recursive: true);
          await output.writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      await capture('home');
      await tester.tap(find.byKey(const Key('catalogue-floating-filters')));
      await tester.pumpAndSettle();
      await capture('filters');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      final router = harness.container.read(routerProvider);
      router.go('/settings');
      await tester.pumpAndSettle();
      await capture('settings');
      await tester.tap(find.byKey(const Key('settings-search-toggle')));
      await tester.pumpAndSettle();
      await capture('settings-search');
      await tester.enterText(find.byKey(const Key('settings-search')), 'lec');
      await tester.pumpAndSettle();
      await capture('settings-search-results');
      await tester.tap(find.byKey(const Key('close-search')));
      await tester.pumpAndSettle();
      router.go('/settings/appearance');
      await tester.pumpAndSettle();
      await capture('settings-section');
      router.go('/history');
      await tester.pumpAndSettle();
      await capture('history');
      router.go('/downloads');
      await tester.pumpAndSettle();
      await capture('downloads');
      router.go('/');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open-search')));
      await tester.pumpAndSettle();
      await capture('search');
      await tester.tap(find.byKey(const Key('close-search')));
      await tester.pumpAndSettle();
      router.go('/settings/appearance');
      await tester.pumpAndSettle();
      await capture('settings-section');
      router.go('/history');
      await tester.pumpAndSettle();
      await capture('history');
      router.go('/downloads');
      await tester.pumpAndSettle();
      await capture('downloads');
      router.go('/');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open-search')));
      await tester.pumpAndSettle();
      await capture('search');
      await tester.enterText(find.byKey(const Key('expanded-search')), 'a');
      await tester.pumpAndSettle();
      await capture('search-results');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.enterText(find.byKey(const Key('expanded-search')), 'a');
      await tester.pumpAndSettle();
      await capture('search-results');
      await tester.tap(find.byKey(const Key('close-search')));
      await tester.pumpAndSettle();
      // Close inside the body: a teardown close leaves the 2-minute timers
      // pending and the run waiting.
      await harness.close(tester);
      await settleReaderImages(tester);
      await tester.runAsync(() async {
        // Writes started under fake time may never resume: bound the wait.
        await covers.flush().timeout(
          const Duration(seconds: 2),
          onTimeout: () {},
        );
        covers.close();
        client.close();
        await temporary.delete(recursive: true);
      });
    });
  }
}
