import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/images/image_enhancement.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/settings/data/ui_preferences_store.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';

void main() {
  test('legacy navigation style is ignored when restoring appearance', () {
    final preferences = UiPreferences.fromJson({
      'floatingNavigation': true,
      'locale': 'fr',
    });
    expect(preferences.locale, 'fr');
    expect(preferences.toJson(), isNot(contains('floatingNavigation')));
  });

  test('catalogue layout JSON preserves explicit list preference and rejects malformed values', () {
    for (final value in [null, 'true', 1, false]) {
      expect(
        UiPreferences.fromJson({'catalogueListView': value}).catalogueListView,
        isFalse,
      );
    }
    final saved = const UiPreferences().copyWith(catalogueListView: true);
    expect(UiPreferences.fromJson(saved.toJson()).catalogueListView, isTrue);
    expect(saved.copyWith(homePortraitColumns: 4).catalogueListView, isTrue);
  });
  test(
    'system theme defaults validate families and retain legacy fixed themes',
    () {
      for (final invalid in [null, 'unknown', 'system', 42]) {
        final value = UiPreferences.fromJson({
          'appearance': 'ocean',
          'systemLightTheme': invalid,
          'systemDarkTheme': invalid,
        });
        expect(value.appearance, AppAppearance.ocean);
        expect(value.lightTheme, AppAppearance.light);
        expect(value.darkTheme, AppAppearance.inkora);
      }
      final invalid = UiPreferences.fromJson({
        'systemLightTheme': 'plum',
        'systemDarkTheme': 'pearl',
      });
      expect(invalid.lightTheme, AppAppearance.light);
      expect(invalid.darkTheme, AppAppearance.inkora);
      for (final light in AppAppearance.values.where((a) => a.isLight)) {
        for (final dark in AppAppearance.values.where((a) => a.isDark)) {
          final original = UiPreferences(
            systemLightTheme: light,
            systemDarkTheme: dark,
            locale: 'fr',
          );
          final roundTrip = UiPreferences.fromJson(
            original
                .copyWith(homePortraitColumns: 4, homeLandscapeColumns: 7)
                .toJson(),
          );
          expect(roundTrip.lightTheme, light);
          expect(roundTrip.darkTheme, dark);
          expect(roundTrip.appearance, AppAppearance.system);
          expect(roundTrip.locale, 'fr');
          expect(roundTrip.homePortraitColumns, 4);
          expect(roundTrip.homeLandscapeColumns, 7);
        }
      }
    },
  );

  test('Home counts default to 2/6 and legacy opacity is retired', () {
    const fresh = UiPreferences();
    expect(fresh.homePortraitColumns, 2);
    expect(fresh.homeLandscapeColumns, 6);
    expect(fresh.imageEnhancement, ImageEnhancement.balanced);
    final old = UiPreferences.fromJson({
      'panelOpacity': .88,
      'imageEnhancement': 'off',
    });
    expect(old.imageEnhancement, ImageEnhancement.off);
    expect(old.toJson(), isNot(contains('panelOpacity')));
    expect(old.toJson(), isNot(contains('density')));
  });

  test('legacy density migrates once to independent Home counts', () {
    final compact = UiPreferences.fromJson({'density': 'compact'});
    expect(compact.homePortraitColumns, 4);
    expect(compact.homeLandscapeColumns, 7);
    expect(compact.toJson(), isNot(contains('density')));
    final explicit = UiPreferences.fromJson({
      'density': 'compact',
      'homePortraitColumns': 2,
      'homeLandscapeColumns': 5,
    });
    expect(explicit.homePortraitColumns, 2);
    expect(explicit.homeLandscapeColumns, 5);
    expect(explicit.homeColumnsFor(599, 800), 2);
    expect(explicit.homeColumnsFor(600, 400), 5);
  });

  test('malformed Home counts fall back to supported values', () {
    for (final value in [null, '4', 3.5, 0, 1, 5, double.nan]) {
      expect(
        UiPreferences.fromJson({'homePortraitColumns': value})
            .homePortraitColumns,
        2,
      );
    }
    for (final value in [null, '7', 6.5, 0, 4, 8, double.infinity]) {
      expect(
        UiPreferences.fromJson({'homeLandscapeColumns': value})
            .homeLandscapeColumns,
        6,
      );
    }
  });
  test(
    'discovery writes do not re-emit unchanged appearance preferences',
    () async {
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final store = UiPreferencesStore(database);
      await store.save(const UiPreferences(appearance: AppAppearance.light));
      final appearances = <AppAppearance>[];
      final first = Completer<void>();
      final changed = Completer<void>();
      final subscription = store.watch().listen((value) {
        appearances.add(value.appearance);
        if (!first.isCompleted) first.complete();
        if (value.appearance == AppAppearance.dark && !changed.isCompleted) {
          changed.complete();
        }
      });
      addTearDown(subscription.cancel);
      await first.future;
      await database
          .into(database.appPreferences)
          .insert(
            AppPreferencesCompanion.insert(
              key: 'discovery:account',
              payload: '{}',
            ),
          );
      // Wait for a real table notification so the unchanged UI query also runs.
      await database
          .select(database.appPreferences)
          .watch()
          .firstWhere(
            (rows) => rows.any((row) => row.key == 'discovery:account'),
          );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(appearances, [AppAppearance.light]);
      await store.save(const UiPreferences(appearance: AppAppearance.dark));
      await changed.future;
      expect(appearances, [AppAppearance.light, AppAppearance.dark]);
    },
  );
  test('appearance persists across reopen and v4 upgrade preserves existing records', () async {
    final directory = await Directory.systemTemp.createTemp(
      'inkora-ui-migration-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/metadata.sqlite');
    var database = AppDatabase(NativeDatabase(file));
    await database
        .into(database.serverProfiles)
        .insert(
          ServerProfilesCompanion.insert(
            id: 'existing',
            displayName: 'Personal',
            baseUrl: 'https://example.test/',
          ),
        );
    await database.customStatement(
      "INSERT INTO reader_positions (account_id,book_id,revision,page_index,fraction) VALUES ('account', 'book', 'revision', 2, 0.5)",
    );
    await database.customStatement('DROP TABLE app_preferences');
    await database.customStatement('DROP TABLE resume_snapshots');
    await database.customStatement('DROP INDEX catalogue_document_books');
    await database.customStatement(
      'ALTER TABLE catalogue_entries DROP COLUMN descriptive_metadata',
    );
    await database.customStatement('PRAGMA user_version=4');
    await database.close();
    database = AppDatabase(NativeDatabase(file));
    final store = UiPreferencesStore(database);
    expect((await store.watch().first).appearance, AppAppearance.system);
    expect(
      (await database.select(database.serverProfiles).getSingle()).id,
      'existing',
    );
    expect(
      (await database.select(database.readerPositions).getSingle()).fraction,
      .5,
    );
    await store.save(
      const UiPreferences(
        appearance: AppAppearance.amoled,
        homePortraitColumns: 4,
        homeLandscapeColumns: 7,
        catalogueListView: true,
        textScale: 1.3,
        reduceMotion: true,
        imageEnhancement: ImageEnhancement.balanced,
        imageEnhancementMethod: ImageEnhancementMethod.edgeAdaptive,
      ),
    );
    await database.close();
    database = AppDatabase(NativeDatabase(file));
    try {
      final restored = await UiPreferencesStore(database).watch().first;
      expect(restored.appearance, AppAppearance.amoled);
      expect(restored.homePortraitColumns, 4);
      expect(restored.homeLandscapeColumns, 7);
      expect(restored.catalogueListView, isTrue);
      expect(restored.textScale, 1.3);
      expect(restored.reduceMotion, isTrue);
      expect(restored.copyWith(locale: 'fr').homePortraitColumns, 4);
      expect(restored.imageEnhancement, ImageEnhancement.balanced);
      expect(
        restored.copyWith(locale: 'fr').imageEnhancement,
        ImageEnhancement.balanced,
      );
      expect(
        restored.copyWith(locale: 'fr').imageEnhancementMethod,
        ImageEnhancementMethod.edgeAdaptive,
      );
    } finally {
      await database.close();
    }
  });

  test(
    'corrupt and future preference fields fall back to usable defaults',
    () async {
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await database
          .into(database.appPreferences)
          .insert(AppPreferencesCompanion.insert(key: 'ui', payload: 'broken'));
      final store = UiPreferencesStore(database);
      expect((await store.watch().first).appearance, AppAppearance.system);
      final preferences = UiPreferences.fromJson({
        'appearance': 'future-theme',
        'textScale': 20,
        'imageEnhancement': 'future-enhancement',
        'imageEnhancementMethod': 'future-method',
      });
      expect(preferences.textScale, 1);
      expect(preferences.appearance, AppAppearance.system);
      expect(preferences.imageEnhancement, ImageEnhancement.balanced);
      expect(
        preferences.imageEnhancementMethod,
        ImageEnhancementMethod.standard,
      );
      expect(
        UiPreferences.fromJson({}).imageEnhancement,
        ImageEnhancement.balanced,
      );
      expect(
        UiPreferences.fromJson({}).imageEnhancementMethod,
        ImageEnhancementMethod.standard,
      );
    },
  );
}
