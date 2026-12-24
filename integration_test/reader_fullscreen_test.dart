import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/widgets/ink_surface.dart';
import 'package:inkora/reader/application/reader_providers.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/domain/gesture_zones.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_chrome.dart';
import 'package:inkora/reader/presentation/reader_screen.dart';
import 'package:inkora/reader/presentation/reader_system_ui.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/reader_fakes.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  for (final showSystemBars in [false, true]) {
    testWidgets(
      'native reader overlay preserves the system bars preference ($showSystemBars)',
      (tester) async {
        final manifest = readerManifest();
        final container = ProviderContainer(
          overrides: [
            openReaderProvider(manifest.bookId).overrideWith(
              (ref) async =>
                  OpenReader(manifest, FixturePageSource(), ReaderLocator(0)),
            ),
            readingSettingsProvider(manifest.bookId).overrideWith(
              (ref) => Stream.value(
                const ReadingSettings(mode: ReadingMode.webtoon),
              ),
            ),
            readerRepositoryProvider.overrideWith((ref) async => null),
          ],
        );
        Future<void> settleBars() async {
          await tester.pumpAndSettle();
          await Future<void>.delayed(const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
        }

        Future<void> expectBars({bool? visible}) async {
          expect(
            await ReaderSystemUi.channel.invokeMethod<bool>('statusBarVisible'),
            visible ?? showSystemBars,
          );
          expect(
            await ReaderSystemUi.channel.invokeMethod<bool>(
              'navigationBarVisible',
            ),
            visible ?? showSystemBars,
          );
        }

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: ReaderScreen(
                bookId: manifest.bookId,
                gestureZones: GestureZones(showSystemBars: showSystemBars),
              ),
            ),
          ),
        );
        await settleBars();
        expect(find.byType(AppBar), findsNothing);
        await expectBars();
        await tester.tapAt(tester.getCenter(find.byType(ReaderScreen)));
        await settleBars();
        expect(find.byTooltip('Settings'), findsOneWidget);
        final topSurface = find.descendant(
          of: find.byType(ReaderTopBar),
          matching: find.byType(InkOverlaySurface),
        );
        final topInset = MediaQuery.paddingOf(
          tester.element(find.byType(ReaderScreen)),
        ).top;
        expect(topInset, greaterThan(0));
        expect(tester.getTopLeft(topSurface).dy, closeTo(topInset + 8, 1));
        expect(find.byKey(const Key('reader-page-slider')), findsOneWidget);
        await expectBars();
        await tester.tapAt(tester.getCenter(find.byType(ReaderScreen)));
        await settleBars();
        expect(find.byType(AppBar), findsNothing);
        await expectBars();
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: Text('Reader closed'))),
        );
        await settleBars();
        await expectBars(visible: true);
        container.dispose();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
