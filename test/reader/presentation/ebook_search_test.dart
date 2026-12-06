import 'dart:async';

import 'package:flutter_readium/flutter_readium.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/domain/page_source.dart';
import 'package:inkora/reader/presentation/ebook_search_sheet.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final (background, throwsAfterCancel) in [
    (false, false),
    (true, false),
    (true, true),
  ]) {
    testWidgets(
      'search fits keyboard and cancels on ${background ? "background" : "close"} (late error: $throwsAfterCancel)',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        CancellationSignal? signal;
        final result = Completer<List<TextSearchResult>>();
        var requests = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                viewInsets: EdgeInsets.only(bottom: 300),
                textScaler: TextScaler.linear(2),
              ),
              child: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: EbookSearchSheet(
                    search: (query, cancellation) {
                      expect(query, 'lantern');
                      signal = cancellation;
                      requests++;
                      return requests == 1 ? result.future : Future.value([]);
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField), 'lantern');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pump();
        expect(requests, 1);
        expect(tester.takeException(), isNull);
        // Starting another search during the in-flight request is coalesced.
        await tester.tap(find.byTooltip('Search'));
        await tester.pump();
        expect(requests, 1);
        if (background) {
          for (final state in [
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }
        } else {
          await tester.pumpWidget(const SizedBox.shrink());
        }
        expect(signal!.isCancelled, isTrue);
        if (throwsAfterCancel) {
          result.completeError(StateError('Interrupted search'));
        } else {
          result.complete([]);
        }
        await tester.pump();
        expect(find.text('No matches found.'), findsNothing);
        expect(find.text('Search is unavailable for this book.'), findsNothing);
        expect(tester.takeException(), isNull);
        if (background) {
          for (final state in [
            AppLifecycleState.hidden,
            AppLifecycleState.inactive,
            AppLifecycleState.resumed,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }
          await tester.tap(find.byTooltip('Search'));
          await tester.pump();
          expect(requests, 2);
          expect(find.text('No matches found.'), findsOneWidget);
        }
      },
    );
  }

  testWidgets('a new query clears old hits and retry opens its own result', (
    tester,
  ) async {
    final failure = Completer<List<TextSearchResult>>();
    final empty = Completer<List<TextSearchResult>>();
    final first = Locator(href: 'first.xhtml', type: 'application/xhtml+xml');
    final last = Locator(href: 'last.xhtml', type: 'application/xhtml+xml');
    Locator? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selected = await showModalBottomSheet<Locator>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => EbookSearchSheet(
                    search: (query, _) => switch (query) {
                      'first' => Future.value([
                        TextSearchResult(
                          chapterTitle: 'First hit',
                          locator: first,
                        ),
                      ]),
                      'failure' => failure.future,
                      'empty' => empty.future,
                      _ => Future.value([
                        TextSearchResult(
                          chapterTitle: 'Last hit',
                          locator: last,
                        ),
                      ]),
                    },
                  ),
                );
              },
              child: const Text('Open search'),
            ),
          ),
        ),
      ),
    );
    Future<void> submit(String query) async {
      await tester.enterText(find.byType(TextField), query);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
    }

    await tester.tap(find.text('Open search'));
    await tester.pumpAndSettle();
    await submit('first');
    expect(find.text('First hit'), findsOneWidget);
    await submit('failure');
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
    failure.completeError(StateError('Active search failed'));
    await tester.pump();
    expect(find.byType(ListTile), findsNothing);
    expect(find.text('Search is unavailable for this book.'), findsOneWidget);
    await submit('empty');
    empty.complete([]);
    await tester.pump();
    expect(find.text('No matches found.'), findsOneWidget);
    await submit('last');
    await tester.tap(find.text('Last hit'));
    await tester.pumpAndSettle();
    expect(selected, same(last));
  });
}
