import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/library/data/cover_repository.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/resume_entry.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/reader/data/page_network_gate.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/catalogue_artwork.dart';
import '../test/support/catalogue_fakes.dart';
import '../test/support/connection_fakes.dart';
import '../test/support/reader_widget_support.dart';
import '../test/support/ui_harness.dart';

/// Continue reading running to both screen edges (at rest, then scrolled), and
/// the Settings page with its search as the main action. Fictional fixture only.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive
    ..shouldPropagateDevicePointerEvents = true;
  testWidgets('capture the Continue reading peek and the Settings bar', (
    tester,
  ) async {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    final root = await Directory.systemTemp.createTemp('inkora-peek-');
    final artwork = <String, Uint8List>{};
    for (var i = 0; i < demonstrationTitles.length; i++) {
      artwork['demo-$i'] = await demonstrationCover(i);
    }
    final client = fixtureClient(
      savedSession.endpoint,
      savedSession.credentials,
      FixtureAdapter((request) {
        final id = request.uri.pathSegments.firstWhere(
          (part) => artwork.containsKey(part),
          orElse: () => 'demo-0',
        );
        return ResponseBody.fromBytes(
          artwork[id]!,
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
    final harness = await UiHarness.create(
      tester,
      covers: covers,
      resumeEntries: [
        for (var i = 0; i < 5; i++)
          ResumeEntry(
            item: entry(
              'book-$i',
              seriesId: 'demo-$i',
              title: '${demonstrationTitles[i]} 1',
              number: 1,
            ),
            seriesTitle: demonstrationTitles[i],
            pageIndex: 2 + i,
            pageCount: 20,
            fraction: .1 + i * .15,
          ),
      ],
      preferences: const UiPreferences(locale: 'fr'),
      catalogue: [
        const CatalogueItem(
          kind: CatalogueKind.library,
          id: 'library-a',
          title: 'Bibliothèque de démonstration',
        ),
        for (var i = 0; i < demonstrationTitles.length; i++)
          CatalogueItem(
            kind: CatalogueKind.series,
            id: 'demo-$i',
            title: demonstrationTitles[i],
            libraryId: 'library-a',
            itemCount: 4 + i,
          ),
      ],
    );
    addTearDown(() async {
      await harness.close(tester);
      await covers.flush();
      covers.close();
      client.close();
      await root.delete(recursive: true);
      await SystemChrome.setPreferredOrientations([]);
    });
    await harness.mount(tester);
    await binding.convertFlutterSurfaceToImage();
    final router = harness.container.read(routerProvider);
    Future<void> capture(String name) async {
      await settleReaderImages(tester);
      expect(tester.takeException(), isNull);
      await binding.takeScreenshot(name);
    }

    await capture('peek-01-home');
    await tester.drag(
      find.byKey(const PageStorageKey('resume-carousel')),
      const Offset(-150, 0),
    );
    await capture('peek-03-home-scrolled');
    router.go('/settings');
    await capture('peek-02-settings');
  });
}
