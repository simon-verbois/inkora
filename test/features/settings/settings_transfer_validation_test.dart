import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/settings/data/settings_transfer.dart';
import 'package:inkora/reader/data/raster_bookmarks.dart';
import 'package:inkora/reader/domain/reading_settings.dart';

Map<String, Object?> backup({
  bool portable = false,
  Object? account = 'a',
  Object? ui = const <String, Object?>{},
  Object? preferences,
  Object? bookmarks,
}) => {
  'format': 'inkora-settings',
  'version': 1,
  'portable': portable,
  'account': account,
  'ui': ui,
  'preferences':
      preferences ??
      [
        {
          'scope': 'global',
          'id': '',
          'value': const ReadingOverrides(mode: ReadingMode.webtoon).toJson(),
        },
      ],
  'bookmarks':
      bookmarks ??
      [
        {
          'kind': 'raster',
          'book': 'book',
          'values': [const RasterBookmark('v', 2, .4, 'Scene').toJson()],
        },
      ],
};

Map<String, Object?> preference(Object? scope, Object? id, Object? value) => {
  'scope': scope,
  'id': id,
  'value': value,
};

Map<String, Object?> bookmark(Object? kind, Object? book, Object? values) => {
  'kind': kind,
  'book': book,
  'values': values,
};

void main() {
  final webtoon = const ReadingOverrides(mode: ReadingMode.webtoon).toJson();
  final raster = const RasterBookmark('v', 2, .4, 'Scene').toJson();

  test('valid files normalize without setup state or unknown fields', () {
    final file = backup(
      ui: {'appearance': 'ocean', 'setupCompleted': true, 'setupStep': 3},
      bookmarks: [
        {
          ...bookmark('raster', 'book', [raster]),
          'extra': true,
        },
      ],
    );
    final value = SettingsTransfer.validate(jsonDecode(jsonEncode(file)));
    expect(value['account'], 'a');
    expect(value['portable'], isFalse);
    final ui = value['ui'] as Map<String, Object?>;
    expect(ui['appearance'], 'ocean');
    expect(ui.containsKey('setupCompleted'), isFalse);
    expect(ui.containsKey('setupStep'), isFalse);
    final preferences = value['preferences'] as List<Object?>;
    expect(preferences.single, {'scope': 'global', 'id': '', 'value': webtoon});
    expect((value['bookmarks'] as List<Object?>).single, {
      'kind': 'raster',
      'book': 'book',
      'values': [raster],
    });
    // A normalized preview validates again unchanged (apply revalidates).
    expect(SettingsTransfer.validate(value), value);
  });

  test(
    'reader device settings and accessibility options travel with the UI',
    () {
      final value = SettingsTransfer.validate(
        backup(
          ui: {
            'reader': {
              'keepScreenOn': false,
              'orientation': 'landscape',
              'brightness': .4,
              'edgeTap': 'turnPage',
              'reverseEdgeTaps': true,
              'doubleTapZoom': true,
              'unknown': 1,
            },
            'highContrast': true,
            'largeTouchTargets': true,
          },
        ),
      );
      final ui = value['ui'] as Map<String, Object?>;
      expect(ui['reader'], {
        'keepScreenOn': false,
        'orientation': 'landscape',
        'brightness': .4,
        'edgeTap': 'turnPage',
        'reverseEdgeTaps': true,
        'doubleTapZoom': true,
      });
      expect(ui['highContrast'], isTrue);
      expect(ui['largeTouchTargets'], isTrue);
      // Older backups without these keys import the defaults.
      final old =
          SettingsTransfer.validate(backup())['ui'] as Map<String, Object?>;
      expect((old['reader'] as Map)['keepScreenOn'], isTrue);
      expect((old['reader'] as Map)['edgeTap'], 'controls');
      expect(old['highContrast'], isFalse);
      expect(SettingsTransfer.validate(value), value);
    },
  );

  group('reading profiles', () {
    final profile = const ReadingOverrides(
      mode: ReadingMode.manga,
      profileName: 'Night manga',
    ).toJson();
    final library = const ReadingOverrides(profileId: 'p-night').toJson();

    test('custom profiles and library bindings travel with the backup', () {
      final value = SettingsTransfer.validate(
        backup(
          preferences: [
            preference('profile', 'p-night', profile),
            preference('library', 'library-a', library),
          ],
        ),
      );
      final preferences = value['preferences'] as List<Object?>;
      expect(preferences, [
        {'scope': 'profile', 'id': 'p-night', 'value': profile},
        {'scope': 'library', 'id': 'library-a', 'value': library},
      ]);
      expect(SettingsTransfer.validate(value), value);
    });

    final invalid = <String, Object?>{
      'a nameless profile': preference(
        'profile',
        'p-night',
        const ReadingOverrides(mode: ReadingMode.manga).toJson(),
      ),
      'a profile without an id': preference('profile', '', profile),
      'a built-in id': preference('profile', 'builtin-manga', profile),
      'a name on a library': preference('library', 'library-a', profile),
      'a binding on a series': preference('series', 'series-a', library),
    };
    for (final entry in invalid.entries) {
      test('reject ${entry.key}', () {
        expect(
          () => SettingsTransfer.validate(backup(preferences: [entry.value])),
          throwsFormatException,
        );
      });
    }

    test('portable files carry no profiles', () {
      expect(
        () => SettingsTransfer.validate(
          backup(
            portable: true,
            account: null,
            preferences: [preference('profile', 'p-night', profile)],
          ),
        ),
        throwsFormatException,
      );
    });
  });

  test('portable files drop the account and keep global preferences', () {
    final value = SettingsTransfer.validate(
      backup(portable: true, account: null, bookmarks: const <Object?>[]),
    );
    expect(value.containsKey('account'), isFalse);
    expect(value['preferences'], hasLength(1));
  });

  final malformed = <String, Object?>{
    'top-level list': <Object?>[],
    'top-level string': 'https://example.com',
    'null': null,
    'wrong format': {...backup(), 'format': 'other'},
    'unsupported version': {...backup(), 'version': 2},
    'string version': {...backup(), 'version': '1'},
    'portable not a bool': {...backup(), 'portable': 'yes'},
    'missing account': backup(account: null),
    'numeric account': backup(account: 7),
    'oversized account': backup(account: 'a' * 4097),
    'ui not a map': backup(ui: 'dark'),
    'ui list': backup(ui: <Object?>[]),
    'preferences not a list': backup(preferences: {'scope': 'global'}),
    'bookmarks not a list': backup(bookmarks: 'none'),
    'preference not a map': backup(preferences: ['global']),
    'unknown scope': backup(preferences: [preference('chapter', 'x', webtoon)]),
    'numeric scope': backup(preferences: [preference(1, '', webtoon)]),
    'numeric id': backup(preferences: [preference('global', 0, webtoon)]),
    'oversized id': backup(
      preferences: [preference('book', 'b' * 1025, webtoon)],
    ),
    'global with id': backup(preferences: [preference('global', 'x', webtoon)]),
    'book without id': backup(preferences: [preference('book', '', webtoon)]),
    'duplicate preference': backup(
      preferences: [
        preference('global', '', webtoon),
        preference('global', '', webtoon),
      ],
    ),
    'value not a map': backup(preferences: [preference('global', '', 'x')]),
    'unknown mode': backup(
      preferences: [
        preference('global', '', {'mode': 'sideways'}),
      ],
    ),
    'mistyped spacing': backup(
      preferences: [
        preference('global', '', {'spacing': 'wide'}),
      ],
    ),
    'out of range spacing': backup(
      preferences: [
        preference('global', '', {'spacing': 1000}),
      ],
    ),
    'library binding outside book scope': backup(
      preferences: [
        preference('global', '', {'libraryDefaults': true}),
      ],
    ),
    'portable book preference': backup(
      portable: true,
      bookmarks: const <Object?>[],
      preferences: [preference('book', 'b', webtoon)],
    ),
    'portable bookmarks': backup(portable: true),
    'bookmark not a map': backup(bookmarks: ['raster']),
    'unknown bookmark kind': backup(
      bookmarks: [
        bookmark('pdf', 'book', [raster]),
      ],
    ),
    'empty bookmark book': backup(
      bookmarks: [
        bookmark('raster', '', [raster]),
      ],
    ),
    'numeric bookmark book': backup(
      bookmarks: [
        bookmark('raster', 3, [raster]),
      ],
    ),
    'bookmark values not a list': backup(
      bookmarks: [bookmark('raster', 'book', raster)],
    ),
    'too many bookmark values': backup(
      bookmarks: [bookmark('raster', 'book', List.filled(201, raster))],
    ),
    'duplicate bookmark book': backup(
      bookmarks: [
        bookmark('raster', 'book', [raster]),
        bookmark('raster', 'book', [raster]),
      ],
    ),
    'bookmark value not a map': backup(
      bookmarks: [
        bookmark('raster', 'book', ['page 2']),
      ],
    ),
    'raster bookmark missing fields': backup(
      bookmarks: [
        bookmark('raster', 'book', [
          {'revision': 'v'},
        ]),
      ],
    ),
    'raster bookmark mistyped page': backup(
      bookmarks: [
        bookmark('raster', 'book', [
          {...raster, 'page': '2'},
        ]),
      ],
    ),
    'raster bookmark out of range': backup(
      bookmarks: [
        bookmark('raster', 'book', [
          {...raster, 'fraction': 2},
        ]),
      ],
    ),
    'ebook bookmark without href': backup(
      bookmarks: [
        bookmark('ebook', 'epub', [
          {'type': 'application/xhtml+xml', 'locations': <String, Object?>{}},
        ]),
      ],
    ),
  };
  for (final MapEntry(key: name, value: file) in malformed.entries) {
    test('rejects $name with a FormatException', () {
      expect(() => SettingsTransfer.validate(file), throwsFormatException);
    });
  }

  group('with a database', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    test(
      'inspect rejects decoded JSON that is not a settings object',
      () async {
        final transfer = SettingsTransfer(db, 'a');
        for (final text in ['[]', '"text"', '42', 'null']) {
          await expectLater(
            transfer.inspect(Uint8List.fromList(utf8.encode(text))),
            throwsFormatException,
            reason: text,
          );
        }
      },
    );

    test('apply rejects malformed previews before any write', () async {
      final transfer = SettingsTransfer(db, 'a');
      for (final name in [
        'unknown scope',
        'raster bookmark missing fields',
        'mistyped spacing',
      ]) {
        await expectLater(
          transfer.apply(malformed[name]! as Map<String, dynamic>),
          throwsFormatException,
          reason: name,
        );
      }
      expect(await db.select(db.appPreferences).get(), isEmpty);
      expect(await db.select(db.readingPreferences).get(), isEmpty);
    });

    test('apply rejects corrupt stored bookmarks and rolls back', () async {
      final key = 'raster-bookmarks:${jsonEncode(['a', 'book'])}';
      await db.customStatement(
        'INSERT INTO app_preferences(key,payload) VALUES (?,?)',
        [key, '{"not":"a list"}'],
      );
      await expectLater(
        SettingsTransfer(db, 'a').apply(backup()),
        throwsFormatException,
      );
      final rows = await db.select(db.appPreferences).get();
      expect(rows.map((row) => row.key), [key]);
      expect(await db.select(db.readingPreferences).get(), isEmpty);
    });

    test('valid previews apply preferences and merge bookmarks', () async {
      final transfer = SettingsTransfer(db, 'a');
      await transfer.apply(backup());
      expect(await RasterBookmarks(db, 'a', 'book').read(), hasLength(1));
      final rows = await db.select(db.readingPreferences).get();
      expect(rows.single.scope, 'global');
      expect(jsonDecode(rows.single.payload), webtoon);
    });
  });
}
