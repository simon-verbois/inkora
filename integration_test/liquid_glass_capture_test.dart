import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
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

/// Shows the glass chrome on a device with a fictional catalogue. Each state is
/// announced on the log as `CAPTURE:<name>` and held on screen, so the real
/// display (shader, system bars) can be captured with `adb exec-out screencap`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('show the glass chrome', (tester) async {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    late Directory temporary;
    final artwork = <Uint8List>[];
    await tester.runAsync(() async {
      temporary = await Directory.systemTemp.createTemp('inkora-glass-');
      for (var i = 0; i < 12; i++) {
        artwork.add(await demonstrationCover(i));
      }
    });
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
      temporary,
      savedSession.accountId,
    );
    final series = [
      for (var i = 0; i < 12; i++)
        CatalogueItem(
          kind: CatalogueKind.series,
          id: 'series-$i',
          libraryId: 'library-a',
          title: demonstrationTitles[i],
          itemCount: 8,
          summary: i != 0
              ? ''
              : 'Dans un quartier qui ne s’éveille qu’à la nuit tombée, une '
                    'jeune libraire découvre des manuscrits qui réécrivent '
                    'la ville. Chaque page déplace une rue, efface un voisin '
                    'ou rouvre une porte murée depuis vingt ans. Avec pour '
                    'seuls alliés un veilleur insomniaque et un chat sans '
                    'maître, elle doit retrouver l’auteur avant le matin.',
          metadata: i != 0
              ? const CatalogueMetadata()
              : const CatalogueMetadata(
                  status: 'ONGOING',
                  genres: ['Mystery', 'Fantasy', 'Drama'],
                  authors: [CatalogueAuthor('Mira Solane', 'writer')],
                ),
        ),
    ];
    final harness = await UiHarness.create(
      tester,
      covers: covers,
      resumeEntries: const [],
      preferences: const UiPreferences(
        locale: 'fr',
        appearance: AppAppearance.dark,
      ),
      catalogue: [
        const CatalogueItem(
          kind: CatalogueKind.library,
          id: 'library-a',
          title: 'Manga',
        ),
        ...series,
        for (var i = 1; i <= 8; i++)
          CatalogueItem(
            kind: CatalogueKind.book,
            id: 'volume-$i',
            seriesId: 'series-0',
            libraryId: 'library-a',
            title: 'Moonlit District · $i',
            number: i.toDouble(),
            pageCount: 192,
          ),
      ],
      overrides: [
        homeShelvesProvider.overrideWith(
          (ref) => Stream.value({
            HomeShelf.addedSeries: series,
            HomeShelf.updatedSeries: series.reversed.toList(),
          }),
        ),
      ],
    );
    await harness.mount(tester);
    await tester.runAsync(
      () => ui.FragmentProgram.fromAsset('assets/shaders/glass.frag'),
    );
    Future<void> capture(String name) async {
      await settleReaderImages(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      debugPrint('CAPTURE:$name');
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpAndSettle();
    await capture('warmup');
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -330),
    );
    await capture('home');
    final router = harness.container.read(routerProvider);
    router.go('/library/library-a');
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -200),
    );
    await capture('library');
    final drag = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('open-home'))),
    );
    await drag.moveBy(const Offset(30, 0));
    await drag.moveBy(const Offset(40, 0));
    await capture('drop');
    await drag.cancel();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('catalogue-floating-filters')));
    await capture('filters');
    await tester.tapAt(const Offset(10, 60));
    await tester.pumpAndSettle();
    router.go('/catalogue/series/series-0');
    await capture('series');
    Future<void> slide(double dy) =>
        tester.drag(find.byType(CustomScrollView).first, Offset(0, dy));
    await slide(-170);
    await capture('series-mid');
    await slide(-250);
    await capture('series-scrolled');
    await slide(900);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('series-synopsis-toggle')));
    await tester.pumpAndSettle();
    await slide(-150);
    await capture('series-open');
    router.go('/settings');
    await capture('settings');
    await tester.drag(
      find.byKey(const Key('settings-index-scroll')),
      const Offset(0, -420),
    );
    await capture('settings-scrolled');
    router.go('/settings/quality');
    await capture('settings-quality');
    router.go('/settings/appearance');
    await capture('settings-appearance');
    await tester.tap(find.byKey(const Key('appearance-glass-effects')));
    await tester.pumpAndSettle();
    await capture('settings-effects-off');
    router.go('/');
    await capture('home-effects-off');
    debugPrint('CAPTURE:done shader=${ui.ImageFilter.isShaderFilterSupported}');
  });
}
