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

/// Host-rendered captures of the shared toolbar and bottom bar across form
/// factors, appearances and locales (fictional fixture):
///
///   INKORA_CAPTURE_DIR=artifacts/chrome flutter test --no-pub \
///     test/screenshots/chrome_variants_capture_test.dart
///
/// Skipped unless INKORA_CAPTURE_DIR is set.
void main() {
  final directory = Platform.environment['INKORA_CAPTURE_DIR'];
  const variants = [
    ('phone-light-fr', Size(390, 844), 'fr', AppAppearance.light, 1.0),
    ('phone-dark-en', Size(390, 844), 'en', AppAppearance.inkora, 1.0),
    ('phone-light-de', Size(360, 780), 'de', AppAppearance.light, 1.0),
    ('phone-dark-el-large', Size(360, 780), 'el', AppAppearance.dark, 1.3),
    ('tablet-light-fr', Size(1280, 800), 'fr', AppAppearance.light, 1.0),
    ('tablet-dark-pt', Size(800, 1280), 'pt', AppAppearance.inkora, 1.0),
  ];
  for (final (name, size, locale, appearance, scale) in variants) {
    testWidgets('capture chrome $name', skip: directory == null, (
      tester,
    ) async {
      tester.view.physicalSize = size;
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
        temporary = await Directory.systemTemp.createTemp('inkora-chrome-');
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
        preferences: UiPreferences(locale: locale, appearance: appearance),
        catalogue: [
          const CatalogueItem(
            kind: CatalogueKind.library,
            id: 'library-a',
            title: 'Manga',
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
      const key = Key('chrome-capture');
      await harness.mount(tester, captureKey: key, textScale: scale);
      Future<void> capture(String page) async {
        await settleReaderImages(tester);
        expect(tester.takeException(), isNull, reason: '$name $page');
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(key),
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final output = File('$directory/$name-$page.png');
          await output.parent.create(recursive: true);
          await output.writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      final router = harness.container.read(routerProvider);
      for (final (page, path) in [
        ('home', '/'),
        ('downloads', '/downloads'),
        ('history', '/history'),
        ('settings', '/settings'),
        ('appearance', '/settings/appearance'),
        ('servers', '/settings/servers'),
        ('about', '/about'),
      ]) {
        router.go(path);
        await tester.pumpAndSettle();
        await capture(page);
      }
      await harness.close(tester);
      await settleReaderImages(tester);
      await tester.runAsync(() async {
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
