import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/theme/inkora_theme.dart';
import 'package:inkora/features/library/application/cover_providers.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_filters.dart';
import 'package:inkora/features/library/presentation/book_cover.dart';
import 'package:inkora/offline/application/offline_coordinator.dart';
import 'package:inkora/offline/data/download_store.dart';
import 'package:material_ui/material_ui.dart';

const _book = CatalogueItem(
  kind: CatalogueKind.book,
  id: 'b1',
  title: 'Moonlit District',
);

Future<void> _pump(WidgetTester tester, List<Widget> covers) async {
  tester.view.physicalSize = const Size(700, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        coverRepositoryProvider.overrideWith((ref) async => null),
        downloadedIdentitiesProvider.overrideWith(
          (ref) => Stream.value(const <String>{}),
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
            child: Wrap(spacing: 12, children: covers),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final width in [32.0, 60.0, 140.0]) {
    testWidgets('marks are icon-only discs inside the cover at $width dp', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, [
        for (final status in [
          ReadingStatus.unread,
          ReadingStatus.inProgress,
          ReadingStatus.completed,
        ])
          SizedBox(
            width: width,
            height: width / .7,
            child: BookCover(
              item: _book,
              width: width,
              readingStatus: status,
              downloaded: status == ReadingStatus.completed,
            ),
          ),
      ]);
      for (final key in const [
        'cover-unread',
        'cover-in-progress',
        'cover-completed',
        'cover-offline',
      ]) {
        final mark = find.byKey(Key(key));
        expect(mark, findsOneWidget, reason: key);
        final cover = tester.getRect(
          find.ancestor(of: mark, matching: find.byType(BookCover)),
        );
        final box = tester.getRect(mark);
        expect(cover.contains(box.topLeft), isTrue, reason: key);
        expect(cover.contains(box.bottomRight), isTrue, reason: key);
        expect(
          tester.widget<DecoratedBox>(mark).decoration,
          isA<BoxDecoration>().having(
            (decoration) => decoration.shape,
            'shape',
            BoxShape.circle,
          ),
        );
      }
      for (final text in const [
        'Unread',
        'In progress',
        'Completed',
        'Ready offline',
      ]) {
        expect(find.text(text), findsNothing, reason: 'icon only: $text');
        if (width >= 60) {
          expect(find.bySemanticsLabel(text), findsOneWidget);
        }
      }
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('hiding the reading mark keeps the offline mark', (tester) async {
    await _pump(tester, const [
      SizedBox(
        width: 140,
        height: 200,
        child: BookCover(
          item: _book,
          width: 140,
          readingStatus: ReadingStatus.inProgress,
          downloaded: true,
          showReadingStatus: false,
        ),
      ),
      SizedBox(
        width: 140,
        height: 200,
        child: BookCover(
          item: _book,
          width: 140,
          readingStatus: ReadingStatus.inProgress,
          showReadingStatus: false,
        ),
      ),
    ]);
    expect(find.byKey(const Key('cover-offline')), findsOneWidget);
    expect(find.byKey(const Key('cover-in-progress')), findsNothing);
    expect(find.byKey(const Key('cover-unread')), findsNothing);
    expect(find.byKey(const Key('cover-completed')), findsNothing);
  });
}
