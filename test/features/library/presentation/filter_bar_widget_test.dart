import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/widgets/ink_filter_bar.dart';
import 'package:inkora/app/widgets/ink_screen_header.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/catalogue_fakes.dart';
import '../../../support/ui_harness.dart';

void main() {
  for (final (size, scale, locale) in [
    (const Size(390, 844), 1.0, 'en'),
    (const Size(390, 844), 2.0, 'en'),
    (const Size(390, 844), 2.0, 'fr'),
    (const Size(390, 844), 2.0, 'de'),
    (const Size(390, 844), 2.0, 'pl'),
    (const Size(800, 1280), 1.0, 'en'),
    (const Size(1280, 800), 1.0, 'en'),
  ]) {
    testWidgets(
      'browse pages share the Home floating tools, sheet filters and sort at $size/$scale/$locale',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final harness = await UiHarness.create(
          tester,
          preferences: UiPreferences(locale: locale),
          catalogue: [
            entry('library-a', kind: CatalogueKind.library),
            series(
              'Adventure series',
              library: 'library-a',
              genres: ['Adventure'],
            ),
            series('Fantasy series', library: 'library-a', genres: ['Fantasy']),
          ],
        );
        addTearDown(() => harness.close(tester));
        await harness.mount(tester, textScale: scale);
        unawaited(
          harness.container
              .read(routerProvider)
              .push<void>('/catalogue/series'),
        );
        await tester.pumpAndSettle();
        String tr(String text) =>
            AppStrings.of(tester.element(find.byType(InkScreenHeader)))
                .text(text);
        Future<void> tapVisible(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        // No inline toolbar: the pushed page uses Home's floating controls and
        // the header search.
        expect(find.byKey(const Key('catalogue-tools')), findsNothing);
        expect(find.byKey(const Key('catalogue-chips')), findsNothing);
        expect(
          find.descendant(
            of: find.byType(InkScreenHeader),
            matching: find.byKey(const Key('open-search')),
          ),
          findsOneWidget,
        );
        final library = find.byKey(const Key('catalogue-floating-library'));
        final filters = find.byKey(const Key('catalogue-floating-filters'));
        expect(tester.getSize(library), const Size.square(52));
        expect(tester.getSize(filters), const Size.square(52));
        expect(
          tester.widget<Badge>(find.byType(Badge)).isLabelVisible,
          isFalse,
        );

        // Reading status, sort and saved searches live in the Filters panel.
        await tapVisible(filters);
        expect(
          find.byKey(const Key('catalogue-saved-searches')),
          findsOneWidget,
        );
        InkFilterChip chip(String key) =>
            tester.widget<InkFilterChip>(find.byKey(ValueKey(key)));
        expect(chip('reading-filter-any').selected, isTrue);
        for (final status in ['any', 'unread', 'inProgress', 'completed']) {
          expect(
            find.byKey(ValueKey('reading-filter-$status')),
            findsOneWidget,
          );
        }
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('reading-filter-unread')),
            matching: find.text(tr('Unread')),
          ),
          findsOneWidget,
        );
        await tapVisible(find.byKey(const ValueKey('reading-filter-unread')));
        expect(chip('reading-filter-unread').selected, isTrue);
        expect(chip('reading-filter-any').selected, isFalse);
        await tapVisible(find.byKey(const ValueKey('reading-filter-any')));

        final sort = find.byKey(const Key('catalogue-sort'));
        await tapVisible(sort);
        final checked = tester
            .widgetList<CheckedPopupMenuItem<CatalogueSort>>(
              find.byType(CheckedPopupMenuItem<CatalogueSort>),
            )
            .where((item) => item.checked)
            .toList();
        expect(checked, hasLength(1));
        expect(checked.single.value, CatalogueSort.title);
        await tester.tap(
          find.byWidgetPredicate(
            (widget) =>
                widget is CheckedPopupMenuItem<CatalogueSort> &&
                widget.value == CatalogueSort.recentlyUpdated,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: sort, matching: find.text(tr('Updated'))),
          size.width >= 600 || scale <= 1.5 ? findsOneWidget : findsNothing,
        );

        await tapVisible(find.byKey(const ValueKey('filter-genres-Adventure')));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(
          find.text(tr('Show results ({0})').replaceFirst('{0}', '1')),
          findsOneWidget,
        );
        await tapVisible(find.byKey(const Key('filters-apply')));
        expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);
        expect(find.text('Adventure series'), findsWidgets);
        expect(find.text('Fantasy series'), findsNothing);
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }
}
