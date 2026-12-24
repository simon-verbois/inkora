import 'dart:ui' show Tristate, ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/theme/inkora_theme.dart';
import 'package:inkora/features/library/application/cover_providers.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_filters.dart';
import 'package:inkora/features/library/domain/resume_entry.dart';
import 'package:inkora/features/library/presentation/book_cover.dart';
import 'package:inkora/features/library/presentation/catalogue_card.dart';
import 'package:inkora/offline/application/offline_coordinator.dart';
import 'package:inkora/offline/data/download_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/catalogue_fakes.dart';

Future<void> _pump(
  WidgetTester tester,
  Size size,
  Widget child, {
  Set<String> downloaded = const {},
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        coverRepositoryProvider.overrideWith((ref) async => null),
        downloadedIdentitiesProvider.overrideWith(
          (ref) => Stream.value(downloaded),
        ),
        downloadsProvider.overrideWith(
          (ref) => Stream.value(const <DownloadJob>[]),
        ),
        offlineCoordinatorProvider.overrideWith((ref) async => null),
      ],
      child: MaterialApp(
        theme: InkoraTheme.dark(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 140, height: 300, child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a series cover opens details directly with no extra actions', (
    tester,
  ) async {
    var opened = false;
    await _pump(
      tester,
      const Size(390, 844),
      InkCoverTile(
        item: entry('series-a', kind: CatalogueKind.series),
        overlay: true,
        onOpen: (_) => opened = true,
      ),
    );
    final cover = tester.getCenter(find.byType(BookCover));
    await tester.longPressAt(cover);
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((widget) => widget is PopupMenuItem),
      findsNothing,
    );
    await tester.tapAt(cover);
    expect(opened, isTrue);
  });

  testWidgets('overlay progress has two rounded segments with a visible gap', (
    tester,
  ) async {
    final book = entry('book-a', number: 1);
    await _pump(
      tester,
      const Size(320, 640),
      InkCoverTile(
        item: book,
        overlay: true,
        resume: ResumeEntry(
          item: book,
          seriesTitle: 'Moonlit District',
          pageIndex: 0,
          pageCount: 400,
          fraction: 0,
        ),
      ),
    );
    final bar = find.byKey(const Key('cover-progress'));
    final barRect = tester.getRect(bar);
    final segments = find.descendant(
      of: bar,
      matching: find.byType(DecoratedBox),
    );
    expect(segments, findsNWidgets(2));
    final read = tester.getRect(segments.first);
    final remaining = tester.getRect(segments.last);
    expect(read.width, 6);
    expect(read.height, 6);
    expect(read.left, barRect.left);
    expect(remaining.right, barRect.right);
    expect(remaining.left - read.right, 4);
    // The bar is clipped by the card's rounded corners instead of poking out.
    expect(
      find.ancestor(
        of: bar,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is ClipRRect && widget.borderRadius == InkRadius.medium,
        ),
      ),
      findsOneWidget,
    );
    for (final segment in tester.widgetList<DecoratedBox>(segments)) {
      expect(
        (segment.decoration as BoxDecoration).borderRadius,
        InkRadius.round,
      );
    }
  });

  testWidgets(
    'press feedback paints only the cover and captions remain tappable',
    (tester) async {
      const capture = Key('capture');
      var opened = 0;
      await _pump(
        tester,
        const Size(390, 844),
        RepaintBoundary(
          key: capture,
          child: InkCoverTile(
            item: const CatalogueItem(
              kind: CatalogueKind.book,
              id: 'press',
              title: 'Caption',
              pageCount: 20,
            ),
            onOpen: (_) => opened++,
          ),
        ),
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(capture),
      );
      Future<List<int>> pixels() async {
        final image = await boundary.toImage(pixelRatio: 1);
        final data = await image.toByteData(format: ImageByteFormat.rawRgba);
        final result = data!.buffer.asUint8List().toList();
        image.dispose();
        return result;
      }

      final before = await tester.runAsync(pixels);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(BookCover)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      final during = await tester.runAsync(pixels);
      final coverBottom =
          tester.getBottomLeft(find.byType(BookCover)).dy -
          tester.getTopLeft(find.byKey(capture)).dy;
      final captionOffset = coverBottom.ceil() * 140 * 4;
      expect(during!.sublist(captionOffset), before!.sublist(captionOffset));
      expect(
        during.sublist(0, captionOffset),
        isNot(before.sublist(0, captionOffset)),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(opened, 1);
      await tester.tap(find.text('Caption'));
      await tester.pumpAndSettle();
      expect(opened, 2);
    },
  );

  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets('cover badges and one combined label at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      final volume = CatalogueItem(
        kind: CatalogueKind.book,
        id: 'b1',
        title: 'Moonlit District 1',
        seriesId: 's',
        number: 1,
        pageCount: 20,
        readingStatus: ReadingStatus.completed,
      );
      await _pump(
        tester,
        size,
        InkCoverTile(item: volume),
        downloaded: {'book:b1'},
      );
      expect(find.byKey(const ValueKey('cover-volume-b1')), findsNothing);
      // A finished book is darkened, not badged.
      expect(find.byKey(const Key('cover-completed')), findsNothing);
      expect(find.text('Completed'), findsNothing);
      expect(find.byKey(const Key('cover-offline')), findsOneWidget);
      expect(find.text('Ready offline'), findsNothing, reason: 'icon only');
      expect(find.byKey(const Key('cover-unavailable')), findsNothing);
      // The former per-cover overflow button is gone.
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      final node = tester.getSemantics(find.byType(InkCoverTile));
      expect(node.label, 'Moonlit District 1, 20 pages, Read, Ready offline');
      expect(node.flagsCollection.isButton, isTrue);
      expect(
        node.getSemanticsData().customSemanticsActionIds,
        isNotEmpty,
        reason: 'menu entries are reachable without a long press',
      );
      // Long press lists the secondary actions; removal is offered.
      await tester.longPress(find.byType(InkCoverTile));
      await tester.pumpAndSettle();
      expect(find.text('Read book'), findsOneWidget);
      expect(find.text('Remove download'), findsOneWidget);
      await tester.tap(find.text('Remove download'));
      await tester.pumpAndSettle();
      expect(find.text('Remove this download?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ink-confirm-cancel')));
      await tester.pumpAndSettle();
      semantics.dispose();
    });

    testWidgets('resume progress bar and unavailable badge at $size', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final resume = ResumeEntry(
        item: entry('book-a', number: 3),
        seriesTitle: 'Moonlit District',
        pageIndex: 45,
        pageCount: 100,
        fraction: 0,
      );
      await _pump(
        tester,
        size,
        InkCoverTile(
          item: const CatalogueItem(
            kind: CatalogueKind.series,
            id: 'series-a',
            title: 'Moonlit District',
          ),
          resume: resume,
          onOpen: (_) {},
        ),
      );
      expect(
        find.byKey(const Key('cover-in-progress')),
        findsNothing,
        reason: 'Continue reading cards show the progress bar, not a mark',
      );
      expect(find.text('In progress'), findsNothing);
      expect(find.text('book-a · 45 %'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('cover-progress')),
            )
            .value,
        .45,
      );
      expect(
        tester.getSemantics(find.byType(InkCoverTile)).label,
        'Moonlit District, book-a · 45 %, In progress',
      );
      await tester.longPress(find.byType(InkCoverTile));
      await tester.pumpAndSettle();
      expect(find.text('Continue reading'), findsOneWidget);
      expect(find.text('View details'), findsOneWidget);
      await tester.tapAt(const Offset(5, 700));
      await tester.pumpAndSettle();

      await _pump(
        tester,
        size,
        InkCoverTile(
          item: entry('gone', available: false, kind: CatalogueKind.series),
        ),
      );
      expect(find.byKey(const Key('cover-unavailable')), findsOneWidget);
      expect(find.text('Item unavailable'), findsNothing, reason: 'icon only');
      expect(
        tester
            .getSemantics(find.byType(InkCoverTile))
            .flagsCollection
            .isEnabled,
        Tristate.isFalse,
      );
      semantics.dispose();
    });
  }

  testWidgets('thumbnail corner encodes reading and download independently', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    const unread = Key('cover-unread');
    const offline = Key('cover-offline');
    const book = CatalogueItem(
      kind: CatalogueKind.book,
      id: 'b1',
      title: 'Moonlit District',
    );
    await _pump(
      tester,
      const Size(390, 844),
      const Row(
        children: [
          BookCover(item: book, width: 32),
          BookCover(
            item: book,
            width: 32,
            muted: true,
            readingStatus: ReadingStatus.completed,
            downloaded: true,
          ),
          BookCover(
            item: book,
            width: 32,
            readingStatus: ReadingStatus.completed,
          ),
        ],
      ),
    );
    final covers = find.byType(BookCover);
    for (var i = 0; i < 3; i++) {
      final cover = covers.at(i);
      final artwork = find.descendant(
        of: cover,
        matching: find.byType(ClipRRect),
      );
      expect(tester.getRect(artwork), tester.getRect(cover));
      expect(tester.widget<ClipRRect>(artwork).borderRadius, InkRadius.small);
    }
    final first = tester.getRect(covers.at(0));
    final badge = tester.getRect(find.byKey(unread));
    // The unread flag sits flush in the cover's top-right corner.
    expect(badge.top, first.top);
    expect(badge.right, first.right);
    expect(find.bySemanticsLabel('Unread'), findsOneWidget);
    expect(find.text('Unread'), findsNothing);
    expect(find.bySemanticsLabel('Ready offline'), findsOneWidget);
    expect(find.byKey(offline), findsOneWidget);
    expect(find.byKey(const Key('cover-completed')), findsNothing);
    expect(find.bySemanticsLabel('Completed'), findsNothing);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('shelf announces skeleton loading once', (tester) async {
    await _pump(
      tester,
      const Size(390, 844),
      Builder(builder: (context) => coverSkeletonBuilder(context, 0)),
    );
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    expect(find.byType(CoverTileSkeleton), findsOneWidget);
  });
}
