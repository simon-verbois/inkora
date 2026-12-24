import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/library/application/catalogue_providers.dart';
import 'package:inkora/features/library/data/cover_repository.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_metadata.dart';
import 'package:inkora/features/library/domain/home_shelf.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/reader/data/page_network_gate.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/catalogue_artwork.dart';
import '../test/support/connection_fakes.dart';
import '../test/support/reader_widget_support.dart';
import '../test/support/ui_harness.dart';

/// Home filters (top, scrolled down, scrolled back up) and the book page, with
/// a fictional catalogue.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('capture Home scrolling and the book page', (tester) async {
    final root = await Directory.systemTemp.createTemp('inkora-home-capture-');
    final artwork = [
      for (var i = 0; i < demonstrationTitles.length; i++)
        await demonstrationCover(i),
    ];
    final client = fixtureClient(
      savedSession.endpoint,
      savedSession.credentials,
      FixtureAdapter((request) {
        final id = request.uri.pathSegments.reversed.skip(1).first;
        final index = int.tryParse(id.split('-').last) ?? 0;
        return ResponseBody.fromBytes(
          artwork[index % artwork.length],
          200,
          headers: {
            'content-type': ['image/png'],
          },
        );
      }),
    );
    final covers = CoverRepository(
      client,
      PageNetworkGate(),
      Directory('${root.path}/covers'),
      savedSession.accountId,
    );
    final series = [
      for (var i = 0; i < 10; i++)
        CatalogueItem(
          kind: CatalogueKind.series,
          id: 'series-$i',
          libraryId: 'library-a',
          title: demonstrationTitles[i % demonstrationTitles.length],
        ),
    ];
    const novel = CatalogueItem(
      kind: CatalogueKind.book,
      id: 'novel-1',
      libraryId: 'library-a',
      seriesId: 'series-1',
      title: 'The Lantern Keeper',
      summary:
          'An illustrated journey through the quiet streets of the old city.',
      metadata: CatalogueMetadata(
        mediaType: 'application/epub+zip',
        authors: [CatalogueAuthor('Camille Laurent', 'writer')],
      ),
    );
    final harness = await UiHarness.create(
      tester,
      covers: covers,
      resumeEntries: const [],
      preferences: const UiPreferences(locale: 'fr'),
      catalogue: [
        const CatalogueItem(
          kind: CatalogueKind.library,
          id: 'library-a',
          title: 'Bibliothèque de démonstration',
        ),
        ...series,
        novel,
      ],
      overrides: [
        homeShelvesProvider.overrideWith(
          (ref) => Stream.value({
            HomeShelf.addedSeries: series,
            HomeShelf.updatedSeries: series,
          }),
        ),
      ],
    );
    addTearDown(() async {
      await covers.flush();
      covers.close();
      client.close();
      await root.delete(recursive: true);
    });
    await harness.mount(tester);
    await binding.convertFlutterSurfaceToImage();
    Future<void> capture(String name) async {
      await settleReaderImages(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await binding.takeScreenshot(name);
    }

    final list = find.byType(CustomScrollView).first;
    await capture('home-top');
    await tester.drag(list, const Offset(0, -500));
    await capture('home-scrolled-down');
    await tester.drag(list, const Offset(0, 120));
    await capture('home-scrolled-up');
    harness.container.read(routerProvider).go('/catalogue/book/novel-1');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('detail-library-link')), findsNothing);
    await capture('book-page');
    await harness.close(tester);
  });
}
