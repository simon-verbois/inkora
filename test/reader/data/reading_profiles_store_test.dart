import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/reader/data/reader_store.dart';
import 'package:inkora/reader/domain/reading_profiles.dart';
import 'package:inkora/reader/domain/reading_settings.dart';

import '../../support/reader_fakes.dart';

void main() {
  late AppDatabase database;
  late ReaderStore store;
  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    store = ReaderStore(database, 'reader-account');
  });
  tearDown(() => database.close());

  group('built-in profiles', () {
    test('cover the four reading modes with their optimised defaults', () {
      expect(
        ReadingProfile.builtInProfiles.map((profile) => profile.mode),
        unorderedEquals(ReadingMode.values),
      );
      expect(ReadingProfile.builtInProfiles.every((p) => p.builtIn), isTrue);
      final manga = ReadingSettings.resolve([
        ReadingProfile.forMode(ReadingMode.manga).overrides,
      ]);
      expect(manga.direction, ReadingDirection.rightToLeft);
      expect(manga.fit, ReadingFit.content);
      final webtoon = ReadingSettings.resolve([
        ReadingProfile.forMode(ReadingMode.webtoon).overrides,
      ]);
      expect(webtoon.fit, ReadingFit.comfort);
      expect(
        ReadingProfile.builtInById('builtin-ebook')?.mode,
        ReadingMode.ebook,
      );
      expect(ReadingProfile.builtInById('p-custom'), isNull);
    });

    test('cannot be saved, renamed or deleted', () async {
      expect(
        () => store.saveOverrides(
          SettingsScope.profile,
          'builtin-manga',
          const ReadingOverrides(mode: ReadingMode.manga, profileName: 'Manga'),
        ),
        throwsArgumentError,
      );
      expect(() => store.deleteProfile('builtin-manga'), throwsArgumentError);
      expect(
        () => store.renameProfile('builtin-manga', 'Mine'),
        throwsArgumentError,
      );
      expect(await store.customProfiles().first, isEmpty);
    });
  });

  group('custom profiles', () {
    test(
      'are created from a profile, listed by name and kept per account',
      () async {
        final night = await store.createProfile(
          '  night manga ',
          from: ReadingProfile.forMode(ReadingMode.manga).overrides,
        );
        final bright = await store.createProfile('Bright');
        expect(night.name, 'night manga');
        expect(ReadingProfile.isBuiltInId(night.id), isFalse);
        expect(night.id, isNot(bright.id));
        final profiles = await store.customProfiles().first;
        expect(profiles.map((p) => p.name), ['Bright', 'night manga']);
        expect(profiles.last.mode, ReadingMode.manga);
        expect(
          await ReaderStore(database, 'other').customProfiles().first,
          isEmpty,
        );
      },
    );

    test('reject empty and overlong names', () async {
      expect(() => store.createProfile('  '), throwsArgumentError);
      expect(
        () => store.createProfile('x' * (ReadingProfile.maxNameLength + 1)),
        throwsArgumentError,
      );
      expect(await store.customProfiles().first, isEmpty);
    });

    test('rename keeps the settings', () async {
      final profile = await store.createProfile(
        'Old',
        from: const ReadingOverrides(
          mode: ReadingMode.webtoon,
          background: ReadingBackground.sepia,
        ),
      );
      await store.renameProfile(profile.id, 'New');
      final stored = (await store.customProfiles().first).single;
      expect(stored.name, 'New');
      expect(stored.overrides.background, ReadingBackground.sepia);
      expect(
        () => store.renameProfile('p-missing', 'Anything'),
        throwsArgumentError,
      );
    });

    test('profile names and bindings stay on their own scope', () async {
      await expectLater(
        store.saveOverrides(
          SettingsScope.library,
          'library',
          const ReadingOverrides(profileName: 'Wrong'),
        ),
        throwsArgumentError,
      );
      await expectLater(
        store.saveOverrides(
          SettingsScope.series,
          'series',
          const ReadingOverrides(profileId: 'builtin-manga'),
        ),
        throwsArgumentError,
      );
      await expectLater(
        store.saveOverrides(
          SettingsScope.profile,
          'p-unnamed',
          const ReadingOverrides(mode: ReadingMode.manga),
        ),
        throwsArgumentError,
      );
    });
  });

  group('library profiles', () {
    final manifest = readerManifest();

    test(
      'a built-in profile sets the mode of every book in the library',
      () async {
        expect((await store.settings(manifest).first).mode, ReadingMode.comics);
        await store.assignProfile('library', 'builtin-manga');
        final settings = await store.settings(manifest).first;
        expect(settings.mode, ReadingMode.manga);
        expect(settings.direction, ReadingDirection.rightToLeft);
        expect(
          (await store.overrides(SettingsScope.library, 'library')).profileId,
          'builtin-manga',
        );
      },
    );

    test(
      'layers sit between global, library, series and book settings',
      () async {
        await store.saveOverrides(
          SettingsScope.global,
          '',
          const ReadingOverrides(
            background: ReadingBackground.gray,
            spacing: 4,
          ),
        );
        final profile = await store.createProfile(
          'Tuned',
          from: const ReadingOverrides(
            mode: ReadingMode.manga,
            background: ReadingBackground.sepia,
            spacing: 12,
          ),
        );
        await store.assignProfile('library', profile.id);
        var settings = await store.settings(manifest).first;
        expect(settings.background, ReadingBackground.sepia, reason: 'profile');
        expect(settings.spacing, 12);
        await store.saveOverrides(
          SettingsScope.library,
          'library',
          ReadingOverrides(profileId: profile.id, spacing: 20),
        );
        settings = await store.settings(manifest).first;
        expect(settings.spacing, 20, reason: 'library beats the profile');
        expect(settings.background, ReadingBackground.sepia);
        await store.saveOverrides(
          SettingsScope.book,
          manifest.bookId,
          const ReadingOverrides(background: ReadingBackground.black),
        );
        expect(
          (await store.settings(manifest).first).background,
          ReadingBackground.black,
          reason: 'book beats the profile',
        );
      },
    );

    test('editing a profile reaches every library that uses it live', () async {
      final profile = await store.createProfile(
        'Shared',
        from: ReadingProfile.forMode(ReadingMode.comics).overrides,
      );
      await store.assignProfile('library', profile.id);
      final emitted = <ReadingSettings>[];
      final subscription = store.settings(manifest).listen(emitted.add);
      addTearDown(subscription.cancel);
      await pumpEventQueue();
      expect(emitted.last.direction, ReadingDirection.leftToRight);
      final stored = await store.overrides(SettingsScope.profile, profile.id);
      await store.saveOverrides(
        SettingsScope.profile,
        profile.id,
        ReadingOverrides.fromJson({
          ...stored.toJson(),
          'direction': 'rightToLeft',
        }),
      );
      await pumpEventQueue();
      expect(emitted.last.direction, ReadingDirection.rightToLeft);
    });

    test(
      'deleting a profile returns its libraries to the app defaults',
      () async {
        final profile = await store.createProfile(
          'Gone',
          from: ReadingProfile.forMode(ReadingMode.webtoon).overrides,
        );
        await store.assignProfile('library', profile.id);
        await store.assignProfile('other-library', 'builtin-manga');
        await store.saveOverrides(
          SettingsScope.series,
          'series',
          const ReadingOverrides(spacing: 8),
        );
        expect(
          (await store.settings(manifest).first).mode,
          ReadingMode.webtoon,
        );
        await store.deleteProfile(profile.id);
        expect(await store.customProfiles().first, isEmpty);
        expect(
          (await store.overrides(SettingsScope.library, 'library')).profileId,
          isNull,
        );
        final settings = await store.settings(manifest).first;
        expect(settings.mode, ReadingMode.comics);
        expect(settings.spacing, 8, reason: 'series settings are kept');
        expect(
          (await store.overrides(
            SettingsScope.library,
            'other-library',
          )).profileId,
          'builtin-manga',
          reason: 'other libraries are untouched',
        );
      },
    );

    test(
      'a missing profile is ignored instead of breaking the reader',
      () async {
        await store.saveOverrides(
          SettingsScope.library,
          'library',
          const ReadingOverrides(profileId: 'p-vanished', spacing: 6),
        );
        final settings = await store.settings(manifest).first;
        expect(settings.mode, ReadingMode.comics);
        expect(settings.spacing, 6);
      },
    );

    test(
      'assigning replaces library overrides; none restores app defaults',
      () async {
        await store.saveOverrides(
          SettingsScope.library,
          'library',
          const ReadingOverrides(mode: ReadingMode.webtoon, spacing: 9),
        );
        await store.assignProfile('library', 'builtin-comics');
        final library = await store.overrides(SettingsScope.library, 'library');
        expect(library.profileId, 'builtin-comics');
        expect(library.mode, isNull);
        expect(library.spacing, isNull);
        await store.assignProfile('library', null);
        expect(
          (await store.libraryDefaults().first).containsKey('library'),
          isFalse,
        );
        await expectLater(
          store.assignProfile('library', 'p-unknown'),
          throwsArgumentError,
        );
      },
    );
  });

  group('serialisation', () {
    test('profile identity survives JSON and is validated', () {
      final value = ReadingOverrides.fromJson(
        const ReadingOverrides(profileId: 'p-1', profileName: 'Name').toJson(),
      );
      expect(value.profileId, 'p-1');
      expect(value.profileName, 'Name');
      expect(ReadingOverrides.fromJson({}).profileId, isNull);
      expect(
        () => ReadingOverrides.fromJson({'profileName': ' '}),
        throwsFormatException,
      );
      expect(
        () => ReadingOverrides.fromJson({'profileId': ''}),
        throwsFormatException,
      );
    });
  });
}
