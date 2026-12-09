import 'dart:convert';

import '../../../core/storage/app_database.dart';

/// Whether to look for a release at launch, and which release was already
/// offered. Kept apart from the UI preferences so that neither is saved in, or
/// restored from, a settings backup.
final class UpdatePreferences {
  const UpdatePreferences({this.checkAtLaunch = true, this.promptedVersion});
  final bool checkAtLaunch;
  final String? promptedVersion;

  UpdatePreferences copyWith({bool? checkAtLaunch, String? promptedVersion}) =>
      UpdatePreferences(
        checkAtLaunch: checkAtLaunch ?? this.checkAtLaunch,
        promptedVersion: promptedVersion ?? this.promptedVersion,
      );

  Map<String, Object?> toJson() => {
    'checkAtLaunch': checkAtLaunch,
    'promptedVersion': promptedVersion,
  };

  factory UpdatePreferences.fromJson(Map<String, dynamic> json) =>
      UpdatePreferences(
        checkAtLaunch: json['checkAtLaunch'] != false,
        promptedVersion: json['promptedVersion'] is String
            ? json['promptedVersion'] as String
            : null,
      );
}

final class UpdatePreferencesStore {
  UpdatePreferencesStore(this.database);
  final AppDatabase database;

  static const _key = 'updates';

  UpdatePreferences _decode(String? payload) {
    if (payload == null) return const UpdatePreferences();
    try {
      return UpdatePreferences.fromJson(
        jsonDecode(payload) as Map<String, dynamic>,
      );
    } catch (_) {
      return const UpdatePreferences();
    }
  }

  Stream<UpdatePreferences> watch() =>
      (database.select(database.appPreferences)
            ..where((row) => row.key.equals(_key)))
          .watchSingleOrNull()
          .map((row) => _decode(row?.payload))
          .distinct(
            (a, b) =>
                a.checkAtLaunch == b.checkAtLaunch &&
                a.promptedVersion == b.promptedVersion,
          );

  Future<UpdatePreferences> read() async => _decode(
    (await (database.select(
      database.appPreferences,
    )..where((row) => row.key.equals(_key))).getSingleOrNull())?.payload,
  );

  Future<void> update(UpdatePreferences Function(UpdatePreferences) change) =>
      database.transaction(() async {
        final next = change(await read());
        await database
            .into(database.appPreferences)
            .insertOnConflictUpdate(
              AppPreferencesCompanion.insert(
                key: _key,
                payload: jsonEncode(next.toJson()),
              ),
            );
      });
}
