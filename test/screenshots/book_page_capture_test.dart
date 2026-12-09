import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/library/application/website_icon_providers.dart';
import 'package:inkora/features/library/data/cover_repository.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_metadata.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/reader/data/page_network_gate.dart';
import 'package:material_ui/material_ui.dart';

import '../support/catalogue_artwork.dart';
import '../support/connection_fakes.dart';
import '../support/reader_widget_support.dart';
import '../support/ui_harness.dart';

/// Host-rendered capture of the standalone ebook page (fictional fixture), the
/// fallback when no Android emulator can start:
///
///   INKORA_CAPTURE_DIR=artifacts/book-page flutter test --no-pub \
///     test/screenshots/book_page_capture_test.dart
///
/// Skipped unless INKORA_CAPTURE_DIR is set. Run it with the pinned Flutter SDK
/// (FLUTTER_ROOT) so Roboto can be loaded for realistic text.
void main() {
  final directory = Platform.environment['INKORA_CAPTURE_DIR'];
  testWidgets('capture the ebook page', skip: directory == null, (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late Directory temporary;
    late Uint8List cover, logo;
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
      temporary = await Directory.systemTemp.createTemp('inkora-book-page-');
      cover = await demonstrationCover(0);
      // A stand-in site logo; the real ones are fetched and cached at runtime.
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(0, 0, 64, 64),
            const Radius.circular(14),
          ),
          Paint()..color = const Color(0xFF3B6FD4),
        )
        ..drawCircle(
          const Offset(32, 32),
          14,
          Paint()..color = const Color(0xFFFFFFFF),
        );
      final picture = await recorder.endRecording().toImage(64, 64);
      logo = (await picture.toByteData(format: ui.ImageByteFormat.png))!.buffer
          .asUint8List();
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
      preferences: const UiPreferences(locale: 'fr'),
      overrides: [
        websiteIconProvider.overrideWith(
          (ref, host) => host.startsWith('nothing') ? null : logo,
        ),
      ],
      catalogue: [
        const CatalogueItem(
          kind: CatalogueKind.library,
          id: 'library-a',
          title: 'Bibliothèque',
        ),
        const CatalogueItem(
          kind: CatalogueKind.series,
          id: 'series-a',
          libraryId: 'library-a',
          title: 'Moonlit District',
          itemCount: 20,
          summary:
              'Dans les ruelles d’une ville où la nuit semble ne jamais finir, '
              'une jeune enquêtrice suit la trace de lanternes mystérieuses.',
          metadata: CatalogueMetadata(
            status: 'ENDED',
            readingDirection: 'WEBTOON',
            genres: ['action', 'fantastique', 'drame'],
            publisher: 'Daum, DNC Webtoon, Kakao',
            releaseDate: '2018-03-04',
            authors: [
              CatalogueAuthor('Camille Laurent', 'writer'),
              CatalogueAuthor('Jang Seong-Rak', 'penciller'),
            ],
            links: [
              CatalogueLink('Google Books', 'https://books.google.test/x'),
              CatalogueLink('Open Library', 'https://openlibrary.org/x'),
              CatalogueLink('AniList', 'https://anilist.co/x'),
              CatalogueLink('Site 0', 'https://site0.test/x'),
              CatalogueLink('Site 1', 'https://site1.test/x'),
              CatalogueLink('Site 2', 'https://site2.test/x'),
              CatalogueLink('Site 3', 'https://site3.test/x'),
              CatalogueLink('Site 4', 'https://site4.test/x'),
              CatalogueLink('Site 5', 'https://site5.test/x'),
              CatalogueLink('Site 6', 'https://site6.test/x'),
              CatalogueLink('Site 7', 'https://site7.test/x'),
              CatalogueLink('Site 8', 'https://site8.test/x'),
            ],
          ),
        ),
        const CatalogueItem(
          kind: CatalogueKind.book,
          id: 'novel',
          libraryId: 'library-a',
          title: 'Le Gardien des lanternes : Livre 3',
          summary:
              'Dans les ruelles d’une ville où la nuit semble ne jamais finir, '
              'une jeune enquêtrice suit la trace de lanternes mystérieuses.\n'
              'Chaque lumière révèle une histoire oubliée et rapproche les '
              'habitants d’un secret enfoui depuis des générations.\n'
              'Ce recueil inclut un portfolio de 16 pages d’illustrations.',
          metadata: CatalogueMetadata(
            mediaType: 'application/epub+zip',
            authors: [CatalogueAuthor('Camille Laurent', 'writer')],
            genres: ['Mystère', 'Aventure', 'Fantastique'],
            tags: ['lanternes', 'enquête'],
            publisher: 'Éditions du Fixture',
            language: 'fr',
            // A placeholder date, as some EPUB files carry.
            releaseDate: '0101-01-01',
            isbn: '9780000000002',
            links: [
              CatalogueLink('Google Books', 'https://books.google.test/x'),
              CatalogueLink('Open Library', 'https://openlibrary.org/x'),
              CatalogueLink('BnF', 'https://catalogue.bnf.test/x'),
              CatalogueLink('Site', 'https://nothing.test/x'),
            ],
          ),
        ),
      ],
    );
    addTearDown(() async {
      await harness.close(tester);
      await tester.runAsync(() async {
        await covers.flush();
        covers.close();
        client.close();
        await temporary.delete(recursive: true);
      });
    });
    const key = Key('book-page-capture');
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
        final output = File('$directory/$name.png');
        await output.parent.create(recursive: true);
        await output.writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }

    harness.container.read(routerProvider).go('/catalogue/book/novel');
    await tester.pumpAndSettle();
    await capture('book-page-top');
    await tester.tap(find.byKey(const Key('book-details-button')));
    await tester.pumpAndSettle();
    await capture('book-page-details');
    // Close the details sheet before opening the series page.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    harness.container.read(routerProvider).go('/catalogue/series/series-a');
    await tester.pumpAndSettle();
    await capture('series-page');
    harness.container.read(routerProvider).go('/settings/appearance');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('info-template-series')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await capture('settings-info-cards');
    await tester.tap(find.byKey(const ValueKey('info-cell-series-0')));
    await tester.pumpAndSettle();
    await capture('settings-choose-fact');
  });
}
