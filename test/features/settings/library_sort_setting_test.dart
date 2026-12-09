import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/settings/application/ui_preferences_provider.dart';
import 'package:inkora/features/settings/data/settings_transfer.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/features/settings/presentation/library_sort_setting.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/ui_harness.dart';

void main() {
  group('default catalogue sort preference', () {
    test('is A to Z, survives JSON and ignores unusable values', () {
      expect(const UiPreferences().defaultCatalogueSort, CatalogueSort.title);
      for (final sort in UiPreferences.catalogueSortChoices) {
        final restored = UiPreferences.fromJson(
          UiPreferences(defaultCatalogueSort: sort).toJson(),
        );
        expect(restored.defaultCatalogueSort, sort);
      }
      // A book-number sort only exists inside a series; unknown names and
      // older files without the key fall back to A to Z.
      for (final value in ['sequence', 'bogus', 3, null]) {
        expect(
          UiPreferences.fromJson({'defaultCatalogueSort': value})
              .defaultCatalogueSort,
          CatalogueSort.title,
        );
      }
      expect(
        UiPreferences.fromJson({}).defaultCatalogueSort,
        CatalogueSort.title,
      );
    });

    test('follows the settings backup and its validation', () {
      Map<String, Object?> backup(Object? sort) => {
        'format': 'inkora-settings',
        'version': 1,
        'portable': true,
        'ui': {'defaultCatalogueSort': sort},
        'preferences': <Object?>[],
        'bookmarks': <Object?>[],
      };
      final checked = SettingsTransfer.validate(backup('recentlyUpdated'));
      expect((checked['ui'] as Map)['defaultCatalogueSort'], 'recentlyUpdated');
      expect(
        (SettingsTransfer.validate(backup('nonsense'))['ui']
            as Map)['defaultCatalogueSort'],
        'title',
      );
    });
  });

  testWidgets('Library display offers a default sort and saves the choice', (
    tester,
  ) async {
    final harness = await UiHarness.create(tester);
    await harness.mount(tester);
    harness.container.read(routerProvider).go('/settings/library-display');
    await tester.pumpAndSettle();
    final setting = find.byKey(const Key('default-catalogue-sort'));
    expect(find.byType(LibrarySortSetting), findsOneWidget);
    expect(find.text('Default sort'), findsOneWidget);
    await tester.ensureVisible(setting);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: setting, matching: find.text('Title A–Z')),
      findsOneWidget,
    );
    await tester.tap(setting);
    await tester.pumpAndSettle();
    // Book number is for series pages only: not offered here.
    expect(find.text('Book number'), findsNothing);
    await tester.tap(find.text('Recently updated').last);
    await tester.pumpAndSettle();
    final store = await tester.runAsync(
      () => harness.container.read(uiPreferencesStoreProvider),
    );
    final saved = await tester.runAsync(() => store!.watch().first);
    expect(saved!.defaultCatalogueSort, CatalogueSort.recentlyUpdated);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });
}
