import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_readium/flutter_readium.dart' hide ReadingProgression;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/theme/inkora_theme.dart';
import 'package:inkora/app/widgets/image_enhancement.dart';
import 'package:inkora/core/images/image_enhancement.dart';
import 'package:inkora/core/network/komga/komga_client.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/library/application/catalogue_providers.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/reader/data/ebook_bookmarks.dart';
import 'package:inkora/reader/data/page_network_gate.dart';
import 'package:inkora/reader/data/reader_asset_store.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/data/reader_store.dart';
import 'package:inkora/reader/domain/ebook_locator.dart';
import 'package:inkora/reader/domain/page_source.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/ebook_font_picker.dart';
import 'package:inkora/reader/presentation/ebook_fonts.dart';
import 'package:inkora/reader/presentation/ebook_paper_background.dart';
import 'package:inkora/reader/presentation/ebook_pdf_surface.dart';
import 'package:inkora/reader/presentation/ebook_presentation.dart';
import 'package:inkora/reader/presentation/ebook_reader_screen.dart';
import 'package:inkora/reader/presentation/ebook_selection.dart';
import 'package:inkora/reader/presentation/reader_system_ui.dart';
import 'package:inkora/reader/presentation/reading_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import '../test/app/ink_helpers_widget_test.dart'
    show registerReaderSheetGestureTests;
import '../test/reader/presentation/reader_settings_order_test.dart'
    show registerSettingsDensityTest;
import '../test/support/connection_fakes.dart';
import '../test/support/reader_fakes.dart';
import 'support/ebook_fixtures.dart';
import 'support/image_ebook_fixture.dart';
import 'support/ui_fixture_binding.dart';

Future<void> until(WidgetTester tester, bool Function() predicate) async {
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 200));
    if (predicate()) return;
  }
  fail('Native ebook did not become ready within 20 seconds');
}

Future<Map<String, dynamic>> epubLayout() async {
  final raw = await EbookPresentation.channel.invokeMethod<String>('layout');
  dynamic value = jsonDecode(raw!);
  if (value is String) value = jsonDecode(value);
  return Map<String, dynamic>.from(value as Map);
}

/// Reads the native layout until [ready] holds (up to five seconds).
/// `EbookPresentation.configure` replies once the state is recorded and
/// redraws the divider and page styles afterwards.
Future<Map<String, dynamic>> epubLayoutWhen(
  WidgetTester tester,
  bool Function(Map<String, dynamic> layout) ready,
) async {
  var layout = await epubLayout();
  for (var i = 0; i < 25 && !ready(layout); i++) {
    await tester.pump(const Duration(milliseconds: 200));
    layout = await epubLayout();
  }
  return layout;
}

Rect epubContentBounds(
  WidgetTester tester,
  Rect paper,
  Map<String, dynamic> layout,
) {
  final ratio = tester.view.devicePixelRatio;
  final content = (layout['paperContent'] as List).cast<num>();
  return Rect.fromLTWH(
    paper.left + content[0] / ratio,
    paper.top + content[1] / ratio,
    content[2] / ratio,
    content[3] / ratio,
  );
}

/// Native ebook fixture: installs the {EPUB, PDF} download offline, opens
/// the production reader at the first position and waits until it is ready.
Future<_EbookSession> _openFixture(
  WidgetTester tester,
  UiFixtureIntegrationBinding binding, {
  required bool epub,
}) async {
  const curlTest = bool.fromEnvironment('EPUB_CURL_TEST');
  final session = _EbookSession();
  final messenger = binding.defaultBinaryMessenger;
  messenger.setMockMessageHandler(ReaderSystemUi.channel.name, (message) {
    session.systemUiCalls++;
    return messenger.delegate.send(ReaderSystemUi.channel.name, message);
  });
  addTearDown(
    () => messenger.setMockMessageHandler(ReaderSystemUi.channel.name, null),
  );
  final support = await getTemporaryDirectory();
  final root = await Directory('${support.path}/ebook-native-fixture')
      .create(recursive: true);
  final db = AppDatabase(NativeDatabase.memory());
  final assets = ReaderAssetStore(
    db,
    Directory('${root.path}/cache'),
    Directory('${root.path}/downloads'),
  );
  const enhancementTest = bool.fromEnvironment('ENHANCEMENT_NATIVE');
  final bytes = base64Decode(
    epub
        ? (enhancementTest ? imageEpubFixtureBase64 : epubFixtureBase64)
        : pdfFixtureBase64,
  );
  final positions = epub
      ? ((jsonDecode(epubPositionsJson) as Map)['positions'] as List)
            .map((p) => Map<String, dynamic>.from(p as Map))
            .toList()
      : <Map<String, dynamic>>[];
  final manifest = ReaderManifest(
    accountId: 'synthetic-account',
    bookId: epub ? 'epub-fixture' : 'pdf-fixture',
    revision: epub ? 'epub-r1' : 'pdf-r1',
    title: epub ? 'Inkora EPUB fixture' : 'Inkora PDF fixture',
    documentType: epub ? 'application/epub+zip' : 'application/pdf',
    positions: positions,
    pages: [
      for (var i = 0; i < (epub ? positions.length : 3); i++)
        PageDimensions(1, 1, sizeBytes: i == 0 ? bytes.length : 0),
    ],
  );
  final file = File('${root.path}/fixture.${epub ? "epub" : "pdf"}');
  await file.writeAsBytes(bytes);
  final asset = await inspectDownloadAsset(file, manifest.documentType!);
  await assets.installVerifiedDownload(manifest, {
    0: asset,
  }, CancellationController());
  final client = fixtureClient(
    savedSession.endpoint,
    savedSession.credentials,
    FixtureAdapter(
      (_) => throw StateError(
        'Offline native reader must not request the network',
      ),
    ),
  );
  final store = ReaderStore(db, 'synthetic-account');
  final repo = ReaderRepository(
    store,
    assets,
    client,
    PageNetworkGate(),
    isCurrent: () => true,
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 500));
    repo.close();
    client.close();
    await db.close();
    if (await root.exists()) await root.delete(recursive: true);
  });
  final engine = FlutterReadium();
  var ready = false;
  final status = engine.onReaderStatusChanged.listen((s) {
    if (s == ReadiumReaderStatus.ready) ready = true;
  });

  Future<void> open(
    ReaderLocator initial, {
    double margins = 1,
    double lineHeight = 1.5,
    EbookPageInsets? pageInsets,
    String font = 'publisher',
    bool separator = false,
    bool pageNumbers = true,
    bool? paperTexture,
    int? customBackground,
    int? customText,
    bool publisherStyles = true,
    ReadingBackground background = ReadingBackground.sepia,
    bool scroll = false,
    bool animation = true,
    String columns = 'auto',
  }) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        catalogueItemProvider((CatalogueKind.book, manifest.bookId))
            .overrideWith((ref) => Stream.value(null)),
      ],
      child: ImageEnhancementScope(
        level: enhancementTest
            ? ImageEnhancement.balanced
            : ImageEnhancement.off,
        child: MaterialApp(
          theme: InkoraTheme.forest(),
          debugShowCheckedModeBanner: !curlTest,
          home: EbookReaderScreen(
            reader: OpenReader(
              manifest,
              FixturePageSource(),
              initial,
              offline: true,
            ),
            repository: repo,
            settings: ReadingSettings(
              mode: ReadingMode.ebook,
              pageAnimation: animation,
              background: background,
              ebook: EbookSettings(
                margins: margins,
                lineHeight: lineHeight,
                pageNumbers: pageNumbers,
                paperTexture: paperTexture,
                customColors: customBackground != null,
                backgroundColor: customBackground ?? 0xf4ecd8,
                textColor: customText,
                publisherStyles: publisherStyles,
                pageInsets: pageInsets,
                font: font,
                scroll: scroll,
                columnSeparator: separator,
                columns: columns,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  const curlDouble = bool.fromEnvironment('EPUB_CURL_DOUBLE');
  await open(
    ReaderLocator(0),
    columns: curlTest && curlDouble ? 'two' : 'auto',
  );
  await until(
    tester,
    () => epub
        ? ready
        : tester.any(find.byType(PdfViewer)) &&
              tester
                  .widget<PdfViewer>(find.byType(PdfViewer))
                  .controller!
                  .isReady &&
              tester
                      .widget<PdfViewer>(find.byType(PdfViewer))
                      .controller!
                      .pageNumber !=
                  null,
  );
  expect(find.textContaining('Unable to open'), findsNothing);
  final surface = find.byType(epub ? ReadiumReaderWidget : EbookPdfSurface);
  final surfaceState = tester.state(surface);
  final surfaceBounds = tester.getRect(surface);
  session
    ..root = root
    ..db = db
    ..assets = assets
    ..manifest = manifest
    ..client = client
    ..store = store
    ..repo = repo
    ..engine = engine
    ..status = status
    ..open = open
    ..surface = surface
    ..surfaceState = surfaceState
    ..surfaceBounds = surfaceBounds;
  return session;
}

typedef _OpenEbook = Future<void> Function(
  ReaderLocator initial, {
  double margins,
  double lineHeight,
  EbookPageInsets? pageInsets,
  String font,
  bool separator,
  bool pageNumbers,
  bool? paperTexture,
  int? customBackground,
  int? customText,
  bool publisherStyles,
  ReadingBackground background,
  bool scroll,
  bool animation,
  String columns,
});

/// State shared by the native ebook scenarios.
final class _EbookSession {
  int systemUiCalls = 0;
  late final Directory root;
  late final AppDatabase db;
  late final ReaderAssetStore assets;
  late final ReaderManifest manifest;
  late final KomgaClient client;
  late final ReaderStore store;
  late final ReaderRepository repo;
  late final FlutterReadium engine;
  late final StreamSubscription<ReadiumReaderStatus> status;
  late final _OpenEbook open;
  late final Finder surface;
  late final State surfaceState;
  late final Rect surfaceBounds;
}

void main() {
  const curlTest = bool.fromEnvironment('EPUB_CURL_TEST');
  const paginationTest = bool.fromEnvironment('EPUB_PAGINATION_TEST');
  final binding = UiFixtureIntegrationBinding()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  if (curlTest ||
      const bool.fromEnvironment('BOOKMARK_NATIVE_GESTURE') ||
      const bool.fromEnvironment('EPUB_REFINEMENT_CAPTURE') ||
      const bool.fromEnvironment('READING_PAPER_CAPTURE')) {
    binding.shouldPropagateDevicePointerEvents = true;
  }
  if (!curlTest) {
    registerSettingsDensityTest();
    registerReaderSheetGestureTests();
  }
  for (final epub in [true, false]) {
    if (!epub && (curlTest || paginationTest)) continue;
    // Dedicated device drivers select one EPUB scenario with a dart-define.
    if (epub && curlTest) {
      testWidgets('local EPUB page curl tracks drags, flicks and cancels', (
        tester,
      ) async {
        final session = await _openFixture(tester, binding, epub: epub);
        final engine = session.engine;
        final surface = session.surface;
        final surfaceState = session.surfaceState;
        const curlDouble = bool.fromEnvironment('EPUB_CURL_DOUBLE');
        Future<Map<String, dynamic>> settledCurl(int captures) async {
          Map<String, dynamic> layout = {};
          for (var i = 0; i < 30; i++) {
            await tester.pump(const Duration(milliseconds: 160));
            layout = await epubLayout();
            if (layout['curlCaptures'] == captures &&
                layout['curlActive'] == false) {
              return layout;
            }
          }
          fail('Native curl did not settle after capture $captures: $layout');
        }

        Future<Map<String, dynamic>> readyNeighbor() async {
          Map<String, dynamic> layout = {};
          for (var i = 0; i < 60; i++) {
            await tester.pump(const Duration(milliseconds: 160));
            layout = await epubLayout();
            if (layout['curlPreviewReady'] == true) return layout;
          }
          fail('Native adjacent EPUB page did not become ready: $layout');
        }

        final updates = <Locator>[];
        final subscription = engine.onTextLocatorChanged.listen(updates.add);
        addTearDown(subscription.cancel);
        await tester.pump(const Duration(milliseconds: 500));
        final before = await readyNeighbor();
        expect(before['columns'], curlDouble ? '2' : '1');
        final ratio = tester.view.devicePixelRatio;
        final bounds = tester.getRect(surface);
        final content = epubContentBounds(tester, bounds, before);
        expect(bounds, tester.getRect(find.byType(EbookReaderScreen)));
        final size = (before['paperSize'] as List).cast<num>();
        expect(size[0], closeTo(bounds.width * ratio, 1));
        expect(size[1], closeTo(bounds.height * ratio, 1));
        expect(content.top, greaterThan(bounds.top));
        expect(content.bottom, lessThan(bounds.bottom));
        final firstText = (before['firstText'] as List).cast<num>();
        final cssScale = (before['devicePixelRatio'] as num) / ratio;
        final word =
            content.topLeft +
            Offset(
              (firstText[0] + firstText[2] * .28) * cssScale,
              (firstText[1] + firstText[3] / 2) * cssScale,
            );
        expect(content.contains(word), isTrue);
        final wordX = (word.dx * ratio).round();
        final wordY = (word.dy * ratio).round();
        debugPrint('EPUB_CURL_SELECT_READY $wordX $wordY $wordX $wordY');
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          if ((await epubLayout())['hasTextSelection'] == true) break;
        }
        expect((await epubLayout())['hasTextSelection'], true);
        expect((await epubLayout())['curlCaptures'], before['curlCaptures']);
        await clearEbookSelection();
        await tester.pump(const Duration(milliseconds: 250));
        expect((await epubLayout())['hasTextSelection'], false);
        final beforeTurn = updates.length;
        await EbookPresentation.turn(1, animated: true);
        await tester.pump(const Duration(milliseconds: 60));
        expect(updates, hasLength(beforeTurn));
        await until(tester, () => updates.length > beforeTurn);
        final afterButton = await settledCurl(
          (before['curlCaptures'] as int) + 1,
        );
        expect(
          afterButton['curlRenderedFrames'],
          greaterThan(before['curlRenderedFrames'] as int),
        );
        expect(tester.state(surface), same(surfaceState));

        void requestSwipe(
          String label,
          Offset from,
          double end, {
          double tilt = 0,
        }) {
          final to = bounds.left + bounds.width * end;
          final endY = from.dy - bounds.height * tilt;
          debugPrint(
            'EPUB_CURL_${label}_READY '
            '${(from.dx * ratio).round()} ${(from.dy * ratio).round()} '
            '${(to * ratio).round()} ${(endY * ratio).round()}',
          );
        }

        // Readium may emit intermediate positions while its instant native
        // jump reaches the spread shown by the completed overlay.
        await tester.pump(const Duration(milliseconds: 700));
        final beforeCenter = await readyNeighbor();
        final centerLocator = updates.last;
        final centerUpdates = updates.length;
        requestSwipe(
          'CENTER',
          Offset(bounds.left + bounds.width * .68, bounds.center.dy),
          .13,
        );
        Map<String, dynamic> afterCenter = {};
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          afterCenter = await epubLayout();
          if (afterCenter['curlIgnoredCenterDrags'] !=
              beforeCenter['curlIgnoredCenterDrags']) {
            break;
          }
        }
        expect(
          afterCenter['curlIgnoredCenterDrags'],
          (beforeCenter['curlIgnoredCenterDrags'] as int) + 1,
        );
        await tester.pump(const Duration(milliseconds: 600));
        afterCenter = await epubLayout();
        expect(afterCenter['curlCaptures'], beforeCenter['curlCaptures']);
        expect(afterCenter['curlActive'], false);
        expect(afterCenter['scrollX'], beforeCenter['scrollX']);
        expect(updates, hasLength(centerUpdates));
        expect(updates.last, centerLocator);

        final edge = bounds.left + bounds.width * .9;
        await readyNeighbor();
        final beforeCancel = updates.last;
        // A substantial fold still springs back when released early.
        final shortDrag = .43;
        requestSwipe('CANCEL', Offset(edge, bounds.center.dy), .9 - shortDrag);
        final afterCancel = await settledCurl(
          (afterButton['curlCaptures'] as int) + 1,
        );
        expect(afterCancel['curlReleaseProgress'], inExclusiveRange(.4, .6));
        expect(updates.last, beforeCancel);
        expect(
          afterCancel['curlRenderedFrames'],
          greaterThan(afterButton['curlRenderedFrames'] as int),
        );

        await readyNeighbor();
        final beforeDrag = updates.last;
        // Start above Readium's inset text viewport and clear of system edges.
        final cornerY = content.top - 4;
        expect(cornerY, greaterThan(bounds.top));
        requestSwipe(
          'DRAG',
          Offset(edge, cornerY),
          .32,
          tilt: curlDouble ? -.23 : .055,
        );
        await until(tester, () => updates.last != beforeDrag);
        final afterDrag = await settledCurl(
          (afterCancel['curlCaptures'] as int) + 1,
        );
        expect(afterDrag['curlReleaseProgress'], greaterThanOrEqualTo(.6));
        final verticalTangent = afterDrag['curlReleaseVerticalTangent'] as num;
        expect(
          verticalTangent * (curlDouble ? 1 : -1),
          inExclusiveRange(.01, .54),
        );
        expect(
          afterDrag['curlRenderedFrames'],
          greaterThan(afterCancel['curlRenderedFrames'] as int),
        );

        expect(
          afterDrag['curlDiagonalFrames'],
          greaterThan(afterCancel['curlDiagonalFrames'] as int),
        );

        expect(
          afterDrag['curlUnderlayFrames'],
          greaterThan(afterCancel['curlUnderlayFrames'] as int),
        );
        if (curlDouble) {
          expect(
            afterDrag['curlVersoFrames'],
            greaterThan(afterCancel['curlVersoFrames'] as int),
          );
        }

        await tester.pump(const Duration(milliseconds: 700));
        await readyNeighbor();
        final beforeFlick = updates.last;
        // Repeat the cancelled drag's path at a higher release speed.
        requestSwipe('FLICK', Offset(edge, bounds.center.dy), .9 - shortDrag);
        final afterFlick = await settledCurl(
          (afterDrag['curlCaptures'] as int) + 1,
        );
        expect(afterFlick['curlReleaseProgress'], inExclusiveRange(.4, .6));
        expect(afterFlick['curlReleaseVerticalTangent'], closeTo(0, .001));
        await until(tester, () => updates.last != beforeFlick);

        await EbookPresentation.configure(animations: false, separator: false);
        final beforeInstant = updates.last;
        await EbookPresentation.turn(-1, animated: true);
        await until(tester, () => updates.last != beforeInstant);
        expect(
          (await epubLayout())['curlCaptures'],
          afterFlick['curlCaptures'],
        );
        expect(tester.state(surface), same(surfaceState));
        debugPrint(
          'EPUB_CURL_RESULT captures=${afterFlick['curlCaptures']} '
          'renderedFrames=${afterFlick['curlRenderedFrames']} '
          'diagonalFrames=${afterDrag['curlDiagonalFrames']} '
          'verticalTangent=$verticalTangent '
          'underlayFrames=${afterDrag['curlUnderlayFrames']} '
          'versoFrames=${afterDrag['curlVersoFrames']} '
          'cancelPreservedLocation=true flickTurned=true instantDidNotCapture=true',
        );
        return;
      });
      continue;
    }
    if (epub && paginationTest) {
      testWidgets('local EPUB page numbers follow one and two column pagination', (
        tester,
      ) async {
        final session = await _openFixture(tester, binding, epub: epub);
        final engine = session.engine;
        final open = session.open;
        final surface = session.surface;
        final first = find.byKey(const ValueKey('ebook-page-number-0'));
        final second = find.byKey(const ValueKey('ebook-page-number-1'));
        List<int> folio() => tester
            .widget<Text>(first)
            .data!
            .split(' / ')
            .map(int.parse)
            .toList();
        await until(tester, () => tester.any(first));
        final initialFolio = folio();
        final initialProbe = await epubLayout();
        expect(initialFolio.first, 1);
        expect(initialFolio.last, greaterThan(4));
        expect(initialProbe['paginationResourcesMeasured'], 2);
        expect(initialProbe['paginationActiveResources'], 0);
        final nativeState = tester.state(surface);
        await EbookPresentation.turn(1, animated: false);
        await until(
          tester,
          () => tester.any(first) && folio().first > initialFolio.first,
        );
        expect(folio().last, initialFolio.last);
        expect(
          (await epubLayout())['paginationCalculations'],
          initialProbe['paginationCalculations'],
        );
        if (tester.any(second)) {
          expect(
            tester.widget<Text>(second).data,
            '${folio().first + 1} / ${folio().last}',
          );
        }
        await open(ReaderLocator(0), columns: 'one');
        await until(tester, () => tester.any(first) && !tester.any(second));
        final one = folio();
        expect(one.last, greaterThan(0));
        expect(tester.state(surface), same(nativeState));
        final nativeBounds = epubContentBounds(
          tester,
          tester.getRect(surface),
          await epubLayout(),
        );
        expect(
          tester.getRect(first).top,
          greaterThanOrEqualTo(nativeBounds.bottom),
        );
        final beforeColor = await epubLayout();
        await open(
          ReaderLocator(0),
          columns: 'one',
          background: ReadingBackground.black,
        );
        await until(tester, () => tester.any(first));
        expect(folio().last, one.last);
        expect(
          (await epubLayout())['paginationCalculations'],
          beforeColor['paginationCalculations'],
        );
        await open(
          ReaderLocator(0),
          columns: 'one',
          lineHeight: 2.5,
          publisherStyles: false,
          font: 'lato',
        );
        await until(tester, () => tester.any(first) && folio().last > one.last);
        final spaced = folio();
        await engine.goToLocator(
          Locator(
            href: 'EPUB/chapter2.xhtml',
            type: 'application/xhtml+xml',
            locations: const Locations(progression: 0),
          ),
        );
        await until(
          tester,
          () => tester.any(first) && folio().first > spaced.last ~/ 2,
        );
        expect(folio().last, spaced.last);
        final chapterTwo = folio();
        await engine.goToLocator(
          Locator(
            href: 'EPUB/chapter2.xhtml',
            type: 'application/xhtml+xml',
            locations: const Locations(progression: 1),
          ),
        );
        await until(
          tester,
          () => tester.any(first) && folio().first == spaced.last,
        );
        debugPrint(
          'EPUB_PAGINATION_REFLOW: initial=$one spaced=$spaced second=$chapterTwo last=${folio()}',
        );
        await open(ReaderLocator(0), columns: 'one', pageNumbers: false);
        await tester.pump(const Duration(milliseconds: 500));
        expect(first, findsNothing);
        expect((await epubLayout())['paginationActiveResources'], 0);
        await open(ReaderLocator(0), columns: 'one');
        await until(tester, () => tester.any(first));
        expect(tester.state(surface), same(nativeState));
        await open(ReaderLocator(0), scroll: true);
        await tester.pump(const Duration(milliseconds: 500));
        expect(first, findsNothing);
        await open(ReaderLocator(0), columns: 'two', separator: true);
        await until(tester, () => tester.any(first));
        final two = folio();
        expect(tester.any(second), (await epubLayout())['columns'] == '2');
        final beforeTrim = await epubLayout();
        await EbookPresentation.trimMemory();
        final trimmed = jsonDecode(
          (await EbookPresentation.channel.invokeMethod<String>('pagination'))!,
        ) as Map;
        expect(trimmed['total'], two.last);
        expect(
          (await epubLayout())['paginationCalculations'],
          (beforeTrim['paginationCalculations'] as int) + 1,
        );
        expect((await epubLayout())['paginationActiveResources'], 0);
        expect(
          (await epubLayout())['dividerGradientBuilds'],
          beforeTrim['dividerGradientBuilds'],
        );
        expect(tester.state(surface), same(nativeState));
        debugPrint(
          'EPUB_PAGINATION_RESULT: one=$one two=$two native=${await epubLayout()}',
        );
        // Dedicated screenshot driver captures both the native publication and Flutter footer.
        await binding.convertFlutterSurfaceToImage();
        await tester.pump();
        await binding.takeScreenshot('epub-page-numbers-two');
        return;
      });
      continue;
    }
    testWidgets(
      'local ${epub ? "EPUB" : "PDF"} opens, navigates, searches and persists position',
      (tester) async {
        final session = await _openFixture(tester, binding, epub: epub);
        final db = session.db;
        final manifest = session.manifest;
        final store = session.store;
        final engine = session.engine;
        final open = session.open;
        final surface = session.surface;
        final surfaceState = session.surfaceState;
        final surfaceBounds = session.surfaceBounds;
        const enhancementTest = bool.fromEnvironment('ENHANCEMENT_NATIVE');
        Locator? location;
        await tester.pump(const Duration(milliseconds: 600));
        final uiCallsBeforeControls = session.systemUiCalls;
        final initialLayout = epub ? await epubLayout() : null;
        for (var i = 0; i < 4; i++) {
          if (epub) {
            final controls = tester
                .widget<ReadiumReaderWidget>(surface)
                .shouldShowControls!;
            controls.value = !controls.value;
          } else {
            tester.widget<EbookPdfSurface>(surface).onToggleControls();
          }
          await tester.pump(const Duration(milliseconds: 350));
          expect(tester.getRect(surface), surfaceBounds);
          expect(tester.state(surface), same(surfaceState));
        }
        expect(session.systemUiCalls, uiCallsBeforeControls);
        if (epub) {
          final layout = await epubLayout();
          if (const bool.fromEnvironment('EPUB_REFINEMENT_CAPTURE') ||
              const bool.fromEnvironment('READING_PAPER_CAPTURE')) {
            await EbookPresentation.configure(
              animations: true,
              separator: true,
            );
            await tester.pump(const Duration(milliseconds: 200));
            debugPrint('EPUB_REFINEMENT_CAPTURE: divider-sepia');
            await tester.pump(const Duration(seconds: 3));
            await EbookPresentation.configure(
              animations: true,
              separator: true,
            );
            debugPrint('EPUB_REFINEMENT_CAPTURE: divider-slide');
            await tester.pump(const Duration(seconds: 5));
          }
          expect(layout['viewportWidth'], initialLayout!['viewportWidth']);
          expect(layout['viewportHeight'], initialLayout['viewportHeight']);
        }

        final locations = engine.onTextLocatorChanged.listen((l) {
          location = l;
          if (const bool.fromEnvironment('BOOKMARK_NATIVE_GESTURE')) {
            debugPrint(
              'BOOKMARK_LOCATION ${l.href} ${l.locations?.progression}',
            );
          }
        });
        await tester.pump(const Duration(milliseconds: 500));
        if (epub && enhancementTest) {
          expect((await epubLayout())['enhancedImages'], greaterThan(0));
          final state = tester.state(find.byType(ReadiumReaderWidget));
          await EbookPresentation.configure(animations: true, separator: false);
          expect((await epubLayout())['enhancedImages'], 0);
          await EbookPresentation.configure(
            animations: true,
            separator: false,
            imageEnhancement: ImageEnhancement.balanced,
          );
          expect((await epubLayout())['enhancedImages'], greaterThan(0));
          expect(tester.state(find.byType(ReadiumReaderWidget)), same(state));
        }
        if (epub) {
          await open(
            ReaderLocator(0),
            columns: 'two',
            pageInsets: const EbookPageInsets(
              left: 0,
              right: 0,
              top: 0,
              bottom: 0,
            ),
            separator: true,
            animation: false,
          );
          await tester.pump(const Duration(milliseconds: 900));
          final layout = await epubLayout();
          // Readium keeps a single column on narrow (phone portrait)
          // viewports; the separator is drawn only between real columns.
          final view = tester.view;
          final wide =
              view.physicalSize.shortestSide / view.devicePixelRatio >= 600;
          expect(layout['columns'], wide ? '2' : '1');
          // The center gutter exists only between real columns.
          if (wide) {
            expect(
              double.parse(
                (layout['paddingLeft'] as String).replaceAll('px', ''),
              ),
              greaterThanOrEqualTo(16),
            );
            expect(
              double.parse(
                (layout['paddingRight'] as String).replaceAll('px', ''),
              ),
              greaterThanOrEqualTo(16),
            );
            expect(layout['crossingLines'], 0);
          }

          expect(layout['rule'], 'none');
          expect(layout['dividerCount'], wide ? 1 : 0);
          expect(layout['dividerVisible'], wide);
          for (final enabled in [false, true, false, true]) {
            await EbookPresentation.configure(
              animations: false,
              separator: enabled,
            );
            final toggled = await epubLayoutWhen(
              tester,
              (layout) => layout['dividerVisible'] == (enabled && wide),
            );
            expect(toggled['dividerVisible'], enabled && wide);
            expect(toggled['dividerCount'], enabled && wide ? 1 : 0);
            expect(toggled['rule'], 'none');
          }
          if (wide) {
            expect(
              (layout['dividerLeft'] as num).toDouble(),
              closeTo((layout['viewportWidth'] as num) / 2, 1),
            );
            // WebView quantizes a CSS pixel to its physical-pixel grid.
            expect(
              layout['dividerWidth'],
              allOf(greaterThan(0), lessThanOrEqualTo(1)),
            );
          }
          if (wide) {
            await EbookPresentation.configure(
              animations: true,
              separator: true,
            );
            final gradientsBefore = (await epubLayoutWhen(
              tester,
              (layout) => layout['dividerVisible'] == true,
            ))['dividerGradientBuilds'];
            // Exercise Readium's own slide to measure the live gutter.
            // The Inkora curl uses a bounded image of that gutter instead.
            await (surfaceState as ReadiumReaderWidgetInterface).goForward(
              animated: true,
            );
            var moved = false;
            for (var frame = 0; frame < 10; frame++) {
              await tester.pump(const Duration(milliseconds: 20));
              final motion = await epubLayout();
              final left = (motion['dividerLeft'] as num).toDouble();
              final center = (motion['viewportWidth'] as num).toDouble() / 2;
              if ((left - center).abs() > 2) moved = true;
              expect(motion['dividerGradientBuilds'], gradientsBefore);
            }
            expect(
              moved,
              true,
              reason: 'The divider must follow animated page content.',
            );
            await tester.pump(const Duration(milliseconds: 500));
            expect((await epubLayout())['dividerCount'], 1);
            await EbookPresentation.turn(-1, animated: false);
            await tester.pump(const Duration(milliseconds: 400));
          }
          expect(await EbookPresentation.turn(1, animated: false), isTrue);
          await tester.pump(const Duration(milliseconds: 400));
          final turned = await epubLayout();
          expect(turned['rule'], 'none');
          expect(turned['dividerCount'], wide ? 1 : 0);
          expect(turned['dividerVisible'], wide);
          if (wide) {
            expect(
              turned['dividerLeft'],
              closeTo((turned['viewportWidth'] as num) / 2, 1),
            );
          }
          tester
                  .widget<ReadiumReaderWidget>(find.byType(ReadiumReaderWidget))
                  .shouldShowControls!
                  .value =
              true;
          await tester.pump(const Duration(milliseconds: 300));
          debugPrint('READER_UX_TWO_COLUMNS_READY');
          await tester.pump(const Duration(seconds: 2));
          tester
                  .widget<ReadiumReaderWidget>(find.byType(ReadiumReaderWidget))
                  .shouldShowControls!
                  .value =
              false;
          await tester.pump(const Duration(milliseconds: 300));
          final publicationState = tester.state(
            find.byType(ReadiumReaderWidget),
          );
          await open(
            ReaderLocator(0),
            columns: 'one',
            separator: true,
            animation: false,
          );
          await tester.pump(const Duration(milliseconds: 700));
          expect((await epubLayout())['columns'], '1');
          expect((await epubLayout())['dividerVisible'], false);
          expect(
            tester.state(find.byType(ReadiumReaderWidget)),
            same(publicationState),
          );
          await open(ReaderLocator(0), columns: 'one', separator: false);
          await tester.pump(const Duration(milliseconds: 700));
          expect((await epubLayout())['rule'], 'none');
          expect((await epubLayout())['dividerCount'], 0);
          await open(
            ReaderLocator(0),
            columns: 'two',
            scroll: true,
            separator: true,
          );
          await tester.pump(const Duration(milliseconds: 700));
          expect((await epubLayout())['dividerVisible'], false);
          await open(ReaderLocator(0), columns: 'one', separator: false);
          await tester.pump(const Duration(milliseconds: 700));
        }
        if (epub) {
          await engine.goForward();
        } else {
          await tester
              .widget<PdfViewer>(find.byType(PdfViewer))
              .controller!
              .goToPage(pageNumber: 2, duration: Duration.zero);
        }
        await until(
          tester,
          () => epub
              ? location != null && (location!.locations?.progression ?? 0) > 0
              : tester
                        .widget<PdfViewer>(find.byType(PdfViewer))
                        .controller!
                        .pageNumber ==
                    2,
        );
        await tester.pump(const Duration(milliseconds: 700));
        if (!epub) {
          for (var attempt = 0; attempt < 30; attempt++) {
            if ((await store.locator(manifest)).pageIndex == 1) break;
            await tester.pump(const Duration(milliseconds: 100));
          }
        }
        final saved = await store.locator(manifest);
        if (const bool.fromEnvironment('INPUT_LIFECYCLE')) {
          const input = MethodChannel('inkora/input_configuration');
          final before = (await input.invokeMapMethod<String, int>(
            'snapshot',
          ))!;
          final publication = tester.state(
            find.byType(epub ? ReadiumReaderWidget : PdfViewer),
          );
          final locator = await store.locator(manifest);
          debugPrint('INPUT_READY_${epub ? 'EPUB' : 'PDF'}');
          var attached = false;
          var detached = false;
          for (var attempt = 0; attempt < 300; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            final current = (await input.invokeMapMethod<String, int>(
              'snapshot',
            ))!;
            expect(current['instance'], before['instance']);
            expect(
              tester.state(find.byType(epub ? ReadiumReaderWidget : PdfViewer)),
              same(publication),
            );
            if (current['navigation'] == 2) attached = true;
            if (attached && current['navigation'] == before['navigation']) {
              detached = true;
              break;
            }
          }
          expect(
            attached,
            isTrue,
            reason: 'Host must register the temporary DPAD keyboard',
          );
          expect(
            detached,
            isTrue,
            reason: 'Host must remove the temporary DPAD keyboard',
          );
          final after = await store.locator(manifest);
          expect(after.pageIndex, locator.pageIndex);
          expect(after.documentLocator, locator.documentLocator);
          debugPrint('INPUT_RETAINED_${epub ? 'EPUB' : 'PDF'}');
        }
        if (epub) {
          expect(saved.documentLocator, isNotNull);
        } else {
          expect(saved.pageIndex, 1);
        }
        if (!epub) {
          final controller = tester
              .widget<PdfViewer>(find.byType(PdfViewer))
              .controller!;
          final initialZoom = controller.currentZoom;
          await controller.setZoom(
            controller.centerPosition,
            initialZoom * 1.5,
            duration: Duration.zero,
          );
          await tester.pump(const Duration(milliseconds: 300));
          expect(controller.currentZoom, greaterThan(initialZoom));
          await controller.setZoom(
            controller.centerPosition,
            initialZoom,
            duration: Duration.zero,
          );
        }
        if (epub) {
          await tester.tapAt(tester.getCenter(find.byType(EbookReaderScreen)));
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.byTooltip('Contents'), findsOneWidget);
          await tester.tap(find.byTooltip('Contents'));
          await tester.pumpAndSettle();
          expect(find.text('Second chapter'), findsOneWidget);
          await tester.tap(find.text('Second chapter'));
          await until(
            tester,
            () => location?.href.contains('chapter2') ?? false,
          );
          // Entry into a different resource must not add layout CSS after
          // the native navigator publishes its ready location.
          final entered = await epubLayout();
          expect(entered['lateLayoutStyle'], false);
          expect(entered['fontsLoaded'], true);
          for (var sample = 0; sample < 4; sample++) {
            await tester.pump(const Duration(milliseconds: 50));
            final frame = await epubLayout();
            expect(frame['firstText'], entered['firstText']);
            expect(frame['paddingLeft'], entered['paddingLeft']);
            expect(frame['paddingRight'], entered['paddingRight']);
          }
          await engine.setEPUBPreferences(
            const EPUBPreferences(fontSize: 1.6, lineHeight: 1.8),
          );
          await tester.pump(const Duration(milliseconds: 700));
          expect(location!.href, contains('chapter2'));
          final screen = tester.getRect(find.byType(EbookReaderScreen));
          final nativeSurface = find.byType(ReadiumReaderWidget);
          final surface = epubContentBounds(
            tester,
            tester.getRect(nativeSurface),
            await epubLayout(),
          );
          final safe = MediaQuery.viewPaddingOf(
            tester.element(find.byType(EbookReaderScreen)),
          );
          expect(surface.top - screen.top, closeTo(safe.top + 24, 1));
          expect(screen.bottom - surface.bottom, closeTo(safe.bottom + 24, 1));
          await open(ReaderLocator(0), margins: 2, font: 'baskerville');
          // Every offered bundled family must actually load inside Readium,
          // while changing only typography above the same publication surface.
          final chapter = location!.href;
          for (final font in EbookFont.values.where(
            (font) => font.previewFamily != null,
          )) {
            await open(
              ReaderLocator(0),
              margins: 2,
              font: font.id,
              publisherStyles: false,
            );
            Map<String, dynamic> probe = {};
            for (var attempt = 0; attempt < 50; attempt++) {
              await tester.pump(const Duration(milliseconds: 100));
              probe = await epubLayout();
              if (probe['fontsLoaded'] == true &&
                  (probe['loadedFontFamilies'] as List).any(
                    (family) => family.toString().contains(font.nativeFamily!),
                  ) &&
                  probe['fontFamily'].toString().contains(font.nativeFamily!)) {
                break;
              }
            }
            expect(probe['fontsLoaded'], true);
            expect(probe['fontFamily'], contains(font.nativeFamily!));
            expect(
              (probe['loadedFontFamilies'] as List).any(
                (family) => family.toString().contains(font.nativeFamily!),
              ),
              true,
            );
            expect(
              tester.state(find.byType(ReadiumReaderWidget)),
              same(surfaceState),
            );
            expect(location!.href, chapter);
          }
          for (final background in ReadingBackground.values) {
            await open(
              ReaderLocator(0),
              columns: 'two',
              separator: true,
              background: background,
              font: 'gentium',
              publisherStyles: false,
            );
            await tester.pump(const Duration(milliseconds: 300));
            final textured =
                background == ReadingBackground.paper ||
                background == ReadingBackground.ivory;
            var tone = await epubLayout();
            // Native preference/reflow callbacks can apply the style after the
            // bridge returns. Await its observable state, retaining both checks
            // and a bounded failure rather than assuming a 300 ms completion.
            for (
              var attempt = 0;
              attempt < 25 &&
                  (tone['paperTexture'] != textured ||
                      tone['paperImage'] != textured);
              attempt++
            ) {
              await tester.pump(const Duration(milliseconds: 200));
              tone = await epubLayout();
            }
            expect(tone['dividerAlpha'], 46);
            expect(tone['dividerColor'], background.inkColor.toARGB32());
            expect(tone['paperTexture'], textured);
            expect(
              tone['paperImage'],
              textured,
              reason: 'Paper image for ${background.name}: $tone',
            );
            if (textured) {
              expect(tone['paperTileWidth'], inInclusiveRange(1, 512));
              expect(tone['paperTileHeight'], inInclusiveRange(1, 512));
              expect(tone['paperDecodeCount'], 1);
              expect(
                tone['paperEncodedLength'],
                inInclusiveRange(1, 384 * 1024),
              );
            }
            if (const bool.fromEnvironment('READING_PAPER_CAPTURE') &&
                [
                  ReadingBackground.paper,
                  ReadingBackground.gray,
                  ReadingBackground.slate,
                ].contains(background)) {
              debugPrint('READING_PAPER_CAPTURE: ${background.name}');
              await tester.pump(const Duration(seconds: 3));
            }
          }
          for (final background in ReadingBackground.values) {
            for (final enabled in [true, false, true]) {
              await open(
                ReaderLocator(0),
                background: background,
                paperTexture: enabled,
              );
              await tester.pump(const Duration(milliseconds: 300));
              final tone = await epubLayout();
              expect(tone['paperTexture'], enabled);
              expect(tone['paperImage'], enabled);
              expect(tone['paperDecodeCount'], 1);
              expect(
                tester.state(find.byType(ReadiumReaderWidget)),
                same(surfaceState),
              );
            }
          }
          String cssColor(int rgb) =>
              'rgb(${rgb >> 16 & 255}, ${rgb >> 8 & 255}, ${rgb & 255})';
          for (final rgb in [0x102030, 0xf0e0d0, 0x777777, 0x00a060]) {
            for (final manual in [null, 0x804020]) {
              for (final textured in [true, false]) {
                await open(
                  ReaderLocator(0),
                  customBackground: rgb,
                  customText: manual,
                  paperTexture: textured,
                  publisherStyles: false,
                );
                await tester.pump(const Duration(milliseconds: 350));
                final tone = await epubLayout();
                final ink =
                    manual ??
                    (automaticEbookInk(Color(0xff000000 | rgb)).toARGB32() &
                        0xffffff);
                expect(tone['backgroundColor'], cssColor(rgb));
                expect(tone['textColor'], cssColor(ink));
                expect(tone['paperTexture'], textured);
                expect(tone['paperDecodeCount'], 1);
                expect(
                  tester.state(find.byType(ReadiumReaderWidget)),
                  same(surfaceState),
                );
                if (const bool.fromEnvironment('CUSTOM_COLORS_CAPTURE') &&
                    manual == null &&
                    textured) {
                  debugPrint('CUSTOM_COLORS_CAPTURE: ${rgb.toRadixString(16)}');
                  await tester.pump(const Duration(seconds: 4));
                }
              }
            }
          }
          final tileBytes = await EbookPresentation.paperTile();
          final codec = await ui.instantiateImageCodec(tileBytes);
          final frame = await codec.getNextFrame();
          final pixels = (await frame.image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          var maximumAlpha = 0;
          for (var offset = 3; offset < pixels.lengthInBytes; offset += 4) {
            final alpha = pixels.getUint8(offset);
            if (alpha > maximumAlpha) maximumAlpha = alpha;
          }
          expect(maximumAlpha, inInclusiveRange(1, 16));
          expect(frame.image.width, 512);
          expect(frame.image.height, 512);
          debugPrint(
            'PAPER_DETAIL_METRICS: width=${frame.image.width} height=${frame.image.height} bytes=${tileBytes.length} alpha=$maximumAlpha',
          );
          frame.image.dispose();
          codec.dispose();
          for (final background in [0xf0e0d0, 0x102030]) {
            await open(
              ReaderLocator(0),
              customBackground: background,
              paperTexture: true,
              publisherStyles: false,
              pageInsets: const EbookPageInsets(
                left: 80,
                top: 64,
                right: 96,
                bottom: 80,
              ),
            );
            await tester.pump(const Duration(milliseconds: 500));
            final backgroundWidget = find.byKey(
              const Key('ebook-full-background'),
            );
            expect(
              tester.getRect(backgroundWidget),
              Rect.fromLTWH(
                0,
                0,
                MediaQuery.sizeOf(tester.element(backgroundWidget)).width,
                MediaQuery.sizeOf(tester.element(backgroundWidget)).height,
              ),
            );
            expect(find.byType(EbookPaperBackground), findsOneWidget);
            final tone = await epubLayout();
            expect(tone['paperDecodeCount'], 1);
            final tileWidth = tone['paperTileWidth'] as num;
            final cssWidth = double.parse(
              (tone['paperBackgroundSize'] as String).split('px').first,
            );
            expect(
              cssWidth * (tone['devicePixelRatio'] as num),
              closeTo(tileWidth, .01),
            );
            if (const bool.fromEnvironment('PAPER_REFINEMENT_CAPTURE')) {
              debugPrint(
                'PAPER_REFINEMENT_CAPTURE: ${background.toRadixString(16)}',
              );
              await tester.pump(const Duration(seconds: 4));
            }
          }
          await open(
            ReaderLocator(0),
            background: ReadingBackground.paper,
            font: 'gentium',
            publisherStyles: false,
          );
          await tester.pump(const Duration(milliseconds: 400));
          await EbookPresentation.trimMemory();
          expect((await epubLayout())['paperEncodedLength'], 0);
          await EbookPresentation.configure(
            animations: false,
            separator: false,
            paperTexture: true,
          );
          final reloaded = await epubLayoutWhen(
            tester,
            (layout) => layout['paperDecodeCount'] == 2,
          );
          expect(reloaded['paperDecodeCount'], 2);
          expect(reloaded['paperEncodedLength'], greaterThan(0));
          if (const bool.fromEnvironment('EPUB_REFINEMENT_CAPTURE')) {
            for (final family in ['baskerville', 'gentium']) {
              await open(
                ReaderLocator(0),
                margins: 1.3,
                font: family,
                publisherStyles: false,
              );
              for (final factor in [1.0, 1.125, 1.25]) {
                await engine.setEPUBPreferences(
                  EPUBPreferences(
                    fontFamily: EbookFont.values
                        .firstWhere((font) => font.id == family)
                        .nativeFamily,
                    fontSize: factor,
                    publisherStyles: false,
                    lineHeight: 1.5,
                    pageMargins: 1.3,
                    backgroundColor: ReadingBackground.sepia.paperColor,
                    textColor: ReadingBackground.sepia.inkColor,
                  ),
                );
                await tester.pump(const Duration(milliseconds: 700));
                final raster = await epubLayout();
                expect(raster['fontsLoaded'], true);
                expect(
                  raster['fontFamily'],
                  contains(
                    EbookFont.values
                        .firstWhere((font) => font.id == family)
                        .nativeFamily!,
                  ),
                );
                expect(raster['visualScale'], 1);
                expect(raster['rootTransform'], 'none');
                expect(raster['bodyTransform'], 'none');
                final nativeRect = tester.getRect(
                  find.byType(ReadiumReaderWidget),
                );
                final ratio = tester.view.devicePixelRatio;
                for (final edge in [
                  nativeRect.left,
                  nativeRect.top,
                  nativeRect.right,
                  nativeRect.bottom,
                ]) {
                  expect(
                    edge * ratio,
                    closeTo((edge * ratio).roundToDouble(), .001),
                  );
                }
                debugPrint(
                  'EPUB_REFINEMENT_METRICS: $family/$factor ${jsonEncode(raster)}',
                );
                debugPrint('EPUB_REFINEMENT_CAPTURE: $family-$factor');
                await tester.pump(const Duration(seconds: 3));
              }
            }
          }

          await tester.pump(const Duration(milliseconds: 900));
          await open(
            ReaderLocator(0),
            margins: 2,
            font: 'gentium',
            publisherStyles: false,
          );
          await tester.pump(const Duration(milliseconds: 400));
          final wideSurface = epubContentBounds(
            tester,
            tester.getRect(nativeSurface),
            await epubLayout(),
          );
          expect(wideSurface.top - screen.top, closeTo(safe.top + 48, 1));
          expect(
            screen.bottom - wideSurface.bottom,
            closeTo(safe.bottom + 48, 1),
          );
          expect(location!.href, contains('chapter2'));
          await open(
            ReaderLocator(0),
            pageInsets: const EbookPageInsets(
              left: 17,
              top: 43,
              right: 29,
              bottom: 61,
            ),
          );
          await tester.pump(const Duration(milliseconds: 900));
          final customSurface = epubContentBounds(
            tester,
            tester.getRect(nativeSurface),
            await epubLayout(),
          );
          expect(customSurface.left - screen.left, closeTo(safe.left + 17, 1));
          expect(customSurface.top - screen.top, closeTo(safe.top + 43, 1));
          expect(
            screen.right - customSurface.right,
            closeTo(safe.right + 29, 1),
          );
          expect(
            screen.bottom - customSurface.bottom,
            closeTo(safe.bottom + 61, 1),
          );
          expect(location!.href, contains('chapter2'));
        }
        if (epub) {
          final results = await engine.searchInPublication('lantern');
          expect(results, isNotEmpty);
        } else {
          await tester.tapAt(tester.getCenter(find.byType(EbookReaderScreen)));
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.byKey(const Key('reader-more')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Search in book'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), 'lantern');
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await until(
            tester,
            () =>
                tester.any(find.textContaining('The lantern lights the path.')),
          );
        }
        if (!epub) {
          Navigator.of(tester.element(find.byType(TextField))).pop();
          await tester.pumpAndSettle();
        }
        // Exercise the production modal above the native publication surface.
        await tester.tap(find.byKey(const Key('reader-details')));
        await tester.pumpAndSettle();
        final details = find.text('Book details');
        expect(details, findsOneWidget);
        expect(find.text(manifest.title), findsWidgets);
        Navigator.of(tester.element(details)).pop();
        await tester.pumpAndSettle();
        final settingsAction = find.byTooltip('Settings');
        if (!tester.any(settingsAction)) {
          await tester.tapAt(tester.getCenter(find.byType(EbookReaderScreen)));
          await until(tester, () => tester.any(settingsAction));
        }
        await tester.tap(settingsAction);
        await tester.pumpAndSettle();
        expect(find.text('Appearance'), findsOneWidget);
        if (epub) {
          await tester.tap(find.text('Appearance'));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('ebook-fontSize')), findsNothing);
          expect(find.byType(EbookFontPicker), findsOneWidget);
        }
        // The live settings sheet has no Close button: system Back closes it.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          find.byType(epub ? ReadiumReaderWidget : PdfViewer),
          findsOneWidget,
        );
        expect(await db.select(db.readingPreferences).get(), isEmpty);
        final bookmarks = EbookBookmarks(
          db,
          manifest.accountId,
          manifest.bookId,
        );
        if (epub && const bool.fromEnvironment('BOOKMARK_NATIVE_GESTURE')) {
          // Host adb performs a real long press and taps the native menu item.
          // Keep fixtures isolated and the application installed during driving.
          await tester.tapAt(tester.getCenter(find.byType(EbookReaderScreen)));
          await tester.pump(const Duration(milliseconds: 300));
          debugPrint('BOOKMARK_SELECTION_READY');
          for (var attempt = 0; attempt < 450; attempt++) {
            await tester.pump(const Duration(milliseconds: 200));
            if ((await bookmarks.read()).isNotEmpty) break;
          }
          final selection = (await bookmarks.read()).single;
          expect(selection.excerpt, isNotEmpty);
          debugPrint('BOOKMARK_ANCHOR ${selection.encode()}');
          final textAnchor = selection.value['text'] as Map;
          expect(textAnchor['before'] ?? textAnchor['after'], isNotNull);
          expect(
            Locator.fromJson(selection.value)!.text?.highlight,
            selection.excerpt,
          );
          await open(ReaderLocator(0), margins: 1.5, font: 'sans-serif');
          await tester.pump(const Duration(milliseconds: 1000));
          expect(
            (await bookmarks.read()).single.bookmarkKey,
            selection.bookmarkKey,
          );
          debugPrint('BOOKMARK_REFLOW_READY');
          await tester.pump(const Duration(seconds: 2));
          await engine.goToLocator(
            Locator(
              href: selection.href,
              type: 'application/xhtml+xml',
              locations: const Locations(progression: .75),
            ),
          );
          await until(
            tester,
            () => (location?.locations?.progression ?? 0) > .5,
          );
        } else if (!epub) {
          final viewer = tester.widget<PdfViewer>(find.byType(PdfViewer));
          final controller = viewer.controller!;
          // The synthetic PDF's second line starts at PDF (40,555).
          final documentRect = controller.calcRectForRectInsidePage(
            pageNumber: 2,
            rect: const PdfRect(42, 570, 67, 550),
          );
          final point = controller.documentToGlobal(documentRect.center)!;
          await tester.longPressAt(point);
          await until(tester, () => tester.any(find.text('Add bookmark')));
          expect(find.byKey(const Key('reader-details')), findsNothing);
          await tester.tap(find.text('Add bookmark'));
          await until(tester, () => tester.any(find.text('Bookmark added')));
          final selection = (await bookmarks.read()).single;
          expect(selection.excerpt, isNotEmpty);
          expect(selection.pdfRectangle, isNotNull);
          final native = Locator.fromJson(selection.value)!;
          expect(
            EbookLocator(Map<String, dynamic>.from(native.toJson()))
                .pdfRectangle,
            selection.pdfRectangle,
          );
          // Dismiss the confirmation so it does not cover reader controls.
          ScaffoldMessenger.of(tester.element(find.byType(PdfViewer)))
              .clearSnackBars();
          await tester.pump(const Duration(milliseconds: 400));
          await controller.goToPage(pageNumber: 3, duration: Duration.zero);
          await until(tester, () => controller.pageNumber == 3);
          final previousZoom = controller.currentZoom;
          await controller.setZoom(
            controller.centerPosition,
            previousZoom * 1.5,
            duration: Duration.zero,
          );
          expect(controller.currentZoom, greaterThan(previousZoom));
          // The selection hides chrome; reveal it after dismissing selection.
          await tester.tapAt(
            tester.getBottomRight(find.byType(PdfViewer)) -
                const Offset(24, 24),
          );
          await tester.pump(const Duration(milliseconds: 400));
        }
        if (epub) {
          tester
                  .widget<ReadiumReaderWidget>(find.byType(ReadiumReaderWidget))
                  .shouldShowControls!
                  .value =
              true;
          await tester.pump(const Duration(milliseconds: 400));
        } else if (!tester.any(find.byKey(const Key('reader-more')))) {
          await tester.tapAt(tester.getCenter(find.byType(EbookReaderScreen)));
          await tester.pump(const Duration(milliseconds: 400));
        }
        await tester.tap(find.byTooltip('Bookmarks'));
        await tester.pumpAndSettle();
        final pdfBookmarkZoom = epub
            ? null
            : tester
                  .widget<PdfViewer>(find.byType(PdfViewer))
                  .controller!
                  .currentZoom;
        final preciseBookmarks = await bookmarks.read();
        final preciseCount = preciseBookmarks.length;
        if (preciseCount > 0) {
          final beforeJump = location?.locations?.progression ?? 0;
          if (epub) debugPrint('BOOKMARK_BEFORE_JUMP $beforeJump');
          await tester.tap(find.text(preciseBookmarks.first.excerpt));
          if (epub) {
            await tester.pump(const Duration(milliseconds: 700));
            debugPrint('BOOKMARK_AFTER_JUMP ${location?.toJson()}');
            await until(
              tester,
              () => (location?.locations?.progression ?? 1) < beforeJump,
            );
            expect(location!.href, contains('chapter2'));
            tester
                    .widget<ReadiumReaderWidget>(
                      find.byType(ReadiumReaderWidget),
                    )
                    .shouldShowControls!
                    .value =
                true;
          } else {
            await until(
              tester,
              () =>
                  tester
                      .widget<PdfViewer>(find.byType(PdfViewer))
                      .controller!
                      .pageNumber ==
                  2,
            );
            final controller = tester
                .widget<PdfViewer>(find.byType(PdfViewer))
                .controller!;
            expect(controller.currentZoom, closeTo(pdfBookmarkZoom!, .001));
            final rect = preciseBookmarks.first.pdfRectangle!;
            final target = controller.calcRectForRectInsidePage(
              pageNumber: 2,
              rect: PdfRect(rect[0], rect[1], rect[2], rect[3]),
            );
            expect(controller.visibleRect.contains(target.center), true);
          }
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.byTooltip('Bookmarks'));
          await tester.pumpAndSettle();
          expect(find.text(preciseBookmarks.first.excerpt), findsOneWidget);
        }
        await tester.tap(find.byTooltip('Add bookmark'));
        await until(
          tester,
          () => tester.any(find.byTooltip('Remove bookmark')),
        );
        expect(
          await EbookBookmarks(db, manifest.accountId, manifest.bookId).read(),
          hasLength(preciseCount + 1),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
        await session.status.cancel();
        await locations.cancel();
        final resume = await store.locator(manifest);
        if (!epub) expect(resume.pageIndex, 1);
        await open(resume);
        expect(await bookmarks.read(), hasLength(preciseCount + 1));
        await until(
          tester,
          () => epub
              ? tester.any(find.byType(ReadiumReaderWidget))
              : tester.any(find.byType(PdfViewer)) &&
                    tester
                        .widget<PdfViewer>(find.byType(PdfViewer))
                        .controller!
                        .isReady &&
                    tester
                            .widget<PdfViewer>(find.byType(PdfViewer))
                            .controller!
                            .pageNumber ==
                        resume.pageIndex + 1,
        );
        if (epub) {
          await tester.pump(const Duration(milliseconds: 800));
          Locator? restored;
          final resumedLocations = engine.onTextLocatorChanged.listen(
            (l) => restored = l,
          );
          await engine.goForward();
          await until(tester, () => restored != null);
          expect(restored!.href, contains('chapter2'));
          await resumedLocations.cancel();
        } else {
          expect(
            tester
                .widget<PdfViewer>(find.byType(PdfViewer))
                .controller!
                .pageNumber,
            2,
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
      },
    );
  }
}
