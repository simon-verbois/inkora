import 'package:flutter/material.dart' hide SwitchListTile;
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/info_card.dart';
import 'package:inkora/features/settings/application/ui_preferences_provider.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:material_ui/material_ui.dart' show SwitchListTile;

import '../../support/ui_harness.dart';

Future<UiHarness> _open(
  WidgetTester tester, {
  UiPreferences preferences = const UiPreferences(),
  double textScale = 1,
}) async {
  final harness = await UiHarness.create(tester, preferences: preferences);
  addTearDown(() => harness.close(tester));
  await harness.mount(tester, textScale: textScale);
  harness.container.read(routerProvider).go('/settings/library-display');
  await tester.pumpAndSettle();
  return harness;
}

Future<void> _reveal(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

InfoCardConfig _saved(UiHarness harness, CatalogueKind kind) {
  final preferences = harness.container
      .read(uiPreferencesProvider)
      .requireValue;
  return kind == CatalogueKind.book
      ? preferences.bookInfoCard
      : preferences.seriesInfoCard;
}

void main() {
  for (final locale in AppStrings.supportedLocales) {
    testWidgets(
      'both card editors fit at 320 dp and 200% in ${locale.languageCode}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final harness = await _open(
          tester,
          preferences: UiPreferences(locale: locale.languageCode),
          textScale: 2,
        );
        for (final key in [
          'info-template-series',
          'info-cell-series-0',
          'info-template-book',
          'info-cell-book-2',
        ]) {
          final target = find.byKey(ValueKey(key));
          await _reveal(tester, target);
          expect(target, findsOneWidget, reason: key);
        }
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }

  testWidgets('choosing what a cell shows is saved for that page only', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await _open(tester);
    final cell = find.byKey(const ValueKey('info-cell-book-1'));
    await _reveal(tester, cell);
    await tester.tap(cell);
    await tester.pumpAndSettle();
    // The book page offers its own facts, not the series' book count.
    expect(find.byKey(const ValueKey('info-fact-isbn')), findsOneWidget);
    expect(find.byKey(const ValueKey('info-fact-bookCount')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('info-fact-language')));
    await tester.pumpAndSettle();
    expect(_saved(harness, CatalogueKind.book).facts, [
      InfoFact.publisher,
      InfoFact.language,
      InfoFact.websites,
    ]);
    expect(_saved(harness, CatalogueKind.series), InfoCardConfig.series);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  testWidgets('a cell can be emptied and the template changed', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await _open(tester);
    final cell = find.byKey(const ValueKey('info-cell-series-0'));
    await _reveal(tester, cell);
    await tester.tap(cell);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('info-fact-bookCount')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('info-fact-none')));
    await tester.pumpAndSettle();
    expect(_saved(harness, CatalogueKind.series).facts.first, InfoFact.none);

    final template = find.byKey(const ValueKey('info-template-series'));
    await _reveal(tester, template);
    await tester.tap(template);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Four tiles').last);
    await tester.pumpAndSettle();
    final series = _saved(harness, CatalogueKind.series);
    expect(series.template, InfoTemplate.grid);
    expect(series.facts, [
      InfoFact.none,
      InfoFact.publisher,
      InfoFact.websites,
      InfoFact.none,
    ]);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  testWidgets('genres and the whole card can be hidden per page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await _open(tester);
    final genres = find.byKey(const ValueKey('info-genres-book'));
    await _reveal(tester, genres);
    expect(tester.widget<SwitchListTile>(genres).value, isTrue);
    await tester.tap(genres);
    await tester.pumpAndSettle();
    expect(_saved(harness, CatalogueKind.book).genres, isFalse);
    expect(_saved(harness, CatalogueKind.series).genres, isTrue);

    final template = find.byKey(const ValueKey('info-template-series'));
    await _reveal(tester, template);
    await tester.tap(template);
    await tester.pumpAndSettle();
    await tester.tap(find.text('No card').last);
    await tester.pumpAndSettle();
    final series = _saved(harness, CatalogueKind.series);
    expect(series.template, InfoTemplate.hidden);
    expect(series.facts, isEmpty);
    expect(find.byKey(const ValueKey('info-cell-series-0')), findsNothing);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });
}
