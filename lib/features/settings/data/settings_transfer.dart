import 'dart:convert';
import 'dart:isolate';

import 'package:drift/drift.dart';

import '../../../core/storage/app_database.dart';
import '../../../reader/data/raster_bookmarks.dart';
import '../../../reader/domain/ebook_locator.dart';
import '../../../reader/domain/reading_profiles.dart';
import '../../../reader/domain/reading_settings.dart';
import '../domain/ui_preferences.dart';
import 'ui_preferences_store.dart';

/// No credentials, media files, progress, downloads or pending operations.
/// Files include account tuning and local bookmarks. All input is validated before a transaction can write.
final class SettingsTransfer {
  SettingsTransfer(this.database, this.account);
  final AppDatabase database;
  final String account;
  static const maxBytes = 4 * 1024 * 1024;

  Future<Uint8List> export() async {
    // Exact JSON-account prefixes keep other accounts' rows out of the worker.
    // Their final comma has the next lexical bound '-', so the primary-key
    // index can serve both ranges without LIKE wildcards or a table scan.
    final bookmarkPrefixes = [
      for (final kind in ['ebook', 'raster'])
        '$kind-bookmarks:[${jsonEncode(account)},',
    ];
    final data = await database.transaction(() async {
      final ui = await (database.select(
        database.appPreferences,
      )..where((r) => r.key.equals('ui'))).getSingleOrNull();
      final preferences =
          await (database.select(database.readingPreferences)..where(
                (r) =>
                    r.accountId.equals(account) &
                    r.scope.isIn(SettingsScope.values.map((s) => s.name)),
              ))
              .get();
      final bookmarks = await database
          .customSelect(
            'SELECT key,payload FROM app_preferences WHERE (key>=? AND key<?) OR (key>=? AND key<?)',
            variables: [
              for (final prefix in bookmarkPrefixes) ...[
                Variable(prefix),
                Variable('${prefix.substring(0, prefix.length - 1)}-'),
              ],
            ],
          )
          .get()
          .then(
            (rows) => rows
                .map(
                  (r) => AppPreference(
                    key: r.read<String>('key'),
                    payload: r.read<String>('payload'),
                  ),
                )
                .toList(),
          );
      return (
        ui: ui?.payload,
        preferences: [
          for (final p in preferences)
            (scope: p.scope, id: p.scopeId, payload: p.payload),
        ],
        bookmarks: [
          for (final b in bookmarks) (key: b.key, payload: b.payload),
        ],
      );
    });
    return _exportWorker(data, account);
  }

  Future<Map<String, dynamic>> inspect(Uint8List bytes) {
    if (bytes.length > maxBytes) {
      throw const FormatException('Backup exceeds size limit');
    }
    return Isolate.run(() => validate(jsonDecode(utf8.decode(bytes))));
  }

  /// Validates an untrusted settings file and returns its normalized form.
  /// Every malformed shape, type or value throws [FormatException].
  static Map<String, dynamic> validate(Object? raw) =>
      _Backup.parse(raw).toJson();

  Future<void> apply(Map<String, dynamic> preview) async {
    // Revalidate; callers cannot bypass inspection by constructing a map.
    final checked = await _validateWorker(preview);
    if (!checked.portable && checked.account != account) {
      throw const FormatException(
        'This backup belongs to another server or account.',
      );
    }
    await database.transaction(() async {
      final current = await UiPreferencesStore(database).watch().first;
      await UiPreferencesStore(database).save(
        UiPreferences.fromJson({
          ...checked.ui,
          'setupCompleted': current.setupCompleted,
          'setupStep': current.setupStep,
          'setupVersion': UiPreferences.setupVersion,
        }),
      );
      for (final p in checked.preferences) {
        await database.customUpdate(
          'INSERT INTO reading_preferences(account_id,scope,scope_id,payload) VALUES (?,?,?,?) ON CONFLICT(account_id,scope,scope_id) DO UPDATE SET payload=excluded.payload WHERE reading_preferences.payload<>excluded.payload',
          variables: [
            Variable(account),
            Variable(p.scope.name),
            Variable(p.id),
            Variable(jsonEncode(p.value)),
          ],
          updates: {database.readingPreferences},
        );
      }
      for (final b in checked.bookmarks) {
        final key = '${b.kind}-bookmarks:${jsonEncode([account, b.book])}';
        final existing = await database
            .customSelect(
              'SELECT payload FROM app_preferences WHERE key=?',
              variables: [Variable(key)],
            )
            .getSingleOrNull();
        final previous = existing?.read<String>('payload');
        final payload = await _mergeWorker(previous, b);
        await database.customUpdate(
          'INSERT INTO app_preferences(key,payload) VALUES (?,?) ON CONFLICT(key) DO UPDATE SET payload=excluded.payload WHERE app_preferences.payload<>excluded.payload',
          variables: [Variable(key), Variable(payload)],
          updates: {database.appPreferences},
        );
      }
    });
  }
}

typedef _ExportRows = ({
  String? ui,
  List<({String scope, String id, String payload})> preferences,
  List<({String key, String payload})> bookmarks,
});

typedef _Json = Map<String, Object?>;

/// Runs a decoder over untrusted input. Model decoders report schema
/// mismatches through casts and lookups; the import surface only exposes
/// [FormatException], so those failures are translated here.
T _decode<T>(String message, T Function() decode) {
  try {
    return decode();
  } on FormatException {
    rethrow;
  } on TypeError {
    throw FormatException(message);
  } on StateError {
    throw FormatException(message);
  } on ArgumentError {
    throw FormatException(message);
  }
}

final class _Preference {
  const _Preference(this.scope, this.id, this.value);
  final SettingsScope scope;
  final String id;
  final _Json value;
}

final class _Bookmarks {
  const _Bookmarks(this.kind, this.book, this.values);
  final String kind;
  final String book;
  final List<_Json> values;
  bool get ebook => kind == 'ebook';
}

final class _Backup {
  const _Backup({
    required this.portable,
    required this.account,
    required this.ui,
    required this.preferences,
    required this.bookmarks,
  });
  final bool portable;
  final String? account;
  final _Json ui;
  final List<_Preference> preferences;
  final List<_Bookmarks> bookmarks;

  static _Backup parse(Object? raw) {
    if (raw is! _Json ||
        raw['format'] != 'inkora-settings' ||
        raw['version'] != 1) {
      throw const FormatException('Invalid backup format or version');
    }
    final portable = raw['portable'];
    if (portable is! bool) {
      throw const FormatException('Invalid backup format or version');
    }
    final account = raw['account'];
    if (!portable && (account is! String || account.length > 4096)) {
      throw const FormatException('Missing backup account');
    }
    final rawUi = raw['ui'];
    if (rawUi is! _Json) {
      throw const FormatException('Invalid UI preferences');
    }
    final ui =
        _decode(
            'Invalid UI preferences',
            () => UiPreferences.fromJson(rawUi),
          ).toJson()
          ..remove('setupCompleted')
          ..remove('setupStep')
          ..remove('setupVersion');
    final prefs = raw['preferences'];
    final bookmarks = raw['bookmarks'];
    if (prefs is! List<Object?> ||
        prefs.length > 20000 ||
        bookmarks is! List<Object?> ||
        bookmarks.length > 10000 ||
        portable && bookmarks.isNotEmpty) {
      throw const FormatException('Invalid backup entries');
    }
    return _Backup(
      portable: portable,
      account: portable ? null : account as String,
      ui: ui,
      preferences: _preferences(prefs, portable: portable),
      bookmarks: _bookmarks(bookmarks),
    );
  }

  static List<_Preference> _preferences(
    List<Object?> raw, {
    required bool portable,
  }) {
    final identities = <String>{};
    final normalized = <_Preference>[];
    for (final p in raw) {
      if (p is! Map) throw const FormatException('Invalid reading preferences');
      final scopeName = p['scope'];
      final id = p['id'];
      final rawValue = p['value'];
      if (scopeName is! String ||
          id is! String ||
          id.length > 1024 ||
          rawValue is! _Json) {
        throw const FormatException('Invalid reading preferences');
      }
      final scope = SettingsScope.values
          .where((value) => value.name == scopeName)
          .firstOrNull;
      if (scope == null ||
          (scope == SettingsScope.global) != (id == '') ||
          portable && scope != SettingsScope.global ||
          !identities.add('${scope.name}:$id')) {
        throw const FormatException('Invalid preference scope');
      }
      final value = _decode('Invalid reading preferences', () {
        final value = ReadingOverrides.fromJson(rawValue);
        ReadingSettings.resolve([value]);
        return value;
      });
      if (scope != SettingsScope.book && value.libraryDefaults) {
        throw const FormatException('Invalid library binding');
      }
      // A profile is stored under its own name; only libraries name a profile.
      if ((scope == SettingsScope.profile) != (value.profileName != null) ||
          (scope == SettingsScope.profile && ReadingProfile.isBuiltInId(id)) ||
          (scope != SettingsScope.library && value.profileId != null)) {
        throw const FormatException('Invalid reading profile');
      }
      normalized.add(_Preference(scope, id, value.toJson()));
    }
    return normalized;
  }

  static List<_Bookmarks> _bookmarks(List<Object?> raw) {
    final identities = <String>{};
    final normalized = <_Bookmarks>[];
    for (final b in raw) {
      if (b is! Map) throw const FormatException('Invalid bookmarks');
      final kind = b['kind'];
      final book = b['book'];
      final values = b['values'];
      if (kind is! String ||
          !{'ebook', 'raster'}.contains(kind) ||
          book is! String ||
          book.isEmpty ||
          book.length > 1024 ||
          values is! List<Object?> ||
          values.length > 200 ||
          !identities.add('$kind:$book')) {
        throw const FormatException('Invalid bookmarks');
      }
      final checked = <_Json>[];
      for (final v in values) {
        if (v is! _Json) throw const FormatException('Invalid bookmark');
        _decode('Invalid bookmark', () {
          if (kind == 'raster') {
            RasterBookmark.fromJson(v);
          } else {
            EbookLocator(v);
          }
        });
        checked.add(v);
      }
      normalized.add(_Bookmarks(kind, book, checked));
    }
    return normalized;
  }

  Map<String, dynamic> toJson() => {
    'format': 'inkora-settings',
    'version': 1,
    'portable': portable,
    if (!portable) 'account': account,
    'ui': ui,
    'preferences': [
      for (final p in preferences)
        <String, dynamic>{'scope': p.scope.name, 'id': p.id, 'value': p.value},
    ],
    'bookmarks': [
      for (final b in bookmarks)
        <String, dynamic>{'kind': b.kind, 'book': b.book, 'values': b.values},
    ],
  };
}

Future<Uint8List> _exportWorker(_ExportRows data, String accountId) =>
    Isolate.run(() {
      final ui =
          UiPreferences.fromJson(
              data.ui == null
                  ? {}
                  : jsonDecode(data.ui!) as Map<String, dynamic>,
            ).toJson()
            ..remove('setupCompleted')
            ..remove('setupStep')
            ..remove('setupVersion');
      final bookmarks = <Object>[];
      for (final b in data.bookmarks) {
        final raster = b.key.startsWith('raster-');
        final identity =
            jsonDecode(b.key.substring(raster ? 17 : 16)) as List<Object?>;
        if (identity.length == 2 && identity[0] == accountId) {
          bookmarks.add({
            'kind': raster ? 'raster' : 'ebook',
            'book': identity[1],
            'values': jsonDecode(b.payload),
          });
        }
      }
      final result = <String, dynamic>{
        'format': 'inkora-settings',
        'version': 1,
        'portable': false,
        'account': accountId,
        'ui': ui,
        'preferences': [
          for (final p in data.preferences)
            {'scope': p.scope, 'id': p.id, 'value': jsonDecode(p.payload)},
        ],
        'bookmarks': bookmarks,
      };
      final bytes = Uint8List.fromList(utf8.encode(jsonEncode(result)));
      if (bytes.length > SettingsTransfer.maxBytes) {
        throw const FormatException('Backup exceeds size limit');
      }
      return bytes;
    });

Future<String> _mergeWorker(String? previous, _Bookmarks b) => Isolate.run(() {
  final values = <String, Object?>{};
  String identity(Object? raw) {
    if (raw is! Map) throw const FormatException('Invalid bookmark');
    return b.ebook
        ? EbookLocator(Map<String, dynamic>.from(raw)).bookmarkKey
        : '${raw['revision']}:${raw['page']}:${raw['fraction']}';
  }

  final stored = previous == null ? const <Object?>[] : jsonDecode(previous);
  if (stored is! List<Object?>) {
    throw const FormatException('Invalid stored bookmarks');
  }
  for (final v in stored) {
    values[identity(v)] = v;
  }
  for (final v in b.values) {
    values[identity(v)] = v;
  }
  if (values.length > 200) {
    throw const FormatException('Bookmark limit reached');
  }
  return jsonEncode(values.values.toList());
});

Future<_Backup> _validateWorker(Map<String, dynamic> preview) =>
    Isolate.run(() => _Backup.parse(preview));
